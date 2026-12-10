-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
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
  from public.store_events where environment = 'PRODUCTION'),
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
  'demandes_apple', (select count(*) from public.store_events where type = 'CONSUMPTION_REQUEST'),
  'depuis', (select min(event_at) from public.store_events));
$function$
;
