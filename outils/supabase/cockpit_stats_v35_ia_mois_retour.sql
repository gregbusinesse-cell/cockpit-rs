-- Retour v35 : retirer `mois_liste` du bloc `ia`.
do $$ begin
  execute replace(pg_get_functiondef('cockpit_stats.sante()'::regprocedure),
    $q$'mois_liste', (select coalesce(jsonb_agg(jsonb_build_array(m, u) order by m), '[]') from (
       select to_char(at at time zone 'Europe/Paris', 'YYYY-MM') m, round(sum(usd), 2) u from public.ai_spend
       where at >= date_trunc('month', now()) - interval '5 months' group by 1) x),$q$, '');
end $$;
