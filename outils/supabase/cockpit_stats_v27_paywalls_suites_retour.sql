-- Retour arrière de cockpit_stats_v27_paywalls_suites.sql : Segments ne dit plus ce que deviennent les achats -50 % lancés
-- (les deux colonnes ajoutées à pg_temp.pwg restent, sans effet).
do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.segments_calculer()'::regprocedure);
  s := regexp_replace(s, '    ''suites_paywall'', .*?(?=    ''parcours_paywall'', )', '', 's');
  execute s;
end $d$;
