-- Cockpit v25 : Segments, Paywalls, ce qui manquait : chaque offre (mensuel, annuel, famille, annuel -50 %) et le parcours
-- cadeau puis -50 %, sur les mêmes installs que le reste de la page (`tout` = 30 jours, `maj` = depuis la 2.2.10).
-- Essais et payés viennent des stores, comme les autres tableaux. Ajoute `offres_paywall` et `cadeau` à segments_calculer(),
-- par remplacement de texte comme les v20 et v23 (à appliquer après la v23). Retour : cockpit_stats_v25_paywalls_offres_retour.sql.
do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.segments_calculer()'::regprocedure);
  if position('pg_temp.pwo' in s) > 0 then return; end if;
  if position('pg_temp.maj' in s) = 0 or position('  drop table if exists pg_temp.g;' in s) = 0 or position('    ''pays'', (select' in s) = 0 then
    raise exception 'segments_calculer a changé : v25 à revoir';
  end if;
  s := replace(s, '  drop table if exists pg_temp.g;',
'  -- pwo : un geste d''achat ou de cadeau par ligne, avec son offre ; les essais et paiements viennent des stores
  drop table if exists pg_temp.pwo;
  create temp table pwo on commit drop as
    select x.device_id,
      case when x.event = ''paywall_step'' and x.props->>''step'' in (''gift'', ''exit_gift'') or x.event = ''winback_gift_opened'' then ''cadeau''
           when x.event = ''winback_page_viewed'' or x.event = ''paywall_step'' and x.props->>''step'' = ''offer50'' then ''vu''
           when x.event in (''purchase_started'', ''winback_purchase_started'') then ''lance''
           when x.event in (''purchase_cancelled'', ''winback_purchase_cancelled'') then ''annule'' end geste,
      case when x.event like ''winback%'' or x.event = ''paywall_step'' or x.props->>''placement'' = ''winback'' or x.props->>''paywall_source'' = ''winback''
                or x.props->>''product_id'' like ''%winback%'' then ''moins50''
           when x.props->>''product_id'' like ''%family%'' then ''famille'' when x.props->>''product_id'' like ''%monthly%'' then ''mensuel''
           when x.props->>''product_id'' ~ ''annual|yearly'' then ''annuel'' end offre
    from public.app_events x join pg_temp.d using (device_id)
    where x.received_at >= v_de and not x.is_test and x.event in (''purchase_started'', ''purchase_cancelled'', ''winback_gift_opened'',
      ''winback_page_viewed'', ''winback_purchase_started'', ''winback_purchase_cancelled'', ''paywall_step'');
  insert into pg_temp.pwo
    select a.device_id, g.geste, p.offre
    from pg_temp.abo a
    join (select coalesce(original_transaction_id, coalesce(user_id::text, app_user_id, rc_event_id) || coalesce(product_id, '''')) id,
            case when bool_or(product_id like ''%winback%'' or coalesce(offer_code, '''') like ''winback%'' or presented_offering_id = ''winback'') then ''moins50''
                 when bool_or(product_id like ''%family%'') then ''famille'' when bool_or(product_id like ''%monthly%'') then ''mensuel''
                 when bool_or(product_id ~ ''annual|yearly'') then ''annuel'' end offre
          from public.store_events where environment = ''PRODUCTION'' group by 1) p using (id)
    cross join lateral (values (''essai'', a.essai), (''paye'', a.paye)) g(geste, oui)
    where a.device_id is not null and g.oui;
  drop table if exists pg_temp.g;');
  s := replace(s, '    ''pays'', (select',
'    ''offres_paywall'', (select jsonb_agg(to_jsonb(x) - ''rang'' order by v, rang) from (
      select pop.v, k.offre, k.rang, count(distinct p.device_id) filter (where p.geste = ''lance'') lances,
        count(distinct p.device_id) filter (where p.geste = ''annule'') annules,
        count(distinct p.device_id) filter (where p.geste = ''essai'') essais, count(distinct p.device_id) filter (where p.geste = ''paye'') payants
      from (values (''tout''), (''maj'')) pop(v)
      cross join (values (1, ''mensuel''), (2, ''annuel''), (3, ''famille''), (4, ''moins50'')) k(rang, offre)
      left join pg_temp.pwo p on p.offre = k.offre and (pop.v = ''tout'' or p.device_id in (select device_id from pg_temp.maj))
      group by 1, 2, 3) x),
    ''cadeau'', (select jsonb_agg(to_jsonb(x)) from (
      select pop.v, count(distinct p.device_id) filter (where p.geste = ''cadeau'') ouvert, count(distinct p.device_id) filter (where p.geste = ''vu'') vu,
        count(distinct p.device_id) filter (where p.geste = ''lance'') lance, count(distinct p.device_id) filter (where p.geste = ''paye'') paye
      from (values (''tout''), (''maj'')) pop(v)
      left join pg_temp.pwo p on p.offre = ''moins50'' and (pop.v = ''tout'' or p.device_id in (select device_id from pg_temp.maj))
      group by 1) x),
    ''pays'', (select');
  execute s;
end $d$;
revoke all on function cockpit_stats.segments_calculer() from public, anon, authenticated;
