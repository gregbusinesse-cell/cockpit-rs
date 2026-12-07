-- Cockpit v20 : (1) le détail des ventes par offre réelle pour « Brut et net » (plus de « Inconnu » : produit, code d'offre et
-- store disent l'offre), (2) les 4 paywalls de la 2.2.10 dans Segments (design DA1 / DA2 croisé avec l'accès gratuit
-- freemium / hard). Le design vient de paywall_shown (source flow_da1 / flow_da2) ou de paywall_step (design).
-- (2) modifie la fonction en production par remplacement de texte (pas de réécriture complète : elle a été retouchée depuis la v15).
-- Retour : cockpit_stats_v20_offres_paywalls_retour.sql.

create or replace function public.cockpit_stats_offres(p_depuis date, p_jusqua date)
returns jsonb language sql stable security definer set search_path = '' set statement_timeout = '8s' as $f$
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
$f$;
revoke all on function public.cockpit_stats_offres(date, date) from public, anon, authenticated;
grant execute on function public.cockpit_stats_offres(date, date) to service_role;

do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.segments_calculer()'::regprocedure);
  if position('pg_temp.pdz' in s) > 0 then return; end if;
  s := replace(s, '  drop table if exists pg_temp.g;',
'  drop table if exists pg_temp.pdz;
  create temp table pdz on commit drop as
    select distinct on (x.device_id) x.device_id, substring(coalesce(x.props->>''design'', x.props->>''source'') from ''da[12]$'') design
    from public.app_events x join pg_temp.d using (device_id)
    where x.received_at >= v_de and not x.is_test and x.event in (''paywall_shown'', ''paywall_step'')
      and coalesce(x.props->>''design'', x.props->>''source'') ~ ''da[12]$''
    order by x.device_id, x.ts;
  create unique index on pg_temp.pdz (device_id);
  drop table if exists pg_temp.g;');
  s := replace(s, '      union all select ''paywall'', f.variante where f.variante is not null',
'      union all select ''paywall'', f.variante where f.variante is not null
      union all select ''design'', z.design from pg_temp.pdz z where z.device_id = f.device_id
      union all select ''paywall4'', f.variante || ''|'' || z.design from pg_temp.pdz z where z.device_id = f.device_id and f.variante is not null');
  execute s;
end $d$;
revoke all on function cockpit_stats.segments_calculer() from public, anon, authenticated;
notify pgrst, 'reload schema';
