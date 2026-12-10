-- Cockpit v32, onglet « Onboarding » (l'espace d'Adam) : jusqu'où les gens vont dans l'onboarding Zest, écran par écran,
-- jusqu'au paywall. Seulement les installations venues des stores (install_source app_store ou play_store) : ni TestFlight,
-- ni local, ni tests, ni appareils de l'équipe. Les écrans viennent des événements eux-mêmes (onboarding_step_viewed,
-- step_id « z_<page> » de l'enum ZP) : un écran ajouté, retiré ou déplacé dans le code apparaît tout seul.
-- Un appareil = une ligne de chaque dimension : store, pays, restriction choisie (le dernier toucher « restriction »
-- de l'onboarding, une seule possible), version de l'app au début de son onboarding. Le cube reste additif : l'écran
-- fait les sommes selon les filtres choisis. Précalculé toutes les heures. Retour : cockpit_stats_v32_onboarding_retour.sql.
create table if not exists cockpit_stats.onboarding_cache (
  seul boolean primary key default true check (seul),
  calcule timestamptz not null default now(),
  contenu jsonb not null
);
alter table cockpit_stats.onboarding_cache enable row level security;
revoke all on cockpit_stats.onboarding_cache from public, anon, authenticated;

create or replace function cockpit_stats.onboarding_calculer() returns integer
language plpgsql security definer set search_path = '' set statement_timeout = '240s' as $f$
declare
  -- l'onboarding Zest (écrans z_) est sorti en store le 7 déc. 2026 ; on garde 90 jours
  v_de timestamptz := greatest(now() - interval '90 days', timestamptz '2026-12-07 00:00+01');
  v_n integer;
begin
  if not pg_try_advisory_xact_lock(hashtext('cockpit_stats.onboarding')) then return 0; end if;
  drop table if exists pg_temp.ob_ev, pg_temp.ob_dev, pg_temp.ob_vu;

  create temp table ob_ev on commit drop as
    select x.device_id dev, x.event, x.received_at, x.country, x.app_version, x.props
    from public.app_events x
    where x.event in ('onboarding_step_viewed', 'onboarding_reached_paywall', 'onboarding_tap')
      and x.received_at >= v_de and not x.is_test and x.device_id is not null
      and x.props->>'install_source' in ('app_store', 'play_store')
      and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id);

  -- les écrans vus (z_<page>), plus « paywall » pour l'arrivée au paywall
  create temp table ob_vu on commit drop as
    select dev, substr(props->>'step_id', 3) etape, min((props->>'step_index')::int) rang
    from pg_temp.ob_ev
    where event = 'onboarding_step_viewed' and props->>'step_id' like 'z\_%' and coalesce(props->>'step_index', '') ~ '^\d+$'
    group by 1, 2;
  insert into pg_temp.ob_vu
    select distinct e.dev, 'paywall', 1000 from pg_temp.ob_ev e
    where e.event = 'onboarding_reached_paywall' and exists (select 1 from pg_temp.ob_vu v where v.dev = e.dev);

  create temp table ob_dev on commit drop as
    select e.dev,
      min(e.props->>'install_source') boutique,
      coalesce(mode() within group (order by e.country) filter (where e.country is not null), '?') pays,
      coalesce((array_agg(e.props->>'label' order by e.received_at desc)
        filter (where e.event = 'onboarding_tap' and e.props->>'element' = 'restriction' and e.props->>'label' is not null))[1], '-') restriction,
      coalesce((array_agg(e.app_version order by e.received_at) filter (where e.event = 'onboarding_step_viewed'))[1], '?') version
    from pg_temp.ob_ev e
    where exists (select 1 from pg_temp.ob_vu v where v.dev = e.dev)
    group by e.dev;
  select count(*) into v_n from pg_temp.ob_dev;

  insert into cockpit_stats.onboarding_cache (seul, calcule, contenu)
  with
    -- l'ordre des écrans : le rang le plus courant (l'enum ZP), le paywall en dernier
    etapes as (
      select etape, percentile_disc(0.5) within group (order by rang) rang, count(*) n from pg_temp.ob_vu group by etape),
    et as (select etape, rang, row_number() over (order by rang, n desc) - 1 i from etapes),
    dimb as (select boutique v, row_number() over (order by count(*) desc) - 1 i from pg_temp.ob_dev group by 1),
    dimp as (select pays v, row_number() over (order by count(*) desc) - 1 i from pg_temp.ob_dev group by 1),
    dimr as (select restriction v, row_number() over (order by count(*) desc) - 1 i from pg_temp.ob_dev group by 1),
    dimv as (select version v, row_number() over (order by string_to_array(regexp_replace(version, '[^0-9.]', '', 'g'), '.')::int[] desc nulls last) - 1 i
             from pg_temp.ob_dev where version ~ '^\d+(\.\d+)*' group by 1
             union all select '?', 999 where exists (select 1 from pg_temp.ob_dev where version !~ '^\d+(\.\d+)*')),
    groupe as (
      select d.dev, b.i ib, p.i ip, r.i ir, v.i iv from pg_temp.ob_dev d
      join dimb b on b.v = d.boutique join dimp p on p.v = d.pays join dimr r on r.v = d.restriction join dimv v on v.v = d.version),
    departs as (select ib, ip, ir, iv, count(*) n from groupe group by 1, 2, 3, 4),
    cube as (select g.ib, g.ip, g.ir, g.iv, et.i ie, count(*) n from groupe g join pg_temp.ob_vu u using (dev) join et using (etape)
             group by 1, 2, 3, 4, 5),
    -- le dernier écran vu par chacun : c'est là qu'il est parti (le paywall pour ceux qui sont allés au bout).
    -- Un écran sauté (noMoreReply, specialty, hours, since selon les réponses) n'est donc pas compté comme une perte.
    fin as (select u.dev, max(et.i) ie from pg_temp.ob_vu u join et using (etape) group by u.dev),
    fins as (select g.ib, g.ip, g.ir, g.iv, f.ie, count(*) n from groupe g join fin f using (dev) group by 1, 2, 3, 4, 5)
  select true, now(), jsonb_build_object(
    'depuis', v_de,
    'appareils', v_n,
    'etapes', (select jsonb_agg(etape order by i) from et),
    'boutiques', (select jsonb_agg(v order by i) from dimb),
    'pays', (select jsonb_agg(v order by i) from dimp),
    'restrictions', (select jsonb_agg(v order by i) from dimr),
    'versions', (select jsonb_agg(v order by i) from dimv),
    -- [store, pays, restriction, version, appareils qui ont commencé]
    'departs', coalesce((select jsonb_agg(jsonb_build_array(ib, ip, ir, iv, n)) from departs), '[]'),
    -- [store, pays, restriction, version, écran, appareils qui l'ont vu]
    'vus', coalesce((select jsonb_agg(jsonb_build_array(ib, ip, ir, iv, ie, n)) from cube), '[]'),
    -- [store, pays, restriction, version, dernier écran vu, appareils]
    'fins', coalesce((select jsonb_agg(jsonb_build_array(ib, ip, ir, iv, ie, n)) from fins), '[]'))
  on conflict (seul) do update set calcule = now(), contenu = excluded.contenu;
  return v_n;
end
$f$;
revoke all on function cockpit_stats.onboarding_calculer() from public, anon, authenticated;

create or replace function public.cockpit_stats_onboarding() returns jsonb
language sql stable security definer set search_path = '' as $f$
  select contenu || jsonb_build_object('calcule', calcule) from cockpit_stats.onboarding_cache;
$f$;
revoke all on function public.cockpit_stats_onboarding() from public, anon, authenticated;
grant execute on function public.cockpit_stats_onboarding() to service_role;

select cron.schedule('cockpit-stats-onboarding', '41 * * * *', 'select cockpit_stats.onboarding_calculer()');
