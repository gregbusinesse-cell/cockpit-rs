-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION cockpit_stats.demandes_equipe(p_depuis date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '10s'
AS $function$
with t as (
  select 'reports' source, created_at from public.reports
  union all select 'product_submissions', created_at from public.product_submissions
  union all select 'recipe_reports', created_at from public.recipe_reports
  union all select 'health_pro_requests', created_at from public.health_pro_requests
  union all select 'engagement_prize_claims', created_at from public.engagement_prize_claims
  union all select 'restaurant_photo_submissions', created_at from public.restaurant_photo_submissions
  union all select 'recipe_share_submissions', created_at from public.recipe_share_submissions),
j as (
  select (created_at at time zone 'Europe/Paris')::date jour, source, count(*) n
  from t where created_at >= (p_depuis::timestamp at time zone 'Europe/Paris') group by 1, 2)
select jsonb_build_object(
  'jours', (select coalesce(jsonb_agg(jsonb_build_array(jour, source, n) order by jour), '[]') from j),
  'envois_suivis', (select jsonb_build_object('depuis', min(created_at),
      'envoyes', count(*) filter (where status = 'sent'), 'autres', count(*) filter (where status <> 'sent'))
    from public.mail_journal));
$function$
;
