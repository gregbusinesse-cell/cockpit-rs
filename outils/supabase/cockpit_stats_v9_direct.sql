-- Cockpit : les chiffres du jour lus en direct. Les cumuls ne tournent que toutes les 5 minutes : pour aujourd'hui,
-- actifs et installs sont complétés par les sessions déjà reçues (jamais moins que le cumul) ; essais, ventes et scans
-- sont lus directement. Objet NOUVEAU, lecture seule. S'applique après cockpit_stats.sql et cockpit_stats_v7.sql.
-- Retour arrière : cockpit_stats_v9_direct_retour.sql.
create or replace function public.cockpit_stats_live(p_depuis date)
returns jsonb language sql stable security definer set search_path = '' set statement_timeout = '15s' as $f$
with p as (select (now() at time zone 'Europe/Paris')::date auj,
                  (((now() at time zone 'Europe/Paris')::date)::timestamp at time zone 'Europe/Paris') debut),
s as (select cockpit_stats.series(greatest(p_depuis, current_date - 40)) v),
d as (
  select x.platform pf, count(distinct x.device_id) actifs,
         count(distinct x.device_id) filter (where x.props->>'is_first_session' = 'true') installs
  from p, public.app_events x
  where x.event = 'session_started' and x.received_at >= p.debut and x.ts >= p.debut and x.ts <= now() and not x.is_test
    and x.platform in ('ios', 'android')
  group by 1),
j as (
  select coalesce(jsonb_agg(
      case when e->>'jour' = p.auj::text and d.pf is not null then e || jsonb_build_object(
        'actifs', greatest((e->>'actifs')::bigint, d.actifs),
        'installs', greatest((e->>'installs')::bigint, d.installs),
        'actifs_a_cette_heure', greatest((e->>'actifs_a_cette_heure')::bigint, d.actifs),
        'installs_a_cette_heure', greatest((e->>'installs_a_cette_heure')::bigint, d.installs))
      else e end), '[]') jours
  from p cross join s cross join lateral jsonb_array_elements(s.v->'jours') e left join d on d.pf = e->>'pf')
select jsonb_build_object(
  'lu', now(),
  'series', s.v || jsonb_build_object('jours', j.jours || coalesce((
      select jsonb_agg(jsonb_build_object('jour', p.auj, 'pf', d.pf, 'actifs', d.actifs, 'installs', d.installs,
                                          'actifs_a_cette_heure', d.actifs, 'installs_a_cette_heure', d.installs))
      from d, p where not exists (select 1 from jsonb_array_elements(s.v->'jours') e
                                   where e->>'jour' = p.auj::text and e->>'pf' = d.pf)), '[]')),
  'scans', public.cockpit_stats_detail(greatest(p_depuis, current_date - 40), null)->'ronds',
  'ventes', public.cockpit_stats_ventes(greatest(p_depuis, current_date - 40)))
from s, j
$f$;
revoke all on function public.cockpit_stats_live(date) from public, anon, authenticated;
grant execute on function public.cockpit_stats_live(date) to service_role;
notify pgrst, 'reload schema';
