-- Retour arrière de cockpit_stats_v11_suivi.sql. La porte du jeton répond alors une erreur à « suivi », le reste marche.
select cron.unschedule('cockpit-stats-suivi') where exists (select 1 from cron.job where jobname = 'cockpit-stats-suivi');
drop function if exists public.cockpit_stats_suivi();
drop function if exists cockpit_stats.suivi_calculer();
drop table if exists cockpit_stats.suivi_cache;
