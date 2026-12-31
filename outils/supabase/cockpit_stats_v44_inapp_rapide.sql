-- Cockpit v44 (contrôle du 01/01/2027) : inapp_calculer() (onglet « In-app ») était coupé à 2 minutes, dont le passage unique de
-- la nuit du 31/12 : l'écran restait au 29/12. Les tapotements de rage (analytics.rage_taps) étaient relus en entier pour chaque
-- pays. Ici : lus une fois dans ia_rage, puis filtrés par pays. Même période (jours finis), mêmes lignes, même résultat.
-- À passer après la v42. Retour : cockpit_stats_v44_inapp_rapide_retour.sql. Ne pas lancer le calcul à la main en journée.
do $fix$
declare v text;
  c_drop constant text := 'pg_temp.ia_st, pg_temp.ia_ab;';
  c_index constant text := '  create index on pg_temp.ia_act (dev, jour);';
  c_lit constant text := $a$from analytics.rage_taps(((v_r - 13)::timestamp at time zone 'Europe/Paris'), ((v_r + 1)::timestamp at time zone 'Europe/Paris')) r
      where$a$;
begin
  v := pg_get_functiondef('cockpit_stats.inapp_calculer()'::regprocedure);
  if v like '%ia_rage%' or position(c_drop in v) = 0 or position(c_index in v) = 0 or position(c_lit in v) = 0 then
    raise exception 'inapp_calculer : texte attendu introuvable';
  end if;
  v := replace(v, c_drop, 'pg_temp.ia_st, pg_temp.ia_ab, pg_temp.ia_rage;');
  v := replace(v, c_lit, $b$from pg_temp.ia_rage r
      where$b$);
  v := replace(v, c_index, $c$  create temp table ia_rage on commit drop as
    select r.at, r.screen, r.label, r.device_id
    from analytics.rage_taps(((v_r - 13)::timestamp at time zone 'Europe/Paris'), ((v_r + 1)::timestamp at time zone 'Europe/Paris')) r;

$c$ || c_index);
  execute v;
end $fix$;
