-- Retour arrière de cockpit_stats_v25_paywalls_offres.sql : Segments ne calcule plus les offres ni le cadeau.
do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.segments_calculer()'::regprocedure);
  s := regexp_replace(s, '  -- pwo : un geste.*?(?=  drop table if exists pg_temp\.g;)', '', 's');
  s := regexp_replace(s, '    ''offres_paywall'', .*?(?=    ''pays'', )', '', 's');
  execute s;
end $d$;
