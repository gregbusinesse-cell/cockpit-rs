-- Retour de v21 : KPI de la page In-app seulement pour hier, avant-hier et 7 jours avant.
do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.inapp_calculer()'::regprocedure);
  s := replace(s, 'unnest(array[0, 1, 7, 30, 90, 182, 365]) k', 'unnest(array[0, 1, 7]) k');
  execute s;
end $d$;
revoke all on function cockpit_stats.inapp_calculer() from public, anon, authenticated;
select cockpit_stats.inapp_calculer();
