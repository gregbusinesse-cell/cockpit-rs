-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION cockpit_stats.pays_ok(p_pays text, v text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select p_pays is null or case when p_pays = 'autres' then v not in ('FR','US','CH','BE') else v = p_pays end
$function$
;
