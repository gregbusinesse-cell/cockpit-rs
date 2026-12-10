-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION cockpit_stats.courbes(p_pays text, p_plateforme text, p_depuis date, p_jusqua date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '10s'
AS $function$
with x as (
  select jour, case when mesure = 'actifs' then 'actifs' else cle end serie, sum(appareils)::bigint n
  from cockpit_stats.cumul_jour
  where jour between p_depuis and p_jusqua and cockpit_stats.pays_ok(p_pays, pays)
    and (p_plateforme is null or plateforme = p_plateforme)
    and (mesure = 'actifs' or (mesure = 'evenement' and cle in
        ('scan_completed', 'paywall_shown', 'purchase_started', 'purchase_completed', 'recipe_opened', 'notification_opened')))
  group by 1, 2
  union all
  select cohorte, 'installs', sum(n)::bigint from cockpit_stats.cumul_cohorte
  where mesure = 'seg' and cle = 'tous' and sous = 'installs' and cohorte between p_depuis and p_jusqua
    and cockpit_stats.pays_ok(p_pays, pays) and (p_plateforme is null or plateforme = p_plateforme)
  group by 1)
select coalesce(jsonb_agg(jsonb_build_array(jour, serie, n) order by jour), '[]') from x;
$function$
;
