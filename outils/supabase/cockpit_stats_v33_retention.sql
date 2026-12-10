-- Cockpit v33, onglet « Rétention » : qui revient dans l'app Zest, combien de temps, pour quoi faire.
-- Source : public.app_events (le relais maison ; PostHog n'en reçoit qu'une copie). Seulement les appareils installés
-- depuis les stores (install_source app_store ou play_store) : ni TestFlight, ni local, ni tests, ni équipe.
-- Deux tables tenues à jour toutes les heures (les 3 derniers jours de Paris sont recalculés) :
--   ret_jour     un appareil, un jour de Paris : sessions, durée, et l'usage de chaque fonction ;
--   ret_appareil un appareil : jour d'installation, store, pays, gratuit ou payant, restrictions, version, source.
-- La fonction public.cockpit_stats_retention(filtres) lit ces tables à la demande : chaque filtre est appliqué
-- sur l'appareil, rien n'est approché. Retour : cockpit_stats_v33_retention_retour.sql.
create table if not exists cockpit_stats.ret_appareil (
  dev uuid primary key,
  installe date not null,
  boutique text not null,
  pays text not null,
  payant boolean not null,
  restrictions text not null,
  version text not null,
  source text not null,
  maj timestamptz not null default now()
);
create table if not exists cockpit_stats.ret_jour (
  dev uuid not null,
  jour date not null,
  sessions integer not null,
  resumes integer not null,
  duree_s bigint not null,
  scans integer not null,
  recherches integer not null,
  listes integer not null,
  recettes integer not null,
  notifs integer not null,
  onglets integer not null,
  primary key (dev, jour)
);
create table if not exists cockpit_stats.ret_onglet (
  dev uuid not null,
  jour date not null,
  onglet text not null,
  n integer not null,
  primary key (dev, jour, onglet)
);
create index if not exists ret_jour_jour on cockpit_stats.ret_jour (jour);
alter table cockpit_stats.ret_appareil enable row level security;
alter table cockpit_stats.ret_jour enable row level security;
alter table cockpit_stats.ret_onglet enable row level security;
revoke all on cockpit_stats.ret_appareil, cockpit_stats.ret_jour, cockpit_stats.ret_onglet from public, anon, authenticated;

-- p_jours : combien de jours de Paris recalculer (3 chaque heure ; 20 au premier passage, depuis le début des données)
create or replace function cockpit_stats.retention_calculer(p_jours integer default 3) returns integer
language plpgsql security definer set search_path = '' set statement_timeout = '280s' as $f$
declare
  v_jour date := (now() at time zone 'Europe/Paris')::date - (p_jours - 1);
  v_de timestamptz := (v_jour::timestamp at time zone 'Europe/Paris');
  v_n integer;
begin
  if not pg_try_advisory_xact_lock(hashtext('cockpit_stats.retention')) then return 0; end if;
  drop table if exists pg_temp.re_ev;

  create temp table re_ev on commit drop as
    select x.device_id dev, x.event, x.ts, (x.ts at time zone 'Europe/Paris')::date jour, x.country, x.app_version, x.tier, x.props
    from public.app_events x
    where x.event in ('session_started', 'session_summary', 'scan_completed', 'catalog_search_submitted', 'recipe_searched',
                      'restaurant_search_submitted', 'profile_ingredient_search', 'list_item_added', 'list_created', 'list_opened',
                      'shopping_list_opened', 'catalog_product_added_to_list', 'list_item_checked', 'recipe_opened',
                      'notification_opened', 'screen_view', 'onboarding_step_viewed')
      and x.received_at >= v_de - interval '1 day' and x.ts >= v_de and x.ts < now() + interval '10 minutes'
      and not coalesce(x.is_test, false) and x.device_id is not null and x.platform in ('ios', 'android')
      and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id);

  -- l'appareil : ce qui est connu le plus récemment l'emporte ; le jour d'installation, lui, ne fait que reculer
  insert into cockpit_stats.ret_appareil as a (dev, installe, boutique, pays, payant, restrictions, version, source, maj)
    select dev,
      min(case when coalesce(props->>'days_since_install', props->>'ctx_days_since_install') ~ '^\d+$'
               then jour - coalesce(props->>'days_since_install', props->>'ctx_days_since_install')::int else jour end),
      coalesce((array_agg(coalesce(props->>'ctx_install_source', props->>'install_source') order by ts desc)
        filter (where coalesce(props->>'ctx_install_source', props->>'install_source') is not null))[1], '?'),
      coalesce((array_agg(country order by ts desc) filter (where country is not null))[1], '?'),
      coalesce((array_agg(tier order by ts desc) filter (where tier is not null))[1] = 'subscriber', false),
      coalesce((array_agg(props->>'ctx_restrictions' order by ts desc) filter (where event = 'session_started' and props ? 'ctx_restrictions'))[1], ''),
      coalesce((array_agg(app_version order by ts desc) filter (where app_version is not null))[1], '?'),
      coalesce((array_agg(props->>'ctx_acq_source' order by ts desc) filter (where props->>'ctx_acq_source' is not null))[1], 'inconnue'),
      now()
    from pg_temp.re_ev group by dev
  on conflict (dev) do update set
    installe = least(a.installe, excluded.installe),
    boutique = case when excluded.boutique = '?' then a.boutique else excluded.boutique end,
    pays = case when excluded.pays = '?' then a.pays else excluded.pays end,
    payant = excluded.payant,
    restrictions = case when excluded.restrictions = '' then a.restrictions else excluded.restrictions end,
    version = case when excluded.version = '?' then a.version else excluded.version end,
    source = case when excluded.source = 'inconnue' then a.source else excluded.source end,
    maj = now();

  delete from cockpit_stats.ret_jour where jour >= v_jour;
  insert into cockpit_stats.ret_jour
    select dev, jour,
      count(*) filter (where event = 'session_started'),
      count(*) filter (where event = 'session_summary' and props->>'duration_s' ~ '^\d+(\.\d+)?$'),
      coalesce(sum((props->>'duration_s')::numeric) filter (where event = 'session_summary' and props->>'duration_s' ~ '^\d+(\.\d+)?$'), 0)::bigint,
      count(*) filter (where event = 'scan_completed'),
      count(*) filter (where event in ('catalog_search_submitted', 'recipe_searched', 'restaurant_search_submitted', 'profile_ingredient_search')),
      count(*) filter (where event in ('list_item_added', 'list_created', 'list_opened', 'shopping_list_opened', 'catalog_product_added_to_list', 'list_item_checked')),
      count(*) filter (where event = 'recipe_opened'),
      count(*) filter (where event = 'notification_opened'),
      count(*) filter (where event = 'screen_view')
    from pg_temp.re_ev where event <> 'onboarding_step_viewed'
    group by dev, jour;
  get diagnostics v_n = row_count;

  delete from cockpit_stats.ret_onglet where jour >= v_jour;
  insert into cockpit_stats.ret_onglet
    select dev, jour, props->>'section', count(*) from pg_temp.re_ev
    where event = 'screen_view' and props->>'section' is not null group by 1, 2, 3;
  return v_n;
end
$f$;
revoke all on function cockpit_stats.retention_calculer(integer) from public, anon, authenticated;

-- Les chiffres de l'onglet, pour les filtres choisis (null = tous). p_restriction : une restriction contenue dans la liste
-- de l'appareil. Les jours sont ceux de Paris ; « hier » est le dernier jour complet.
create or replace function public.cockpit_stats_retention(
  p_boutique text default null, p_pays text default null, p_payant boolean default null,
  p_restriction text default null, p_version text default null, p_source text default null)
returns jsonb language sql stable security definer set search_path = '' set statement_timeout = '60s' as $f$
with
  aujourdhui as (select (now() at time zone 'Europe/Paris')::date j),
  -- le début des installations suivies (cockpit_stats.appareil, les mêmes installs que Data)
  debut as (select date '2026-11-26' j),
  -- un appareil actif, ses filtres : ceux de cockpit_stats.appareil pour un nouvel appareil (installation, restrictions,
  -- « comment as-tu connu Zest »), sinon ce que ses événements disent
  base as (
    select r.dev, case r.boutique when 'app_store' then 'ios' else 'android' end plateforme, r.pays, r.payant, r.version,
      coalesce(nullif(array_to_string(a.restrictions, ','), ''), r.restrictions) restrictions,
      coalesce(nullif(a.source, 'skipped'), 'inconnue') source,
      case when a.nouveau then (a.install_at at time zone 'Europe/Paris')::date end installe
    from cockpit_stats.ret_appareil r left join cockpit_stats.appareil a on a.device_id = r.dev
    where r.boutique in ('app_store', 'play_store')),
  app as (
    select b.* from base b
    where (p_boutique is null or b.plateforme = p_boutique) and (p_pays is null or b.pays = p_pays)
      and (p_payant is null or b.payant = p_payant)
      and (p_restriction is null or p_restriction = any (string_to_array(b.restrictions, ',')))
      and (p_version is null or b.version = p_version) and (p_source is null or b.source = p_source)),
  jours as (select r.* from cockpit_stats.ret_jour r join app using (dev)),
  actifs as (select dev, jour from jours where sessions > 0),
  nouveaux as (select a.dev, a.installe from app a, debut d where a.installe >= d.j),
  retention as (
    select n, count(*) filter (where nv.installe + n < (select j from aujourdhui)) eligibles,
      count(*) filter (where nv.installe + n < (select j from aujourdhui)
                         and exists (select 1 from actifs x where x.dev = nv.dev and x.jour = nv.installe + n)) revenus
    from nouveaux nv cross join unnest(array[1, 3, 7, 14, 30]) n group by n),
  cohortes as (select date_trunc('week', installe)::date semaine, count(*) taille from nouveaux group by 1),
  cohortes_k as (
    select c.semaine, c.taille, k,
      count(*) filter (where nv.installe + 7 * k + 6 < (select j from aujourdhui)) eligibles,
      count(*) filter (where nv.installe + 7 * k + 6 < (select j from aujourdhui)
                         and exists (select 1 from actifs x where x.dev = nv.dev and x.jour between nv.installe + 7 * k and nv.installe + 7 * k + 6)) revenus
    from cohortes c cross join unnest(array[1, 2, 3, 4]) k join nouveaux nv on date_trunc('week', nv.installe)::date = c.semaine
    group by 1, 2, 3),
  dau as (
    select g::date jour, (select count(distinct dev) from actifs x where x.jour = g::date) n,
      (select coalesce(sum(sessions), 0) from jours x where x.jour = g::date) sessions,
      (select coalesce(sum(duree_s), 0) from jours x where x.jour = g::date) duree_s,
      (select coalesce(sum(resumes), 0) from jours x where x.jour = g::date) resumes
    from aujourdhui a, debut d, generate_series(greatest(d.j, a.j - 30), a.j - 1, interval '1 day') g),
  fonctions as (
    select f.nom, p.periode, count(distinct x.dev) utilisateurs, sum(f.n) fois
    from aujourdhui a cross join (values (7), (30)) p(periode)
    join jours x on x.jour between a.j - p.periode and a.j - 1
    cross join lateral (values ('scans', x.scans), ('recherches', x.recherches), ('listes de courses', x.listes), ('recettes', x.recettes),
                               ('notifications ouvertes', x.notifs), ('onglets', x.onglets)) f(nom, n)
    where f.n > 0 group by 1, 2),
  onglets as (
    select o.onglet, count(distinct o.dev) utilisateurs, sum(o.n) fois
    from aujourdhui a, cockpit_stats.ret_onglet o join app using (dev)
    where o.jour between a.j - 7 and a.j - 1 group by 1),
  dims as (
    select jsonb_build_object(
      'plateformes', jsonb_build_array('ios', 'android'),
      'pays', (select jsonb_agg(v order by n desc) from (select pays v, count(*) n from base where pays <> '?' group by 1 having count(*) >= 5) t),
      'restrictions', (select jsonb_agg(v order by n desc) from (select r v, count(*) n from base, unnest(string_to_array(restrictions, ',')) r where r <> '' group by 1 having count(*) >= 5) t),
      'versions', (select jsonb_agg(v order by string_to_array(v, '.')::int[] desc) from (select version v from base where version ~ '^\d+(\.\d+)*$' group by 1 having count(*) >= 5) t),
      'sources', (select jsonb_agg(v order by n desc) from (select source v, count(*) n from base group by 1) t)) d)
select jsonb_build_object(
  'calcule', (select max(maj) from cockpit_stats.ret_appareil),
  'debut', (select j from debut),
  'appareils', (select count(*) from app),
  'nouveaux', (select count(*) from nouveaux),
  'filtres', (select d from dims),
  'retention', (select jsonb_agg(jsonb_build_object('jour', n, 'eligibles', eligibles, 'revenus', revenus) order by n) from retention),
  'cohortes', (select jsonb_agg(jsonb_build_object('semaine', semaine, 'taille', taille, 'semaines', s) order by semaine desc) from (
      select semaine, taille, jsonb_agg(jsonb_build_object('k', k, 'eligibles', eligibles, 'revenus', revenus) order by k) s
      from cohortes_k group by 1, 2) t),
  'jours', (select jsonb_agg(jsonb_build_object('jour', jour, 'actifs', n, 'sessions', sessions, 'duree_s', duree_s, 'resumes', resumes) order by jour) from dau),
  'wau', (select count(distinct dev) from actifs, aujourdhui a where jour between a.j - 7 and a.j - 1),
  'mau', (select count(distinct dev) from actifs, aujourdhui a where jour between a.j - 30 and a.j - 1),
  'fonctions', (select jsonb_agg(jsonb_build_object('nom', nom, 'periode', periode, 'utilisateurs', utilisateurs, 'fois', fois)) from fonctions),
  'onglets', (select jsonb_agg(jsonb_build_object('onglet', onglet, 'utilisateurs', utilisateurs, 'fois', fois) order by utilisateurs desc) from onglets));
$f$;
revoke all on function public.cockpit_stats_retention(text, text, boolean, text, text, text) from public, anon, authenticated;
grant execute on function public.cockpit_stats_retention(text, text, boolean, text, text, text) to service_role;

select cron.schedule('cockpit-stats-retention', '47 * * * *', 'select cockpit_stats.retention_calculer(3)');
