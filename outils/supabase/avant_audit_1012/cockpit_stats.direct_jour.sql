-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION cockpit_stats.direct_jour()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
with d as (select (date_trunc('day', now() at time zone 'Europe/Paris') at time zone 'Europe/Paris') debut),
e as materialized (
  select x.event, x.device_id, x.props->>'step_index' etape
  from public.app_events x
  where x.event = any (array['session_started', 'scan_completed', 'onboarding_step_viewed', 'onboarding_completed',
                             'paywall_shown', 'purchase_started', 'purchase_completed', 'purchase_failed', 'scan_failed', '$exception'])
    and x.received_at >= (select d.debut from d) and not x.is_test
    and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id)),
s as (select x.type, x.period_type, x.store, x.country_code, x.price_usd, x.received_at from public.store_events x
      where x.received_at >= (select d.debut from d) and x.environment = 'PRODUCTION')
select jsonb_build_object(
  'actifs', (select count(distinct e.device_id) from e where e.event = 'session_started'),
  'onboarding_debut', (select count(distinct e.device_id) from e where e.event = 'onboarding_step_viewed' and e.etape in ('0', '1')),
  'onboarding_fini', (select count(distinct e.device_id) from e where e.event = 'onboarding_completed'),
  'paywall', (select count(distinct e.device_id) from e where e.event = 'paywall_shown'),
  'achats_lances', (select count(distinct e.device_id) from e where e.event = 'purchase_started'),
  'achats_reussis', (select count(distinct e.device_id) from e where e.event = 'purchase_completed'),
  'achats_rates', (select count(*) from e where e.event = 'purchase_failed'),
  'scans', (select count(*) from e where e.event = 'scan_completed'),
  'scans_rates', (select count(*) from e where e.event = 'scan_failed'),
  'plantages', (select count(*) from e where e.event = '$exception'),
  'essais', (select count(*) from s where s.type = 'INITIAL_PURCHASE' and s.period_type = 'TRIAL'),
  'ventes', (select count(*) from s where s.type in ('INITIAL_PURCHASE', 'RENEWAL', 'NON_RENEWING_PURCHASE') and coalesce(s.price_usd, 0) > 0),
  'ventes_usd', (select coalesce(round(sum(s.price_usd), 2), 0) from s where s.type in ('INITIAL_PURCHASE', 'RENEWAL', 'NON_RENEWING_PURCHASE') and coalesce(s.price_usd, 0) > 0),
  'stores', (select coalesce(jsonb_agg(jsonb_build_array(y.received_at, y.type, y.period_type, y.store, y.country_code, y.price_usd) order by y.received_at desc), '[]')
             from (select s.* from s order by s.received_at desc limit 10) y))
$function$
;
