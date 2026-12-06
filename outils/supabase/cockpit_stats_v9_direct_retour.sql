-- Retour arrière de cockpit_stats_v9_direct.sql (réappliquer ensuite cockpit_equipe_jeton.sql sans « live »).
drop function if exists public.cockpit_stats_live(date);
notify pgrst, 'reload schema';
