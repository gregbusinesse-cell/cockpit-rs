-- Retour arrière complet : supprime uniquement les objets créés par cockpit_stats.sql et cockpit_stats_cron.sql.
select cron.unschedule(jobid) from cron.job where jobname = 'cockpit-stats-horaire';
drop function if exists public.cockpit_stats_lire(text, text, text, date, date);
drop function if exists public.cockpit_stats_detail(date, date);
drop schema if exists cockpit_stats cascade;
