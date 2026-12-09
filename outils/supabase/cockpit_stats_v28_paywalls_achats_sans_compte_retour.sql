-- Retour arrière de cockpit_stats_v28_paywalls_achats_sans_compte.sql : les achats sans compte ne sont plus rattachés.
do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.segments_calculer()'::regprocedure);
  s := regexp_replace(s, '  -- achats sans compte : .*?(?=  -- pwg : ce que chaque install)', '', 's');
  execute s;
end $d$;
