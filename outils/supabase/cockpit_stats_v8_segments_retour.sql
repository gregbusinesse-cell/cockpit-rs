-- Retour arrière de cockpit_stats_v8_segments.sql. Si cockpit_equipe_jeton.sql sert « segments », le réappliquer
-- ensuite dans sa version d'avant : sans la fonction, cette demande répond une erreur, le reste continue.
select cron.unschedule('cockpit-stats-segments');
drop function if exists public.cockpit_stats_segments();
drop function if exists cockpit_stats.segments_calculer();
drop table if exists cockpit_stats.segments_cache;
