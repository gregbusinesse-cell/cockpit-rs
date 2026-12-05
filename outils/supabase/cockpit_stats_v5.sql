-- Cockpit, section « Bugs et frictions » de New data : pannes, abandons, tapotements de rage et avis.
-- S'applique après cockpit_stats.sql, v2, v3, v4 et le suivi maison de l'app (analytics.team_devices, analytics.rage_taps).
-- Aucun texte saisi ni restriction : seulement des noms d'événements, des codes de cause, des écrans et des comptes.
-- Retour arrière : réappliquer cockpit_stats_v3.sql (public.cockpit_stats_lire), puis
-- drop function if exists cockpit_stats.frictions(text, text, date, date);

create or replace function cockpit_stats.frictions(p_pays text, p_plateforme text, p_depuis date, p_jusqua date)
returns jsonb language sql stable security definer set search_path = '' set statement_timeout = '20s' as $f$
with b as (
  select (p_depuis::timestamp at time zone 'Europe/Paris') de,
         least(((p_jusqua + 1)::timestamp at time zone 'Europe/Paris'), now()) a),
e as materialized (
  select (x.ts at time zone 'Europe/Paris')::date jour, x.event, x.device_id, x.props,
         coalesce(x.app_version, '?') || coalesce(' (' || x.build || ')', '') version, coalesce(x.platform, '?') pf
  from b, public.app_events x
  where x.received_at >= b.de and x.received_at < b.a and not x.is_test
    and x.event in ('$exception', 'network_error', 'scan_failed', 'scan_camera_start_failed', 'scan_camera_permission_blocked',
      'purchase_failed', 'purchase_cancelled', 'ingredients_read_failed', 'menu_analysis_failed', 'menu_photo_rejected',
      'menu_scan_blocked', 'recipe_analysis_failed', 'recipe_open_failed', 'meal_plan_recipe_swap_failed', 'restaurant_ask_failed',
      'engagement_join_failed', 'winback_db_error', 'winback_blocked', 'profile_creation_blocked', 'auth_zest_creation_failed',
      'paywall_shown_to_subscriber', 'lookup_not_found', 'scan_quota_exhausted',
      'flow_abandoned', 'product_submission_abandoned', 'restaurant_review_abandoned', 'recipe_review_abandoned',
      'travel_card_create_abandoned', 'meal_plan_wizard_exited', 'post_purchase_auth_abandoned', 'coach_tour_skipped',
      'plus_gate_later_tapped', 'winback_dismissed', 'paywall_continued_free', 'scan_quota_banner_dismissed',
      'restaurant_no_results_shown', 'delete_account_confirmed', 'logout_tapped', 'list_item_removed',
      'feedback_pop_answered', 'meal_plan_feedback', 'menu_analysis_feedback', 'scan_feedback_answered', 'scan_report_submitted')
    and (p_plateforme is null or x.platform = p_plateforme)
    and cockpit_stats.pays_ok(p_pays, coalesce(x.country, '??'))
    and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id)),
panne as (
  select event from (values ('$exception'), ('network_error'), ('scan_failed'), ('scan_camera_start_failed'), ('purchase_failed'),
    ('ingredients_read_failed'), ('menu_analysis_failed'), ('recipe_analysis_failed'), ('recipe_open_failed'),
    ('meal_plan_recipe_swap_failed'), ('restaurant_ask_failed'), ('engagement_join_failed'), ('winback_db_error'),
    ('auth_zest_creation_failed'), ('paywall_shown_to_subscriber')) v(event)),
avis as (
  select e.event, coalesce(case when e.props->>'question' ~ '^[a-z0-9_]{1,40}$' then e.props->>'question' end, '') question,
         coalesce(e.props->>'useful', e.props->>'helpful') reponse, e.device_id
  from e where e.event in ('feedback_pop_answered', 'meal_plan_feedback', 'menu_analysis_feedback', 'scan_feedback_answered'))
select jsonb_build_object(
  'jours', (select coalesce(jsonb_agg(jsonb_build_array(jour, n, appareils) order by jour), '[]') from (
      select jour, count(*) n, count(distinct device_id) appareils from e where event in (select event from panne) group by 1) s),
  'pannes', (select coalesce(jsonb_agg(jsonb_build_array(event, n, appareils) order by n desc), '[]') from (
      select event, count(*) n, count(distinct device_id) appareils from e where event in (select event from panne) group by 1) s),
  'causes', (select coalesce(jsonb_agg(jsonb_build_array(event, cause, n, appareils) order by n desc), '[]') from (
      select event, cause, count(*) n, count(distinct device_id) appareils from (
        select event, device_id, coalesce(
          case when event = 'network_error' then substring(props->>'message' from 'type: ([A-Za-z_]+)') end,
          case when coalesce(props->>'error_type', props->>'reason', props->>'error_readable', props->>'status', props->>'source')
                    ~ '^[A-Za-z0-9_ .|():-]{1,80}$'
               then coalesce(props->>'error_type', props->>'reason', props->>'error_readable', props->>'status', props->>'source') end,
          'cause non transmise') cause
        from e where event in (select event from panne)) c
      group by 1, 2 order by 3 desc limit 40) s),
  'versions', (select coalesce(jsonb_agg(jsonb_build_array(version, pf, n, appareils) order by n desc), '[]') from (
      select version, pf, count(*) n, count(distinct device_id) appareils from e where event in (select event from panne)
      group by 1, 2 order by 3 desc limit 12) s),
  'freins', (select coalesce(jsonb_agg(jsonb_build_array(event, sous, n, appareils) order by appareils desc), '[]') from (
      select event, case when event = 'flow_abandoned' then coalesce(props->>'flow', '') || ' · ' || coalesce(props->>'step', '') else '' end sous,
             count(*) n, count(distinct device_id) appareils
      from e where event not in (select event from panne) and event not in (select a.event from avis a)
      group by 1, 2 order by 4 desc limit 30) s),
  'avis', (select coalesce(jsonb_agg(jsonb_build_array(event, question, oui, non) order by oui + non desc), '[]') from (
      select event, question, count(*) filter (where reponse = 'true') oui, count(*) filter (where reponse = 'false') non
      from avis group by 1, 2) s where oui + non > 0),
  -- le brut des appuis n'est gardé que 14 jours ; le filtre pays et plateforme s'y applique aussi
  'rage', (select coalesce(jsonb_agg(jsonb_build_array(screen, label, n, appareils) order by n desc), '[]') from (
      select r.screen, coalesce(r.label, '') label, count(*) n, count(distinct r.device_id) appareils
      from b, analytics.rage_taps(greatest(b.de, now() - interval '14 days'), b.a) r
      where (p_plateforme is null or r.platform = p_plateforme) and cockpit_stats.pays_ok(p_pays, coalesce(r.country, '??'))
      group by 1, 2 order by 3 desc limit 20) s))
$f$;
revoke all on function cockpit_stats.frictions(text, text, date, date) from public, anon, authenticated;

create or replace function public.cockpit_stats_lire(
  quoi text, p_pays text default null, p_plateforme text default null,
  p_depuis date default current_date - 27, p_jusqua date default current_date + 1)
returns jsonb language sql stable security definer set search_path = '' as $f$
  select case quoi
    when 'tableau' then cockpit_stats.exporter(p_pays, p_plateforme, p_depuis, p_jusqua)
      || jsonb_build_object('remboursements', cockpit_stats.remboursements(p_pays, p_plateforme, p_depuis, p_jusqua),
                            'courrier', cockpit_stats.demandes_equipe(p_depuis),
                            'courbes', cockpit_stats.courbes(p_pays, p_plateforme, p_depuis, p_jusqua),
                            'stores', cockpit_stats.pays_des_stores(p_plateforme, p_depuis, p_jusqua),
                            'frictions', cockpit_stats.frictions(p_pays, p_plateforme, p_depuis, p_jusqua))
    when 'series' then cockpit_stats.series(p_depuis)
    when 'sante' then cockpit_stats.sante()
  end
$f$;
revoke all on function public.cockpit_stats_lire(text, text, text, date, date) from public, anon, authenticated;
grant execute on function public.cockpit_stats_lire(text, text, text, date, date) to service_role;
