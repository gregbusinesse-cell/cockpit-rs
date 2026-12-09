-- Cockpit v28 : Segments, Paywalls. Les achats des stores sans compte (la personne n'a pas encore créé son compte au moment de
-- payer) ne se rattachaient à aucun appareil : essais et payés sortaient trop bas, et les achats -50 % lancés puis payés
-- apparaissaient « sans suite ». On les rattache maintenant à l'appareil qui a lancé le même produit dans les 10 minutes avant
-- (`purchase_started` ou `winback_purchase_started`, même identifiant de produit). Modifie segments_calculer() à la suite de la v27.
-- Retour : cockpit_stats_v28_paywalls_achats_sans_compte_retour.sql.
do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.segments_calculer()'::regprocedure);
  if position('achats sans compte' in s) > 0 then return; end if;
  if position('  -- pwg : ce que chaque install' in s) = 0 then
    raise exception 'segments_calculer a changé : v28 à revoir';
  end if;
  s := replace(s, '  -- pwg : ce que chaque install',
'  -- achats sans compte : un achat des stores rattaché à l''appareil qui a lancé le même produit dans les 10 minutes avant
  insert into pg_temp.pwo
    select distinct a.device_id, case when s.period_type = ''TRIAL'' then ''essai'' else ''paye'' end,
      case when s.product_id like ''%winback%'' or coalesce(s.offer_code, '''') like ''winback%'' or s.presented_offering_id = ''winback'' then ''moins50''
           when s.product_id like ''%family%'' then ''famille'' when s.product_id like ''%monthly%'' then ''mensuel''
           when s.product_id ~ ''annual|yearly'' then ''annuel'' end
    from public.app_events a join pg_temp.d using (device_id)
    join public.store_events s on s.environment = ''PRODUCTION'' and s.type = ''INITIAL_PURCHASE'' and s.product_id = a.props->>''product_id''
      and coalesce(s.purchased_at, s.event_at) between a.ts and a.ts + interval ''10 minutes''
    where a.received_at >= v_de - interval ''1 day'' and not a.is_test and a.event in (''purchase_started'', ''winback_purchase_started'')
      and (s.period_type = ''TRIAL'' or coalesce(s.price_usd, 0) > 0);
  -- pwg : ce que chaque install');
  execute s;
end $d$;
revoke all on function cockpit_stats.segments_calculer() from public, anon, authenticated;
