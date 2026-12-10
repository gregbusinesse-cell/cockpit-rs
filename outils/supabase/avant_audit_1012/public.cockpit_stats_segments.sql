-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION public.cockpit_stats_segments()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select valeur || jsonb_build_object('calcule', calcule, 'premier',
           (select min(install_at) from cockpit_stats.appareil where nouveau and install_at >= (valeur->>'depuis')::date))
  from cockpit_stats.segments_cache
$function$
;
