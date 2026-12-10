-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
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
  from public.store_events where environment = 'PRODUCTION' group by 1),
-- seuls les abonnements dont le début a été vu comptent : un renouvellement isolé n'a pas d'histoire
abf as (
  select ab.* from ab where (debut at time zone 'Europe/Paris')::date between p_depuis and p_jusqua
    and (essai or exists (select 1 from public.store_events s where s.environment = 'PRODUCTION'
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
      select 1 from public.store_events s where s.user_id = pl.user_id and s.environment = 'PRODUCTION'
        and s.type = 'INITIAL_PURCHASE' and s.event_at between pl.opened_at and pl.opened_at + interval '24 hours')) achats_24h
  from pl group by 1),
offres as (
  select coalesce(variant, 'sans variante') variante, count(shown_at) montrees, count(notified_at) notifiees,
    count(opened_at) ouvertes, count(purchased_at) achetees, count(dismissed_at) refusees
  from public.winback_offers
  where (coalesce(shown_at, notified_at) at time zone 'Europe/Paris')::date between p_depuis and p_jusqua group by 1)
select jsonb_build_object(
  'calcul', (select valeur from cockpit_stats.etat where cle = 'calcul'),
  'brut_jusqua', (select valeur from cockpit_stats.etat where cle = 'brut'),
  'debut_mesures', (select min(jour) from cockpit_stats.cumul_jour),
  'debut_stores', (select min(event_at) from public.store_events),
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
