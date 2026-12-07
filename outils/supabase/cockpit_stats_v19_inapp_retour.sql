-- Retour arrière de cockpit_stats_v19_inapp.sql. L'onglet In-app dit alors son erreur, le reste marche.
select cron.unschedule('cockpit-stats-inapp') where exists (select 1 from cron.job where jobname = 'cockpit-stats-inapp');
drop function if exists public.cockpit_stats_inapp();
drop function if exists cockpit_stats.inapp_calculer();
drop table if exists cockpit_stats.inapp_cache;
