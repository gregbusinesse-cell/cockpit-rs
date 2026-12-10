-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION public.cockpit_stats_argent_ecrire(p jsonb)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  insert into cockpit_stats.argent (seul, recu, contenu) values (true, now(), p)
  on conflict (seul) do update set recu = now(), contenu = excluded.contenu;
$function$
;
