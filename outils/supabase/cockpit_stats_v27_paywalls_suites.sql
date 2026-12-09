-- Cockpit v27 : Segments, Paywalls. Ce que deviennent les achats -50 % lancés, par chemin : payé, annulé (fenêtre de paiement
-- fermée), erreur, ou sans suite (l'app n'a plus rien envoyé). Ajoute `suites_paywall` [{v, parcours, paye, annule, erreur,
-- sans_suite}] à segments_calculer() (à appliquer après la v26). Retour : cockpit_stats_v27_paywalls_suites_retour.sql.
do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.segments_calculer()'::regprocedure);
  if position('annule50' in s) > 0 then return; end if;
  if position(' paye
    from public.app_events x join pg_temp.d using (device_id)' in s) = 0
     or position('''winback_widget_tapped'', ''winback_page_viewed'', ''premium_exit_offer'')' in s) = 0
     or position('    ''parcours_paywall'', (select' in s) = 0 then
    raise exception 'segments_calculer a changé : v27 à revoir';
  end if;
  s := replace(s, ' paye
    from public.app_events x join pg_temp.d using (device_id)', ' paye,
      coalesce(bool_or(x.event = ''winback_purchase_cancelled'' or x.event = ''purchase_cancelled'' and (x.props->>''placement'' = ''winback''
        or x.props->>''paywall_source'' = ''winback'' or x.props->>''product_id'' like ''%winback%'')), false) annule50,
      coalesce(bool_or(x.event = ''winback_purchase_failed'' or x.event = ''purchase_failed'' and (x.props->>''placement'' = ''winback''
        or x.props->>''paywall_source'' = ''winback'' or x.props->>''product_id'' like ''%winback%'')), false) erreur50
    from public.app_events x join pg_temp.d using (device_id)');
  s := replace(s, '''winback_widget_tapped'', ''winback_page_viewed'', ''premium_exit_offer'')',
    '''winback_widget_tapped'', ''winback_page_viewed'', ''premium_exit_offer'',
      ''purchase_cancelled'', ''winback_purchase_cancelled'', ''purchase_failed'', ''winback_purchase_failed'')');
  s := replace(s, '    ''parcours_paywall'', (select',
'    ''suites_paywall'', (select jsonb_agg(to_jsonb(x)) from (
      select pop.v, k.parcours, count(*) filter (where p.paye) paye, count(*) filter (where not p.paye and p.annule50) annule,
        count(*) filter (where not p.paye and not p.annule50 and p.erreur50) erreur,
        count(*) filter (where not p.paye and not p.annule50 and not p.erreur50) sans_suite
      from (values (''tout''), (''maj'')) pop(v)
      join pg_temp.pwg p on pop.v = ''tout'' or p.device_id in (select device_id from pg_temp.maj)
      cross join lateral (values (''croix'', p.c1 and p.c2 and p.c3), (''app'', p.a1 and p.a2 and p.a3 and p.a4),
        (''sortie'', p.s1 and p.s2 and p.s3)) k(parcours, lance)
      where k.lance
      group by 1, 2) x),
    ''parcours_paywall'', (select');
  execute s;
end $d$;
revoke all on function cockpit_stats.segments_calculer() from public, anon, authenticated;
