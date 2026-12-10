// Génère cockpit_stats_v30_audit_chiffres.sql à partir des définitions sauvegardées dans avant_audit_1012/ :
// chaque remplacement doit trouver son texte (une fois, ou au moins une fois pour un remplacement global), sinon
// le script s'arrête. Usage : node outils/supabase/generer_v30.js > outils/supabase/cockpit_stats_v30_audit_chiffres.sql
const fs = require("fs");
const path = require("path");
const AVANT = path.join(__dirname, "avant_audit_1012");
const lire = (f) => fs.readFileSync(path.join(AVANT, f + ".sql"), "utf8").replace(/^--.*\n/, "").replace(/;\n$/, "");
function patch(nom, def, regles) {
  for (const [avant, apres, tous] of regles) {
    const n = def.split(avant).length - 1;
    if (tous ? n < 1 : n !== 1) throw new Error(`${nom} : « ${avant.slice(0, 70)} » trouvé ${n} fois`);
    def = def.split(avant).join(apres);
  }
  return def + ";\n";
}
const VUE = ["public.store_events", "cockpit_stats.store_events_uniques", true];
const RELANCE = `(s.product_id like '%winback%' or coalesce(s.offer_code, '') like 'winback%' or s.presented_offering_id = 'winback')`;
const sortie = [];
const s = (x) => sortie.push(x);

s(`-- Cockpit v30 : audit des chiffres du 10/12/2026. Définitions d'avant : avant_audit_1012/*.sql (retour : les rejouer).
-- Généré par generer_v30.js depuis ces sauvegardes.
-- 1. Onboarding 2.2.10 : les écrans \`z_…\` sont lus comme les \`g_…\` (étapes, chemin, réponses).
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
`);

s(patch("integrer", lire("cockpit_stats.integrer"), [
  [`    coalesce(\n      min(ts) filter (where event = 'session_started' and props->>'is_first_session' = 'true'),`,
   `    -- jamais après la réception : l'horloge du téléphone peut être en avance\n    least(coalesce(\n      min(ts) filter (where event = 'session_started' and props->>'is_first_session' = 'true'),`],
  [`props->>'days_since_first_open' ~ '^\\d{1,4}$')),\n    coalesce(bool_or(`,
   `props->>'days_since_first_open' ~ '^\\d{1,4}$')), min(received_at)),\n    coalesce(bool_or(`],
  [`  insert into cockpit_stats.appareil_jour as x`,
   `  -- l'identifiant RevenueCat de l'appareil : premier moyen de rattacher un achat des stores
  update cockpit_stats.appareil a set rc_app_user_id = r.rc
  from (select distinct on (device_id) device_id, props->>'rc_app_user_id' rc from pg_temp.lot
        where coalesce(props->>'rc_app_user_id', '') <> '' order by device_id, ts desc) r
  where a.device_id = r.device_id and a.rc_app_user_id is distinct from r.rc;

  -- le test A/B du paywall : la variante tirée par le serveur fait foi
  update cockpit_stats.appareil a set variante = p.variant
  from public.paywall_ab_assignments p
  where p.device_id = a.device_id and a.variante is distinct from p.variant;

  insert into cockpit_stats.appareil_jour as x`],
  [`and props->>'step_id' like 'g\\_%'`, `and (props->>'step_id' like 'g\\_%' or props->>'step_id' like 'z\\_%')`],
  [`e.etape = 'g_gWelcome') then 'general'\n`,
   `e.etape = 'g_gWelcome') then 'general'\n      -- 2.2.10 : un seul parcours, engagé après « Pour qui » (z_forWho, écran 7)\n      when exists (select 1 from cockpit_stats.appareil_etape e where e.device_id = a.device_id and e.etape like 'z\\_%' and e.rang >= 8) then 'general'\n`],
]));

const ID_ABO = `coalesce(original_transaction_id, coalesce(user_id::text, app_user_id, rc_event_id) || coalesce(product_id, ''))`;
s(patch("segments_calculer", lire("cockpit_stats.segments_calculer"), [
  VUE,
  [`a.user_id, a.achat_at,\n           a.plateforme,`, `a.user_id, a.achat_at, a.rc_app_user_id rc,\n           a.plateforme,`],
  [`      (array_agg(user_id) filter (where user_id is not null))[1] uid, min(coalesce(purchased_at, event_at)) debut,\n      case max(store)`,
   `      (array_agg(user_id) filter (where user_id is not null))[1] uid, min(coalesce(purchased_at, event_at)) debut,\n      (array_agg(app_user_id) filter (where app_user_id is not null))[1] rc,\n      case max(store)`],
  [`  select t.*, coalesce(\n      (select d.device_id from pg_temp.d d where t.uid is not null`,
   `  select t.*, coalesce(\n      (select d.device_id from pg_temp.d d where t.rc is not null and d.rc = t.rc limit 1),\n      (select d.device_id from pg_temp.d d where t.uid is not null`],
  [`      union all select 'paywall_maj', f.variante from pg_temp.maj m where m.device_id = f.device_id and f.variante is not null
      union all select 'design', z.design from pg_temp.pdz z where z.device_id = f.device_id
      union all select 'paywall4', f.variante || '|' || z.design from pg_temp.pdz z where z.device_id = f.device_id and f.variante is not null`,
   `      -- le test A/B : variante et design tirés par le serveur (paywall_ab_assignments), seule source
      union all select 'paywall_maj', p.variant from public.paywall_ab_assignments p where p.device_id = f.device_id
      union all select 'design', p.design from public.paywall_ab_assignments p where p.device_id = f.device_id
      union all select 'paywall4', p.variant || '|' || p.design from public.paywall_ab_assignments p where p.device_id = f.device_id`],
  [`etape like 'g\\_%' group by 1, 2),`, `(etape like 'g\\_%' or etape like 'z\\_%') group by 1, 2),`],
  [`pas in ('g_feel', 'g_worry', 'g_gWorry', 'g_source', 'g_whom')`, `pas in ('g_feel', 'g_worry', 'g_gWorry', 'g_source', 'g_whom', 'z_feel', 'z_no_more')`],
  [`        select coalesce(original_transaction_id, rc_event_id) id, event_at,`, `        select ${ID_ABO} id, event_at,`],
  [`and provider = 'revenuecat' and event_at >= v_de) t`, `and event_at >= v_de) t`],
  [`        and t.event_at >= case when pop.v = 'tout' then v_de
                               else (select coalesce(min(a.install_at), now()) from cockpit_stats.appareil a join pg_temp.maj m using (device_id)) end`,
   `        -- 2.2.10 : les achats rattachés à un appareil de la 2.2.10 (et non tout ce qui suit la première install)
        and (pop.v = 'tout' or t.id in (select a.id from pg_temp.abo a join pg_temp.maj m using (device_id)))`],
]));

s(patch("cumuler_cohortes", lire("cockpit_stats.cumuler_cohortes"), [
  VUE,
  [`      (array_agg(user_id) filter (where user_id is not null))[1] uid, min(coalesce(purchased_at, event_at)) debut,\n      case max(store)`,
   `      (array_agg(user_id) filter (where user_id is not null))[1] uid, min(coalesce(purchased_at, event_at)) debut,\n      (array_agg(app_user_id) filter (where app_user_id is not null))[1] rc,\n      case max(store)`],
  [`    select t.*, coalesce(\n      (select c.device_id from pg_temp.c c where t.uid is not null`,
   `    select t.*, coalesce(\n      (select c.device_id from pg_temp.c c where t.rc is not null and c.rc_app_user_id = t.rc limit 1),\n      (select c.device_id from pg_temp.c c where t.uid is not null`],
]));

s(patch("exporter", lire("cockpit_stats.exporter"), [
  VUE,
  [`count(opened_at) ouvertes, count(purchased_at) achetees, count(dismissed_at) refusees\n  from public.winback_offers`,
   `count(opened_at) ouvertes,
    -- achetée = un achat -50 % vu par les stores pour ce compte après l'offre (purchased_at de l'app n'est pas fiable)
    count(*) filter (where exists (select 1 from cockpit_stats.store_events_uniques s
      where s.environment = 'PRODUCTION' and s.type = 'INITIAL_PURCHASE' and s.user_id = o.user_id and ${RELANCE}
        and s.event_at >= coalesce(o.shown_at, o.notified_at))) achetees,
    count(dismissed_at) refusees
  from public.winback_offers o`],
  [`  'offres', (select coalesce(jsonb_agg(to_jsonb(offres)), '[]') from offres),`,
   `  'offres', (select coalesce(jsonb_agg(to_jsonb(offres)), '[]') from offres),
  -- toutes les ventes -50 % des stores sur la période, comptes connus ou non
  'ventes_relance', (select count(*) from cockpit_stats.store_events_uniques s
      where s.environment = 'PRODUCTION' and s.type = 'INITIAL_PURCHASE' and ${RELANCE}
        and (s.event_at at time zone 'Europe/Paris')::date between p_depuis and p_jusqua
        and (p_plateforme is null or s.store = case p_plateforme when 'ios' then 'APP_STORE' else 'PLAY_STORE' end)),`],
]));

s(patch("inapp_calculer", lire("cockpit_stats.inapp_calculer"), [
  [`unnest(array[0, 1, 7, 30, 90, 182, 365]) k),`, `unnest(array[0, 1, 7, 30]) k),`],
  [`    evj as materialized (select e.* from pg_temp.ia_evj e join dv using (dev) where e.jour between v_r - 13 and v_r),`,
   `    evj as materialized (select e.* from pg_temp.ia_evj e join dv using (dev) where e.jour between v_r - 13 and v_r),
    -- sessions = session_started, scans = scan_completed (session_summary n'arrive pas toujours)
    evs as materialized (select e.dev, e.jour, e.event, e.n from pg_temp.ia_evj e join dv using (dev)
                         where e.event in ('session_started', 'scan_completed')),`],
  [`        'sessions_par_actif', (select round(count(*)::numeric / nullif(count(distinct (dev, jour)), 0), 2) from ses where jour between r - 6 and r),
        'scans_par_actif', (select round(sum(scans)::numeric / nullif(count(distinct (dev, jour)), 0), 2) from ses where jour between r - 6 and r),`,
   `        'sessions_par_actif', (select round(coalesce(sum(n) filter (where event = 'session_started'), 0)::numeric
            / nullif((select count(*) from act where jour between r - 6 and r), 0), 2) from evs where jour between r - 6 and r),
        'scans_par_actif', (select round(coalesce(sum(n) filter (where event = 'scan_completed'), 0)::numeric
            / nullif((select count(*) from act where jour between r - 6 and r), 0), 2) from evs where jour between r - 6 and r),`],
  [`        (select count(*) from ses where jour = j),\n        (select round(avg(duree)) from ses where jour = j),\n        (select coalesce(sum(scans), 0) from ses where jour = j)) order by j), '[]') v`,
   `        (select coalesce(sum(n), 0) from evs where jour = j and event = 'session_started'),\n        (select round(avg(duree)) from ses where jour = j),\n        (select coalesce(sum(n), 0) from evs where jour = j and event = 'scan_completed')) order by j), '[]') v`],
  [`from ses where num >= 1 and jour between v_r - 27 and v_r group by 1) t),`, `from ses where num >= 1 and jour between v_r - 6 and v_r group by 1) t),`],
]));

s(patch("sante", lire("cockpit_stats.sante"), [
  [`           'mois_usd', (select coalesce(sum(usd), 0) from public.ai_spend where at >= date_trunc('month', now())))`,
   `           'mois_usd', (select coalesce(sum(usd), 0) from public.ai_spend where at >= date_trunc('month', now())),
           'releve', (select max(at) from public.ai_spend),
           'jours', (select coalesce(jsonb_agg(jsonb_build_array(j, u) order by j), '[]') from (
               select (at at time zone 'Europe/Paris')::date j, round(sum(usd), 2) u from public.ai_spend
               where at >= now() - interval '14 days' group by 1) x),
           'recherches_jour', (select coalesce(jsonb_object_agg(status, n), '{}') from (
               select status, count(*) n from public.ai_product_lookups where updated_at >= date_trunc('day', now()) group by 1) x),
           'recherches_7j', (select coalesce(jsonb_object_agg(status, n), '{}') from (
               select status, count(*) n from public.ai_product_lookups where updated_at >= now() - interval '7 days' group by 1) x))`],
]));

s(patch("cockpit_stats_ventes", lire("public.cockpit_stats_ventes"), [
  VUE,
  [`case when s.country_code is null then 'inconnu' when s.country_code in ('FR', 'US', 'CH', 'BE') then s.country_code else 'autres' end pays,`,
   `coalesce(upper(nullif(s.country_code, '')), 'inconnu') pays,`],
]));
for (const f of ["public.cockpit_stats_offres", "cockpit_stats.direct_jour", "cockpit_stats.pays_des_stores", "cockpit_stats.remboursements",
                 "cockpit_stats.series", "cockpit_stats.suivi_calculer"]) {
  s(patch(f, lire(f), [VUE]));
}

s(`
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
  and e.props->>'step_index' ~ '^\\d{1,3}$' and e.props->>'step_id' like 'z\\_%'
group by 1, 2, 3
on conflict (device_id, rang, etape) do update set vu_at = least(x.vu_at, excluded.vu_at);

update cockpit_stats.appareil a set chemin = 'general'
where coalesce(a.chemin, 'avant_choix') = 'avant_choix'
  and exists (select 1 from cockpit_stats.appareil_etape e where e.device_id = a.device_id and e.etape like 'z\\_%' and e.rang >= 8);

update cockpit_stats.appareil a set variante = p.variant
from public.paywall_ab_assignments p where p.device_id = a.device_id and a.variante is distinct from p.variant;

update cockpit_stats.appareil a set install_at = r.recu
from (select a2.device_id, (select min(e.received_at) from public.app_events e where e.device_id = a2.device_id
        and e.received_at > now() - interval '100 days') recu
      from cockpit_stats.appareil a2 where a2.install_at > a2.touche_at) r
where a.device_id = r.device_id and r.recu is not null and r.recu < a.install_at;
`);
process.stdout.write(sortie.join("\n"));
