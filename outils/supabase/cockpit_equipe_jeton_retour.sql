-- Retire tout ce qu'a ajouté cockpit_equipe_jeton.sql, rien d'autre.
drop function if exists public.cockpit_equipe_lire_jeton(text, text, text[], text, text, date, date);
drop table if exists cockpit_stats.jeton_invite;
