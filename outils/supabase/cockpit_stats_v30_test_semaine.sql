-- Cockpit v30 : Segments, Paywalls. Bloc « Test de la semaine » : deux réglages tirés au sort par appareil, lus un par un :
-- `pw_access` (freemium / hard) et `pw_price` (p7999 / p5999), portés par les événements de l'app (`app_events.props`).
-- Par valeur : installs, paywall vu, essais, payés (achats des stores rattachés à l'appareil par son compte RevenueCat ou son
-- compte, ou par l'achat lancé dans les 10 minutes avant) et revenu cumulé à 7 puis 14 jours après l'install, sur les seuls
-- installs assez anciens (`base7`, `base14`). Vide tant que l'app n'envoie pas les réglages.
-- Ajoute `test_semaine` [{reglage, valeur, installs, vus, essais, payes, base7, rev7, base14, rev14}] à segments_calculer().
-- Retour : cockpit_stats_v30_test_semaine_retour.sql.
do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.segments_calculer()'::regprocedure);
  if position('test_semaine' in s) > 0 then return; end if;
  if position('  drop table if exists pg_temp.g;' in s) = 0 or position('    ''pays'', (select' in s) = 0 then
    raise exception 'segments_calculer a changé : v30 à revoir';
  end if;
  s := replace(s, '  drop table if exists pg_temp.g;', $q$  -- pwt : le test de la semaine, un appareil par ligne avec ses deux réglages, ses essais, ses payés et son revenu
  drop table if exists pg_temp.pwt;
  create temp table pwt on commit drop as
    select x.device_id, min(x.ts) premier,
      (array_agg(x.props->>'pw_access' order by x.ts) filter (where x.props->>'pw_access' in ('freemium', 'hard')))[1] acces,
      (array_agg(x.props->>'pw_price' order by x.ts) filter (where x.props->>'pw_price' in ('p7999', 'p5999')))[1] prix,
      bool_or(x.event = 'paywall_shown') vu
    from public.app_events x
    where x.received_at >= v_de and not x.is_test and (x.props ? 'pw_access' or x.props ? 'pw_price')
      and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id)
    group by x.device_id;
  drop table if exists pg_temp.pwt_s;
  create temp table pwt_s on commit drop as
    select distinct t.device_id, s.type, s.period_type, s.is_trial_conversion, s.event_at, s.original_transaction_id,
      case when s.type in ('INITIAL_PURCHASE', 'RENEWAL', 'NON_RENEWING_PURCHASE') and s.period_type <> 'TRIAL' and s.price_usd > 0
           then case when s.currency = 'EUR' then s.price_local else s.price_usd * coalesce(
             (select sum(price_local) / nullif(sum(price_usd), 0) from cockpit_stats.store_events_uniques
               where environment = 'PRODUCTION' and currency = 'EUR' and price_usd > 0 and event_at >= now() - interval '30 days'), 0.9) end
      end euros
    from pg_temp.pwt t
    left join cockpit_stats.appareil a using (device_id)
    join cockpit_stats.store_events_uniques s on s.environment = 'PRODUCTION' and s.event_at >= v_de - interval '1 day'
      and (s.app_user_id = a.rc_app_user_id or s.user_id = a.user_id
           or exists (select 1 from public.app_events l where l.device_id = t.device_id and not l.is_test
                and l.event in ('purchase_started', 'winback_purchase_started') and l.props->>'product_id' = s.product_id
                and coalesce(s.purchased_at, s.event_at) between l.ts and l.ts + interval '10 minutes'));
  drop table if exists pg_temp.pwt_d;
  create temp table pwt_d on commit drop as
    select t.device_id, t.acces, t.prix, coalesce(t.vu, false) vu, coalesce(a.install_at, t.premier) install_at,
      exists (select 1 from pg_temp.pwt_s s where s.device_id = t.device_id and s.type = 'INITIAL_PURCHASE' and s.period_type = 'TRIAL') essai,
      exists (select 1 from pg_temp.pwt_s s where s.device_id = t.device_id and s.euros is not null
        or s.device_id = t.device_id and s.type = 'RENEWAL' and s.is_trial_conversion) paye,
      (select coalesce(sum(s.euros), 0) from pg_temp.pwt_s s where s.device_id = t.device_id
         and s.event_at <= coalesce(a.install_at, t.premier) + interval '7 days') rev7,
      (select coalesce(sum(s.euros), 0) from pg_temp.pwt_s s where s.device_id = t.device_id
         and s.event_at <= coalesce(a.install_at, t.premier) + interval '14 days') rev14
    from pg_temp.pwt t left join cockpit_stats.appareil a using (device_id);
  drop table if exists pg_temp.g;$q$);
  s := replace(s, '    ''pays'', (select', $q$    'test_semaine', (select coalesce(jsonb_agg(to_jsonb(x) - 'rang' order by reglage, rang), '[]') from (
      select k.reglage, k.valeur, k.rang, count(*) installs, count(*) filter (where p.vu) vus,
        count(*) filter (where p.essai) essais, count(*) filter (where p.paye) payes,
        count(*) filter (where p.install_at <= now() - interval '7 days') base7,
        round(coalesce(sum(p.rev7) filter (where p.install_at <= now() - interval '7 days'), 0)::numeric, 2) rev7,
        count(*) filter (where p.install_at <= now() - interval '14 days') base14,
        round(coalesce(sum(p.rev14) filter (where p.install_at <= now() - interval '14 days'), 0)::numeric, 2) rev14
      from pg_temp.pwt_d p
      cross join lateral (values ('acces', p.acces, case p.acces when 'freemium' then 1 else 2 end),
        ('prix', p.prix, case p.prix when 'p7999' then 1 else 2 end)) k(reglage, valeur, rang)
      where k.valeur is not null
      group by 1, 2, 3) x),
    'pays', (select$q$);
  execute s;
end $d$;
revoke all on function cockpit_stats.segments_calculer() from public, anon, authenticated;
