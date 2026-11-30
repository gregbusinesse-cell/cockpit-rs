-- Retire tout ce qu'a ajouté cockpit_equipe.sql, rien d'autre.
drop function if exists public.cockpit_equipe_publier(text, jsonb, text[]);
drop function if exists public.cockpit_equipe_lire(text, text[], text, text, date, date);
drop function if exists cockpit_stats.est_membre();
drop table if exists cockpit_stats.instantane_etat;
drop table if exists cockpit_stats.instantane;
drop table if exists cockpit_stats.membre;
