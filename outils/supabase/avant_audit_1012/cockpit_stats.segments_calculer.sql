-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION cockpit_stats.segments_calculer()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '150s'
 SET work_mem TO '64MB'
AS $function$
declare
  v_auj date := (now() at time zone 'Europe/Paris')::date;
  v_de timestamptz := (((now() at time zone 'Europe/Paris')::date - 29)::timestamp at time zone 'Europe/Paris');
  v_resultat jsonb;
begin
  if not pg_try_advisory_xact_lock(hashtext('cockpit_stats.segments')) then return 0; end if;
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
  drop table if exists pg_temp.pdz;
  create temp table pdz on commit drop as
    select distinct on (x.device_id) x.device_id, substring(coalesce(x.props->>'design', x.props->>'source') from 'da[12]$') design
    from public.app_events x join pg_temp.d using (device_id)
    where x.received_at >= v_de and not x.is_test and x.event in ('paywall_shown', 'paywall_step')
      and coalesce(x.props->>'design', x.props->>'source') ~ 'da[12]$'
    order by x.device_id, x.ts;
  create unique index on pg_temp.pdz (device_id);
  drop table if exists pg_temp.maj;
  create temp table maj on commit drop as
    select a.device_id from cockpit_stats.appareil a join pg_temp.d using (device_id)
    where case when a.version ~ '^\d{1,4}(\.\d{1,4}){1,3}$' then string_to_array(a.version, '.')::int[] >= array[2, 2, 10] else false end;
  create unique index on pg_temp.maj (device_id);
  -- pwo : un geste d'achat ou de cadeau par ligne, avec son offre ; les essais et paiements viennent des stores
  drop table if exists pg_temp.pwo;
  create temp table pwo on commit drop as
    select x.device_id,
      case when x.event = 'paywall_step' and x.props->>'step' in ('gift', 'exit_gift') or x.event = 'winback_gift_opened' then 'cadeau'
           when x.event = 'winback_page_viewed' or x.event = 'paywall_step' and x.props->>'step' = 'offer50' then 'vu'
           when x.event in ('purchase_started', 'winback_purchase_started') then 'lance'
           when x.event in ('purchase_cancelled', 'winback_purchase_cancelled') then 'annule' end geste,
      case when x.event like 'winback%' or x.event = 'paywall_step' or x.props->>'placement' = 'winback' or x.props->>'paywall_source' = 'winback'
                or x.props->>'product_id' like '%winback%' then 'moins50'
           when x.props->>'product_id' like '%family%' then 'famille' when x.props->>'product_id' like '%monthly%' then 'mensuel'
           when x.props->>'product_id' ~ 'annual|yearly' then 'annuel' end offre
    from public.app_events x join pg_temp.d using (device_id)
    where x.received_at >= v_de and not x.is_test and x.event in ('purchase_started', 'purchase_cancelled', 'winback_gift_opened',
      'winback_page_viewed', 'winback_purchase_started', 'winback_purchase_cancelled', 'paywall_step');
  insert into pg_temp.pwo
    select a.device_id, g.geste, p.offre
    from pg_temp.abo a
    join (select coalesce(original_transaction_id, coalesce(user_id::text, app_user_id, rc_event_id) || coalesce(product_id, '')) id,
            case when bool_or(product_id like '%winback%' or coalesce(offer_code, '') like 'winback%' or presented_offering_id = 'winback') then 'moins50'
                 when bool_or(product_id like '%family%') then 'famille' when bool_or(product_id like '%monthly%') then 'mensuel'
                 when bool_or(product_id ~ 'annual|yearly') then 'annuel' end offre
          from public.store_events where environment = 'PRODUCTION' group by 1) p using (id)
    cross join lateral (values ('essai', a.essai), ('paye', a.paye)) g(geste, oui)
    where a.device_id is not null and g.oui;
  -- achats sans compte : un achat des stores rattaché à l'appareil qui a lancé le même produit dans les 10 minutes avant
  insert into pg_temp.pwo
    select distinct a.device_id, case when s.period_type = 'TRIAL' then 'essai' else 'paye' end,
      case when s.product_id like '%winback%' or coalesce(s.offer_code, '') like 'winback%' or s.presented_offering_id = 'winback' then 'moins50'
           when s.product_id like '%family%' then 'famille' when s.product_id like '%monthly%' then 'mensuel'
           when s.product_id ~ 'annual|yearly' then 'annuel' end
    from public.app_events a join pg_temp.d using (device_id)
    join public.store_events s on s.environment = 'PRODUCTION' and s.type = 'INITIAL_PURCHASE' and s.product_id = a.props->>'product_id'
      and coalesce(s.purchased_at, s.event_at) between a.ts and a.ts + interval '10 minutes'
    where a.received_at >= v_de - interval '1 day' and not a.is_test and a.event in ('purchase_started', 'winback_purchase_started')
      and (s.period_type = 'TRIAL' or coalesce(s.price_usd, 0) > 0);
  -- pwg : ce que chaque install a fait sur la page des abonnements et sur les chemins vers le -50 %
  drop table if exists pg_temp.pwg;
  create temp table pwg on commit drop as
    select x.device_id,
      bool_or(x.event = 'paywall_step' and x.props->>'step' = 'paywall') page,
      bool_or(x.event = 'paywall_plan_selected' and x.props->>'package_type' = 'annual') annuel,
      bool_or(x.event = 'paywall_plan_selected' and x.props->>'package_type' = 'monthly') mensuel,
      bool_or(x.event = 'purchase_started') lance,
      bool_or(x.event = 'paywall_close_tapped') croix,
      bool_or(x.event = 'paywall_left' and x.props->>'how' = 'closed') quitte,
      bool_or(x.event = 'paywall_continued_free') gratuit,
      bool_or(x.event = 'paywall_step' and x.props->>'step' = 'gift') c1,
      bool_or(x.event = 'paywall_step' and x.props->>'step' = 'offer50') c2,
      bool_or(x.event = 'paywall_step' and x.props->>'step' = 'payment50' or x.event = 'winback_purchase_started') c3,
      bool_or(x.event = 'winback_widget_shown') a1,
      bool_or(x.event = 'winback_widget_tapped') a2,
      bool_or(x.event = 'winback_page_viewed') a3,
      bool_or(x.event = 'winback_purchase_started') a4,
      bool_or(x.event = 'premium_exit_offer' or x.event = 'paywall_step' and x.props->>'step' = 'exit_gift') s1,
      bool_or(x.props->>'step' = 'exit_offer' or x.event = 'premium_exit_offer' and x.props->>'step' = 'offer') s2,
      bool_or(x.props->>'step' = 'exit_payment' or x.event = 'premium_exit_offer' and x.props->>'action' = 'accepted') s3,
      exists (select 1 from pg_temp.pwo o where o.device_id = x.device_id and o.geste = 'paye' and o.offre = 'moins50') paye,
      coalesce(bool_or(x.event = 'winback_purchase_cancelled' or x.event = 'purchase_cancelled' and (x.props->>'placement' = 'winback'
        or x.props->>'paywall_source' = 'winback' or x.props->>'product_id' like '%winback%')), false) annule50,
      coalesce(bool_or(x.event = 'winback_purchase_failed' or x.event = 'purchase_failed' and (x.props->>'placement' = 'winback'
        or x.props->>'paywall_source' = 'winback' or x.props->>'product_id' like '%winback%')), false) erreur50
    from public.app_events x join pg_temp.d using (device_id)
    where x.received_at >= v_de and not x.is_test and x.event in ('paywall_step', 'paywall_plan_selected', 'purchase_started',
      'paywall_close_tapped', 'paywall_left', 'paywall_continued_free', 'winback_purchase_started', 'winback_widget_shown',
      'winback_widget_tapped', 'winback_page_viewed', 'premium_exit_offer',
      'purchase_cancelled', 'winback_purchase_cancelled', 'purchase_failed', 'winback_purchase_failed')
    group by x.device_id;
  drop table if exists pg_temp.g;
  create temp table g on commit drop as
    select f.device_id, x.type, x.cle from pg_temp.f f cross join lateral (
      select 'tous' type, '' cle
      union all select 'restriction', r from unnest(case when cardinality(f.restrictions) = 0 then
                    case when f.ob_fini then array['aucune'] else array[]::text[] end else f.restrictions end) r
      union all select 'chemin', f.chemin
      union all select 'paywall', f.variante where f.variante is not null
      union all select 'maj', '' from pg_temp.maj m where m.device_id = f.device_id
      union all select 'paywall_maj', f.variante from pg_temp.maj m where m.device_id = f.device_id and f.variante is not null
      union all select 'design', z.design from pg_temp.pdz z where z.device_id = f.device_id
      union all select 'paywall4', f.variante || '|' || z.design from pg_temp.pdz z where z.device_id = f.device_id and f.variante is not null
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
  st as (
    select country_code pays,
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
    'sources_maj', (select coalesce(jsonb_agg(to_jsonb(x) order by vus desc), '[]') from (
      select e.source, count(distinct e.device_id) vus,
        count(distinct e.device_id) filter (where d.achat_reussi and d.achat_at >= e.ts) achats
      from pg_temp.e e join pg_temp.d d using (device_id) join pg_temp.maj m using (device_id)
      where e.event = 'paywall_shown' and e.source is not null
      group by 1 having count(distinct e.device_id) >= 5) x),
    'offres_paywall', (select jsonb_agg(to_jsonb(x) - 'rang' order by v, rang) from (
      select pop.v, k.offre, k.rang, count(distinct p.device_id) filter (where p.geste = 'lance') lances,
        count(distinct p.device_id) filter (where p.geste = 'annule') annules,
        count(distinct p.device_id) filter (where p.geste = 'essai') essais, count(distinct p.device_id) filter (where p.geste = 'paye') payants
      from (values ('tout'), ('maj')) pop(v)
      cross join (values (1, 'mensuel'), (2, 'annuel'), (3, 'famille'), (4, 'moins50')) k(rang, offre)
      left join pg_temp.pwo p on p.offre = k.offre and (pop.v = 'tout' or p.device_id in (select device_id from pg_temp.maj))
      group by 1, 2, 3) x),
    'revenuecat_paywall', (select jsonb_agg(to_jsonb(x) - 'rang' order by v, rang) from (
      select pop.v, k.rang, k.offre, count(distinct t.id) filter (where t.geste = 'essai') essais, count(distinct t.id) filter (where t.geste = 'paye') payants
      from (values ('tout'), ('maj')) pop(v)
      cross join (values (1, 'mensuel'), (2, 'annuel'), (3, 'famille'), (4, 'moins50')) k(rang, offre)
      left join (
        select coalesce(original_transaction_id, rc_event_id) id, event_at,
          case when product_id like '%winback%' or coalesce(offer_code, '') like 'winback%' or presented_offering_id = 'winback' then 'moins50'
               when product_id like '%family%' then 'famille' when product_id like '%monthly%' then 'mensuel'
               when product_id ~ 'annual|yearly' then 'annuel' end offre,
          case when type = 'INITIAL_PURCHASE' and period_type = 'TRIAL' then 'essai'
               when type = 'INITIAL_PURCHASE' and period_type <> 'TRIAL' and coalesce(price_usd, 0) > 0
                 or type = 'RENEWAL' and coalesce(is_trial_conversion, false) then 'paye' end geste
        from public.store_events where environment = 'PRODUCTION' and provider = 'revenuecat' and event_at >= v_de) t
        on t.offre = k.offre and t.geste is not null
        and t.event_at >= case when pop.v = 'tout' then v_de
                               else (select coalesce(min(a.install_at), now()) from cockpit_stats.appareil a join pg_temp.maj m using (device_id)) end
      group by 1, 2, 3) x),
    'suites_paywall', (select jsonb_agg(to_jsonb(x)) from (
      select pop.v, k.parcours, count(*) filter (where p.paye) paye, count(*) filter (where not p.paye and p.annule50) annule,
        count(*) filter (where not p.paye and not p.annule50 and p.erreur50) erreur,
        count(*) filter (where not p.paye and not p.annule50 and not p.erreur50) sans_suite
      from (values ('tout'), ('maj')) pop(v)
      join pg_temp.pwg p on pop.v = 'tout' or p.device_id in (select device_id from pg_temp.maj)
      cross join lateral (values ('croix', p.c1 and p.c2 and p.c3), ('app', p.a1 and p.a2 and p.a3 and p.a4),
        ('sortie', p.s1 and p.s2 and p.s3)) k(parcours, lance)
      where k.lance
      group by 1, 2) x),
    'parcours_paywall', (select jsonb_agg(to_jsonb(x) order by v, parcours, rang) from (
      select pop.v, k.parcours, k.rang, k.etape, count(*) filter (where k.oui) n
      from (values ('tout'), ('maj')) pop(v)
      join pg_temp.pwg p on pop.v = 'tout' or p.device_id in (select device_id from pg_temp.maj)
      cross join lateral (values
        ('page', 1, 'vus', p.page), ('page', 2, 'annuel', p.page and p.annuel), ('page', 3, 'mensuel', p.page and p.mensuel),
        ('page', 4, 'lance', p.page and p.lance), ('page', 5, 'croix', p.page and p.croix), ('page', 6, 'quitte', p.page and p.quitte),
        ('page', 7, 'gratuit', p.page and p.gratuit),
        ('croix', 1, 'cadeau', p.c1), ('croix', 2, 'offre', p.c1 and p.c2), ('croix', 3, 'lance', p.c1 and p.c2 and p.c3),
        ('croix', 4, 'paye', p.c1 and p.c2 and p.c3 and p.paye),
        ('app', 1, 'petit', p.a1), ('app', 2, 'touche', p.a1 and p.a2), ('app', 3, 'offre', p.a1 and p.a2 and p.a3),
        ('app', 4, 'lance', p.a1 and p.a2 and p.a3 and p.a4), ('app', 5, 'paye', p.a1 and p.a2 and p.a3 and p.a4 and p.paye),
        ('sortie', 1, 'cadeau', p.s1), ('sortie', 2, 'offre', p.s1 and p.s2), ('sortie', 3, 'lance', p.s1 and p.s2 and p.s3),
        ('sortie', 4, 'paye', p.s1 and p.s2 and p.s3 and p.paye)) k(parcours, rang, etape, oui)
      group by 1, 2, 3, 4) x),
    'pays', (select coalesce(jsonb_agg(to_jsonb(x) order by brut desc), '[]') from argent x))
  into v_resultat;
  insert into cockpit_stats.segments_cache values (true, clock_timestamp(), v_resultat)
    on conflict (seul) do update set calcule = excluded.calcule, valeur = excluded.valeur;
  return 1;
end $function$
;
