-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION cockpit_stats.series(p_depuis date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '15s'
AS $function$
with p as (select (now() at time zone 'Europe/Paris')::date auj),
a as (
  select aj.jour, coalesce(ap.plateforme, '?') pf, count(*) actifs,
    count(*) filter (where ap.nouveau and (ap.install_at at time zone 'Europe/Paris')::date = aj.jour) installs,
    count(*) filter (where aj.premiere <= now() - make_interval(days => p.auj - aj.jour)) actifs_a_cette_heure,
    count(*) filter (where ap.nouveau and (ap.install_at at time zone 'Europe/Paris')::date = aj.jour
       and ap.install_at <= now() - make_interval(days => p.auj - aj.jour)) installs_a_cette_heure
  from p, cockpit_stats.appareil_jour aj join cockpit_stats.appareil ap using (device_id)
  where aj.jour >= p_depuis group by 1, 2),
e as (
  select (event_at at time zone 'Europe/Paris')::date jour,
         case store when 'APP_STORE' then 'ios' when 'PLAY_STORE' then 'android' else '?' end pf,
         count(*) essais,
         count(*) filter (where event_at <= now() - make_interval(days => p.auj - (event_at at time zone 'Europe/Paris')::date)) essais_a_cette_heure
  from p, public.store_events where environment = 'PRODUCTION' and type = 'INITIAL_PURCHASE' and period_type = 'TRIAL'
  group by 1, 2)
select jsonb_build_object(
  'calcul', (select valeur from cockpit_stats.etat where cle = 'calcul'),
  'jours', (select coalesce(jsonb_agg(to_jsonb(a)), '[]') from a),
  'essais', (select coalesce(jsonb_agg(to_jsonb(e)), '[]') from e where jour >= p_depuis),
  'achats', (select coalesce(jsonb_agg(to_jsonb(f)), '[]') from (
      select md5(rc_event_id) id, event_at, type, period_type, product_id, price_local, currency, country_code
      from public.store_events
      where environment = 'PRODUCTION' and type in ('INITIAL_PURCHASE','RENEWAL') and event_at > now() - interval '3 days'
      order by event_at desc limit 200) f));
$function$
;
