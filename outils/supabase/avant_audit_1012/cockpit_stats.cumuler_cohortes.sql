-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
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
      case max(store) when 'APP_STORE' then 'ios' when 'PLAY_STORE' then 'android' end pf,
      coalesce(bool_or(period_type = 'TRIAL' and type = 'INITIAL_PURCHASE'), false) essai,
      coalesce(bool_or(period_type = 'TRIAL' and type = 'INITIAL_PURCHASE' and expiration_at < now() - interval '1 day'), false) essai_mur,
      coalesce(bool_or(type in ('INITIAL_PURCHASE','RENEWAL','NON_RENEWING_PURCHASE') and period_type <> 'TRIAL' and coalesce(price_usd, 0) > 0), false) paye,
      coalesce(sum(price_usd) filter (where type in ('INITIAL_PURCHASE','RENEWAL','NON_RENEWING_PURCHASE') and period_type <> 'TRIAL'), 0) usd
    from public.store_events where environment = 'PRODUCTION' group by 1),
  r as (
    select t.*, coalesce(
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
