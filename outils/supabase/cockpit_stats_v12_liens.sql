-- Cockpit v12, écran « Liens » : combien de gens viennent de chaque lien de bio, de story ou de compte UGC
-- (fonction Edge go, tables link_clicks et link_attributions, événements portant link_source), par lien et par pays.
-- Lecture seule de ces tables : le système go/attribute n'est ni modifié ni remplacé. Aucune IP, aucun identifiant, que des comptes.
-- Tous les liens, y compris ig-zestus, tt-zestus et les liens de test (l'ancienne vue analytics.link_funnel les cachait).
-- Précalculé toutes les heures. Objets nouveaux seulement. Retour : cockpit_stats_v12_liens_retour.sql.
create table if not exists cockpit_stats.liens_cache (
  seul boolean primary key default true check (seul),
  calcule timestamptz not null default now(),
  contenu jsonb not null
);
alter table cockpit_stats.liens_cache enable row level security;
revoke all on cockpit_stats.liens_cache from public, anon, authenticated;

create or replace function cockpit_stats.liens_calculer() returns integer
language plpgsql security definer set search_path = '' set statement_timeout = '150s' as $f$
declare v jsonb;
begin
  if not pg_try_advisory_xact_lock(hashtext('cockpit_stats.liens')) then return 0; end if;
  with pers as (
    -- une personne = un lien (le dernier vu) ; appareils de l'équipe et tests retirés
    select e.person_id, max(e.props->>'link_source') lien, max(nullif(upper(e.country), '')) pays_app
    from analytics.events e
    where e.props->>'link_source' is not null and not e.is_test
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
  select jsonb_build_object('lignes', coalesce(jsonb_agg(jsonb_build_array(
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

create or replace function public.cockpit_stats_liens() returns jsonb
language sql stable security definer set search_path = '' as $f$
  select contenu || jsonb_build_object('calcule', calcule) from cockpit_stats.liens_cache;
$f$;
revoke all on function public.cockpit_stats_liens() from public, anon, authenticated;
grant execute on function public.cockpit_stats_liens() to service_role;

-- La porte de l'équipe, à part de cockpit_equipe_lire et de cockpit_equipe_lire_jeton (qu'on ne touche pas) :
-- un membre connecté par code e-mail, ou un invité avec son jeton. Sinon erreur 42501, jamais une ligne.
create or replace function public.cockpit_equipe_liens(p_jeton text default null) returns jsonb
language plpgsql stable security definer set search_path = '' set statement_timeout = '8s' as $f$
begin
  if not (coalesce(cockpit_stats.est_membre(), false)
          or coalesce(length(p_jeton) between 40 and 200 and exists (
               select 1 from cockpit_stats.jeton_invite j
               where j.actif and j.empreinte = encode(sha256(convert_to(p_jeton, 'UTF8')), 'hex')), false)) then
    raise exception 'acces refuse' using errcode = '42501';
  end if;
  return public.cockpit_stats_liens();
end
$f$;
revoke all on function public.cockpit_equipe_liens(text) from public;
grant execute on function public.cockpit_equipe_liens(text) to anon, authenticated;

select cockpit_stats.liens_calculer();
select cron.schedule('cockpit-stats-liens', '23 * * * *', 'select cockpit_stats.liens_calculer()');
notify pgrst, 'reload schema';
