-- Cockpit v16 : les ventes des stores donnent le pays réel (plus de regroupement « autres »), pour le tableau Argent par pays.
-- Redéfinit seulement public.cockpit_stats_ventes(date) : la fonction de cockpit_stats_v7.sql, une ligne changée.
-- A rejouer APRES que tous les postes ont le Cockpit qui sait lire ces codes : un ancien Cockpit n'additionnerait plus rien
-- dans son filtre « Autres ». Si la fonction a été retouchée en production depuis la v7, comparer avant.
-- Retour : cockpit_stats_v16_ventes_pays_retour.sql.
create or replace function public.cockpit_stats_ventes(p_depuis date)
returns jsonb language sql stable security definer set search_path = '' set statement_timeout = '8s' as $f$
with taux as (
  select sum(price_local) / nullif(sum(price_usd), 0) eur from public.store_events
  where environment = 'PRODUCTION' and currency = 'EUR' and price_usd > 0 and event_at > now() - interval '30 days'),
e as (
  select (s.event_at at time zone 'Europe/Paris')::date jour,
    case s.store when 'APP_STORE' then 'ios' when 'PLAY_STORE' then 'android' else '?' end pf,
    coalesce(upper(s.country_code), 'inconnu') pays,
    case when s.currency = 'EUR' then s.price_local else s.price_usd * t.eur end montant,
    s.type in ('INITIAL_PURCHASE', 'RENEWAL', 'NON_RENEWING_PURCHASE') and s.period_type is distinct from 'TRIAL'
      and s.price_usd > 0 vente,
    s.type = 'CANCELLATION' and s.price_usd < 0 remboursement,
    s.type = 'INITIAL_PURCHASE' and s.period_type = 'TRIAL' essai
  from taux t, public.store_events s
  where s.environment = 'PRODUCTION' and s.event_at >= (p_depuis::timestamp at time zone 'Europe/Paris')),
g as (
  select jour, pf, pays,
    coalesce(round(sum(montant) filter (where vente), 2), 0) brut,
    coalesce(round(-sum(montant) filter (where remboursement), 2), 0) rembourse,
    count(*) filter (where vente) ventes,
    count(*) filter (where essai) essais
  from e group by 1, 2, 3)
select coalesce(jsonb_agg(to_jsonb(g) order by jour, pf, pays), '[]') from g;
$f$;
revoke all on function public.cockpit_stats_ventes(date) from public, anon, authenticated;
grant execute on function public.cockpit_stats_ventes(date) to service_role;
notify pgrst, 'reload schema';
