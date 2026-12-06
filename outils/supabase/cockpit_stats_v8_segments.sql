-- Cockpit, onglet « Segments » : les installs des 30 derniers jours par restriction, parcours, variante de paywall et
-- usage, et l'argent par pays du store. Objets NOUVEAUX seulement ; lit public.app_events, public.store_events et les
-- tables cockpit_stats.appareil*, n'écrit que cockpit_stats.segments_cache. Retour arrière :
-- cockpit_stats_v8_segments_retour.sql. Les restrictions sont des données de santé : un groupe de moins de 5 personnes
-- disparaît, et dans les groupes de santé toute case de 1 à 4 est masquée.

create table if not exists cockpit_stats.segments_cache (
  seul boolean primary key default true check (seul), calcule timestamptz not null, valeur jsonb not null);
alter table cockpit_stats.segments_cache enable row level security;
revoke all on cockpit_stats.segments_cache from public, anon, authenticated;

create or replace function cockpit_stats.segments_calculer() returns integer
language plpgsql security definer set search_path = '' set statement_timeout = '150s' set work_mem = '64MB' as $f$
declare
  v_auj date := (now() at time zone 'Europe/Paris')::date;
  v_de timestamptz := (((now() at time zone 'Europe/Paris')::date - 29)::timestamp at time zone 'Europe/Paris');
  v_resultat jsonb;
begin
  if not pg_try_advisory_xact_lock(hashtext('cockpit_stats.segments')) then return 0; end if;

  -- les installs de la période dont la première session a été vue, hors appareils de l'équipe
  drop table if exists pg_temp.d;
  create temp table d on commit drop as
    select a.device_id, a.install_at, (a.install_at at time zone 'Europe/Paris')::date cohorte, a.user_id, a.achat_at,
           a.plateforme, coalesce(a.restrictions, '{}') restrictions, coalesce(a.chemin, 'avant_choix') chemin, a.variante,
           a.ob_fini, a.paywall_vu, a.achat_lance, a.achat_annule, a.achat_reussi, a.essai_app
    from cockpit_stats.appareil a
    where a.nouveau and a.install_at >= v_de and a.install_at <= now()
      and not exists (select 1 from analytics.team_devices t where t.device_id = a.device_id);
  create unique index on pg_temp.d (device_id);
  analyze pg_temp.d;

  drop table if exists pg_temp.e;
  create temp table e on commit drop as
    select x.device_id, x.session_id, x.ts, x.event,
           x.props->>'step_id' etape, x.props->>'step_index' rang, x.props->>'step' pas, x.props->>'value' valeur,
           x.props->>'element' element, x.props->>'section' section, x.props->>'source' source,
           x.props->>'is_first_session' premiere
    from public.app_events x join pg_temp.d using (device_id)
    where x.received_at >= v_de and not x.is_test
      and x.event in ('onboarding_step_viewed', 'onboarding_tap', 'onboarding_answered', 'scan_completed', 'session_started',
                      'screen_time', 'engagement_joined', 'recipe_opened', 'list_item_added', 'restaurant_opened', 'paywall_shown');
  create index on pg_temp.e (event, device_id);
  analyze pg_temp.e;

  -- abonnements des stores rattachés à un appareil : par le compte, sinon l'achat vu par l'app à moins de 3 minutes
  drop table if exists pg_temp.abo;
  create temp table abo on commit drop as
  with t as (
    select coalesce(original_transaction_id, coalesce(user_id::text, app_user_id, rc_event_id) || coalesce(product_id, '')) id,
      (array_agg(user_id) filter (where user_id is not null))[1] uid, min(coalesce(purchased_at, event_at)) debut,
      case max(store) when 'APP_STORE' then 'ios' when 'PLAY_STORE' then 'android' end pf,
      coalesce(bool_or(period_type = 'TRIAL' and type = 'INITIAL_PURCHASE'), false) essai,
      coalesce(bool_or(period_type = 'TRIAL' and type = 'INITIAL_PURCHASE' and expiration_at < now() - interval '1 day'), false) mur,
      coalesce(bool_or(type = 'CANCELLATION' and period_type = 'TRIAL'), false) resilie,
      coalesce(bool_or(type in ('INITIAL_PURCHASE','RENEWAL','NON_RENEWING_PURCHASE') and period_type <> 'TRIAL' and coalesce(price_usd, 0) > 0), false) paye
    from public.store_events where environment = 'PRODUCTION' group by 1)
  select t.*, coalesce(
      (select d.device_id from pg_temp.d d where t.uid is not null and d.user_id = t.uid limit 1),
      (select d.device_id from pg_temp.d d where d.achat_at between t.debut - interval '3 minutes' and t.debut + interval '3 minutes'
         and d.plateforme = t.pf order by abs(extract(epoch from d.achat_at - t.debut)) limit 1)) device_id
  from t where t.debut >= v_de - interval '1 day';

  -- une ligne par appareil : ce qu'il a fait
  drop table if exists pg_temp.f;
  create temp table f on commit drop as
  with s1 as (select distinct on (device_id) device_id, session_id from pg_temp.e
               where event = 'session_started' and premiere = 'true' order by device_id, ts),
  sc as (select e.device_id, count(*) scans, count(*) filter (where e.session_id = s1.session_id) scans1
           from pg_temp.e e left join s1 using (device_id) where e.event = 'scan_completed' group by 1),
  j as (select d.device_id, count(*) jours, sum(aj.secondes) secondes,
               bool_or(aj.jour = d.cohorte + 1) j1, bool_or(aj.jour = d.cohorte + 7) j7
          from pg_temp.d d join cockpit_stats.appareil_jour aj using (device_id) group by 1),
  fx as (select device_id, bool_or(event = 'engagement_joined') classement,
                array_remove(array_agg(distinct case when event = 'screen_time' then section end), null) sections,
                bool_or(event = 'recipe_opened') recette, bool_or(event = 'list_item_added') liste,
                bool_or(event = 'restaurant_opened') restaurant
           from pg_temp.e group by 1),
  ab as (select device_id, bool_or(essai) essai, bool_or(essai and mur) mur, bool_or(essai and mur and paye) paye_apres,
                bool_or(essai and resilie) resilie, bool_or(paye) paye
           from pg_temp.abo where device_id is not null group by 1)
  select d.*, coalesce(sc.scans, 0) scans, coalesce(sc.scans1, 0) scans1, coalesce(j.jours, 0) jours,
         coalesce(j.secondes, 0) secondes, coalesce(j.j1, false) j1, coalesce(j.j7, false) j7,
         coalesce(fx.classement, false) classement, coalesce(fx.sections, '{}') sections,
         coalesce(fx.recette, false) recette, coalesce(fx.liste, false) liste, coalesce(fx.restaurant, false) restaurant,
         coalesce(ab.essai, false) essai_store, coalesce(ab.mur, false) essai_mur, coalesce(ab.paye_apres, false) essai_paye,
         coalesce(ab.resilie, false) essai_resilie, coalesce(ab.paye, false) paye
  from pg_temp.d d left join sc using (device_id) left join j using (device_id) left join fx using (device_id)
       left join ab using (device_id);

  -- chaque appareil dans chacun de ses groupes
  drop table if exists pg_temp.g;
  create temp table g on commit drop as
    select f.device_id, x.type, x.cle from pg_temp.f f cross join lateral (
      select 'tous' type, '' cle
      union all select 'restriction', r from unnest(case when cardinality(f.restrictions) = 0 then
                    case when f.ob_fini then array['aucune'] else array[]::text[] end else f.restrictions end) r
      union all select 'chemin', f.chemin
      union all select 'paywall', f.variante where f.variante is not null
      union all select 'offre', case when f.paye or f.essai_store or f.achat_reussi then 'abonne' else 'gratuit' end
      union all select 'classement', case when f.classement then 'inscrit' else 'non_inscrit' end
      union all select 'store', coalesce(f.plateforme, '?')) x;
  create index on pg_temp.g (type, cle);
  analyze pg_temp.g;

  with
  agg as (
    select g.type, g.cle, count(*) installs,
      count(*) filter (where f.ob_fini) ob_fini, count(*) filter (where f.paywall_vu) paywall,
      count(*) filter (where f.achat_lance) lances, count(*) filter (where f.achat_annule) annules,
      count(*) filter (where f.achat_reussi) achats, count(*) filter (where f.essai_store) essais,
      count(*) filter (where f.essai_mur) essais_finis, count(*) filter (where f.essai_paye) essais_payes,
      count(*) filter (where f.essai_resilie) essais_resilies, count(*) filter (where f.paye) payants,
      count(*) filter (where f.scans > 0) scan, count(*) filter (where f.scans1 > 0) scan_1re,
      count(*) filter (where f.cohorte <= v_auj - 2) base_j1, count(*) filter (where f.cohorte <= v_auj - 2 and f.j1) j1,
      count(*) filter (where f.cohorte <= v_auj - 8) base_j7, count(*) filter (where f.cohorte <= v_auj - 8 and f.j7) j7,
      round(avg(f.jours), 2) jours, round(avg(f.scans1), 2) scans_1re_moy, round(avg(f.scans), 2) scans_moy,
      round((percentile_cont(0.5) within group (order by f.secondes) / 60.0)::numeric, 1) minutes_med,
      count(*) filter (where f.scans1 = 0) s0, count(*) filter (where f.scans1 = 1) s1,
      count(*) filter (where f.scans1 between 2 and 3) s23, count(*) filter (where f.scans1 > 3) s4,
      count(*) filter (where f.jours <= 1) d1, count(*) filter (where f.jours between 2 and 3) d23,
      count(*) filter (where f.jours between 4 and 7) d47, count(*) filter (where f.jours > 7) d8,
      count(*) filter (where 'recettes' = any(f.sections)) f_recettes, count(*) filter (where 'courses' = any(f.sections)) f_courses,
      count(*) filter (where 'restaurants' = any(f.sections)) f_restaurants, count(*) filter (where 'profil' = any(f.sections)) f_profil,
      count(*) filter (where f.recette) a_recette, count(*) filter (where f.liste) a_liste,
      count(*) filter (where f.restaurant) a_restaurant, count(*) filter (where f.classement) a_classement
    from pg_temp.g g join pg_temp.f f using (device_id) group by 1, 2),
  groupes as (
    select coalesce(jsonb_agg(case when a.type in ('restriction', 'chemin') then
        (select jsonb_object_agg(k, case when k not in ('type', 'cle') and jsonb_typeof(val) = 'number'
                 and k not in ('jours', 'scans_1re_moy', 'scans_moy', 'minutes_med') and (val #>> '{}')::numeric between 1 and 4
               then 'null'::jsonb else val end) from jsonb_each(to_jsonb(a)) y(k, val))
        else to_jsonb(a) end order by a.type, a.installs desc), '[]') j
    from agg a where a.installs >= 5),
  -- le parcours : les écrans de l'onboarding, pour tous, par chemin et par restriction
  vues as (select device_id, etape, min(ts) vu, min(rang::int) filter (where rang ~ '^\d{1,3}$') rang
             from pg_temp.e where event = 'onboarding_step_viewed' and etape like 'g\_%' group by 1, 2),
  suite as (select vues.*, extract(epoch from lead(vu) over (partition by device_id order by vu) - vu) sec,
                   row_number() over (partition by device_id order by vu desc) depuis_fin from vues),
  taps as (select device_id, pas etape, bool_or(element = 'skip') passe, bool_or(element = 'back') retour
             from pg_temp.e where event = 'onboarding_tap' group by 1, 2),
  gp as (select g.* from pg_temp.g g where g.type in ('tous', 'chemin', 'restriction')),
  etapes as (
    select gp.type, gp.cle, s.etape, percentile_disc(0.5) within group (order by s.rang) rang, count(*) vus,
      count(*) filter (where s.depuis_fin = 1 and not f.ob_fini) arretes,
      round((percentile_cont(0.5) within group (order by s.sec) filter (where s.sec between 0 and 1800))::numeric, 1) secondes,
      count(*) filter (where t.passe) passes, count(*) filter (where t.retour) retours
    from gp join suite s using (device_id) join pg_temp.f f using (device_id)
         left join taps t on t.device_id = s.device_id and t.etape = s.etape
    group by 1, 2, 3 having count(*) >= 5),
  etapes_masquees as (
    select case when type = 'tous' then to_jsonb(x) else to_jsonb(x) || jsonb_build_object(
      'arretes', case when arretes between 1 and 4 then null else arretes end,
      'passes', case when passes between 1 and 4 then null else passes end,
      'retours', case when retours between 1 and 4 then null else retours end) end ligne, type, cle, rang, vus from etapes x),
  -- les réponses : douleur principale, objectifs (plusieurs), origine, pour qui
  rep as (
    select x.device_id, x.pas, trim(m) reponse from (
      select distinct on (device_id, pas) device_id, pas, valeur from pg_temp.e
      where event = 'onboarding_answered' and pas in ('g_feel', 'g_worry', 'g_gWorry', 'g_source', 'g_whom') and valeur is not null
      order by device_id, pas, ts desc) x
    cross join lateral regexp_split_to_table(x.valeur, ',(?! )') m
    where x.valeur !~ '^[0-9,]+$'),
  bases as (select gp.type, gp.cle, r.pas, count(distinct r.device_id) total from gp join rep r using (device_id) group by 1, 2, 3),
  comptes as (select gp.type, gp.cle, r.pas, left(r.reponse, 90) reponse, count(distinct r.device_id) n
                from gp join rep r using (device_id) group by 1, 2, 3, 4 having count(distinct r.device_id) >= 5),
  reponses as (
    select * from (select c.type, c.cle, c.pas, c.reponse, c.n, b.total,
        row_number() over (partition by c.type, c.cle, c.pas order by c.n desc) k
      from comptes c join bases b using (type, cle, pas)) y where k <= 8),
  sources as (
    select e.source, count(distinct e.device_id) vus,
      count(distinct e.device_id) filter (where d.achat_reussi and d.achat_at >= e.ts) achats
    from pg_temp.e e join pg_temp.d d using (device_id) where e.event = 'paywall_shown' and e.source is not null
    group by 1 having count(distinct e.device_id) >= 5),
  -- l'argent par pays du store : le seul pays fiable
  st as (
    select case when country_code in ('FR', 'US', 'CH', 'BE') then country_code else 'autres' end pays,
      type, period_type, price_usd, price_local, currency, is_trial_conversion
    from public.store_events where environment = 'PRODUCTION' and country_code is not null
      and event_at >= greatest(v_de, timestamptz '2026-11-27 10:22+00')),
  taux as (select coalesce((select sum(price_local) / nullif(sum(price_usd), 0) from public.store_events
             where environment = 'PRODUCTION' and currency = 'EUR' and price_usd > 0 and event_at >= now() - interval '30 days'), 0.9) eur),
  argent as (
    select p.pays,
      count(*) filter (where type = 'INITIAL_PURCHASE' and period_type = 'TRIAL') essais,
      count(*) filter (where type = 'RENEWAL' and is_trial_conversion) conversions,
      count(*) filter (where type = 'CANCELLATION' and period_type = 'TRIAL') essais_resilies,
      count(*) filter (where type in ('INITIAL_PURCHASE','RENEWAL','NON_RENEWING_PURCHASE') and period_type <> 'TRIAL' and price_usd > 0) ventes,
      round(coalesce(sum(case when currency = 'EUR' then price_local else price_usd * taux.eur end)
        filter (where type in ('INITIAL_PURCHASE','RENEWAL','NON_RENEWING_PURCHASE') and period_type <> 'TRIAL' and price_usd > 0), 0)::numeric, 2) brut,
      round(coalesce(-sum(case when currency = 'EUR' then price_local else price_usd * taux.eur end)
        filter (where type = 'CANCELLATION' and price_usd < 0), 0)::numeric, 2) rembourse
    from st p, taux group by 1)
  select jsonb_build_object(
    'depuis', (v_de at time zone 'Europe/Paris')::date,
    'groupes', (select j from groupes),
    'etapes', (select coalesce(jsonb_agg(ligne order by type, cle, rang, vus desc), '[]') from etapes_masquees),
    'reponses', (select coalesce(jsonb_agg(to_jsonb(x) - 'k' order by type, cle, pas, n desc), '[]') from reponses x),
    'sources', (select coalesce(jsonb_agg(to_jsonb(x) order by vus desc), '[]') from sources x),
    'pays', (select coalesce(jsonb_agg(to_jsonb(x) order by brut desc), '[]') from argent x))
  into v_resultat;

  insert into cockpit_stats.segments_cache values (true, clock_timestamp(), v_resultat)
    on conflict (seul) do update set calcule = excluded.calcule, valeur = excluded.valeur;
  return 1;
end $f$;
revoke all on function cockpit_stats.segments_calculer() from public, anon, authenticated;

create or replace function public.cockpit_stats_segments() returns jsonb
language sql stable security definer set search_path = '' as $f$
  select valeur || jsonb_build_object('calcule', calcule, 'premier',
           (select min(install_at) from cockpit_stats.appareil where nouveau and install_at >= (valeur->>'depuis')::date))
  from cockpit_stats.segments_cache
$f$;
revoke all on function public.cockpit_stats_segments() from public, anon, authenticated;
grant execute on function public.cockpit_stats_segments() to service_role;

select cron.schedule('cockpit-stats-segments', '11,41 * * * *', 'select cockpit_stats.segments_calculer()');
