-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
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
  from public.store_events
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
