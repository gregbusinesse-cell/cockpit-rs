-- v34 (12/12/2026) : l'alerte « disque de la base » se calcule sur 24 h au lieu de ~1 h.
-- Pourquoi : la base (6,6 Go) dépasse la mémoire cache (1 Go). Une rafale de lectures de 10 minutes
-- faisait tomber le taux sous 95 % et déclenchait l'alerte, alors que sur la journée il reste vers 96-97 %.
-- Le budget Disk IO de Supabase se consomme sur la journée : la fenêtre 24 h reflète le vrai risque.
do $$ begin
  execute replace(pg_get_functiondef('cockpit_stats.sante()'::regprocedure),
                  $q$interval '50 minutes'$q$, $q$interval '24 hours'$q$);
end $$;
