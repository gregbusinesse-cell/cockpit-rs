-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION cockpit_stats.cumuler_jour(p_jour date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_de timestamptz := (p_jour::timestamp at time zone 'Europe/Paris');
  v_a timestamptz := ((p_jour + 1)::timestamp at time zone 'Europe/Paris');
begin
  -- Un jour dont le brut a commencé à être purgé garde ses cumuls tels quels.
  if p_jour < current_date - 13 then return; end if;

  drop table if exists pg_temp.j;
  create temp table j on commit drop as
    select ts, device_id, session_id, event, screen, build, props,
           coalesce(country, '??') pays, coalesce(platform, '?') plateforme
    from public.app_events
    where received_at >= v_de and received_at < v_a + interval '3 days'
      and ts >= v_de and ts < v_a and not is_test;
  create index on pg_temp.j (event);

  delete from cockpit_stats.cumul_jour where jour = p_jour;

  insert into cockpit_stats.cumul_jour (jour, pays, plateforme, mesure, cle, sous, n, appareils, somme)
  select p_jour, pays, plateforme, mesure, left(coalesce(cle, '?'), 120), left(coalesce(sous, ''), 120),
         count(*), count(distinct device_id), coalesce(sum(val), 0)
  from (
    select pays, plateforme, device_id, 'actifs'::text mesure, 'tous'::text cle, ''::text sous, null::numeric val from pg_temp.j
    union all
    select pays, plateforme, device_id, 'evenement', event, '', null from pg_temp.j where event <> 'tap_zone'
    union all
    select pays, plateforme, device_id, 'ecran', coalesce(props->>'section', 'autre'),
           regexp_replace(coalesce(screen, '?'), '/[0-9a-f-]{8,}|/[0-9]+', '/:id', 'g'),
           case when props->>'seconds' ~ '^\d+(\.\d+)?$' then least((props->>'seconds')::numeric, 3600) end
      from pg_temp.j where event = 'screen_time'
    union all
    select pays, plateforme, device_id, 'sortie_rapide', coalesce(props->>'section', 'autre'), '', null
      from pg_temp.j where event = 'screen_time' and props->>'quick_exit' = 'true'
    union all
    select pays, plateforme, device_id, 'accueil', coalesce(props->>'card', props->>'step', props->>'tab', props->>'section'), event, null
      from pg_temp.j where event in ('home_card_tapped','home_progress_step_tapped','home_tab_changed','home_saved_item_tapped','home_contribution_tapped')
    union all
    select pays, plateforme, device_id, 'scan', coalesce(props->>'verdict', 'inconnu'), '', null from pg_temp.j where event = 'scan_completed'
    union all
    -- boutons : les éléments nommés (accueil, onboarding), puis les zones nommées à partir de la prochaine version
    select pays, plateforme, device_id, 'bouton', coalesce(nullif(props->>'label', ''), props->>'element'),
           coalesce(props->>'step', screen), null
      from pg_temp.j where event in ('ui_tap','onboarding_tap') and coalesce(nullif(props->>'label', ''), props->>'element') is not null
    union all
    select pays, plateforme, device_id, 'zone_nommee', props->>'label',
           regexp_replace(coalesce(screen, '?'), '/[0-9a-f-]{8,}|/[0-9]+', '/:id', 'g'), null
      from pg_temp.j where event = 'tap_zone' and coalesce(props->>'label', '') <> '' and props->>'tappable' is distinct from 'false'
    union all
    select pays, plateforme, device_id, 'a_cote',
           regexp_replace(coalesce(screen, '?'), '/[0-9a-f-]{8,}|/[0-9]+', '/:id', 'g'), coalesce(props->>'label', ''), null
      from pg_temp.j where event = 'tap_zone' and props->>'tappable' = 'false'
    union all
    select pays, plateforme, device_id, 'taps', regexp_replace(coalesce(screen, '?'), '/[0-9a-f-]{8,}|/[0-9]+', '/:id', 'g'), '', null
      from pg_temp.j where event = 'tap_zone'
    union all
    select pays, plateforme, device_id, 'paywall_source', props->>'source', coalesce(build::text, ''), null
      from pg_temp.j where event = 'paywall_shown'
    union all
    select pays, plateforme, device_id, 'paywall_sortie', coalesce(props->>'plan_selected', '?'), '',
           case when props->>'seconds_on_paywall' ~ '^\d+(\.\d+)?$' then least((props->>'seconds_on_paywall')::numeric, 3600) end
      from pg_temp.j where event = 'paywall_exit'
    union all
    select pays, plateforme, device_id, 'paywall_etape',
           coalesce(props->>'design', '?') || ' · ' || coalesce(props->>'entry', '?'),
           coalesce(props->>'step', '?') || '|' || coalesce(props->>'exit', '?'),
           case when props->>'ms' ~ '^\d+(\.\d+)?$' then least((props->>'ms')::numeric, 3600000) end
      from pg_temp.j where event = 'paywall_step'
    union all
    select pays, plateforme, device_id, 'achat', event,
           case when event in ('purchase_cancelled','purchase_failed') then coalesce(props->>'error_readable', props->>'reason', '?')
                else coalesce(props->>'package_type', '?') end, null
      from pg_temp.j where event in ('purchase_started','purchase_cancelled','purchase_failed','purchase_completed')
    union all
    select pays, plateforme, device_id, 'relance', event, '', null from pg_temp.j
      where event like 'winback\_%' or event like 'quiz\_winback%'
    union all
    select pays, plateforme, device_id, 'permission', coalesce(props->>'endroit', ''), coalesce(props->>'status', 'demandee'), null
      from pg_temp.j where event in ('notif_permission_asked','notif_permission_result')
    union all
    select pays, plateforme, device_id, 'session', 'fin', '',
           case when props->>'duration_s' ~ '^\d+(\.\d+)?$' then least((props->>'duration_s')::numeric, 14400) end
      from pg_temp.j where event = 'session_summary'
    union all
    -- notifications ouvertes : le temps d'écran passé ensuite dans la même session, et l'achat dans la session
    select o.pays, o.plateforme, o.device_id, 'notif_ouverte', coalesce(o.props->>'type', '?'), coalesce(o.props->>'source', ''),
           (select coalesce(sum(least((s.props->>'seconds')::numeric, 3600)), 0) from pg_temp.j s
             where s.event = 'screen_time' and s.session_id = o.session_id and s.ts >= o.ts and s.props->>'seconds' ~ '^\d+(\.\d+)?$')
      from pg_temp.j o where o.event = 'notification_opened'
    union all
    select o.pays, o.plateforme, o.device_id, 'notif_achat', coalesce(o.props->>'type', '?'), '', null
      from pg_temp.j o where o.event = 'notification_opened' and exists (
        select 1 from pg_temp.j a where a.event = 'purchase_completed' and a.device_id = o.device_id and a.ts >= o.ts)
    union all
    -- notifications locales réellement affichées : la seule preuve de réception que l'app remonte
    select pays, plateforme, device_id, 'locale_affichee', 'appareils_avec_notif_affichee', '', null
      from pg_temp.j where event = 'notif_health' and coalesce(props->>'shown_ids', '') <> ''
  ) s
  group by 1, 2, 3, 4, 5, 6;
  drop table pg_temp.j;
end $function$
;
