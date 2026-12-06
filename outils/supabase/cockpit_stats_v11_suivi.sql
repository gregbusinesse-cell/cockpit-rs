-- Cockpit v11, onglet « Suivi » : les événements des 7 derniers jours de l'onboarding, des paywalls, de la relance, du web
-- et des nouveautés, comptés par une clé sans donnée de santé (page, source, étape), appareils de l'équipe retirés.
-- Précalculé toutes les heures. Objets nouveaux seulement, lecture des tables de l'app. Retour : cockpit_stats_v11_suivi_retour.sql.
create table if not exists cockpit_stats.suivi_cache (
  seul boolean primary key default true check (seul),
  calcule timestamptz not null default now(),
  contenu jsonb not null
);
alter table cockpit_stats.suivi_cache enable row level security;
revoke all on cockpit_stats.suivi_cache from public, anon, authenticated;

create or replace function cockpit_stats.suivi_calculer() returns integer
language plpgsql security definer set search_path = '' set statement_timeout = '150s' as $f$
declare
  v_de timestamptz := now() - interval '7 days';
  v jsonb;
begin
  if not pg_try_advisory_xact_lock(hashtext('cockpit_stats.suivi')) then return 0; end if;
  with e as (
    select x.device_id, x.ts, x.event, x.props, x.country, x.lang, x.app_version
    from public.app_events x
    where x.received_at >= v_de and not x.is_test
      and (x.event ~ '^(onboarding_|paywall_|purchase_|winback_|trial_|quiz_|courses_|ai_|offer_|free_nudge_|premium_lock_|product_|shopping_scan_|home_courses_|referral_second_offer_|ingredients_photo_|photo_)'
           or x.event in ('lookup_not_found', 'scan_product_not_found', 'subscription_success', 'daily_offer_shown',
                          'language_changed', 'pay_in_app_tapped', 'session_started', 'restrictions_set'))
      and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id)
  ),
  k as (
    select device_id, ts, event,
      left(coalesce(case
        when event in ('onboarding_step_viewed', 'onboarding_step_time') then props->>'step_id'
        when event = 'onboarding_tap' then concat(props->>'step', '|', props->>'element',
             case when props->>'element' = 'trap_card' then '=' || (props->>'label') end)
        when event in ('onboarding_answered', 'paywall_step', 'ai_instant_step') then props->>'step'
        when event in ('paywall_shown', 'paywall_continued_free', 'paywall_close_tapped', 'paywall_left', 'paywall_plan_selected',
                       'paywall_restore', 'subscription_success') then props->>'source'
        when event = 'paywall_design_assigned' then props->>'paywall_design'
        when event in ('purchase_cancelled', 'purchase_failed') then props->>'placement'
        when event in ('purchase_started', 'purchase_completed') then props->>'package_type'
        when event in ('ai_lookup_result', 'lookup_not_found', 'ai_photo_read_result') then props->>'status'
      end, ''), 60) cle
    from e where event <> 'session_started'
    union all
    select device_id, ts, 'pays', coalesce(nullif(country, ''), '??') from e where event = 'session_started'
    union all
    select device_id, ts, 'langue', coalesce(nullif(lang, ''), '??') from e where event = 'session_started'
    union all
    select device_id, ts, 'version', coalesce(nullif(app_version, ''), '??') from e where event = 'session_started'
    union all
    select device_id, ts, 'pays_boutique', left(upper(props->>'store_country'), 3) from e
      where event = 'paywall_shown' and props->>'store_country' is not null
    union all
    select null, s.event_at, 'stripe', concat(s.type, case when s.period_type = 'TRIAL' then ' (essai)' end)
      from public.store_events s where s.environment = 'PRODUCTION' and s.store = 'STRIPE' and s.event_at >= v_de
  ),
  g as (
    -- la clé « * » : le total de l'événement, ses appareils comptés une seule fois
    select event, case when grouping(cle) = 1 then '*' else cle end cle, count(*) n, count(distinct device_id) appareils, max(ts) dernier
    from k group by grouping sets ((event, cle), (event))
  )
  -- une case d'onboarding de moins de 5 appareils ne donne pas son compte
  select jsonb_build_object('depuis', v_de, 'jours', 7, 'lignes', coalesce(jsonb_agg(jsonb_build_array(event, cle,
           case when event like 'onboarding%' and appareils < 5 then null else n end,
           case when event like 'onboarding%' and appareils < 5 then null else appareils end,
           dernier) order by event, cle), '[]'))
    into v from g;
  insert into cockpit_stats.suivi_cache (seul, calcule, contenu) values (true, now(), v)
  on conflict (seul) do update set calcule = now(), contenu = excluded.contenu;
  return jsonb_array_length(v->'lignes');
end
$f$;
revoke all on function cockpit_stats.suivi_calculer() from public, anon, authenticated;

create or replace function public.cockpit_stats_suivi() returns jsonb
language sql stable security definer set search_path = '' as $f$
  select contenu || jsonb_build_object('calcule', calcule) from cockpit_stats.suivi_cache;
$f$;
revoke all on function public.cockpit_stats_suivi() from public, anon, authenticated;
grant execute on function public.cockpit_stats_suivi() to service_role;

select cron.schedule('cockpit-stats-suivi', '17 * * * *', 'select cockpit_stats.suivi_calculer()');
