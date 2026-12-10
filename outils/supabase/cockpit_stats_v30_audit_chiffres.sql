-- Cockpit v30 : audit des chiffres du 10/12/2026. Définitions d'avant : avant_audit_1012/*.sql (retour : les rejouer).
-- Généré par generer_v30.js depuis ces sauvegardes.
-- 1. Onboarding 2.2.10 : les écrans `z_…` sont lus comme les `g_…` (étapes, chemin, réponses).
-- 4. A/B : variante et design viennent de public.paywall_ab_assignments (integrer, segments_calculer).
-- 5. Relance -50 % : les achats viennent de store_events (exporter), plus de winback_offers.purchased_at.
-- 6. Santé : sante().ia porte la dépense par jour et les recherches IA par statut.
-- 7. Ventes : le vrai country_code (« inconnu » sinon) ; store_events dédoublonnés par fournisseur (vue store_events_uniques).
-- 8. In-app : sessions = session_started, scans = scan_completed ; plus de comparaison à 90, 182, 365 jours ; 7 jours partout.
-- 9. Abonnements rattachés d'abord par rc_app_user_id, puis par compte, puis par l'heure ; filtre 2.2.10 de revenuecat_paywall.
-- 10. Date d'installation plafonnée à l'heure de réception.

alter table cockpit_stats.appareil add column if not exists rc_app_user_id text;
create index if not exists appareil_rc_idx on cockpit_stats.appareil (rc_app_user_id) where rc_app_user_id is not null;

-- Un achat vu par deux fournisseurs (le jour de la bascule RevenueCat -> Adapty) ne compte qu'une fois : RevenueCat d'abord.
create or replace view cockpit_stats.store_events_uniques as
select s.* from public.store_events s
where s.provider is distinct from 'adapty' or not exists (
  select 1 from public.store_events r
  where r.provider = 'revenuecat' and r.environment is not distinct from s.environment and r.type = s.type
    and r.original_transaction_id = s.original_transaction_id
    and r.event_at between s.event_at - interval '1 day' and s.event_at + interval '1 day');
revoke all on cockpit_stats.store_events_uniques from public, anon, authenticated;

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
    -- jamais après la réception : l'horloge du téléphone peut être en avance
    least(coalesce(
      min(ts) filter (where event = 'session_started' and props->>'is_first_session' = 'true'),
      min(ts - make_interval(days => (props->>'days_since_first_open')::int))
        filter (where event = 'session_started' and props->>'days_since_first_open' ~ '^\d{1,4}$')), min(received_at)),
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

  -- l'identifiant RevenueCat de l'appareil : premier moyen de rattacher un achat des stores
  update cockpit_stats.appareil a set rc_app_user_id = r.rc
  from (select distinct on (device_id) device_id, props->>'rc_app_user_id' rc from pg_temp.lot
        where coalesce(props->>'rc_app_user_id', '') <> '' order by device_id, ts desc) r
  where a.device_id = r.device_id and a.rc_app_user_id is distinct from r.rc;

  -- le test A/B du paywall : la variante tirée par le serveur fait foi
  update cockpit_stats.appareil a set variante = p.variant
  from public.paywall_ab_assignments p
  where p.device_id = a.device_id and a.variante is distinct from p.variant;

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
  where event = 'onboarding_step_viewed' and props->>'step_index' ~ '^\d{1,3}$' and (props->>'step_id' like 'g\_%' or props->>'step_id' like 'z\_%')
  group by 1, 2, 3
  on conflict (device_id, rang, etape) do update set vu_at = least(x.vu_at, excluded.vu_at);

  update cockpit_stats.appareil a set chemin = case
      when exists (select 1 from cockpit_stats.appareil_etape e where e.device_id = a.device_id and e.etape = 'g_pWelcome') then 'grossesse'
      when exists (select 1 from cockpit_stats.appareil_etape e where e.device_id = a.device_id and e.etape = 'g_gWelcome') then 'general'
      -- 2.2.10 : un seul parcours, engagé après « Pour qui » (z_forWho, écran 7)
      when exists (select 1 from cockpit_stats.appareil_etape e where e.device_id = a.device_id and e.etape like 'z\_%' and e.rang >= 8) then 'general'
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
    select a.device_id, a.install_at, (a.install_at at time zone 'Europe/Paris')::date cohorte, a.user_id, a.achat_at, a.rc_app_user_id rc,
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
      (array_agg(app_user_id) filter (where app_user_id is not null))[1] rc,
      case max(store) when 'APP_STORE' then 'ios' when 'PLAY_STORE' then 'android' end pf,
      coalesce(bool_or(period_type = 'TRIAL' and type = 'INITIAL_PURCHASE'), false) essai,
      coalesce(bool_or(period_type = 'TRIAL' and type = 'INITIAL_PURCHASE' and expiration_at < now() - interval '1 day'), false) mur,
      coalesce(bool_or(type = 'CANCELLATION' and period_type = 'TRIAL'), false) resilie,
      coalesce(bool_or(type in ('INITIAL_PURCHASE','RENEWAL','NON_RENEWING_PURCHASE') and period_type <> 'TRIAL' and coalesce(price_usd, 0) > 0), false) paye
    from cockpit_stats.store_events_uniques where environment = 'PRODUCTION' group by 1)
  select t.*, coalesce(
      (select d.device_id from pg_temp.d d where t.rc is not null and d.rc = t.rc limit 1),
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
          from cockpit_stats.store_events_uniques where environment = 'PRODUCTION' group by 1) p using (id)
    cross join lateral (values ('essai', a.essai), ('paye', a.paye)) g(geste, oui)
    where a.device_id is not null and g.oui;
  -- achats sans compte : un achat des stores rattaché à l'appareil qui a lancé le même produit dans les 10 minutes avant
  insert into pg_temp.pwo
    select distinct a.device_id, case when s.period_type = 'TRIAL' then 'essai' else 'paye' end,
      case when s.product_id like '%winback%' or coalesce(s.offer_code, '') like 'winback%' or s.presented_offering_id = 'winback' then 'moins50'
           when s.product_id like '%family%' then 'famille' when s.product_id like '%monthly%' then 'mensuel'
           when s.product_id ~ 'annual|yearly' then 'annuel' end
    from public.app_events a join pg_temp.d using (device_id)
    join cockpit_stats.store_events_uniques s on s.environment = 'PRODUCTION' and s.type = 'INITIAL_PURCHASE' and s.product_id = a.props->>'product_id'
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
      -- le test A/B : variante et design tirés par le serveur (paywall_ab_assignments), seule source
      union all select 'paywall_maj', p.variant from public.paywall_ab_assignments p where p.device_id = f.device_id
      union all select 'design', p.design from public.paywall_ab_assignments p where p.device_id = f.device_id
      union all select 'paywall4', p.variant || '|' || p.design from public.paywall_ab_assignments p where p.device_id = f.device_id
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
             from pg_temp.e where event = 'onboarding_step_viewed' and (etape like 'g\_%' or etape like 'z\_%') group by 1, 2),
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
      where event = 'onboarding_answered' and pas in ('g_feel', 'g_worry', 'g_gWorry', 'g_source', 'g_whom', 'z_feel', 'z_no_more') and valeur is not null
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
    from cockpit_stats.store_events_uniques where environment = 'PRODUCTION' and country_code is not null
      and event_at >= greatest(v_de, timestamptz '2026-11-27 10:22+00')),
  taux as (select coalesce((select sum(price_local) / nullif(sum(price_usd), 0) from cockpit_stats.store_events_uniques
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
        select coalesce(original_transaction_id, coalesce(user_id::text, app_user_id, rc_event_id) || coalesce(product_id, '')) id, event_at,
          case when product_id like '%winback%' or coalesce(offer_code, '') like 'winback%' or presented_offering_id = 'winback' then 'moins50'
               when product_id like '%family%' then 'famille' when product_id like '%monthly%' then 'mensuel'
               when product_id ~ 'annual|yearly' then 'annuel' end offre,
          case when type = 'INITIAL_PURCHASE' and period_type = 'TRIAL' then 'essai'
               when type = 'INITIAL_PURCHASE' and period_type <> 'TRIAL' and coalesce(price_usd, 0) > 0
                 or type = 'RENEWAL' and coalesce(is_trial_conversion, false) then 'paye' end geste
        from cockpit_stats.store_events_uniques where environment = 'PRODUCTION' and event_at >= v_de) t
        on t.offre = k.offre and t.geste is not null
        -- 2.2.10 : les achats rattachés à un appareil de la 2.2.10 (et non tout ce qui suit la première install)
        and (pop.v = 'tout' or t.id in (select a.id from pg_temp.abo a join pg_temp.maj m using (device_id)))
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

CREATE OR REPLACE FUNCTION cockpit_stats.cumuler_cohortes(p_depuis date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_depuis date := greatest(p_depuis, current_date - 95);
  v_auj date := (now() at time zone 'Europe/Paris')::date;
begin
  drop table if exists pg_temp.c;
  create temp table c on commit drop as
    select a.*, (a.install_at at time zone 'Europe/Paris')::date cohorte,
           coalesce(a.pays, '??') p, coalesce(a.plateforme, '?') pf
    from cockpit_stats.appareil a
    -- uniquement les installs dont la première session a été vue : les anciennes fausseraient tous les taux
    where a.nouveau and a.install_at >= (v_depuis::timestamp at time zone 'Europe/Paris');
  create index on pg_temp.c (device_id);

  -- Achats vus par les stores, rattachés à un appareil. Les achats anonymes de RevenueCat ne portent presque jamais
  -- le compte : à défaut, on prend l'appareil dont l'app a signalé un achat réussi à moins de 3 minutes, sur la même
  -- plateforme (le plus proche).
  drop table if exists pg_temp.abo;
  create temp table abo on commit drop as
  with t as (
    select coalesce(original_transaction_id, coalesce(user_id::text, app_user_id, rc_event_id) || coalesce(product_id, '')) id,
      (array_agg(user_id) filter (where user_id is not null))[1] uid, min(coalesce(purchased_at, event_at)) debut,
      (array_agg(app_user_id) filter (where app_user_id is not null))[1] rc,
      case max(store) when 'APP_STORE' then 'ios' when 'PLAY_STORE' then 'android' end pf,
      coalesce(bool_or(period_type = 'TRIAL' and type = 'INITIAL_PURCHASE'), false) essai,
      coalesce(bool_or(period_type = 'TRIAL' and type = 'INITIAL_PURCHASE' and expiration_at < now() - interval '1 day'), false) essai_mur,
      coalesce(bool_or(type in ('INITIAL_PURCHASE','RENEWAL','NON_RENEWING_PURCHASE') and period_type <> 'TRIAL' and coalesce(price_usd, 0) > 0), false) paye,
      coalesce(sum(price_usd) filter (where type in ('INITIAL_PURCHASE','RENEWAL','NON_RENEWING_PURCHASE') and period_type <> 'TRIAL'), 0) usd
    from cockpit_stats.store_events_uniques where environment = 'PRODUCTION' group by 1),
  r as (
    select t.*, coalesce(
      (select c.device_id from pg_temp.c c where t.rc is not null and c.rc_app_user_id = t.rc limit 1),
      (select c.device_id from pg_temp.c c where t.uid is not null and c.user_id = t.uid limit 1),
      (select c.device_id from pg_temp.c c where c.achat_at between t.debut - interval '3 minutes' and t.debut + interval '3 minutes'
         and c.plateforme = t.pf order by abs(extract(epoch from c.achat_at - t.debut)) limit 1)) device_id
    from t)
  select device_id, bool_or(essai) essai, bool_or(essai_mur) essai_mur, bool_or(paye) paye,
         bool_or(essai_mur and paye) mur_paye, sum(usd) usd
  from r where device_id is not null group by 1;

  drop table if exists pg_temp.seg;
  create temp table seg on commit drop as
    select device_id, 'tous'::text s from pg_temp.c
    union all select device_id, 'variante:' || coalesce(variante, 'inconnue') from pg_temp.c
    union all select device_id, 'chemin:' || coalesce(chemin, 'avant_choix') from pg_temp.c
    union all select device_id, 'version:' || coalesce(version, '?') || ' (' || coalesce(build::text, '?') || ')' from pg_temp.c
    union all select device_id, 'restriction:' || r from pg_temp.c, unnest(coalesce(restrictions, array['aucune'])) r;
  -- croisements (cockpit_stats_v3.sql ajoute les colonnes de profil)
  insert into pg_temp.seg
    select device_id, 'plateforme:' || pf from pg_temp.c
    union all select device_id, 'source:' || coalesce(source, 'non répondu') from pg_temp.c
    union all select device_id, 'lien:' || lien from pg_temp.c where lien is not null
    union all select device_id, 'pourqui:' || coalesce(pour_qui, 'non répondu') from pg_temp.c
    union all select device_id, 'croise:' || coalesce(variante, 'inconnue') || '|' || pf from pg_temp.c;
  create index on pg_temp.seg (device_id);

  delete from cockpit_stats.cumul_cohorte where cohorte >= v_depuis;

  -- entonnoir complet par segment
  insert into cockpit_stats.cumul_cohorte (cohorte, pays, plateforme, mesure, cle, sous, n, somme)
  select c.cohorte, c.p, c.pf, 'seg', s.s, i.k, count(*) filter (where i.oui), coalesce(sum(i.v) filter (where i.oui), 0)
  from pg_temp.c c
  join pg_temp.seg s using (device_id)
  left join pg_temp.abo b on b.device_id = c.device_id
  cross join lateral (values
    ('installs', true, 0::numeric),
    ('onboarding_fini', c.ob_fini, 0),
    ('paywall_vu', c.paywall_vu, 0),
    ('achat_lance', c.achat_lance, 0),
    ('achat_annule', c.achat_annule, 0),
    ('achat_echoue', c.achat_echoue, 0),
    ('achat_reussi', c.achat_reussi, 0),
    ('continue_gratuit', c.continue_gratuit, 0),
    ('essai', c.essai_app or coalesce(b.essai, false), 0),
    ('achat_rattache_au_store', b.device_id is not null, 0),
    ('essai_arrive_a_terme', coalesce(b.essai_mur, false), 0),
    ('payant_apres_essai_termine', coalesce(b.mur_paye, false), 0),
    ('payant', coalesce(b.paye, false), 0),
    ('revenu_usd', coalesce(b.usd, 0) > 0, coalesce(b.usd, 0))
  ) i(k, oui, v)
  group by 1, 2, 3, 5, 6;

  -- étapes de l'onboarding : atteintes, passées à la suivante, secondes passées (plafonnées à 10 min)
  insert into cockpit_stats.cumul_cohorte (cohorte, pays, plateforme, mesure, cle, sous, n, somme)
  select c.cohorte, c.p, c.pf, 'etape', coalesce(c.chemin, 'avant_choix'),
         lpad(e.rang::text, 3, '0') || '|' || e.etape, count(*), 0
  from pg_temp.c c join cockpit_stats.appareil_etape e using (device_id)
  group by 1, 2, 3, 5, 6;

  insert into cockpit_stats.cumul_cohorte (cohorte, pays, plateforme, mesure, cle, sous, n, somme)
  select c.cohorte, c.p, c.pf, 'etape_duree', coalesce(c.chemin, 'avant_choix'),
         lpad(e.rang::text, 3, '0') || '|' || e.etape, count(*),
         sum(least(extract(epoch from e.suivant - e.vu_at), 600))
  from pg_temp.c c join (
    select device_id, rang, etape, vu_at, lead(vu_at) over (partition by device_id order by rang, vu_at) suivant
    from cockpit_stats.appareil_etape where device_id in (select device_id from pg_temp.c)) e using (device_id)
  where e.suivant is not null and e.suivant >= e.vu_at
  group by 1, 2, 3, 5, 6;

  -- retour jour par jour (J1 à J30), seulement quand le jour est entièrement passé
  insert into cockpit_stats.cumul_cohorte (cohorte, pays, plateforme, mesure, cle, sous, n, somme)
  select c.cohorte, c.p, c.pf, 'retour', s.s, lpad(g.n::text, 2, '0'),
         count(aj.device_id), coalesce(sum(aj.secondes), 0)
  from pg_temp.c c
  join pg_temp.seg s using (device_id)
  cross join generate_series(0, 30) g(n)
  left join cockpit_stats.appareil_jour aj on aj.device_id = c.device_id and aj.jour = c.cohorte + g.n
  where c.cohorte + g.n < v_auj and s.s not like 'version:%'
  group by 1, 2, 3, 5, 6;

  -- notifications : de la demande au premier envoi, chaque marche
  insert into cockpit_stats.cumul_cohorte (cohorte, pays, plateforme, mesure, cle, sous, n, somme)
  select c.cohorte, c.p, c.pf, 'notif', 'chemin_envoi', i.k, count(*) filter (where i.oui), coalesce(sum(i.v) filter (where i.oui), 0)
  from pg_temp.c c
  cross join lateral (
    select
      exists (select 1 from public.push_devices d where d.user_id = c.user_id) jeton,
      exists (select 1 from public.push_devices d where d.user_id = c.user_id and d.enabled and d.invalid_at is null) jeton_valide,
      exists (select 1 from public.push_log l where l.user_id = c.user_id) tentative,
      exists (select 1 from public.push_log l where l.user_id = c.user_id and l.status = 'accepted') envoyee,
      exists (select 1 from public.push_log l where l.user_id = c.user_id and l.opened_at is not null) ouverte
  ) q
  cross join lateral (select c.notif_statut in ('granted','authorized','provisional') oui) a
  cross join lateral (values
    ('0_installs', true, 0::numeric),
    ('1_demandee', c.notif_demande_at is not null, 0),
    ('2_acceptee', coalesce(a.oui, false), coalesce(greatest(extract(epoch from c.notif_reponse_at - c.install_at), 0), 0)),
    ('3_refusee', c.notif_statut = 'denied', 0),
    ('4_compte_connu', coalesce(a.oui, false) and c.user_id is not null, 0),
    ('5_jeton_enregistre', coalesce(a.oui, false) and q.jeton, 0),
    ('6_jeton_valide', coalesce(a.oui, false) and q.jeton_valide, 0),
    ('7_envoi_tente', coalesce(a.oui, false) and q.tentative, 0),
    ('8_acceptee_par_apple_google', coalesce(a.oui, false) and q.envoyee, 0),
    ('9_ouverte', coalesce(a.oui, false) and q.ouverte, 0)
  ) i(k, oui, v)
  group by 1, 2, 3, 6;

  drop table pg_temp.c; drop table pg_temp.abo; drop table pg_temp.seg;
end $function$
;

CREATE OR REPLACE FUNCTION cockpit_stats.exporter(p_pays text, p_plateforme text, p_depuis date, p_jusqua date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '15s'
 SET enable_nestloop TO 'off'
AS $function$
with
cj as (
  select * from cockpit_stats.cumul_jour
  where jour between p_depuis and p_jusqua and cockpit_stats.pays_ok(p_pays, pays)
    and (p_plateforme is null or plateforme = p_plateforme)),
cc as (
  select * from cockpit_stats.cumul_cohorte
  where cohorte between p_depuis and p_jusqua and cockpit_stats.pays_ok(p_pays, pays)
    and (p_plateforme is null or plateforme = p_plateforme)),
jours as (
  select mesure, cle, sous, sum(n)::bigint n, sum(appareils)::bigint appareils, round(sum(somme)) somme
  from cj group by 1, 2, 3),
-- les restrictions sont des données de santé : toute case de moins de 5 personnes disparaît
seg as (
  select cle, sous, sum(n)::bigint n, round(sum(somme), 2) somme from cc where mesure = 'seg' group by 1, 2),
seg_ok as (
  select cle, sous, n, somme from (
    select s.*, max(n) filter (where sous = 'installs') over (partition by cle) base from seg s) s
  where cle not like 'restriction:%' or (base >= 5 and (n >= 5 or n = 0))),
-- base d'un jour de retour : les installs des cohortes pour qui ce jour est passé
base_i as (
  select cle, cohorte, pays, plateforme, n from cc where mesure = 'seg' and sous = 'installs'),
retour as (
  select r.cle, r.sous, sum(r.n)::bigint n, coalesce(sum(i.n), 0)::bigint base, sum(r.somme)::bigint secondes
  from cc r join base_i i using (cle, cohorte, pays, plateforme)
  where r.mesure = 'retour' group by 1, 2),
cohortes as (
  select r.cohorte, r.sous, sum(r.n)::bigint n, sum(i.n)::bigint base
  from cc r join base_i i using (cle, cohorte, pays, plateforme)
  where r.mesure = 'retour' and r.cle = 'tous' group by 1, 2),
-- abonnements : un par transaction d'origine, production seulement
ab as (
  select coalesce(original_transaction_id, user_id::text || coalesce(product_id, ''), rc_event_id) id,
    min(event_at) debut, max(store) magasin, max(country_code) pays,
    coalesce(bool_or(period_type = 'TRIAL' and type = 'INITIAL_PURCHASE'), false) essai,
    max(expiration_at) filter (where period_type = 'TRIAL') fin_essai,
    count(distinct coalesce(transaction_id, rc_event_id)) filter (where type in ('INITIAL_PURCHASE','RENEWAL','NON_RENEWING_PURCHASE')
       and period_type <> 'TRIAL' and coalesce(price_usd, 0) > 0) paiements,
    coalesce(sum(price_usd) filter (where type in ('INITIAL_PURCHASE','RENEWAL','NON_RENEWING_PURCHASE') and period_type <> 'TRIAL'), 0) usd,
    min(event_at) filter (where type = 'CANCELLATION') resilie_at,
    coalesce(bool_or(type = 'CANCELLATION' and period_type = 'TRIAL'), false) resilie_essai,
    coalesce(bool_or(type = 'CANCELLATION' and (cancel_reason = 'CUSTOMER_SUPPORT' or coalesce(price_usd, 0) < 0)), false) rembourse,
    coalesce(bool_or(type = 'EXPIRATION'), false) expire
  from cockpit_stats.store_events_uniques where environment = 'PRODUCTION' group by 1),
-- seuls les abonnements dont le début a été vu comptent : un renouvellement isolé n'a pas d'histoire
abf as (
  select ab.* from ab where (debut at time zone 'Europe/Paris')::date between p_depuis and p_jusqua
    and (essai or exists (select 1 from cockpit_stats.store_events_uniques s where s.environment = 'PRODUCTION'
          and s.type = 'INITIAL_PURCHASE' and coalesce(s.original_transaction_id, s.user_id::text || coalesce(s.product_id, ''), s.rc_event_id) = ab.id))
    and cockpit_stats.pays_ok(p_pays, coalesce(pays, '??'))
    and (p_plateforme is null or magasin = case p_plateforme when 'ios' then 'APP_STORE' else 'PLAY_STORE' end)),
pl as (
  select l.template_key, l.status, l.opened_at, l.user_id, l.error
  from public.push_log l
  where l.created_at >= (p_depuis::timestamp at time zone 'Europe/Paris')
    and l.created_at < ((p_jusqua + 1)::timestamp at time zone 'Europe/Paris')
    and l.status <> 'dry_run' and l.template_key <> 'test_diagnostic'
    and (p_plateforme is null or exists (select 1 from public.push_devices d where d.id = l.device_id and d.platform = p_plateforme))),
push as (
  select template_key, count(distinct user_id) destinataires,
    count(*) filter (where status = 'accepted') envoyees,
    count(*) filter (where status = 'failed') echecs,
    count(*) filter (where status = 'failed' and error like 'UNREGISTERED%') desinstalles,
    count(*) filter (where status = 'skipped_no_device') sans_appareil,
    count(*) filter (where opened_at is not null) ouvertes,
    count(*) filter (where opened_at is not null and exists (
      select 1 from cockpit_stats.store_events_uniques s where s.user_id = pl.user_id and s.environment = 'PRODUCTION'
        and s.type = 'INITIAL_PURCHASE' and s.event_at between pl.opened_at and pl.opened_at + interval '24 hours')) achats_24h
  from pl group by 1),
offres as (
  select coalesce(variant, 'sans variante') variante, count(shown_at) montrees, count(notified_at) notifiees,
    count(opened_at) ouvertes,
    -- achetée = un achat -50 % vu par les stores pour ce compte après l'offre (purchased_at de l'app n'est pas fiable)
    count(*) filter (where exists (select 1 from cockpit_stats.store_events_uniques s
      where s.environment = 'PRODUCTION' and s.type = 'INITIAL_PURCHASE' and s.user_id = o.user_id and (s.product_id like '%winback%' or coalesce(s.offer_code, '') like 'winback%' or s.presented_offering_id = 'winback')
        and s.event_at >= coalesce(o.shown_at, o.notified_at))) achetees,
    count(dismissed_at) refusees
  from public.winback_offers o
  where (coalesce(shown_at, notified_at) at time zone 'Europe/Paris')::date between p_depuis and p_jusqua group by 1)
select jsonb_build_object(
  'calcul', (select valeur from cockpit_stats.etat where cle = 'calcul'),
  'brut_jusqua', (select valeur from cockpit_stats.etat where cle = 'brut'),
  'debut_mesures', (select min(jour) from cockpit_stats.cumul_jour),
  'debut_stores', (select min(event_at) from cockpit_stats.store_events_uniques),
  'pays', (select coalesce(jsonb_object_agg(pays, n), '{}') from (
      select pays, sum(n)::bigint n from cockpit_stats.cumul_cohorte
      where mesure = 'seg' and cle = 'tous' and sous = 'installs' and cohorte between p_depuis and p_jusqua group by 1) x),
  'jours', (select coalesce(jsonb_agg(jsonb_build_array(mesure, cle, sous, n, appareils, somme)), '[]') from jours),
  'segments', (select coalesce(jsonb_agg(jsonb_build_array(cle, sous, n, somme)), '[]') from seg_ok),
  'etapes', (select coalesce(jsonb_agg(jsonb_build_array(cle, sous, mesure, n, s)), '[]') from (
      select cle, sous, mesure, sum(n)::bigint n, round(sum(somme)) s from cc where mesure in ('etape','etape_duree') group by 1, 2, 3) x),
  'retour', (select coalesce(jsonb_agg(jsonb_build_array(cle, sous, n, base, secondes)), '[]') from retour
      where cle not like 'restriction:%' or (base >= 5 and (n >= 5 or n = 0))),
  'cohortes', (select coalesce(jsonb_agg(jsonb_build_array(cohorte, sous, n, base)), '[]') from cohortes),
  'notif_chemin', (select coalesce(jsonb_object_agg(sous, jsonb_build_array(n, s)), '{}') from (
      select sous, sum(n)::bigint n, round(sum(somme)) s from cc where mesure = 'notif' group by 1) x),
  'push', (select coalesce(jsonb_agg(to_jsonb(push) order by envoyees desc), '[]') from push),
  'offres', (select coalesce(jsonb_agg(to_jsonb(offres)), '[]') from offres),
  -- toutes les ventes -50 % des stores sur la période, comptes connus ou non
  'ventes_relance', (select count(*) from cockpit_stats.store_events_uniques s
      where s.environment = 'PRODUCTION' and s.type = 'INITIAL_PURCHASE' and (s.product_id like '%winback%' or coalesce(s.offer_code, '') like 'winback%' or s.presented_offering_id = 'winback')
        and (s.event_at at time zone 'Europe/Paris')::date between p_depuis and p_jusqua
        and (p_plateforme is null or s.store = case p_plateforme when 'ios' then 'APP_STORE' else 'PLAY_STORE' end)),
  'abonnements', (select jsonb_build_object(
      'total', count(*),
      'essais', count(*) filter (where essai),
      'essais_a_terme', count(*) filter (where essai and fin_essai < now() - interval '1 day'),
      'essais_en_cours', count(*) filter (where essai and paiements = 0 and not coalesce(fin_essai < now() - interval '1 day', false)),
      'essais_payants', count(*) filter (where essai and fin_essai < now() - interval '1 day' and paiements > 0),
      'essais_resilies', count(*) filter (where essai and resilie_essai),
      'directs', count(*) filter (where not essai and paiements > 0),
      'paiements_1', count(*) filter (where paiements >= 1),
      'paiements_2', count(*) filter (where paiements >= 2),
      'paiements_3', count(*) filter (where paiements >= 3),
      'paiements_4', count(*) filter (where paiements >= 4),
      'payants_resilies', count(*) filter (where paiements > 0 and resilie_at is not null),
      'rembourses', count(*) filter (where rembourse),
      'expires', count(*) filter (where expire),
      'usd', coalesce(round(sum(usd), 2), 0),
      'resiliation_heures', (select coalesce(jsonb_object_agg(b, n), '{}') from (
          select case when h < 1 then '0' when h < 24 then '1' when h < 48 then '2'
                      when h < 72 then '3' when h < 168 then '4' else '5' end b, count(*) n
          from (select extract(epoch from resilie_at - debut) / 3600 h from abf where resilie_at is not null) y group by 1) z)
    ) from abf));
$function$
;

CREATE OR REPLACE FUNCTION cockpit_stats.inapp_calculer()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '240s'
AS $function$
declare
  v_r date := (now() at time zone 'Europe/Paris')::date - 1;
  v_debut constant date := date '2026-11-26';
  v_de timestamptz;
  v_pays text;
  v_tout jsonb := '{}';
  v_vue jsonb;
  v_portees text[];
begin
  if not pg_try_advisory_xact_lock(hashtext('cockpit_stats.inapp')) then return 0; end if;
  v_de := ((v_r - 40)::timestamp at time zone 'Europe/Paris');

  drop table if exists pg_temp.ia_evj, pg_temp.ia_dev, pg_temp.ia_act, pg_temp.ia_ses, pg_temp.ia_st, pg_temp.ia_ab;
  create temp table ia_evj on commit drop as
    select x.device_id dev, (x.received_at at time zone 'Europe/Paris')::date jour, x.event, max(x.country) pays, count(*)::int n
    from public.app_events x
    where x.received_at >= v_de and not x.is_test and x.device_id is not null
      and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id)
    group by 1, 2, 3;

  create temp table ia_act on commit drop as
    select distinct dev, jour from pg_temp.ia_evj
    where event !~ '(_scheduled|_check|_failed|_expiring_delivery)$' and (event not like 'notif%' or event = 'notification_opened');

  create temp table ia_ses on commit drop as
    select x.device_id dev, (x.received_at at time zone 'Europe/Paris')::date jour,
      extract(hour from x.received_at at time zone 'Europe/Paris')::int heure,
      greatest(coalesce((x.props->>'session_number')::int, 0), 0) num,
      least(greatest(coalesce((x.props->>'duration_s')::numeric, 0), 0), 3600) duree,
      coalesce((x.props->>'scans')::int, 0) scans, x.props
    from public.app_events x
    where x.event = 'session_summary' and x.received_at >= v_de and not x.is_test
      and x.props->>'duration_s' ~ '^\d+(\.\d+)?$' and coalesce(x.props->>'session_number', '0') ~ '^\d+$'
      and coalesce(x.props->>'scans', '0') ~ '^\d+$'
      and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id);

  create temp table ia_dev on commit drop as
    with p as (
      select x.device_id dev, min((x.received_at at time zone 'Europe/Paris')::date - (x.props->>'days_since_first_open')::int) premier
      from public.app_events x
      where x.event = 'session_started' and x.received_at >= v_de and not x.is_test and x.props->>'days_since_first_open' ~ '^\d+$'
      group by 1)
    select e.dev, least(min(e.jour), min(p.premier)) premier,
      coalesce(mode() within group (order by e.pays) filter (where e.pays is not null), '?') pays
    from pg_temp.ia_evj e left join p using (dev)
    group by e.dev;

  create temp table ia_st on commit drop as
    select x.device_id dev, coalesce(x.props->>'section', '?') section, (x.props->>'quick_exit') = 'true' rapide,
      least(coalesce((x.props->>'seconds')::numeric, 0), 1800) secondes
    from public.app_events x
    where x.event = 'screen_time' and x.received_at >= ((v_r - 6)::timestamp at time zone 'Europe/Paris')
      and x.received_at < ((v_r + 1)::timestamp at time zone 'Europe/Paris') and not x.is_test
      and coalesce(x.props->>'seconds', '0') ~ '^\d+(\.\d+)?$'
      and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id);

  create temp table ia_ab on commit drop as
    select x.device_id dev, coalesce(x.props->>'flow', '?') flux, coalesce(x.props->>'step', '?') etape
    from public.app_events x
    where x.event = 'flow_abandoned' and x.received_at >= ((v_r - 6)::timestamp at time zone 'Europe/Paris')
      and x.received_at < ((v_r + 1)::timestamp at time zone 'Europe/Paris') and not x.is_test
      and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id);

  create index on pg_temp.ia_act (dev, jour);
  create index on pg_temp.ia_act (jour);
  create index on pg_temp.ia_dev (premier);
  create index on pg_temp.ia_ses (jour);
  create index on pg_temp.ia_evj (event, jour);
  analyze pg_temp.ia_act; analyze pg_temp.ia_dev; analyze pg_temp.ia_ses; analyze pg_temp.ia_evj;

  select array[null::text] || array(
    select d.pays from pg_temp.ia_dev d join pg_temp.ia_act a using (dev)
    where a.jour between v_r - 6 and v_r and d.pays <> '?'
    group by d.pays having count(distinct d.dev) >= 20 or d.pays = 'US' order by count(distinct d.dev) desc)
  into v_portees;
  if array_position(v_portees, 'US') is null then v_portees := v_portees || 'US'::text; end if;

  foreach v_pays in array v_portees loop
    with dv as materialized (select dev, premier from pg_temp.ia_dev where v_pays is null or pays = v_pays),
    act as materialized (select a.dev, a.jour from pg_temp.ia_act a join dv using (dev)),
    ses as materialized (select s.* from pg_temp.ia_ses s join dv using (dev)),
    evj as materialized (select e.* from pg_temp.ia_evj e join dv using (dev) where e.jour between v_r - 13 and v_r),
    -- sessions = session_started, scans = scan_completed (session_summary n'arrive pas toujours)
    evs as materialized (select e.dev, e.jour, e.event, e.n from pg_temp.ia_evj e join dv using (dev)
                         where e.event in ('session_started', 'scan_completed')),
    refs as (select k, v_r - k r from unnest(array[0, 1, 7, 30]) k),
    kpis as (
      select jsonb_object_agg(k::text, jsonb_build_object(
        'jour', r,
        'actifs', (select count(*) from act where jour = r),
        'actifs7', (select count(distinct dev) from act where jour between r - 6 and r),
        'actifs30', (select count(distinct dev) from act where jour between r - 29 and r),
        'nouveaux', (select count(*) from dv where premier = r),
        'nouveaux7', (select count(*) from dv where premier between r - 6 and r),
        'duree_moy', (select round(avg(duree)) from ses where jour between r - 6 and r),
        'duree_med', (select percentile_cont(0.5) within group (order by duree) from ses where jour between r - 6 and r),
        'sessions_par_actif', (select round(coalesce(sum(n) filter (where event = 'session_started'), 0)::numeric
            / nullif((select count(*) from act where jour between r - 6 and r), 0), 2) from evs where jour between r - 6 and r),
        'scans_par_actif', (select round(coalesce(sum(n) filter (where event = 'scan_completed'), 0)::numeric
            / nullif((select count(*) from act where jour between r - 6 and r), 0), 2) from evs where jour between r - 6 and r),
        'courtes', (select jsonb_build_array(count(*) filter (where duree < 10), count(*)) from ses where jour between r - 6 and r),
        'scans_session', (select jsonb_object_agg(n, (select jsonb_build_array(round(avg(scans), 2), count(*))
                            from ses where num = n and jour between r - 6 and r)) from unnest(array[1, 2, 3]) n),
        'ret', (select jsonb_object_agg(n, (select jsonb_build_array(
                   count(*) filter (where exists (select 1 from act a where a.dev = c.dev and a.jour = c.premier + n)), count(*))
                 from dv c where c.premier between greatest(r - n - 6, v_debut) and r - n)) from unnest(array[1, 2, 3, 4, 5, 7, 14, 30]) n)
      )) v from refs),
    serie as (
      select coalesce(jsonb_agg(jsonb_build_array(j,
        (select count(*) from act where jour = j),
        (select count(*) from dv where premier = j),
        (select coalesce(sum(n), 0) from evs where jour = j and event = 'session_started'),
        (select round(avg(duree)) from ses where jour = j),
        (select coalesce(sum(n), 0) from evs where jour = j and event = 'scan_completed')) order by j), '[]') v
      from generate_series(greatest(v_r - 29, v_debut), v_r, interval '1 day') g, lateral (select g::date j) x),
    cohortes as (
      select coalesce(jsonb_agg(jsonb_build_array(c.premier, c.taille, (
        select jsonb_agg(case when c.premier + n > v_r then null else (
          select count(*) from dv d where d.premier = c.premier and exists (select 1 from act a where a.dev = d.dev and a.jour = d.premier + n)) end
          order by n) from unnest(array[1, 2, 3, 4, 5, 7, 14, 30]) n)) order by c.premier desc), '[]') v
      from (select premier, count(*) taille from dv where premier between greatest(v_r - 27, v_debut) and v_r - 1 group by premier) c),
    numeros as (
      select coalesce(jsonb_agg(jsonb_build_array(rang, sessions, scans, duree, avec_scan) order by rang), '[]') v from (
        select least(num, 6) rang, count(*) sessions, round(avg(scans), 2) scans, round(avg(duree)) duree,
          round(100.0 * count(*) filter (where scans > 0) / count(*), 1) avec_scan
        from ses where num >= 1 and jour between v_r - 6 and v_r group by 1) t),
    durees as (
      select coalesce(jsonb_agg(jsonb_build_array(tranche, n) order by ordre), '[]') v from (
        select case when duree < 10 then 1 when duree < 30 then 2 when duree < 60 then 3 when duree < 180 then 4 when duree < 600 then 5 else 6 end ordre,
          case when duree < 10 then 'Moins de 10 s' when duree < 30 then '10 à 30 s' when duree < 60 then '30 s à 1 min'
               when duree < 180 then '1 à 3 min' when duree < 600 then '3 à 10 min' else 'Plus de 10 min' end tranche, count(*) n
        from ses where jour between v_r - 6 and v_r group by 1, 2) t),
    heures as (
      select coalesce(jsonb_agg(jsonb_build_array(h, (select count(*) from ses where jour between v_r - 6 and v_r and heure = h)) order by h), '[]') v
      from generate_series(0, 23) h),
    sections as (
      select coalesce(jsonb_agg(jsonb_build_array(section, secondes, appareils) order by secondes desc), '[]') v from (
        select substr(t.key, 6) section, sum(least(t.value::numeric, 3600))::bigint secondes, count(distinct s.dev) appareils
        from ses s, jsonb_each_text(s.props) t
        where s.jour between v_r - 6 and v_r and t.key like 'time\_%' and t.value ~ '^\d+(\.\d+)?$'
        group by 1 order by 2 desc limit 15) t),
    fonc as (
      select e.dev, e.jour, e.n, case
        when e.event = 'scan_completed' then 'Scan'
        when e.event like 'scan_history%' then 'Historique des scans'
        when e.event like 'alternative%' or e.event like 'scan_alternatives%' then 'Alternatives'
        when e.event like 'recipe_review%' then 'Avis de recettes'
        when e.event like 'recipe_analysis%' then 'Analyse de recette'
        when e.event like 'recipe_cook%' then 'Cuisine pas à pas'
        when e.event like 'recipe%' or e.event in ('today_recipe_opened', 'today_priority_recipe_opened', 'today_need_recipe_opened') then 'Recettes'
        when e.event like 'list\_%' or e.event = 'catalog_product_added_to_list' then 'Listes de courses'
        when e.event like 'courses%' or e.event like 'cart\_%' or e.event like 'shopping%' or e.event like 'home_courses%' then 'Courses'
        when e.event like 'catalog%' then 'Catalogue'
        when e.event like 'engagement%' or e.event like 'leaderboard%' then 'Classement et concours'
        when e.event like 'quiz%' or e.event like 'streak%' then 'Quiz'
        when e.event like 'meal_plan%' or e.event like 'meal_prep%' then 'Plan de repas'
        when e.event like 'menu\_%' or e.event like 'restaurant%' then 'Menus et restaurants'
        when e.event like 'travel%' then 'Voyage'
        when e.event like 'product_submission%' or e.event like 'ai_instant%' or e.event like 'product_photo%' or e.event like 'ingredients_photo%' then 'Ajout de produits'
        when (e.event like 'zest\_%' or e.event like 'profile%' or e.event like 'restriction\_%')
             and e.event not in ('zest_created', 'restriction_added', 'profile_creation_blocked') then 'Profils et restrictions'
        when e.event like 'referral%' then 'Parrainage'
        when e.event like 'inbox%' then 'Boîte de réception'
        when e.event like 'dashboard%' or e.event like 'home_v2_track%' or e.event in ('suivi_checkin', 'mood_logged', 'preg_track_toggle') then 'Suivi du jour'
        when e.event like 'ingredient_detail%' or e.event like 'ingredient_verdict%' then 'Fiches ingrédients'
      end nom from evj e),
    fonctions as (
      select coalesce(jsonb_agg(jsonb_build_array(nom, u7, n7, u_avant, n_avant) order by u7 desc), '[]') v from (
        select nom, count(distinct dev) filter (where jour > v_r - 7) u7, coalesce(sum(n) filter (where jour > v_r - 7), 0) n7,
          count(distinct dev) filter (where jour <= v_r - 7) u_avant, coalesce(sum(n) filter (where jour <= v_r - 7), 0) n_avant
        from fonc where nom is not null group by nom) t),
    paires(nom, debut, fin) as (values
      ('Scan', 'scan_screen_viewed', 'scan_completed'),
      ('Avis de recette', 'recipe_review_started', 'recipe_review_published'),
      ('Ajout de produit', 'product_submission_started', 'product_submission_submitted'),
      ('Plan de repas', 'meal_plan_wizard_started', 'meal_plan_created'),
      ('Cuisine pas à pas', 'recipe_cook_started', 'recipe_cook_completed'),
      ('Analyse de recette', 'recipe_analysis_started', 'recipe_analysis_completed'),
      ('Analyse de menu', 'menu_scan_started', 'menu_analysis_completed'),
      ('Carte de voyage', 'travel_card_create_started', 'travel_card_create_completed'),
      ('Recette proposée', 'recipe_submit_started', 'recipe_submit_completed'),
      ('Question au restaurant', 'restaurant_ask_started', 'restaurant_ask_sent'),
      ('Avis de restaurant', 'restaurant_review_started', 'restaurant_review_submitted'),
      ('Inscription au concours', 'engagement_join_prompt', 'engagement_joined'),
      ('Sondage du concours', 'engagement_survey_viewed', 'engagement_survey_sent'),
      ('Sondage général', 'general_survey_opened', 'general_survey_answered'),
      ('Formulaire pro de santé', 'health_pro_form_shown', 'health_pro_form_submitted'),
      ('Habitudes de courses', 'shopping_habits_opened', 'shopping_habits_saved'),
      ('Onboarding des courses', 'courses_onboarding_opened', 'courses_onboarding_completed'),
      ('Quiz', 'quiz_opened', 'quiz_finished')),
    formulaires as (
      select coalesce(jsonb_agg(jsonb_build_array(p.nom,
        (select count(distinct dev) from evj where event = p.debut and jour > v_r - 7),
        (select count(distinct dev) from evj where event = p.fin and jour > v_r - 7),
        (select coalesce(sum(n), 0) from evj where event = p.debut and jour > v_r - 7),
        (select coalesce(sum(n), 0) from evj where event = p.fin and jour > v_r - 7),
        (select coalesce(sum(n), 0) from evj where event = p.fin and jour <= v_r - 7))), '[]') v
      from paires p),
    erreurs as (
      select coalesce(jsonb_agg(jsonb_build_array(event, n7, appareils, n_avant) order by n7 desc), '[]') v from (
        select event, coalesce(sum(n) filter (where jour > v_r - 7), 0) n7, count(distinct dev) filter (where jour > v_r - 7) appareils,
          coalesce(sum(n) filter (where jour <= v_r - 7), 0) n_avant
        from evj where event like '%\_failed' or event in ('scan_product_not_found', 'lookup_not_found', 'menu_photo_rejected', 'scan_quota_exhausted', 'feature_limit_reached')
        group by event having coalesce(sum(n) filter (where jour > v_r - 7), 0) > 0 order by 2 desc limit 15) t),
    rage as materialized (
      select (r.at at time zone 'Europe/Paris')::date jour, r.screen, r.label, r.device_id
      from analytics.rage_taps(((v_r - 13)::timestamp at time zone 'Europe/Paris'), ((v_r + 1)::timestamp at time zone 'Europe/Paris')) r
      where v_pays is null or r.device_id in (select dev from dv)),
    rages as (
      select jsonb_build_object(
        'ecrans', (select coalesce(jsonb_agg(jsonb_build_array(screen, n, appareils) order by n desc), '[]') from (
          select screen, count(*) n, count(distinct device_id) appareils from rage where jour > v_r - 7 group by screen order by 2 desc limit 12) t),
        'boutons', (select coalesce(jsonb_agg(jsonb_build_array(label, n) order by n desc), '[]') from (
          select coalesce(label, '?') label, count(*) n from rage where jour > v_r - 7 group by 1 order by 2 desc limit 10) t),
        'jours', (select coalesce(jsonb_agg(jsonb_build_array(j, (select count(*) from rage where jour = j)) order by j), '[]')
          from generate_series(v_r - 13, v_r, interval '1 day') g, lateral (select g::date j) x),
        'n7', (select count(*) from rage where jour > v_r - 7), 'n_avant', (select count(*) from rage where jour <= v_r - 7),
        'n_hier', (select count(*) from rage where jour = v_r), 'n_avant_hier', (select count(*) from rage where jour = v_r - 1),
        'n_sem', (select count(*) from rage where jour = v_r - 7)) v),
    sorties as (
      select coalesce(jsonb_agg(jsonb_build_array(section, vues, rapides, secondes) order by vues desc), '[]') v from (
        select s.section, count(*) vues, count(*) filter (where s.rapide) rapides, round(avg(s.secondes)) secondes
        from pg_temp.ia_st s join dv using (dev) group by s.section having count(*) >= 10 order by 2 desc limit 15) t),
    abandons as (
      select coalesce(jsonb_agg(jsonb_build_array(flux, etape, n, appareils) order by n desc), '[]') v from (
        select a.flux, a.etape, count(*) n, count(distinct a.dev) appareils
        from pg_temp.ia_ab a join dv using (dev) group by 1, 2 order by 3 desc limit 12) t)
    select jsonb_build_object('kpis', kpis.v, 'serie', serie.v, 'cohortes', cohortes.v, 'numeros', numeros.v, 'durees', durees.v,
      'heures', heures.v, 'sections', sections.v, 'fonctions', fonctions.v, 'formulaires', formulaires.v, 'erreurs', erreurs.v,
      'rage', rages.v, 'sorties', sorties.v, 'abandons', abandons.v)
    into v_vue
    from kpis, serie, cohortes, numeros, durees, heures, sections, fonctions, formulaires, erreurs, rages, sorties, abandons;
    v_tout := v_tout || jsonb_build_object(coalesce(v_pays, 'global'), v_vue);
  end loop;

  insert into cockpit_stats.inapp_cache (seul, calcule, contenu)
  values (true, now(), jsonb_build_object('jour', v_r, 'debut', v_debut, 'portees', to_jsonb(v_portees), 'vues', v_tout))
  on conflict (seul) do update set calcule = now(), contenu = excluded.contenu;
  return array_length(v_portees, 1);
end
$function$
;

CREATE OR REPLACE FUNCTION cockpit_stats.sante()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '15s'
AS $function$
with nettoie as (select 1),
cron_ko as (
  select j.jobname fonction, count(*) n, max(d.start_time) dernier, min(d.start_time) premier,
    (array_agg(left(d.return_message, 200) order by d.start_time desc))[1] message
  from cron.job j join cron.job_run_details d using (jobid)
  where d.start_time > now() - interval '24 hours' and d.status = 'failed'
    and d.start_time > coalesce((select max(o.start_time) from cron.job_run_details o
          where o.jobid = j.jobid and o.status = 'succeeded' and o.start_time > now() - interval '24 hours'), '-infinity')
  group by 1),
brut as (
  select 'ai-product-lookup (recherche IA de produits)' fonction, updated_at at,
         case when status = 'error' then coalesce(error_note, 'erreur sans message') end err
  from public.ai_product_lookups where updated_at > now() - interval '24 hours'
  union all
  select 'recipe-share-analyze (analyse de recettes)', created_at, case when not ok then coalesce(error, 'erreur sans message') end
  from public.recipe_analysis_usage where created_at > now() - interval '24 hours'
  union all
  select 'push-send (notifications)', created_at,
         case when status = 'failed' and coalesce(error, '') not like 'UNREGISTERED%' then coalesce(error, 'échec') end
  from public.push_log where created_at > now() - interval '24 hours'
  union all
  select 'push-queue (file de notifications)', created_at, case when status = 'error' and error <> 'no_delivery' then error end
  from public.push_queue where created_at > now() - interval '24 hours'
  union all
  select 'appels des tâches planifiées (pg_net)', created,
         case when status_code >= 400 then 'HTTP ' || status_code end
  from net._http_response where created > now() - interval '24 hours'),
propre as (
  select fonction, at, left(regexp_replace(regexp_replace(err, '[^ @]+@[^ @]+', '(adresse)', 'g'), '[0-9]{7,}|[0-9a-f-]{20,}', '…', 'g'), 220) err
  from brut),
fonctions as (
  select fonction, count(*) total, count(err) erreurs,
    count(err) filter (where at > now() - interval '1 hour') erreurs_1h,
    min(at) filter (where err is not null) premier, max(at) filter (where err is not null) dernier,
    max(at) filter (where err is null) dernier_succes,
    mode() within group (order by err) filter (where err is not null) message
  from propre group by 1)
select jsonb_build_object(
  'base_mo', pg_database_size(current_database()) / 1048576,
  'base_hier_mo', (select db_mb from public.ops_health_log where day < current_date order by day desc limit 1),
  'cache_pct', (select coalesce(
      (select round(100.0 * (s.blks_hit - r.hit) / nullif((s.blks_hit - r.hit) + (s.blks_read - r.lu), 0), 2)
         from cockpit_stats.cache_releves r
         where r.at <= now() - interval '5 minutes' and s.blks_hit >= r.hit
         order by case when r.at <= now() - interval '50 minutes' then r.at end desc nulls last, r.at asc limit 1),
      round(100.0 * s.blks_hit / nullif(s.blks_hit + s.blks_read, 0), 2))
    from pg_stat_database s where s.datname = current_database()),
  'cache_pct_depuis_demarrage', (select round(100.0 * blks_hit / nullif(blks_hit + blks_read, 0), 2) from pg_stat_database where datname = current_database()),
  'connexions', (select count(*) from pg_stat_activity),
  'connexions_max', current_setting('max_connections')::int,
  'usage', (select jsonb_build_object('releve', created_at, 'stockage_octets', metrics->'storage_bytes', 'mau', metrics->'mau_30d')
            from public.usage_history order by created_at desc limit 1),
  'ia', (select jsonb_build_object('actif', b.enabled, 'jour_max_usd', b.daily_usd, 'mois_max_usd', b.monthly_usd,
           'jour_usd', (select coalesce(sum(usd), 0) from public.ai_spend where at >= date_trunc('day', now())),
           'mois_usd', (select coalesce(sum(usd), 0) from public.ai_spend where at >= date_trunc('month', now())),
           'releve', (select max(at) from public.ai_spend),
           'jours', (select coalesce(jsonb_agg(jsonb_build_array(j, u) order by j), '[]') from (
               select (at at time zone 'Europe/Paris')::date j, round(sum(usd), 2) u from public.ai_spend
               where at >= now() - interval '14 days' group by 1) x),
           'recherches_jour', (select coalesce(jsonb_object_agg(status, n), '{}') from (
               select status, count(*) n from public.ai_product_lookups where updated_at >= date_trunc('day', now()) group by 1) x),
           'recherches_7j', (select coalesce(jsonb_object_agg(status, n), '{}') from (
               select status, count(*) n from public.ai_product_lookups where updated_at >= now() - interval '7 days' group by 1) x))
         from public.ai_budget_settings b limit 1),
  'crons', (select coalesce(jsonb_agg(to_jsonb(c)), '[]') from cron_ko c),
  'fonctions', (select coalesce(jsonb_agg(to_jsonb(f)), '[]') from fonctions f where erreurs > 0),
  'reseau_app_1h', (select coalesce(sum(least(n, 30)), 0) from (select count(*) n from public.app_events where event = 'network_error' and received_at > now() - interval '1 hour' and not is_test group by coalesce(device_id::text, user_id::text, '?')) t),
  'mails', (select jsonb_build_object('at', ran_at, 'sain', healthy, 'problemes', report->'problems')
            from public.mail_watch_runs order by ran_at desc limit 1),
  'cumuls_calcul', (select valeur from cockpit_stats.etat where cle = 'calcul'));
$function$
;

CREATE OR REPLACE FUNCTION public.cockpit_stats_ventes(p_depuis date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '8s'
AS $function$
with taux as (
  select sum(price_local) / nullif(sum(price_usd), 0) eur from cockpit_stats.store_events_uniques
  where environment = 'PRODUCTION' and currency = 'EUR' and price_usd > 0 and event_at > now() - interval '30 days'),
e as (
  select (s.event_at at time zone 'Europe/Paris')::date jour,
    case s.store when 'APP_STORE' then 'ios' when 'PLAY_STORE' then 'android' else '?' end pf,
    coalesce(upper(nullif(s.country_code, '')), 'inconnu') pays,
    case when s.currency = 'EUR' then s.price_local else s.price_usd * t.eur end montant,
    s.type in ('INITIAL_PURCHASE', 'RENEWAL', 'NON_RENEWING_PURCHASE') and s.period_type is distinct from 'TRIAL'
      and s.price_usd > 0 vente,
    s.type = 'CANCELLATION' and s.price_usd < 0 remboursement,
    s.type = 'INITIAL_PURCHASE' and s.period_type = 'TRIAL' essai
  from taux t, cockpit_stats.store_events_uniques s
  where s.environment = 'PRODUCTION' and s.event_at >= (p_depuis::timestamp at time zone 'Europe/Paris')),
g as (
  select jour, pf, pays,
    coalesce(round(sum(montant) filter (where vente), 2), 0) brut,
    coalesce(round(-sum(montant) filter (where remboursement), 2), 0) rembourse,
    count(*) filter (where vente) ventes,
    count(*) filter (where essai) essais
  from e group by 1, 2, 3)
select coalesce(jsonb_agg(to_jsonb(g) order by jour, pf, pays), '[]') from g;
$function$
;

CREATE OR REPLACE FUNCTION public.cockpit_stats_offres(p_depuis date, p_jusqua date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '8s'
AS $function$
with taux as (
  select sum(price_local) / nullif(sum(price_usd), 0) eur from cockpit_stats.store_events_uniques
  where environment = 'PRODUCTION' and currency = 'EUR' and price_usd > 0 and event_at > now() - interval '30 days'),
e as (
  select case
      when s.store = 'STRIPE' then 'web'
      when s.product_id like '%winback%' or coalesce(s.offer_code, '') like 'winback%' or s.presented_offering_id = 'winback' then 'relance'
      when coalesce(s.offer_code, '') <> '' and s.offer_code not like 'trial%' then 'code:' || s.offer_code
      when s.product_id like '%annual%' or s.product_id like '%:yearly' then 'annuel'
      when s.product_id like '%monthly%' then 'mensuel'
      else 'autre:' || coalesce(s.product_id, '?') end offre,
    case when s.currency = 'EUR' then s.price_local else s.price_usd * t.eur end montant,
    s.type in ('INITIAL_PURCHASE', 'RENEWAL', 'NON_RENEWING_PURCHASE') and s.period_type is distinct from 'TRIAL' and s.price_usd > 0 vente,
    s.type = 'RENEWAL' renouvellement,
    s.type = 'CANCELLATION' and s.price_usd < 0 remboursement
  from taux t, cockpit_stats.store_events_uniques s
  where s.environment = 'PRODUCTION'
    and s.event_at >= (p_depuis::timestamp at time zone 'Europe/Paris') and s.event_at < ((p_jusqua + 1)::timestamp at time zone 'Europe/Paris'))
select jsonb_build_object(
  'mesure_depuis', (select (min(event_at) at time zone 'Europe/Paris')::date from cockpit_stats.store_events_uniques where environment = 'PRODUCTION'),
  'lignes', coalesce((select jsonb_agg(jsonb_build_array(offre, ventes, renouvellements, avant, rembourse) order by avant desc) from (
    select offre, count(*) filter (where vente) ventes, count(*) filter (where vente and renouvellement) renouvellements,
      coalesce(round(sum(montant) filter (where vente), 2), 0) avant, coalesce(round(-sum(montant) filter (where remboursement), 2), 0) rembourse
    from e group by 1 having count(*) filter (where vente or remboursement) > 0) g), '[]'));
$function$
;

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
s as (select x.type, x.period_type, x.store, x.country_code, x.price_usd, x.received_at from cockpit_stats.store_events_uniques x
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

CREATE OR REPLACE FUNCTION cockpit_stats.pays_des_stores(p_plateforme text, p_depuis date, p_jusqua date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '10s'
AS $function$
with s as (
  select coalesce(country_code, '??') pays, type, period_type, cancel_reason, price_usd,
         coalesce(original_transaction_id, coalesce(user_id::text, app_user_id, rc_event_id) || coalesce(product_id, '')) abo,
         coalesce(transaction_id, rc_event_id) tx
  from cockpit_stats.store_events_uniques
  where environment = 'PRODUCTION' and (event_at at time zone 'Europe/Paris')::date between p_depuis and p_jusqua
    and (p_plateforme is null or store = case p_plateforme when 'ios' then 'APP_STORE' else 'PLAY_STORE' end)),
g as (
  select pays,
    count(distinct abo) filter (where type = 'INITIAL_PURCHASE' and period_type = 'TRIAL') essais,
    count(distinct abo) filter (where type = 'CANCELLATION' and period_type = 'TRIAL') essais_resilies,
    count(distinct tx) filter (where type in ('INITIAL_PURCHASE','RENEWAL','NON_RENEWING_PURCHASE') and period_type <> 'TRIAL' and price_usd > 0) paiements,
    coalesce(round(sum(price_usd) filter (where type in ('INITIAL_PURCHASE','RENEWAL','NON_RENEWING_PURCHASE') and period_type <> 'TRIAL'), 2), 0) usd,
    count(*) filter (where type = 'CANCELLATION' and (cancel_reason = 'CUSTOMER_SUPPORT' or price_usd < 0)) remboursements
  from s group by 1)
select coalesce(jsonb_agg(to_jsonb(g) order by essais + paiements desc), '[]') from g;
$function$
;

CREATE OR REPLACE FUNCTION cockpit_stats.remboursements(p_pays text, p_plateforme text, p_depuis date, p_jusqua date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '15s'
AS $function$
with s as (
  select type, cancel_reason, period_type, store, coalesce(country_code, '??') pays, coalesce(product_id, '?') offre,
         price_usd, event_at, purchased_at, transaction_id, rc_event_id,
         coalesce(original_transaction_id, coalesce(user_id::text, app_user_id, rc_event_id) || coalesce(product_id, '')) abo
  from cockpit_stats.store_events_uniques where environment = 'PRODUCTION'),
debuts as (select abo, min(coalesce(purchased_at, event_at)) debut from s group by 1),
p as (
  select s.*, d.debut from s join debuts d using (abo)
  where (event_at at time zone 'Europe/Paris')::date between p_depuis and p_jusqua
    and cockpit_stats.pays_ok(p_pays, pays)
    and (p_plateforme is null or store = case p_plateforme when 'ios' then 'APP_STORE' else 'PLAY_STORE' end)),
e as (
  select case when type = 'CANCELLATION' and (cancel_reason = 'CUSTOMER_SUPPORT' or coalesce(price_usd, 0) < 0) then 'remboursement'
              when type = 'CANCELLATION' then 'resiliation'
              when type = 'EXPIRATION' then 'expiration'
              else 'paiement_refuse' end cat,
         store, pays, offre, coalesce(cancel_reason, 'NON_PRECISEE') raison,
         case when period_type = 'TRIAL' then 'essai' else 'payant' end periode,
         greatest(-coalesce(price_usd, 0), 0) rendu,
         extract(epoch from event_at - case when type = 'CANCELLATION' and coalesce(price_usd, 0) < 0
                                            then coalesce(purchased_at, debut) else debut end) / 3600 h
  from p where type in ('CANCELLATION', 'EXPIRATION', 'BILLING_ISSUE')),
d as (
  select cat, x.dim, x.cle, count(*) n, round(sum(rendu), 2) usd
  from e cross join lateral (values
    ('tous', 'tous'), ('store', store), ('pays', pays), ('offre', offre), ('raison', raison), ('periode', periode),
    ('delai', case when h < 1 then '0' when h < 24 then '1' when h < 48 then '2' when h < 72 then '3' when h < 168 then '4' else '5' end)
  ) x(dim, cle)
  group by 1, 2, 3),
payes as (
  select count(distinct coalesce(transaction_id, rc_event_id)) n, coalesce(round(sum(price_usd), 2), 0) usd
  from p where type in ('INITIAL_PURCHASE', 'RENEWAL', 'NON_RENEWING_PURCHASE') and period_type <> 'TRIAL' and price_usd > 0)
select jsonb_build_object(
  'lignes', (select coalesce(jsonb_agg(jsonb_build_array(cat, dim, cle, n, usd)), '[]') from d),
  'paiements', (select n from payes), 'encaisse_usd', (select usd from payes),
  'abonnements', (select count(distinct abo) from p where type = 'INITIAL_PURCHASE'),
  'demandes_apple', (select count(*) from cockpit_stats.store_events_uniques where type = 'CONSUMPTION_REQUEST'),
  'depuis', (select min(event_at) from cockpit_stats.store_events_uniques));
$function$
;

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
  from p, cockpit_stats.store_events_uniques where environment = 'PRODUCTION' and type = 'INITIAL_PURCHASE' and period_type = 'TRIAL'
  group by 1, 2)
select jsonb_build_object(
  'calcul', (select valeur from cockpit_stats.etat where cle = 'calcul'),
  'jours', (select coalesce(jsonb_agg(to_jsonb(a)), '[]') from a),
  'essais', (select coalesce(jsonb_agg(to_jsonb(e)), '[]') from e where jour >= p_depuis),
  'achats', (select coalesce(jsonb_agg(to_jsonb(f)), '[]') from (
      select md5(rc_event_id) id, event_at, type, period_type, product_id, price_local, currency, country_code
      from cockpit_stats.store_events_uniques
      where environment = 'PRODUCTION' and type in ('INITIAL_PURCHASE','RENEWAL') and event_at > now() - interval '3 days'
      order by event_at desc limit 200) f));
$function$
;

CREATE OR REPLACE FUNCTION cockpit_stats.suivi_calculer()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '150s'
AS $function$
declare
  v_de timestamptz := now() - interval '7 days';
  v jsonb;
begin
  if not pg_try_advisory_xact_lock(hashtext('cockpit_stats.suivi')) then return 0; end if;
  with e as (
    select x.device_id, x.ts, x.event, x.props, x.country, x.lang, x.app_version
    from public.app_events x
    where x.received_at >= v_de and not x.is_test
      and (x.event ~ '^(onboarding_|paywall_|purchase_|winback_|trial_|quiz_|courses_|ai_|offer_|free_nudge_|premium_lock_|product_|shopping_scan_|home_courses_|referral_second_offer_|ingredients_photo_|photo_)'
           or x.event in ('lookup_not_found', 'scan_product_not_found', 'subscription_success', 'daily_offer_shown',
                          'language_changed', 'pay_in_app_tapped', 'session_started', 'restrictions_set'))
      and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id)
  ),
  k as (
    select device_id, ts, event,
      left(coalesce(case
        when event in ('onboarding_step_viewed', 'onboarding_step_time') then props->>'step_id'
        when event = 'onboarding_tap' then concat(props->>'step', '|', props->>'element',
             case when props->>'element' = 'trap_card' then '=' || (props->>'label') end)
        when event in ('onboarding_answered', 'paywall_step', 'ai_instant_step') then props->>'step'
        when event in ('paywall_shown', 'paywall_continued_free', 'paywall_close_tapped', 'paywall_left', 'paywall_plan_selected',
                       'paywall_restore', 'subscription_success') then props->>'source'
        when event = 'paywall_design_assigned' then props->>'paywall_design'
        when event in ('purchase_cancelled', 'purchase_failed') then props->>'placement'
        when event in ('purchase_started', 'purchase_completed') then props->>'package_type'
        when event in ('ai_lookup_result', 'lookup_not_found', 'ai_photo_read_result') then props->>'status'
      end, ''), 60) cle
    from e where event <> 'session_started'
    union all
    select device_id, ts, 'pays', coalesce(nullif(country, ''), '??') from e where event = 'session_started'
    union all
    select device_id, ts, 'langue', coalesce(nullif(lang, ''), '??') from e where event = 'session_started'
    union all
    select device_id, ts, 'version', coalesce(nullif(app_version, ''), '??') from e where event = 'session_started'
    union all
    select device_id, ts, 'pays_boutique', left(upper(props->>'store_country'), 3) from e
      where event = 'paywall_shown' and props->>'store_country' is not null
    union all
    select null, s.event_at, 'stripe', concat(s.type, case when s.period_type = 'TRIAL' then ' (essai)' end)
      from cockpit_stats.store_events_uniques s where s.environment = 'PRODUCTION' and s.store = 'STRIPE' and s.event_at >= v_de
  ),
  g as (
    select event, case when grouping(cle) = 1 then '*' else cle end cle, count(*) n, count(distinct device_id) appareils, max(ts) dernier
    from k group by grouping sets ((event, cle), (event))
  )
  select jsonb_build_object('depuis', v_de, 'jours', 7, 'lignes', coalesce(jsonb_agg(jsonb_build_array(event, cle,
           case when event like 'onboarding%' and appareils < 5 then null else n end,
           case when event like 'onboarding%' and appareils < 5 then null else appareils end,
           dernier) order by event, cle), '[]'))
    into v from g;
  insert into cockpit_stats.suivi_cache (seul, calcule, contenu) values (true, now(), v)
  on conflict (seul) do update set calcule = now(), contenu = excluded.contenu;
  return jsonb_array_length(v->'lignes');
end
$function$
;


-- Rattrapage, une fois : ce que integrer aurait écrit avec ces règles sur les 100 derniers jours.
update cockpit_stats.appareil a set rc_app_user_id = r.rc
from (select distinct on (device_id) device_id, props->>'rc_app_user_id' rc from public.app_events
      where coalesce(props->>'rc_app_user_id', '') <> '' and received_at > now() - interval '100 days' and not is_test and device_id is not null
      order by device_id, received_at desc) r
where a.device_id = r.device_id and a.rc_app_user_id is distinct from r.rc;

insert into cockpit_stats.appareil_etape as x (device_id, rang, etape, vu_at)
select e.device_id, (e.props->>'step_index')::int, e.props->>'step_id', min(e.ts)
from public.app_events e join cockpit_stats.appareil a using (device_id)
where e.event = 'onboarding_step_viewed' and e.received_at > now() - interval '100 days' and not e.is_test
  and e.props->>'step_index' ~ '^\d{1,3}$' and e.props->>'step_id' like 'z\_%'
group by 1, 2, 3
on conflict (device_id, rang, etape) do update set vu_at = least(x.vu_at, excluded.vu_at);

update cockpit_stats.appareil a set chemin = 'general'
where coalesce(a.chemin, 'avant_choix') = 'avant_choix'
  and exists (select 1 from cockpit_stats.appareil_etape e where e.device_id = a.device_id and e.etape like 'z\_%' and e.rang >= 8);

update cockpit_stats.appareil a set variante = p.variant
from public.paywall_ab_assignments p where p.device_id = a.device_id and a.variante is distinct from p.variant;

update cockpit_stats.appareil a set install_at = r.recu
from (select a2.device_id, (select min(e.received_at) from public.app_events e where e.device_id = a2.device_id
        and e.received_at > now() - interval '100 days') recu
      from cockpit_stats.appareil a2 where a2.install_at > a2.touche_at) r
where a.device_id = r.device_id and r.recu is not null and r.recu < a.install_at;
