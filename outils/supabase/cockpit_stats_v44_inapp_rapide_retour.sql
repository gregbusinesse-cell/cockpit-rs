-- Retour arrière de la v44 : les tapotements de rage sont de nouveau relus pour chaque pays.
do $fix$
declare v text;
begin
  v := pg_get_functiondef('cockpit_stats.inapp_calculer()'::regprocedure);
  if v not like '%ia_rage%' then raise exception 'inapp_calculer : la v44 n''est pas en place'; end if;
  v := replace(v, 'pg_temp.ia_st, pg_temp.ia_ab, pg_temp.ia_rage;', 'pg_temp.ia_st, pg_temp.ia_ab;');
  v := replace(v, $c$  create temp table ia_rage on commit drop as
    select r.at, r.screen, r.label, r.device_id
    from analytics.rage_taps(((v_r - 13)::timestamp at time zone 'Europe/Paris'), ((v_r + 1)::timestamp at time zone 'Europe/Paris')) r;

$c$, '');
  v := replace(v, 'from pg_temp.ia_rage r', $a$from analytics.rage_taps(((v_r - 13)::timestamp at time zone 'Europe/Paris'), ((v_r + 1)::timestamp at time zone 'Europe/Paris')) r$a$);
  execute v;
end $fix$;
