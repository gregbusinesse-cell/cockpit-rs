-- Retour arrière de cockpit_stats_v32_onboarding.sql. L'onglet Onboarding dit alors son erreur, le reste marche.
select cron.unschedule('cockpit-stats-onboarding') where exists (select 1 from cron.job where jobname = 'cockpit-stats-onboarding');
drop function if exists public.cockpit_stats_onboarding();
drop function if exists cockpit_stats.onboarding_calculer();
drop table if exists cockpit_stats.onboarding_cache;
