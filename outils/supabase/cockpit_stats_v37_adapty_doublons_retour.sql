-- Retour v37 : la vue revient à la règle de la v30 (doublon reconnu par original_transaction_id seulement).
create or replace view cockpit_stats.store_events_uniques as
select s.* from public.store_events s
where s.provider is distinct from 'adapty' or not exists (
  select 1 from public.store_events r
  where r.provider = 'revenuecat' and r.environment is not distinct from s.environment and r.type = s.type
    and r.original_transaction_id = s.original_transaction_id
    and r.event_at between s.event_at - interval '1 day' and s.event_at + interval '1 day');
revoke all on cockpit_stats.store_events_uniques from public, anon, authenticated;
