-- Retour v34 : revenir à la fenêtre d'environ 1 h.
do $$ begin
  execute replace(pg_get_functiondef('cockpit_stats.sante()'::regprocedure),
                  $q$interval '24 hours'$q$, $q$interval '50 minutes'$q$);
end $$;
