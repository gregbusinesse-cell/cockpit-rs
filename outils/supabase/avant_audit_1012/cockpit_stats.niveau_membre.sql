-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION cockpit_stats.niveau_membre()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select case when cockpit_stats.est_membre() then
    (select m.niveau from auth.users u join cockpit_stats.membre m on m.email = lower(u.email) and m.actif
     where u.id = auth.uid()) end
$function$
;
