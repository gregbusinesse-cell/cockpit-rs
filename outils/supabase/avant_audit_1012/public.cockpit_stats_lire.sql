-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION public.cockpit_stats_lire(quoi text, p_pays text DEFAULT NULL::text, p_plateforme text DEFAULT NULL::text, p_depuis date DEFAULT (CURRENT_DATE - 27), p_jusqua date DEFAULT (CURRENT_DATE + 1))
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
