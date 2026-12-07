-- Retour arrière de cockpit_stats_v20_offres_paywalls.sql : Brut et net reprend les offres de RevenueCat, Segments les 2 variantes.
drop function if exists public.cockpit_stats_offres(date, date);
do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.segments_calculer()'::regprocedure);
  s := regexp_replace(s, '  drop table if exists pg_temp\.pdz;.*?create unique index on pg_temp\.pdz \(device_id\);\n', '', 's');
  s := regexp_replace(s, '\n      union all select ''design''[^\n]*\n      union all select ''paywall4''[^\n]*', '', 's');
  execute s;
end $d$;
