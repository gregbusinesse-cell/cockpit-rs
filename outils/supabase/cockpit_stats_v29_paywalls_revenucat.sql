-- Cockpit v29 : Segments, Paywalls. Les essais et les payés de chaque offre tels que RevenueCat les compte (webhook `store_events`),
-- sans rattachement aux installs : tous les achats de la période, même ceux dont la personne n'a pas de compte.
-- `tout` = 30 jours, `maj` = depuis le premier install de la 2.2.10. Essai = INITIAL_PURCHASE en TRIAL ; payé = achat direct payant
-- ou essai converti. Ajoute `revenuecat_paywall` [{v, offre, essais, payants}] à segments_calculer() (après la v28).
-- Retour : cockpit_stats_v29_paywalls_revenucat_retour.sql.
do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.segments_calculer()'::regprocedure);
  if position('revenuecat_paywall' in s) > 0 then return; end if;
  if position('    ''suites_paywall'', (select' in s) = 0 then
    raise exception 'segments_calculer a changé : v29 à revoir';
  end if;
  s := replace(s, '    ''suites_paywall'', (select',
'    ''revenuecat_paywall'', (select jsonb_agg(to_jsonb(x) - ''rang'' order by v, rang) from (
      select pop.v, k.rang, k.offre, count(distinct t.id) filter (where t.geste = ''essai'') essais, count(distinct t.id) filter (where t.geste = ''paye'') payants
      from (values (''tout''), (''maj'')) pop(v)
      cross join (values (1, ''mensuel''), (2, ''annuel''), (3, ''famille''), (4, ''moins50'')) k(rang, offre)
      left join (
        select coalesce(original_transaction_id, rc_event_id) id, event_at,
          case when product_id like ''%winback%'' or coalesce(offer_code, '''') like ''winback%'' or presented_offering_id = ''winback'' then ''moins50''
               when product_id like ''%family%'' then ''famille'' when product_id like ''%monthly%'' then ''mensuel''
               when product_id ~ ''annual|yearly'' then ''annuel'' end offre,
          case when type = ''INITIAL_PURCHASE'' and period_type = ''TRIAL'' then ''essai''
               when type = ''INITIAL_PURCHASE'' and period_type <> ''TRIAL'' and coalesce(price_usd, 0) > 0
                 or type = ''RENEWAL'' and coalesce(is_trial_conversion, false) then ''paye'' end geste
        from public.store_events where environment = ''PRODUCTION'' and provider = ''revenuecat'' and event_at >= v_de) t
        on t.offre = k.offre and t.geste is not null
        and t.event_at >= case when pop.v = ''tout'' then v_de
                               else (select coalesce(min(a.install_at), now()) from cockpit_stats.appareil a join pg_temp.maj m using (device_id)) end
      group by 1, 2, 3) x),
    ''suites_paywall'', (select');
  execute s;
end $d$;
revoke all on function cockpit_stats.segments_calculer() from public, anon, authenticated;
