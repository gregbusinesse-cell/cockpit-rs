-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION cockpit_stats.integrer(p_heures integer DEFAULT 12)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_de timestamptz; v_a timestamptz; v_n integer := 0;
begin
  select valeur into v_de from cockpit_stats.etat where cle = 'brut';
  if v_de is null then
    select min(received_at) - interval '1 second' into v_de from public.app_events where not is_test;
    if v_de is null then return 0; end if;
  end if;
  v_a := least(now() - interval '2 minutes', v_de + make_interval(hours => p_heures));
  if v_a <= v_de then return 0; end if;

  drop table if exists pg_temp.lot;
  create temp table lot on commit drop as
    select received_at, ts, user_id, device_id, event, platform, app_version, build, country, props
    from public.app_events
    where received_at > v_de and received_at <= v_a and not is_test and device_id is not null;
  select count(*) into v_n from pg_temp.lot;

  insert into cockpit_stats.appareil as x (device_id, install_at, nouveau, pays, plateforme, build, version, variante,
      restrictions, ob_fini, paywall_vu, achat_lance, achat_annule, achat_echoue, achat_reussi, continue_gratuit,
      notif_demande_at, notif_statut, notif_reponse_at, user_id, achat_at, essai_app, vu_at, touche_at)
  select l.device_id,
    coalesce(
      min(ts) filter (where event = 'session_started' and props->>'is_first_session' = 'true'),
      min(ts - make_interval(days => (props->>'days_since_first_open')::int))
        filter (where event = 'session_started' and props->>'days_since_first_open' ~ '^\d{1,4}$')),
    coalesce(bool_or(event = 'session_started' and props->>'is_first_session' = 'true'), false),
    (array_agg(country order by ts desc) filter (where country is not null))[1],
    (array_agg(platform order by ts desc) filter (where platform is not null))[1],
    (array_agg(build order by ts) filter (where build is not null))[1],
    (array_agg(app_version order by ts) filter (where app_version is not null))[1],
    (array_agg(coalesce(props->>'paywall_variant', props->>'ctx_paywall_variant') order by ts)
      filter (where coalesce(props->>'paywall_variant', props->>'ctx_paywall_variant') is not null))[1],
    (select case when r.v is null then null else
        (select array_agg(distinct t) from unnest(string_to_array(r.v, ',')) t where t <> '') end
      from (select (array_agg(
          case when jsonb_typeof(m.props->'restrictions') = 'array'
               then (select string_agg(e, ',') from jsonb_array_elements_text(m.props->'restrictions') e)
               else m.props->>'restrictions' end order by m.ts desc)
          filter (where m.event in ('restrictions_set','onboarding_completed') and m.props ? 'restrictions'))[1] as v
        from pg_temp.lot m where m.device_id = l.device_id and m.event in ('restrictions_set','onboarding_completed')) r),
    bool_or(event = 'onboarding_completed'),
    bool_or(event = 'paywall_shown'),
    bool_or(event = 'purchase_started'),
    bool_or(event = 'purchase_cancelled'),
    bool_or(event = 'purchase_failed'),
    bool_or(event = 'purchase_completed'),
    bool_or(event = 'paywall_continued_free'),
    min(ts) filter (where event = 'notif_permission_asked'),
    (array_agg(props->>'status' order by ts desc) filter (where event = 'notif_permission_result'))[1],
    min(ts) filter (where event = 'notif_permission_result' and props->>'status' in ('granted','authorized','provisional')),
    (array_agg(user_id order by ts desc) filter (where user_id is not null))[1],
    min(ts) filter (where event = 'purchase_completed'),
    coalesce(bool_or(event = 'purchase_completed' and props->>'trial_days' ~ '^[1-9]'), false),
    max(ts), now()
  from pg_temp.lot l group by l.device_id
  on conflict (device_id) do update set
    install_at = case when x.nouveau then x.install_at when excluded.nouveau then excluded.install_at
                      else coalesce(x.install_at, excluded.install_at) end,
    nouveau = x.nouveau or excluded.nouveau,
    pays = coalesce(excluded.pays, x.pays), plateforme = coalesce(excluded.plateforme, x.plateforme),
    build = coalesce(x.build, excluded.build), version = coalesce(x.version, excluded.version),
    variante = coalesce(x.variante, excluded.variante),
    restrictions = coalesce(excluded.restrictions, x.restrictions),
    ob_fini = x.ob_fini or excluded.ob_fini, paywall_vu = x.paywall_vu or excluded.paywall_vu,
    achat_lance = x.achat_lance or excluded.achat_lance, achat_annule = x.achat_annule or excluded.achat_annule,
    achat_echoue = x.achat_echoue or excluded.achat_echoue, achat_reussi = x.achat_reussi or excluded.achat_reussi,
    continue_gratuit = x.continue_gratuit or excluded.continue_gratuit,
    notif_demande_at = least(x.notif_demande_at, excluded.notif_demande_at),
    notif_statut = coalesce(excluded.notif_statut, x.notif_statut),
    notif_reponse_at = least(x.notif_reponse_at, excluded.notif_reponse_at),
    user_id = coalesce(excluded.user_id, x.user_id),
    achat_at = least(x.achat_at, excluded.achat_at), essai_app = x.essai_app or excluded.essai_app,
    vu_at = greatest(x.vu_at, excluded.vu_at), touche_at = now();

  insert into cockpit_stats.appareil_jour as x (device_id, jour, premiere, secondes)
  select device_id, (ts at time zone 'Europe/Paris')::date, min(ts),
    coalesce(sum(least((props->>'seconds')::numeric, 3600)) filter (where event = 'screen_time' and props->>'seconds' ~ '^\d+(\.\d+)?$'), 0)::int
  from pg_temp.lot where ts > now() - interval '100 days' and ts < now() + interval '1 day'
  group by 1, 2
  on conflict (device_id, jour) do update set
    premiere = least(x.premiere, excluded.premiere), secondes = x.secondes + excluded.secondes;

  insert into cockpit_stats.appareil_etape as x (device_id, rang, etape, vu_at)
  select device_id, (props->>'step_index')::int, props->>'step_id', min(ts)
  from pg_temp.lot
  where event = 'onboarding_step_viewed' and props->>'step_index' ~ '^\d{1,3}$' and props->>'step_id' like 'g\_%'
  group by 1, 2, 3
  on conflict (device_id, rang, etape) do update set vu_at = least(x.vu_at, excluded.vu_at);

  update cockpit_stats.appareil a set chemin = case
      when exists (select 1 from cockpit_stats.appareil_etape e where e.device_id = a.device_id and e.etape = 'g_pWelcome') then 'grossesse'
      when exists (select 1 from cockpit_stats.appareil_etape e where e.device_id = a.device_id and e.etape = 'g_gWelcome') then 'general'
      else 'avant_choix' end
  where a.device_id in (select distinct device_id from pg_temp.lot where event = 'onboarding_step_viewed');

  -- jours dont les cumuls sont à refaire (le jour de l'événement, jamais plus vieux que 3 jours après coup)
  insert into cockpit_stats.etat (cle, valeur)
  select 'jour:' || j::text, now() from (
    select distinct (ts at time zone 'Europe/Paris')::date j from pg_temp.lot
    where ts > received_at - interval '3 days' and ts < received_at + interval '1 day') s
  on conflict (cle) do update set valeur = now();

  insert into cockpit_stats.etat values ('brut', v_a) on conflict (cle) do update set valeur = excluded.valeur;
  drop table pg_temp.lot;
  return v_n;
end $function$
;
