-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION public.cockpit_stats_offres(p_depuis date, p_jusqua date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '8s'
AS $function$
with taux as (
  select sum(price_local) / nullif(sum(price_usd), 0) eur from public.store_events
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
  from taux t, public.store_events s
  where s.environment = 'PRODUCTION'
    and s.event_at >= (p_depuis::timestamp at time zone 'Europe/Paris') and s.event_at < ((p_jusqua + 1)::timestamp at time zone 'Europe/Paris'))
select jsonb_build_object(
  'mesure_depuis', (select (min(event_at) at time zone 'Europe/Paris')::date from public.store_events where environment = 'PRODUCTION'),
  'lignes', coalesce((select jsonb_agg(jsonb_build_array(offre, ventes, renouvellements, avant, rembourse) order by avant desc) from (
    select offre, count(*) filter (where vente) ventes, count(*) filter (where vente and renouvellement) renouvellements,
      coalesce(round(sum(montant) filter (where vente), 2), 0) avant, coalesce(round(-sum(montant) filter (where remboursement), 2), 0) rembourse
    from e group by 1 having count(*) filter (where vente or remboursement) > 0) g), '[]'));
$function$
;
