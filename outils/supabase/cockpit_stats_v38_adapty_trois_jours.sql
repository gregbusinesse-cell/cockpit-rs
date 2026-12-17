-- Cockpit v38 (contrôle du 17/12/2026) : comme la v37, mais à trois jours près au lieu d'un.
-- Quand un paiement est refusé, RevenueCat date la résiliation du refus et Adapty de la fin de la relance (et l'inverse pour
-- la fin d'essai) : 32 h d'écart le 16/12, donc une résiliation et une fin d'essai comptées deux fois.
-- Même règle côté Rust : crates/noyau/src/sources/blocs.rs (sans_doublons_adapty). Retour : _retour.sql.
create or replace view cockpit_stats.store_events_uniques as
select s.rc_event_id, s.type, s.period_type, s.user_id, s.app_user_id, s.product_id, s.store, s.environment, s.price_usd, s.currency,
  s.price_local, s.offer_code, s.is_trial_conversion, s.event_at, s.received_at, s.cancel_reason, s.expiration_at, s.purchased_at,
  s.country_code, s.presented_offering_id, s.new_product_id, s.transaction_id, s.original_transaction_id, s.provider
from public.store_events s
where s.provider is distinct from 'adapty' or not exists (
  select 1 from public.store_events r
  where r.provider = 'revenuecat' and r.environment is not distinct from s.environment and r.type = s.type
    and split_part(r.product_id, ':', 1) = split_part(s.product_id, ':', 1)
    and (r.original_transaction_id = s.original_transaction_id or r.user_id = s.user_id or r.app_user_id = s.app_user_id)
    and r.event_at between s.event_at - interval '3 days' and s.event_at + interval '3 days');
revoke all on cockpit_stats.store_events_uniques from public, anon, authenticated;
