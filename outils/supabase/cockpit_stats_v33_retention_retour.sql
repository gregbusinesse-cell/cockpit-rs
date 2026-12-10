-- Retour de cockpit_stats_v33_retention.sql : tout était nouveau.
select cron.unschedule('cockpit-stats-retention');
drop function if exists public.cockpit_stats_retention(text, text, boolean, text, text, text);
drop function if exists cockpit_stats.retention_calculer(integer);
drop table if exists cockpit_stats.ret_onglet, cockpit_stats.ret_jour, cockpit_stats.ret_appareil;
