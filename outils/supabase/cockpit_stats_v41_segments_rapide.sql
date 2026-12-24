-- Cockpit v41 (contrôle du 24/12/2026) : segments_calculer() dépassait 2 minutes et échouait depuis le 20/12 à 13h41
-- (écran des paywalls et des segments figé). La table pwt_s cherchait, pour chaque appareil × chaque événement des
-- stores, un lancement d'achat dans tout app_events. Ici : les événements des stores et les lancements d'achat sont lus
-- une fois, puis rapprochés par égalité. Même résultat (vérifié sur 109 appareils et 190 achats), sans autre changement.
-- À passer après la v40. Pas de retour arrière : l'ancienne version ne se terminait plus.
do $fix$
declare v text; n text; deb int; fin int;
  c_deb constant text := '  create temp table pwt_s on commit drop as';
  c_fin constant text := '  drop table if exists pg_temp.pwt_d;';
begin
  v := pg_get_functiondef('cockpit_stats.segments_calculer()'::regprocedure);
  deb := position(c_deb in v); fin := position(c_fin in v);
  if deb = 0 or fin <= deb or v like '%pwt_l%' then raise exception 'segments_calculer : texte attendu introuvable'; end if;
  n := $sql$  drop table if exists pg_temp.pwt_e;
  create temp table pwt_e on commit drop as
    select s.* from cockpit_stats.store_events_uniques s where s.environment = 'PRODUCTION' and s.event_at >= v_de - interval '1 day';
  drop table if exists pg_temp.pwt_l;
  create temp table pwt_l on commit drop as
    select l.device_id, l.ts, l.props->>'product_id' produit from public.app_events l join pg_temp.pwt t using (device_id)
    where (not l.is_test or (l.platform = 'android' and l.build = 509080)) and l.event in ('purchase_started', 'winback_purchase_started');
  create temp table pwt_s on commit drop as
    select distinct m.device_id, s.type, s.period_type, s.is_trial_conversion, s.event_at, s.original_transaction_id,
      case when s.type in ('INITIAL_PURCHASE', 'RENEWAL', 'NON_RENEWING_PURCHASE') and s.period_type <> 'TRIAL' and s.price_usd > 0
           then case when s.currency = 'EUR' then s.price_local else s.price_usd * coalesce(
             (select sum(price_local) / nullif(sum(price_usd), 0) from cockpit_stats.store_events_uniques
               where environment = 'PRODUCTION' and currency = 'EUR' and price_usd > 0 and event_at >= now() - interval '30 days'), 0.9) end
      end euros
    from (
      select t.device_id, s.rc_event_id from pg_temp.pwt t join cockpit_stats.appareil a using (device_id)
        join pg_temp.pwt_e s on s.app_user_id = a.rc_app_user_id
      union
      select t.device_id, s.rc_event_id from pg_temp.pwt t join cockpit_stats.appareil a using (device_id)
        join pg_temp.pwt_e s on s.user_id = a.user_id
      union
      select l.device_id, s.rc_event_id from pg_temp.pwt_l l
        join pg_temp.pwt_e s on s.product_id = l.produit and coalesce(s.purchased_at, s.event_at) between l.ts and l.ts + interval '10 minutes') m
    join pg_temp.pwt_e s using (rc_event_id);
$sql$;
  execute left(v, deb - 1) || n || substr(v, fin);
end $fix$;
