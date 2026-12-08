-- Cockpit v26 : Segments, Paywalls. Les gestes sur la page des abonnements et les trois chemins vers le -50 %, chacun à part
-- (cadeau après la croix, petit cadeau dans l'app, offre de sortie), à la place du total `cadeau` de la v25 qui les mélangeait.
-- Remplace `cadeau` par `parcours_paywall` [{v, parcours, rang, etape, n}] dans segments_calculer() (à appliquer après la v25).
-- Retour : cockpit_stats_v26_paywalls_parcours_retour.sql.
do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.segments_calculer()'::regprocedure);
  if position('pg_temp.pwg' in s) > 0 then return; end if;
  if position('    ''cadeau'', (select' in s) = 0 or position('  drop table if exists pg_temp.g;' in s) = 0 then
    raise exception 'segments_calculer a changé : v26 à revoir';
  end if;
  s := replace(s, '  drop table if exists pg_temp.g;',
'  -- pwg : ce que chaque install a fait sur la page des abonnements et sur les chemins vers le -50 %
  drop table if exists pg_temp.pwg;
  create temp table pwg on commit drop as
    select x.device_id,
      bool_or(x.event = ''paywall_step'' and x.props->>''step'' = ''paywall'') page,
      bool_or(x.event = ''paywall_plan_selected'' and x.props->>''package_type'' = ''annual'') annuel,
      bool_or(x.event = ''paywall_plan_selected'' and x.props->>''package_type'' = ''monthly'') mensuel,
      bool_or(x.event = ''purchase_started'') lance,
      bool_or(x.event = ''paywall_close_tapped'') croix,
      bool_or(x.event = ''paywall_left'' and x.props->>''how'' = ''closed'') quitte,
      bool_or(x.event = ''paywall_continued_free'') gratuit,
      bool_or(x.event = ''paywall_step'' and x.props->>''step'' = ''gift'') c1,
      bool_or(x.event = ''paywall_step'' and x.props->>''step'' = ''offer50'') c2,
      bool_or(x.event = ''paywall_step'' and x.props->>''step'' = ''payment50'' or x.event = ''winback_purchase_started'') c3,
      bool_or(x.event = ''winback_widget_shown'') a1,
      bool_or(x.event = ''winback_widget_tapped'') a2,
      bool_or(x.event = ''winback_page_viewed'') a3,
      bool_or(x.event = ''winback_purchase_started'') a4,
      bool_or(x.event = ''premium_exit_offer'' or x.event = ''paywall_step'' and x.props->>''step'' = ''exit_gift'') s1,
      bool_or(x.props->>''step'' = ''exit_offer'' or x.event = ''premium_exit_offer'' and x.props->>''step'' = ''offer'') s2,
      bool_or(x.props->>''step'' = ''exit_payment'' or x.event = ''premium_exit_offer'' and x.props->>''action'' = ''accepted'') s3,
      exists (select 1 from pg_temp.pwo o where o.device_id = x.device_id and o.geste = ''paye'' and o.offre = ''moins50'') paye
    from public.app_events x join pg_temp.d using (device_id)
    where x.received_at >= v_de and not x.is_test and x.event in (''paywall_step'', ''paywall_plan_selected'', ''purchase_started'',
      ''paywall_close_tapped'', ''paywall_left'', ''paywall_continued_free'', ''winback_purchase_started'', ''winback_widget_shown'',
      ''winback_widget_tapped'', ''winback_page_viewed'', ''premium_exit_offer'')
    group by x.device_id;
  drop table if exists pg_temp.g;');
  s := regexp_replace(s, '    ''cadeau'', \(select.*?(?=    ''pays'', )',
'    ''parcours_paywall'', (select jsonb_agg(to_jsonb(x) order by v, parcours, rang) from (
      select pop.v, k.parcours, k.rang, k.etape, count(*) filter (where k.oui) n
      from (values (''tout''), (''maj'')) pop(v)
      join pg_temp.pwg p on pop.v = ''tout'' or p.device_id in (select device_id from pg_temp.maj)
      cross join lateral (values
        (''page'', 1, ''vus'', p.page), (''page'', 2, ''annuel'', p.page and p.annuel), (''page'', 3, ''mensuel'', p.page and p.mensuel),
        (''page'', 4, ''lance'', p.page and p.lance), (''page'', 5, ''croix'', p.page and p.croix), (''page'', 6, ''quitte'', p.page and p.quitte),
        (''page'', 7, ''gratuit'', p.page and p.gratuit),
        (''croix'', 1, ''cadeau'', p.c1), (''croix'', 2, ''offre'', p.c1 and p.c2), (''croix'', 3, ''lance'', p.c1 and p.c2 and p.c3),
        (''croix'', 4, ''paye'', p.c1 and p.c2 and p.c3 and p.paye),
        (''app'', 1, ''petit'', p.a1), (''app'', 2, ''touche'', p.a1 and p.a2), (''app'', 3, ''offre'', p.a1 and p.a2 and p.a3),
        (''app'', 4, ''lance'', p.a1 and p.a2 and p.a3 and p.a4), (''app'', 5, ''paye'', p.a1 and p.a2 and p.a3 and p.a4 and p.paye),
        (''sortie'', 1, ''cadeau'', p.s1), (''sortie'', 2, ''offre'', p.s1 and p.s2), (''sortie'', 3, ''lance'', p.s1 and p.s2 and p.s3),
        (''sortie'', 4, ''paye'', p.s1 and p.s2 and p.s3 and p.paye)) k(parcours, rang, etape, oui)
      group by 1, 2, 3, 4) x),
', 's');
  execute s;
end $d$;
revoke all on function cockpit_stats.segments_calculer() from public, anon, authenticated;
