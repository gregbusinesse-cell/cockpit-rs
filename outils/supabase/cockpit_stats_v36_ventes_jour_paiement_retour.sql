-- Retour v36 : les ventes reviennent au jour de l'événement.
do $$ begin
  execute replace(replace(replace(pg_get_functiondef('public.cockpit_stats_ventes(date)'::regprocedure),
    $q$select ((case when s.type in ('INITIAL_PURCHASE', 'RENEWAL', 'NON_RENEWING_PURCHASE') then coalesce(s.purchased_at, s.event_at)
             else s.event_at end) at time zone 'Europe/Paris')::date jour,$q$,
    $q$select (s.event_at at time zone 'Europe/Paris')::date jour,$q$),
    $q$ - interval '2 days'),$q$, $q$),$q$),
    $q$  from e where jour >= p_depuis group by 1, 2, 3)$q$, $q$  from e group by 1, 2, 3)$q$);
end $$;
