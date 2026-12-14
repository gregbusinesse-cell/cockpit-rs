-- Cockpit v37 (contrôle du 15/12/2026) : les lignes Adapty qui recopient RevenueCat ne comptent plus deux fois.
-- Adapty écrit dans store_events depuis le 14/12 15h53 UTC, sans original_transaction_id : la v30 ne reconnaissait aucun
-- doublon (3 renouvellements sur 3 comptés deux fois). Une ligne Adapty est écartée si RevenueCat a le même type, le même
-- produit (sans le suffixe Play `:monthly`) et la même transaction d'origine ou la même personne (user_id ou app_user_id),
-- à un jour près. Même règle côté Rust : crates/noyau/src/sources/blocs.rs (sans_doublons_adapty). Retour : _retour.sql.
create or replace view cockpit_stats.store_events_uniques as
select s.* from public.store_events s
where s.provider is distinct from 'adapty' or not exists (
  select 1 from public.store_events r
  where r.provider = 'revenuecat' and r.environment is not distinct from s.environment and r.type = s.type
    and split_part(r.product_id, ':', 1) = split_part(s.product_id, ':', 1)
    and (r.original_transaction_id = s.original_transaction_id or r.user_id = s.user_id or r.app_user_id = s.app_user_id)
    and r.event_at between s.event_at - interval '1 day' and s.event_at + interval '1 day');
revoke all on cockpit_stats.store_events_uniques from public, anon, authenticated;
