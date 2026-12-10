-- Retour arrière de cockpit_stats_v30_test_semaine.sql : Segments ne calcule plus le test de la semaine.
do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.segments_calculer()'::regprocedure);
  s := regexp_replace(s, '    ''test_semaine'', .*?(?=    ''pays'', )', '', 's');
  s := regexp_replace(s, '  -- pwt : le test de la semaine.*?(?=  drop table if exists pg_temp\.g;)', '', 's');
  execute s;
end $d$;
revoke all on function cockpit_stats.segments_calculer() from public, anon, authenticated;
