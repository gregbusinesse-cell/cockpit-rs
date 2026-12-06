-- Cockpit v13, écran « Liens » : prend en compte l'attribution de la bio (événement link_attributed de l'app, source_bio de RevenueCat).
-- v12 ne comptait que les événements portant link_source ; l'app envoie plutôt link_attributed {source}. Les deux sont lus,
-- une personne = un lien. Ajoute aussi le bloc « attribution » : combien d'ouvertures ont un lien de bio, combien n'en ont pas.
-- Redéfinit seulement cockpit_stats.liens_calculer() (même signature, même cache, même cron). Retour : cockpit_stats_v13_liens_attribues_retour.sql.
create or replace function cockpit_stats.liens_calculer() returns integer
language plpgsql security definer set search_path = '' set statement_timeout = '150s' as $f$
declare v jsonb;
begin
  if not pg_try_advisory_xact_lock(hashtext('cockpit_stats.liens')) then return 0; end if;
  with pers as (
    -- une personne = un lien (le dernier vu) ; appareils de l'équipe et tests retirés
    -- link_source (v12) ou link_attributed {source} (app avec attribution) ; « none » et vide = pas de lien
    select e.person_id,
      max(coalesce(e.props->>'link_source',
                   case when e.event = 'link_attributed' and coalesce(e.props->>'source', '') not in ('', 'none') then e.props->>'source' end)) lien,
      max(nullif(upper(e.country), '')) pays_app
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
  clics as (
    -- clics humains seulement ; le pays du clic n'est pas rangé par go pour l'instant : « ?? »
    select c.source lien, coalesce(nullif(upper(c.country), ''), '??') pays, count(*) clics, max(c.created_at) dernier
    from public.link_clicks c where not c.is_bot group by 1, 2
  )
  select jsonb_build_object(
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
$f$;
revoke all on function cockpit_stats.liens_calculer() from public, anon, authenticated;

select cockpit_stats.liens_calculer();
notify pgrst, 'reload schema';
