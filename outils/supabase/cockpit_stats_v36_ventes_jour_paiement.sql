-- v36 (12/12/2026) : une vente compte le jour où le client a payé (purchased_at), comme RevenueCat, et non le jour
-- où l'événement est arrivé (event_at). Apple annonce un renouvellement jusqu'à ~8 h avant le paiement : celui payé
-- le 12/12 à 6 h 15 était rangé le 11 (Cockpit 104,93 € contre 119,92 € / 129 $ sur RevenueCat).
-- Les remboursements restent au jour de l'événement.
do $$ begin
  execute replace(replace(pg_get_functiondef('public.cockpit_stats_ventes(date)'::regprocedure),
    $q$select (s.event_at at time zone 'Europe/Paris')::date jour,$q$,
    $q$select ((case when s.type in ('INITIAL_PURCHASE', 'RENEWAL', 'NON_RENEWING_PURCHASE') then coalesce(s.purchased_at, s.event_at)
             else s.event_at end) at time zone 'Europe/Paris')::date jour,$q$),
    $q$where s.environment = 'PRODUCTION' and s.event_at >= (p_depuis::timestamp at time zone 'Europe/Paris')),$q$,
    $q$where s.environment = 'PRODUCTION' and s.event_at >= (p_depuis::timestamp at time zone 'Europe/Paris') - interval '2 days'),$q$);
  execute replace(pg_get_functiondef('public.cockpit_stats_ventes(date)'::regprocedure),
    $q$  from e group by 1, 2, 3)$q$, $q$  from e where jour >= p_depuis group by 1, 2, 3)$q$);
end $$;
