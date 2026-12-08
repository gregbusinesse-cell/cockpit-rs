-- Retour arrière de cockpit_stats_v24_paywall_direct.sql : « En direct » ne calcule plus le morceau `paywall`.
do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.direct()'::regprocedure);
  s := replace(s, ', (''paywall'', interval ''15 seconds'')', '');
  s := replace(s, 'when ''paywall'' then cockpit_stats.direct_paywall() ', '');
  execute s;
end $d$;
delete from cockpit_stats.direct_cache where cle = 'paywall';
drop function if exists cockpit_stats.direct_paywall();
