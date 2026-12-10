-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION cockpit_stats.direct_maintenant()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
with e as materialized (
  select x.received_at, x.event, x.device_id, x.platform, x.app_version, x.screen
  from public.app_events x
  where x.event = any (array['session_started', 'screen_time', 'tap_zone', 'scan_completed', 'onboarding_step_viewed', 'onboarding_completed',
                             'paywall_shown', 'recipe_opened', 'purchase_started', 'purchase_completed', 'purchase_failed', 'scan_failed', '$exception'])
    and x.received_at >= now() - interval '30 minutes' and not x.is_test
    and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id))
select jsonb_build_object(
  'actifs5', (select count(distinct e.device_id) from e where e.received_at >= now() - interval '5 minutes'),
  'actifs30', (select count(distinct e.device_id) from e),
  'dernier', (select max(e.received_at) from e),
  'minutes', (select jsonb_agg(jsonb_build_array(m, coalesce(s.n, 0)) order by m desc) from generate_series(0, 29) m
      left join (select floor(extract(epoch from now() - e.received_at) / 60)::int k, count(distinct e.device_id) n from e group by 1) s on s.k = m),
  'ecrans', (select coalesce(jsonb_agg(jsonb_build_array(s.ecran, s.n) order by s.n desc), '[]') from (
      select regexp_replace(e.screen, '/[0-9a-f-]{8,}|/[0-9]+', '/:id', 'g') ecran, count(distinct e.device_id) n from e
      where e.received_at >= now() - interval '5 minutes' and e.screen is not null group by 1 order by 2 desc limit 8) s),
  'flux', (select coalesce(jsonb_agg(jsonb_build_array(s.received_at, s.event, s.platform, s.app_version) order by s.received_at desc), '[]') from (
      select e.received_at, e.event, e.platform, e.app_version from e
      where e.event in ('onboarding_completed', 'purchase_started', 'purchase_completed', 'purchase_failed', 'scan_completed', 'scan_failed', '$exception')
      order by e.received_at desc limit 15) s))
$function$
;
