-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION public.cockpit_stats_liens()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select contenu || jsonb_build_object('calcule', calcule) from cockpit_stats.liens_cache;
$function$
;
