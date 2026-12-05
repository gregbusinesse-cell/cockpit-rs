-- Cockpit « En direct » : ce qui se passe maintenant dans l'app, relu toutes les 5 s par chaque poste ouvert.
-- Le calcul est partagé : quel que soit le nombre de postes, « maintenant » est recalculé au plus toutes les 5 s et
-- « aujourd'hui » au plus toutes les 30 s. Aucun identifiant, aucun texte saisi, aucune restriction.
-- S'applique après cockpit_stats.sql et le suivi maison (analytics.team_devices). La porte des invités est dans
-- cockpit_equipe.sql (quoi = 'direct'). Retour arrière :
-- drop function if exists public.cockpit_stats_direct(); drop function if exists cockpit_stats.direct();
-- drop table if exists cockpit_stats.direct_cache;

create table if not exists cockpit_stats.direct_cache (cle text primary key, calcule timestamptz not null, valeur jsonb not null);
alter table cockpit_stats.direct_cache enable row level security;
revoke all on cockpit_stats.direct_cache from public, anon, authenticated;

create or replace function cockpit_stats.direct_maintenant() returns jsonb
language sql stable security definer set search_path = '' as $f$
with e as materialized (
  select x.received_at, x.event, x.device_id, x.platform, x.app_version, x.screen
  from public.app_events x
  where x.event = any (array['session_started', 'screen_time', 'tap_zone', 'scan_completed', 'onboarding_step_viewed', 'onboarding_completed',
                             'paywall_shown', 'recipe_opened', 'purchase_started', 'purchase_completed', 'purchase_failed', 'scan_failed', '$exception'])
    and x.received_at >= now() - interval '30 minutes' and not x.is_test
    and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id))
select jsonb_build_object(
  'actifs5', (select count(distinct device_id) from e where received_at >= now() - interval '5 minutes'),
  'actifs30', (select count(distinct device_id) from e),
  'dernier', (select max(received_at) from e),
  'minutes', (select jsonb_agg(jsonb_build_array(m, coalesce(n, 0)) order by m desc) from generate_series(0, 29) m
      left join (select floor(extract(epoch from now() - received_at) / 60)::int k, count(distinct device_id) n from e group by 1) s on s.k = m),
  'ecrans', (select coalesce(jsonb_agg(jsonb_build_array(s.screen, s.n) order by s.n desc), '[]') from (
      select regexp_replace(e.screen, '/[0-9a-f-]{8,}|/[0-9]+', '/:id', 'g') screen, count(distinct e.device_id) n from e
      where e.received_at >= now() - interval '5 minutes' and e.screen is not null group by 1 order by 2 desc limit 8) s),
  'flux', (select coalesce(jsonb_agg(jsonb_build_array(s.received_at, s.event, s.platform, s.app_version) order by s.received_at desc), '[]') from (
      select e.received_at, e.event, e.platform, e.app_version from e
      where e.event in ('onboarding_completed', 'purchase_started', 'purchase_completed', 'purchase_failed', 'scan_completed', 'scan_failed', '$exception')
      order by e.received_at desc limit 15) s))
$f$;
revoke all on function cockpit_stats.direct_maintenant() from public, anon, authenticated;

create or replace function cockpit_stats.direct_jour() returns jsonb
language sql stable security definer set search_path = '' as $f$
with d as (select (date_trunc('day', now() at time zone 'Europe/Paris') at time zone 'Europe/Paris') debut),
e as materialized (
  select x.event, x.device_id, x.props->>'step_index' etape
  from d, public.app_events x
  where x.event = any (array['session_started', 'scan_completed', 'onboarding_step_viewed', 'onboarding_completed',
                             'paywall_shown', 'purchase_started', 'purchase_completed', 'purchase_failed', 'scan_failed', '$exception'])
    and x.received_at >= d.debut and not x.is_test
    and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id)),
s as (select type, period_type, store, country_code, price_usd, received_at from public.store_events, d
      where received_at >= d.debut and environment = 'PRODUCTION')
select jsonb_build_object(
  'actifs', (select count(distinct device_id) from e where event = 'session_started'),
  'onboarding_debut', (select count(distinct device_id) from e where event = 'onboarding_step_viewed' and etape in ('0', '1')),
  'onboarding_fini', (select count(distinct device_id) from e where event = 'onboarding_completed'),
  'paywall', (select count(distinct device_id) from e where event = 'paywall_shown'),
  'achats_lances', (select count(distinct device_id) from e where event = 'purchase_started'),
  'achats_reussis', (select count(distinct device_id) from e where event = 'purchase_completed'),
  'achats_rates', (select count(*) from e where event = 'purchase_failed'),
  'scans', (select count(*) from e where event = 'scan_completed'),
  'scans_rates', (select count(*) from e where event = 'scan_failed'),
  'plantages', (select count(*) from e where event = '$exception'),
  'essais', (select count(*) from s where type = 'INITIAL_PURCHASE' and period_type = 'TRIAL'),
  'ventes', (select count(*) from s where type in ('INITIAL_PURCHASE', 'RENEWAL', 'NON_RENEWING_PURCHASE') and coalesce(price_usd, 0) > 0),
  'ventes_usd', (select coalesce(round(sum(price_usd), 2), 0) from s where type in ('INITIAL_PURCHASE', 'RENEWAL', 'NON_RENEWING_PURCHASE') and coalesce(price_usd, 0) > 0),
  'stores', (select coalesce(jsonb_agg(jsonb_build_array(x.received_at, x.type, x.period_type, x.store, x.country_code, x.price_usd) order by x.received_at desc), '[]')
             from (select * from s order by received_at desc limit 10) x))
$f$;
revoke all on function cockpit_stats.direct_jour() from public, anon, authenticated;

-- Rend les deux morceaux en relisant le cache ; un seul appel à la fois recalcule, les autres lisent la dernière valeur.
create or replace function cockpit_stats.direct() returns jsonb
language plpgsql volatile security definer set search_path = '' as $f$
declare c record; v jsonb;
begin
  for c in select * from (values ('maintenant', interval '5 seconds'), ('jour', interval '30 seconds')) x(cle, age) loop
    if not exists (select 1 from cockpit_stats.direct_cache d where d.cle = c.cle and d.calcule > clock_timestamp() - c.age
                     -- « aujourd'hui » repart à zéro à minuit
                     and (c.cle <> 'jour' or (d.calcule at time zone 'Europe/Paris')::date = (clock_timestamp() at time zone 'Europe/Paris')::date))
       and pg_try_advisory_xact_lock(hashtext('cockpit_direct_' || c.cle)) then
      v := case c.cle when 'maintenant' then cockpit_stats.direct_maintenant() else cockpit_stats.direct_jour() end;
      insert into cockpit_stats.direct_cache values (c.cle, clock_timestamp(), v)
        on conflict (cle) do update set calcule = excluded.calcule, valeur = excluded.valeur;
    end if;
  end loop;
  return (select coalesce(jsonb_object_agg(d.cle, d.valeur || jsonb_build_object('calcule', d.calcule)), '{}') from cockpit_stats.direct_cache d);
end
$f$;
revoke all on function cockpit_stats.direct() from public, anon, authenticated;

create or replace function public.cockpit_stats_direct() returns jsonb
language sql volatile security definer set search_path = '' as $f$ select cockpit_stats.direct() $f$;
revoke all on function public.cockpit_stats_direct() from public, anon, authenticated;
grant execute on function public.cockpit_stats_direct() to service_role;
