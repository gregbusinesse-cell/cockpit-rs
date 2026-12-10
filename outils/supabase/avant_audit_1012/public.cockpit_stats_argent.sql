-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION public.cockpit_stats_argent()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select contenu from cockpit_stats.argent;
$function$
;
