-- v35 (12/12/2026) : le bloc `ia` de cockpit_stats.sante() renvoie aussi `mois_liste`,
-- la dépense IA de l'app mois par mois (6 derniers mois, heure de Paris), pour l'onglet Outils › IA.
do $$ begin
  execute replace(pg_get_functiondef('cockpit_stats.sante()'::regprocedure),
    $q$'releve', (select max(at) from public.ai_spend),$q$,
    $q$'releve', (select max(at) from public.ai_spend),
    'mois_liste', (select coalesce(jsonb_agg(jsonb_build_array(m, u) order by m), '[]') from (
       select to_char(at at time zone 'Europe/Paris', 'YYYY-MM') m, round(sum(usd), 2) u from public.ai_spend
       where at >= date_trunc('month', now()) - interval '5 months' group by 1) x),$q$);
end $$;
