-- Retour arrière de cockpit_stats_v29_paywalls_revenucat.sql : Segments ne calcule plus les essais et payés de RevenueCat.
do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.segments_calculer()'::regprocedure);
  s := regexp_replace(s, '    ''revenuecat_paywall'', .*?(?=    ''suites_paywall'', )', '', 's');
  execute s;
end $d$;
