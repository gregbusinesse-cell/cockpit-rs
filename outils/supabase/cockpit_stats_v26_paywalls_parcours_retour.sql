-- Retour arrière de cockpit_stats_v26_paywalls_parcours.sql : Segments ne calcule plus les parcours ; `cadeau` de la v25
-- ne revient pas (réappliquer la v25 après son retour pour le retrouver).
do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.segments_calculer()'::regprocedure);
  s := regexp_replace(s, '  -- pwg : ce que chaque install.*?(?=  drop table if exists pg_temp\.g;)', '', 's');
  s := regexp_replace(s, '    ''parcours_paywall'', .*?(?=    ''pays'', )', '', 's');
  execute s;
end $d$;
