-- Cockpit v31 : Liens, robots retirés (même navigateur sur 3 liens ou plus le même jour) et clics bruts.
-- Retour : avant_audit_1012/cockpit_stats.liens_calculer.sql. Généré par generer_v31.js.
CREATE OR REPLACE FUNCTION cockpit_stats.liens_calculer()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '150s'
AS $function$
declare v jsonb;
begin
  if not pg_try_advisory_xact_lock(hashtext('cockpit_stats.liens')) then return 0; end if;
  with robots as (
    -- un même navigateur (user-agent) sur 3 liens ou plus le même jour : un robot qui parcourt les bios (6 au 8/12)
    select (c.created_at at time zone 'Europe/Paris')::date jour, c.user_agent from public.link_clicks c
    where not c.is_bot and c.source not like 'test-%' and c.user_agent is not null
    group by 1, 2 having count(distinct c.source) >= 3
  ),
  vrais as (
    -- de vrais visiteurs : ni robots, ni nos essais (liens test-*, navigateur de Claude, script sans moteur), ni le
    -- scan de Google (Google-Safety et les faux navigateurs Windows qui l'accompagnent à moins d'une minute)
    select c.source, c.country, c.created_at from public.link_clicks c
    where not c.is_bot and c.source not like 'test-%'
      and not exists (select 1 from robots r where r.user_agent = c.user_agent
                      and r.jour = (c.created_at at time zone 'Europe/Paris')::date)
      and coalesce(c.user_agent, '') !~* 'Claude/|Google-Safety'
      and coalesce(c.user_agent, '') !~ '^Mozilla/5\.0 \([^)]*\)$'
      and not (coalesce(c.user_agent, '') like '%Windows NT%' and exists (
        select 1 from public.link_clicks g where g.source = c.source and g.user_agent = 'Google-Safety'
          and g.created_at between c.created_at - interval '1 minute' and c.created_at + interval '1 minute'))
  ),
  pers as (
    -- une personne = un lien (le dernier vu) ; appareils de l'équipe et tests retirés
    -- link_source (v12) ou link_attributed {source} (app avec attribution) ; « none » et vide = pas de lien
    select e.person_id,
      max(coalesce(e.props->>'link_source',
                   case when e.event = 'link_attributed' and coalesce(e.props->>'source', '') not in ('', 'none') then e.props->>'source' end)) lien,
      max(nullif(upper(e.country), '')) pays_app, min(e.at) vu
    from analytics.events e
    where (e.props->>'link_source' is not null
           or (e.event = 'link_attributed' and coalesce(e.props->>'source', '') not in ('', 'none')))
      and not e.is_test
      and not exists (select 1 from analytics.team_devices t where t.device_id = e.device_id)
    group by e.person_id
  ),
  boutique as (
    select e.person_id, max(upper(e.props->>'store_country')) pays3
    from analytics.events e
    where e.event = 'paywall_shown' and e.props->>'store_country' is not null
      and e.person_id in (select person_id from pers)
    group by e.person_id
  ),
  inst as (
    select p.lien,
      coalesce(case b.pays3 when 'USA' then 'US' when 'FRA' then 'FR' when 'BEL' then 'BE' when 'CHE' then 'CH'
                            when 'CAN' then 'CA' when 'GBR' then 'GB' when 'DEU' then 'DE' when 'ESP' then 'ES'
                            when 'ITA' then 'IT' else left(b.pays3, 2) end, p.pays_app, '??') pays,
      count(*) installs,
      count(*) filter (where o.saw_paywall) paywall,
      count(*) filter (where o.trial) essais,
      count(*) filter (where o.paid) payants,
      count(*) filter (where o.trial_converted) convertis,
      count(*) filter (where o.took_winback) relances,
      count(*) filter (where o.chose_free) gratuit
    from pers p
    left join boutique b on b.person_id = p.person_id
    left join analytics.person_offer_outcomes o on o.person_id = p.person_id
    group by 1, 2
  ),
  periodes (n) as (values (1), (2), (3), (7), (30), (0)),
  appli as (
    -- la personne derrière chaque appareil venu d'un lien, pour ses essais et ses achats
    select e.device_id, max(e.person_id::text)::uuid person_id
    from analytics.events e
    where (e.props->>'link_source' is not null
           or (e.event = 'link_attributed' and coalesce(e.props->>'source', '') not in ('', 'none')))
      and not e.is_test
    group by e.device_id
  ),
  dl as (
    -- tous les téléchargements : les appareils neufs, hors équipe, avec leur lien quand il y en a un
    select a.install_at, nullif(nullif(a.lien, ''), 'none') lien, o.trial, o.paid
    from cockpit_stats.appareil a
    left join appli p on p.device_id = a.device_id
    left join analytics.person_offer_outcomes o on o.person_id = p.person_id
    where a.nouveau and a.install_at <= now()
      and not exists (select 1 from analytics.team_devices t where t.device_id = a.device_id)
  ),
  comptes_inst as (
    -- par lien et par période (0 = tout) : les téléchargements de la période venus de ce lien
    select dl.lien, d.n, count(*) installs, count(*) filter (where dl.trial) essais, count(*) filter (where dl.paid) payants
    from dl cross join periodes d
    where dl.lien is not null and (d.n = 0 or dl.install_at >= now() - make_interval(days => d.n))
    group by 1, 2
  ),
  comptes_clics as (
    select c.source lien, d.n, count(*) clics
    from vrais c cross join periodes d
    where d.n = 0 or c.created_at >= now() - make_interval(days => d.n)
    group by 1, 2
  ),
  comptes as (
    select coalesce(jsonb_agg(jsonb_build_array(lien, n, coalesce(cc.clics, 0), coalesce(ci.installs, 0),
             coalesce(ci.essais, 0), coalesce(ci.payants, 0)) order by lien, n), '[]') j
    from (select lien, n from comptes_clics union select lien, n from comptes_inst) k
    left join comptes_clics cc using (lien, n) left join comptes_inst ci using (lien, n)
  ),
  clics as (
    -- vrais visiteurs seulement ; le pays du clic n'est pas rangé par go pour l'instant : « ?? »
    select c.source lien, coalesce(nullif(upper(c.country), ''), '??') pays, count(*) clics, max(c.created_at) dernier
    from vrais c group by 1, 2
  )
  select jsonb_build_object(
         'comptes', (select j from comptes),
         -- tous les clics hors robots déclarés et tests, puis ceux retirés comme robots (navigateur sur 3 liens et plus)
         'clics_bruts', (select count(*) from public.link_clicks c where not c.is_bot and c.source not like 'test-%'),
         'clics_robots', (select count(*) from public.link_clicks c where not c.is_bot and c.source not like 'test-%'
             and exists (select 1 from robots r where r.user_agent = c.user_agent and r.jour = (c.created_at at time zone 'Europe/Paris')::date)),
         'downloads', jsonb_build_object(
             'periodes', (select coalesce(jsonb_agg(jsonb_build_array(n, total, avec) order by n), '[]') from (
                 select d.n, count(*) total, count(dl.lien) avec from dl cross join periodes d
                 where d.n = 0 or dl.install_at >= now() - make_interval(days => d.n) group by d.n) x),
             'jours', (select coalesce(jsonb_agg(jsonb_build_array(jour, total, avec) order by jour), '[]') from (
                 select (dl.install_at at time zone 'Europe/Paris')::date jour, count(*) total, count(dl.lien) avec from dl
                 where dl.install_at >= now() - interval '30 days' group by 1) x)),
         'attribution', (select jsonb_build_object(
             'avec_lien', count(distinct x.person_id) filter (where coalesce(x.props->>'source', '') not in ('', 'none')),
             'sans_lien', count(distinct x.person_id) filter (where coalesce(x.props->>'source', '') in ('', 'none')))
           from analytics.events x
           where x.event = 'link_attributed' and not x.is_test
             and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id)),
         'lignes', coalesce(jsonb_agg(jsonb_build_array(
           lien, pays, coalesce(cl.clics, 0), coalesce(i.installs, 0), coalesce(i.paywall, 0), coalesce(i.essais, 0),
           coalesce(i.payants, 0), coalesce(i.convertis, 0), coalesce(i.relances, 0), coalesce(i.gratuit, 0), cl.dernier)
           order by lien, pays), '[]'))
    into v
    from (select lien, pays from clics union select lien, pays from inst) k
    left join clics cl using (lien, pays)
    left join inst i using (lien, pays);
  insert into cockpit_stats.liens_cache (seul, calcule, contenu) values (true, now(), v)
  on conflict (seul) do update set calcule = now(), contenu = excluded.contenu;
  return jsonb_array_length(v->'lignes');
end
$function$
;
select cockpit_stats.liens_calculer();
