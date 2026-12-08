-- Cockpit v24 : l'onglet Data « Paywall », en direct. Un morceau `paywall` ajouté à cockpit_stats.direct() (recalculé au
-- plus toutes les 15 s, lu par la même porte que « En direct »). Aujourd'hui (comparé à hier à la même heure) et 7 jours
-- (comparés aux 7 d'avant) : l'entonnoir, chaque paywall, chaque offre, le cadeau -50 %, les derniers mouvements.
-- Des appareils distincts, hors tests et équipe ; aucun identifiant ne sort. Retour : cockpit_stats_v24_paywall_direct_retour.sql.

create or replace function cockpit_stats.direct_paywall() returns jsonb
language sql stable security definer set search_path = '' set statement_timeout = '8s' as $f$
with per(p, de, a, ade, aa) as (
  select 'jour', j.minuit, now(), j.minuit - interval '1 day', now() - interval '1 day'
    from (select date_trunc('day', now() at time zone 'Europe/Paris') at time zone 'Europe/Paris' minuit) j
  union all select 'sept', now() - interval '7 days', now(), now() - interval '14 days', now() - interval '7 days'),
brut as (
  select x.received_at ts, x.event, x.device_id, x.platform pf, x.props->>'source' source, x.props->>'paywall_source' psource,
         x.props->>'product_id' produit, x.props->>'placement' placement, x.props->>'step' pas
  from public.app_events x
  where x.event = any (array['paywall_shown', 'paywall_step', 'purchase_started', 'purchase_completed', 'purchase_cancelled',
                             'winback_gift_opened', 'winback_page_viewed', 'winback_purchase_started', 'winback_purchased', 'winback_purchase_cancelled'])
    and x.received_at >= now() - interval '15 days' and not x.is_test
    and (x.event <> 'paywall_step' or x.props->>'step' in ('gift', 'exit_gift', 'offer50'))
    and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id)),
-- le dernier paywall vu par l'appareil avant chaque geste : les anciennes versions ne disent pas d'où vient l'achat
rang as (select brut.*, count(*) filter (where event = 'paywall_shown') over (partition by device_id order by ts) k from brut),
suivi as (select rang.*, max(source) filter (where event = 'paywall_shown') over (partition by device_id, k) vu_de from rang),
n as (
  select ts, device_id, pf,
    case when event in ('paywall_shown', 'winback_page_viewed') or (event = 'paywall_step' and pas = 'offer50') then 'vu'
         when event in ('purchase_started', 'winback_purchase_started') then 'lance'
         when event in ('purchase_completed', 'winback_purchased') then 'paye'
         when event in ('purchase_cancelled', 'winback_purchase_cancelled') then 'annule'
         else 'cadeau' end etape,
    case when event like 'winback%' or event = 'paywall_step' or placement = 'winback' or psource = 'winback' or produit like '%winback%' then 'moins50'
         when produit like '%family%' then 'famille' when produit like '%monthly%' then 'mensuel'
         when produit like '%annual%' or produit like '%yearly%' then 'annuel' end offre,
    case when event like 'winback%' or event = 'paywall_step' then 'winback'
         when event = 'paywall_shown' then source else coalesce(psource, vu_de) end src
  from suivi
  where event <> 'paywall_step' or pas is not null),
m as (
  select ts, device_id, pf, etape, offre,
    case when src = 'winback' or offre = 'moins50' then 'moins50' when src = 'flow_da1' then 'da1' when src = 'flow_da2' then 'da2'
         when src = 'auto' then 'ancien' when src = 'family' then 'famille' when src is null then 'inconnu' else 'app' end paywall
  from n),
-- chaque geste dans sa période (avant = false) ou dans la période de comparaison (avant = true)
q as (
  select per.p, m.ts < per.de avant, m.device_id, m.etape, m.offre, m.paywall
  from per join m on (m.ts >= per.de and m.ts <= per.a) or (m.ts >= per.ade and m.ts < least(per.aa, per.de))),
total as (
  select p, avant, count(distinct device_id) filter (where etape = 'vu') vus, count(distinct device_id) filter (where etape = 'lance') lances,
    count(distinct device_id) filter (where etape = 'paye') payes from q group by 1, 2),
pw as (
  select p, avant, paywall cle, count(distinct device_id) filter (where etape = 'vu') vus, count(distinct device_id) filter (where etape = 'lance') lances,
    count(distinct device_id) filter (where etape = 'paye') payes from q group by 1, 2, 3),
off as (
  select p, offre cle, count(distinct device_id) filter (where etape = 'lance') lances, count(distinct device_id) filter (where etape = 'annule') annules,
    count(distinct device_id) filter (where etape = 'paye') payes from q where not avant and offre is not null group by 1, 2),
taux as (select coalesce((select sum(price_local) / nullif(sum(price_usd), 0) from public.store_events
           where environment = 'PRODUCTION' and currency = 'EUR' and price_usd > 0 and event_at > now() - interval '30 days'), 0.9) eur),
-- l'argent réellement encaissé d'après les stores (un essai ne rapporte rien)
st as (
  select per.p,
    case when s.product_id like '%winback%' or coalesce(s.offer_code, '') like 'winback%' or s.presented_offering_id = 'winback' then 'moins50'
         when s.product_id like '%family%' then 'famille' when s.product_id like '%monthly%' then 'mensuel'
         when s.product_id like '%annual%' or s.product_id like '%yearly%' then 'annuel' else 'autre' end cle,
    count(*) ventes, round(sum(case when s.currency = 'EUR' then s.price_local else s.price_usd * taux.eur end)::numeric, 2) euros
  from per join public.store_events s on s.event_at >= per.de and s.event_at <= per.a, taux
  where s.environment = 'PRODUCTION' and s.type in ('INITIAL_PURCHASE', 'RENEWAL', 'NON_RENEWING_PURCHASE')
    and s.period_type is distinct from 'TRIAL' and s.price_usd > 0
  group by 1, 2),
cadeau as (
  select p, count(distinct device_id) filter (where etape = 'cadeau') ouvert, count(distinct device_id) filter (where etape = 'vu') vu,
    count(distinct device_id) filter (where etape = 'lance') lance, count(distinct device_id) filter (where etape = 'paye') paye
  from q where not avant and paywall = 'moins50' group by 1),
jours as (
  select (ts at time zone 'Europe/Paris')::date jour, count(distinct device_id) filter (where etape = 'vu') vus,
    count(distinct device_id) filter (where etape = 'paye') payes
  from m where (ts at time zone 'Europe/Paris')::date > (now() at time zone 'Europe/Paris')::date - 14 group by 1)
select jsonb_build_object(
  'periodes', (select jsonb_object_agg(per.p, jsonb_build_object(
      'total', (select to_jsonb(t) - 'p' - 'avant' from total t where t.p = per.p and not t.avant),
      'avant', (select to_jsonb(t) - 'p' - 'avant' from total t where t.p = per.p and t.avant),
      'paywalls', (select coalesce(jsonb_agg(to_jsonb(x) - 'p' - 'avant' || jsonb_build_object(
          'avus', coalesce(y.vus, 0), 'apayes', coalesce(y.payes, 0))), '[]')
        from pw x left join pw y on y.p = x.p and y.cle = x.cle and y.avant where x.p = per.p and not x.avant),
      'offres', (select coalesce(jsonb_agg(jsonb_build_object('cle', k.cle, 'lances', coalesce(o.lances, 0), 'annules', coalesce(o.annules, 0),
          'payes', coalesce(o.payes, 0), 'ventes', coalesce(s.ventes, 0), 'euros', coalesce(s.euros, 0)) order by k.rang), '[]')
        from (values (1, 'mensuel'), (2, 'annuel'), (3, 'famille'), (4, 'moins50')) k(rang, cle)
          left join off o on o.p = per.p and o.cle = k.cle left join st s on s.p = per.p and s.cle = k.cle),
      'cadeau', (select to_jsonb(c) - 'p' from cadeau c where c.p = per.p))) from per),
  'jours', (select coalesce(jsonb_agg(jsonb_build_array(jour, vus, payes) order by jour), '[]') from jours),
  'flux', (select coalesce(jsonb_agg(jsonb_build_array(f.ts, f.etape, f.offre, f.paywall, f.pf) order by f.ts desc), '[]')
           from (select * from m where etape in ('lance', 'paye', 'annule') and ts > now() - interval '2 days' order by ts desc limit 12) f))
$f$;
revoke all on function cockpit_stats.direct_paywall() from public, anon, authenticated;

do $d$ declare s text; avant_val text := '(''jour'', interval ''30 seconds'')'; avant_cas text := 'when ''maintenant'' then cockpit_stats.direct_maintenant()'; begin
  s := pg_get_functiondef('cockpit_stats.direct()'::regprocedure);
  if position('direct_paywall' in s) > 0 then return; end if;
  if position(avant_val in s) = 0 or position(avant_cas in s) = 0 then raise exception 'direct() a changé : v24 à revoir'; end if;
  s := replace(s, avant_val, avant_val || ', (''paywall'', interval ''15 seconds'')');
  s := replace(s, avant_cas, 'when ''paywall'' then cockpit_stats.direct_paywall() ' || avant_cas);
  execute s;
end $d$;
revoke all on function cockpit_stats.direct() from public, anon, authenticated;
