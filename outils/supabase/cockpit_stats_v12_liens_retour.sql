-- Retour arrière de cockpit_stats_v12_liens.sql. L'écran « Liens » affiche alors une erreur, le reste marche.
select cron.unschedule('cockpit-stats-liens') where exists (select 1 from cron.job where jobname = 'cockpit-stats-liens');
drop function if exists public.cockpit_equipe_liens(text);
drop function if exists public.cockpit_stats_liens();
drop function if exists cockpit_stats.liens_calculer();
drop table if exists cockpit_stats.liens_cache;
notify pgrst, 'reload schema';
