-- v21 : la page In-app compare aussi à 30 jours, 90 jours, 6 mois et 1 an avant (bulles de comparaison du panneau
-- « Ils reviennent ? »). Patch de cockpit_stats.inapp_calculer() (v19) : les KPI sont calculés pour ces dates en plus
-- d'hier, avant-hier et 7 jours avant. Sans historique, les cases restent à 0 et la bulle est grisée côté Cockpit.
-- Retour : cockpit_stats_v21_inapp_comparaisons_retour.sql
do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.inapp_calculer()'::regprocedure);
  if position('array[0, 1, 7, 30, 90, 182, 365]' in s) > 0 then return; end if;
  if position('unnest(array[0, 1, 7]) k' in s) = 0 then raise exception 'inapp_calculer : refs introuvables'; end if;
  s := replace(s, 'unnest(array[0, 1, 7]) k', 'unnest(array[0, 1, 7, 30, 90, 182, 365]) k');
  execute s;
end $d$;
revoke all on function cockpit_stats.inapp_calculer() from public, anon, authenticated;
select cockpit_stats.inapp_calculer();
