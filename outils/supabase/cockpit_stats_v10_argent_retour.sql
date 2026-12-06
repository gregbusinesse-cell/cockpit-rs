-- Retour arrière de cockpit_stats_v10_argent.sql. La porte du jeton répond alors une erreur à « argent » : réappliquer
-- cockpit_equipe_jeton.sql dans sa version d'avant.
drop function if exists public.cockpit_stats_argent_ecrire(jsonb);
drop function if exists public.cockpit_stats_argent();
drop table if exists cockpit_stats.argent;
