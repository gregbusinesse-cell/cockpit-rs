-- Retour arrière de cockpit_stats_v23_paywalls_version.sql : Segments ne calcule plus le filtre « Depuis la 2.2.10 ».
do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.segments_calculer()'::regprocedure);
  s := regexp_replace(s, '  drop table if exists pg_temp\.maj;.*?create unique index on pg_temp\.maj \(device_id\);\n', '', 's');
  s := regexp_replace(s, '      union all select ''maj''[^\n]*\n      union all select ''paywall_maj''[^\n]*\n', '', 's');
  s := regexp_replace(s, '    ''sources_maj'', .*?(?=    ''pays'', )', '', 's');
  execute s;
end $d$;
