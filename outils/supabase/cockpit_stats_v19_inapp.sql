-- Cockpit v19, onglet « In-app » de Data : l'usage dans l'app, global et par pays. Actifs, nouveaux, rétention J1 à J30,
-- sessions (durée, scans par session), fonctionnalités, formulaires, frustration (tapotements de rage, abandons, erreurs).
-- Chaque chiffre est donné pour hier (dernier jour complet), avant-hier et le même jour la semaine d'avant.
-- Précalculé toutes les heures depuis public.app_events, appareils de l'équipe et tests retirés. Aucun texte saisi,
-- aucune restriction : des noms d'événements, des sections et des comptes. Retour : cockpit_stats_v19_inapp_retour.sql.
create table if not exists cockpit_stats.inapp_cache (
  seul boolean primary key default true check (seul),
  calcule timestamptz not null default now(),
  contenu jsonb not null
);
alter table cockpit_stats.inapp_cache enable row level security;
revoke all on cockpit_stats.inapp_cache from public, anon, authenticated;

create or replace function cockpit_stats.inapp_calculer() returns integer
language plpgsql security definer set search_path = '' set statement_timeout = '240s' as $f$
declare
  v_r date := (now() at time zone 'Europe/Paris')::date - 1;
  -- premier jour entier de app_events (DEPUIS de supabase.rs) : une cohorte plus ancienne n'a pas son activité d'avant
  v_debut constant date := date '2026-11-26';
  v_de timestamptz;
  v_pays text;
  v_tout jsonb := '{}';
  v_vue jsonb;
  v_portees text[];
begin
  if not pg_try_advisory_xact_lock(hashtext('cockpit_stats.inapp')) then return 0; end if;
  v_de := ((v_r - 40)::timestamp at time zone 'Europe/Paris');

  drop table if exists pg_temp.ia_evj, pg_temp.ia_dev, pg_temp.ia_act, pg_temp.ia_ses, pg_temp.ia_st, pg_temp.ia_ab;
  -- un appareil, un jour, un événement : le nombre
  create temp table ia_evj on commit drop as
    select x.device_id dev, (x.received_at at time zone 'Europe/Paris')::date jour, x.event, max(x.country) pays, count(*)::int n
    from public.app_events x
    where x.received_at >= v_de and not x.is_test and x.device_id is not null
      and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id)
    group by 1, 2, 3;

  -- actif un jour : au moins un événement venu d'une ouverture de l'app (pas une notif ni une tâche de fond)
  create temp table ia_act on commit drop as
    select distinct dev, jour from pg_temp.ia_evj
    where event !~ '(_scheduled|_check|_failed|_expiring_delivery)$' and (event not like 'notif%' or event = 'notification_opened');

  create temp table ia_ses on commit drop as
    select x.device_id dev, (x.received_at at time zone 'Europe/Paris')::date jour,
      extract(hour from x.received_at at time zone 'Europe/Paris')::int heure,
      greatest(coalesce((x.props->>'session_number')::int, 0), 0) num,
      least(greatest(coalesce((x.props->>'duration_s')::numeric, 0), 0), 3600) duree,
      coalesce((x.props->>'scans')::int, 0) scans, x.props
    from public.app_events x
    where x.event = 'session_summary' and x.received_at >= v_de and not x.is_test
      and x.props->>'duration_s' ~ '^\d+(\.\d+)?$' and coalesce(x.props->>'session_number', '0') ~ '^\d+$'
      and coalesce(x.props->>'scans', '0') ~ '^\d+$'
      and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id);

  -- premier jour : celui que l'app compte (days_since_first_open), sinon le premier événement vu
  create temp table ia_dev on commit drop as
    with p as (
      select x.device_id dev, min((x.received_at at time zone 'Europe/Paris')::date - (x.props->>'days_since_first_open')::int) premier
      from public.app_events x
      where x.event = 'session_started' and x.received_at >= v_de and not x.is_test and x.props->>'days_since_first_open' ~ '^\d+$'
      group by 1)
    select e.dev, least(min(e.jour), min(p.premier)) premier,
      coalesce(mode() within group (order by e.pays) filter (where e.pays is not null), '?') pays
    from pg_temp.ia_evj e left join p using (dev)
    group by e.dev;

  create temp table ia_st on commit drop as
    select x.device_id dev, coalesce(x.props->>'section', '?') section, (x.props->>'quick_exit') = 'true' rapide,
      least(coalesce((x.props->>'seconds')::numeric, 0), 1800) secondes
    from public.app_events x
    where x.event = 'screen_time' and x.received_at >= ((v_r - 6)::timestamp at time zone 'Europe/Paris')
      and x.received_at < ((v_r + 1)::timestamp at time zone 'Europe/Paris') and not x.is_test
      and coalesce(x.props->>'seconds', '0') ~ '^\d+(\.\d+)?$'
      and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id);

  -- les parcours lâchés en route (flow_abandoned : produit inconnu, photos...), sur 7 jours
  create temp table ia_ab on commit drop as
    select x.device_id dev, coalesce(x.props->>'flow', '?') flux, coalesce(x.props->>'step', '?') etape
    from public.app_events x
    where x.event = 'flow_abandoned' and x.received_at >= ((v_r - 6)::timestamp at time zone 'Europe/Paris')
      and x.received_at < ((v_r + 1)::timestamp at time zone 'Europe/Paris') and not x.is_test
      and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id);

  create index on pg_temp.ia_act (dev, jour);
  create index on pg_temp.ia_act (jour);
  create index on pg_temp.ia_dev (premier);
  create index on pg_temp.ia_ses (jour);
  create index on pg_temp.ia_evj (event, jour);
  analyze pg_temp.ia_act; analyze pg_temp.ia_dev; analyze pg_temp.ia_ses; analyze pg_temp.ia_evj;

  -- global, puis chaque pays d'au moins 20 actifs sur 7 jours ; les États-Unis toujours
  select array[null::text] || array(
    select d.pays from pg_temp.ia_dev d join pg_temp.ia_act a using (dev)
    where a.jour between v_r - 6 and v_r and d.pays <> '?'
    group by d.pays having count(distinct d.dev) >= 20 or d.pays = 'US' order by count(distinct d.dev) desc)
  into v_portees;
  if array_position(v_portees, 'US') is null then v_portees := v_portees || 'US'::text; end if;

  foreach v_pays in array v_portees loop
    with dv as materialized (select dev, premier from pg_temp.ia_dev where v_pays is null or pays = v_pays),
    act as materialized (select a.dev, a.jour from pg_temp.ia_act a join dv using (dev)),
    ses as materialized (select s.* from pg_temp.ia_ses s join dv using (dev)),
    evj as materialized (select e.* from pg_temp.ia_evj e join dv using (dev) where e.jour between v_r - 13 and v_r),
    refs as (select k, v_r - k r from unnest(array[0, 1, 7]) k),
    kpis as (
      select jsonb_object_agg(k::text, jsonb_build_object(
        'jour', r,
        'actifs', (select count(*) from act where jour = r),
        'actifs7', (select count(distinct dev) from act where jour between r - 6 and r),
        'actifs30', (select count(distinct dev) from act where jour between r - 29 and r),
        'nouveaux', (select count(*) from dv where premier = r),
        'nouveaux7', (select count(*) from dv where premier between r - 6 and r),
        'duree_moy', (select round(avg(duree)) from ses where jour between r - 6 and r),
        'duree_med', (select percentile_cont(0.5) within group (order by duree) from ses where jour between r - 6 and r),
        'sessions_par_actif', (select round(count(*)::numeric / nullif(count(distinct (dev, jour)), 0), 2) from ses where jour between r - 6 and r),
        'scans_par_actif', (select round(sum(scans)::numeric / nullif(count(distinct (dev, jour)), 0), 2) from ses where jour between r - 6 and r),
        'courtes', (select jsonb_build_array(count(*) filter (where duree < 10), count(*)) from ses where jour between r - 6 and r),
        'scans_session', (select jsonb_object_agg(n, (select jsonb_build_array(round(avg(scans), 2), count(*))
                            from ses where num = n and jour between r - 6 and r)) from unnest(array[1, 2, 3]) n),
        'ret', (select jsonb_object_agg(n, (select jsonb_build_array(
                   count(*) filter (where exists (select 1 from act a where a.dev = c.dev and a.jour = c.premier + n)), count(*))
                 from dv c where c.premier between greatest(r - n - 6, v_debut) and r - n)) from unnest(array[1, 2, 3, 4, 5, 7, 14, 30]) n)
      )) v from refs),
    serie as (
      select coalesce(jsonb_agg(jsonb_build_array(j,
        (select count(*) from act where jour = j),
        (select count(*) from dv where premier = j),
        (select count(*) from ses where jour = j),
        (select round(avg(duree)) from ses where jour = j),
        (select coalesce(sum(scans), 0) from ses where jour = j)) order by j), '[]') v
      from generate_series(greatest(v_r - 29, v_debut), v_r, interval '1 day') g, lateral (select g::date j) x),
    cohortes as (
      select coalesce(jsonb_agg(jsonb_build_array(c.premier, c.taille, (
        select jsonb_agg(case when c.premier + n > v_r then null else (
          select count(*) from dv d where d.premier = c.premier and exists (select 1 from act a where a.dev = d.dev and a.jour = d.premier + n)) end
          order by n) from unnest(array[1, 2, 3, 4, 5, 7, 14, 30]) n)) order by c.premier desc), '[]') v
      from (select premier, count(*) taille from dv where premier between greatest(v_r - 27, v_debut) and v_r - 1 group by premier) c),
    numeros as (
      select coalesce(jsonb_agg(jsonb_build_array(rang, sessions, scans, duree, avec_scan) order by rang), '[]') v from (
        select least(num, 6) rang, count(*) sessions, round(avg(scans), 2) scans, round(avg(duree)) duree,
          round(100.0 * count(*) filter (where scans > 0) / count(*), 1) avec_scan
        from ses where num >= 1 and jour between v_r - 27 and v_r group by 1) t),
    durees as (
      select coalesce(jsonb_agg(jsonb_build_array(tranche, n) order by ordre), '[]') v from (
        select case when duree < 10 then 1 when duree < 30 then 2 when duree < 60 then 3 when duree < 180 then 4 when duree < 600 then 5 else 6 end ordre,
          case when duree < 10 then 'Moins de 10 s' when duree < 30 then '10 à 30 s' when duree < 60 then '30 s à 1 min'
               when duree < 180 then '1 à 3 min' when duree < 600 then '3 à 10 min' else 'Plus de 10 min' end tranche, count(*) n
        from ses where jour between v_r - 6 and v_r group by 1, 2) t),
    heures as (
      select coalesce(jsonb_agg(jsonb_build_array(h, (select count(*) from ses where jour between v_r - 6 and v_r and heure = h)) order by h), '[]') v
      from generate_series(0, 23) h),
    sections as (
      select coalesce(jsonb_agg(jsonb_build_array(section, secondes, appareils) order by secondes desc), '[]') v from (
        select substr(t.key, 6) section, sum(least(t.value::numeric, 3600))::bigint secondes, count(distinct s.dev) appareils
        from ses s, jsonb_each_text(s.props) t
        where s.jour between v_r - 6 and v_r and t.key like 'time\_%' and t.value ~ '^\d+(\.\d+)?$'
        group by 1 order by 2 desc limit 15) t),
    fonc as (
      select e.dev, e.jour, e.n, case
        when e.event = 'scan_completed' then 'Scan'
        when e.event like 'scan_history%' then 'Historique des scans'
        when e.event like 'alternative%' or e.event like 'scan_alternatives%' then 'Alternatives'
        when e.event like 'recipe_review%' then 'Avis de recettes'
        when e.event like 'recipe_analysis%' then 'Analyse de recette'
        when e.event like 'recipe_cook%' then 'Cuisine pas à pas'
        when e.event like 'recipe%' or e.event in ('today_recipe_opened', 'today_priority_recipe_opened', 'today_need_recipe_opened') then 'Recettes'
        when e.event like 'list\_%' or e.event = 'catalog_product_added_to_list' then 'Listes de courses'
        when e.event like 'courses%' or e.event like 'cart\_%' or e.event like 'shopping%' or e.event like 'home_courses%' then 'Courses'
        when e.event like 'catalog%' then 'Catalogue'
        when e.event like 'engagement%' or e.event like 'leaderboard%' then 'Classement et concours'
        when e.event like 'quiz%' or e.event like 'streak%' then 'Quiz'
        when e.event like 'meal_plan%' or e.event like 'meal_prep%' then 'Plan de repas'
        when e.event like 'menu\_%' or e.event like 'restaurant%' then 'Menus et restaurants'
        when e.event like 'travel%' then 'Voyage'
        when e.event like 'product_submission%' or e.event like 'ai_instant%' or e.event like 'product_photo%' or e.event like 'ingredients_photo%' then 'Ajout de produits'
        -- la création des profils pendant l'onboarding n'est pas un usage
        when (e.event like 'zest\_%' or e.event like 'profile%' or e.event like 'restriction\_%')
             and e.event not in ('zest_created', 'restriction_added', 'profile_creation_blocked') then 'Profils et restrictions'
        when e.event like 'referral%' then 'Parrainage'
        when e.event like 'inbox%' then 'Boîte de réception'
        when e.event like 'dashboard%' or e.event like 'home_v2_track%' or e.event in ('suivi_checkin', 'mood_logged', 'preg_track_toggle') then 'Suivi du jour'
        when e.event like 'ingredient_detail%' or e.event like 'ingredient_verdict%' then 'Fiches ingrédients'
      end nom from evj e),
    fonctions as (
      select coalesce(jsonb_agg(jsonb_build_array(nom, u7, n7, u_avant, n_avant) order by u7 desc), '[]') v from (
        select nom, count(distinct dev) filter (where jour > v_r - 7) u7, coalesce(sum(n) filter (where jour > v_r - 7), 0) n7,
          count(distinct dev) filter (where jour <= v_r - 7) u_avant, coalesce(sum(n) filter (where jour <= v_r - 7), 0) n_avant
        from fonc where nom is not null group by nom) t),
    paires(nom, debut, fin) as (values
      ('Scan', 'scan_screen_viewed', 'scan_completed'),
      ('Avis de recette', 'recipe_review_started', 'recipe_review_published'),
      ('Ajout de produit', 'product_submission_started', 'product_submission_submitted'),
      ('Plan de repas', 'meal_plan_wizard_started', 'meal_plan_created'),
      ('Cuisine pas à pas', 'recipe_cook_started', 'recipe_cook_completed'),
      ('Analyse de recette', 'recipe_analysis_started', 'recipe_analysis_completed'),
      ('Analyse de menu', 'menu_scan_started', 'menu_analysis_completed'),
      ('Carte de voyage', 'travel_card_create_started', 'travel_card_create_completed'),
      ('Recette proposée', 'recipe_submit_started', 'recipe_submit_completed'),
      ('Question au restaurant', 'restaurant_ask_started', 'restaurant_ask_sent'),
      ('Avis de restaurant', 'restaurant_review_started', 'restaurant_review_submitted'),
      ('Inscription au concours', 'engagement_join_prompt', 'engagement_joined'),
      ('Sondage du concours', 'engagement_survey_viewed', 'engagement_survey_sent'),
      ('Sondage général', 'general_survey_opened', 'general_survey_answered'),
      ('Formulaire pro de santé', 'health_pro_form_shown', 'health_pro_form_submitted'),
      ('Habitudes de courses', 'shopping_habits_opened', 'shopping_habits_saved'),
      ('Onboarding des courses', 'courses_onboarding_opened', 'courses_onboarding_completed'),
      ('Quiz', 'quiz_opened', 'quiz_finished')),
    formulaires as (
      select coalesce(jsonb_agg(jsonb_build_array(p.nom,
        (select count(distinct dev) from evj where event = p.debut and jour > v_r - 7),
        (select count(distinct dev) from evj where event = p.fin and jour > v_r - 7),
        (select coalesce(sum(n), 0) from evj where event = p.debut and jour > v_r - 7),
        (select coalesce(sum(n), 0) from evj where event = p.fin and jour > v_r - 7),
        (select coalesce(sum(n), 0) from evj where event = p.fin and jour <= v_r - 7))), '[]') v
      from paires p),
    erreurs as (
      select coalesce(jsonb_agg(jsonb_build_array(event, n7, appareils, n_avant) order by n7 desc), '[]') v from (
        select event, coalesce(sum(n) filter (where jour > v_r - 7), 0) n7, count(distinct dev) filter (where jour > v_r - 7) appareils,
          coalesce(sum(n) filter (where jour <= v_r - 7), 0) n_avant
        from evj where event like '%\_failed' or event in ('scan_product_not_found', 'lookup_not_found', 'menu_photo_rejected', 'scan_quota_exhausted', 'feature_limit_reached')
        group by event having coalesce(sum(n) filter (where jour > v_r - 7), 0) > 0 order by 2 desc limit 15) t),
    rage as materialized (
      select (r.at at time zone 'Europe/Paris')::date jour, r.screen, r.label, r.device_id
      from analytics.rage_taps(((v_r - 13)::timestamp at time zone 'Europe/Paris'), ((v_r + 1)::timestamp at time zone 'Europe/Paris')) r
      where v_pays is null or r.device_id in (select dev from dv)),
    rages as (
      select jsonb_build_object(
        'ecrans', (select coalesce(jsonb_agg(jsonb_build_array(screen, n, appareils) order by n desc), '[]') from (
          select screen, count(*) n, count(distinct device_id) appareils from rage where jour > v_r - 7 group by screen order by 2 desc limit 12) t),
        'boutons', (select coalesce(jsonb_agg(jsonb_build_array(label, n) order by n desc), '[]') from (
          select coalesce(label, '?') label, count(*) n from rage where jour > v_r - 7 group by 1 order by 2 desc limit 10) t),
        'jours', (select coalesce(jsonb_agg(jsonb_build_array(j, (select count(*) from rage where jour = j)) order by j), '[]')
          from generate_series(v_r - 13, v_r, interval '1 day') g, lateral (select g::date j) x),
        'n7', (select count(*) from rage where jour > v_r - 7), 'n_avant', (select count(*) from rage where jour <= v_r - 7),
        'n_hier', (select count(*) from rage where jour = v_r), 'n_avant_hier', (select count(*) from rage where jour = v_r - 1),
        'n_sem', (select count(*) from rage where jour = v_r - 7)) v),
    sorties as (
      select coalesce(jsonb_agg(jsonb_build_array(section, vues, rapides, secondes) order by vues desc), '[]') v from (
        select s.section, count(*) vues, count(*) filter (where s.rapide) rapides, round(avg(s.secondes)) secondes
        from pg_temp.ia_st s join dv using (dev) group by s.section having count(*) >= 10 order by 2 desc limit 15) t),
    abandons as (
      select coalesce(jsonb_agg(jsonb_build_array(flux, etape, n, appareils) order by n desc), '[]') v from (
        select a.flux, a.etape, count(*) n, count(distinct a.dev) appareils
        from pg_temp.ia_ab a join dv using (dev) group by 1, 2 order by 3 desc limit 12) t)
    select jsonb_build_object('kpis', kpis.v, 'serie', serie.v, 'cohortes', cohortes.v, 'numeros', numeros.v, 'durees', durees.v,
      'heures', heures.v, 'sections', sections.v, 'fonctions', fonctions.v, 'formulaires', formulaires.v, 'erreurs', erreurs.v,
      'rage', rages.v, 'sorties', sorties.v, 'abandons', abandons.v)
    into v_vue
    from kpis, serie, cohortes, numeros, durees, heures, sections, fonctions, formulaires, erreurs, rages, sorties, abandons;
    v_tout := v_tout || jsonb_build_object(coalesce(v_pays, 'global'), v_vue);
  end loop;

  insert into cockpit_stats.inapp_cache (seul, calcule, contenu)
  values (true, now(), jsonb_build_object('jour', v_r, 'debut', v_debut, 'portees', to_jsonb(v_portees), 'vues', v_tout))
  on conflict (seul) do update set calcule = now(), contenu = excluded.contenu;
  return array_length(v_portees, 1);
end
$f$;
revoke all on function cockpit_stats.inapp_calculer() from public, anon, authenticated;

create or replace function public.cockpit_stats_inapp() returns jsonb
language sql stable security definer set search_path = '' as $f$
  select contenu || jsonb_build_object('calcule', calcule) from cockpit_stats.inapp_cache;
$f$;
revoke all on function public.cockpit_stats_inapp() from public, anon, authenticated;
grant execute on function public.cockpit_stats_inapp() to service_role;

select cron.schedule('cockpit-stats-inapp', '29 * * * *', 'select cockpit_stats.inapp_calculer()');
