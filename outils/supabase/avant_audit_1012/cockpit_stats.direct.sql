-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION cockpit_stats.direct()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c record; v jsonb;
begin
  for c in select * from (values ('maintenant', interval '5 seconds'), ('jour', interval '30 seconds')) x(cle, age) loop
    if not exists (select 1 from cockpit_stats.direct_cache d where d.cle = c.cle and d.calcule > clock_timestamp() - c.age
                     and (c.cle <> 'jour' or (d.calcule at time zone 'Europe/Paris')::date = (clock_timestamp() at time zone 'Europe/Paris')::date))
       and pg_try_advisory_xact_lock(hashtext('cockpit_direct_' || c.cle)) then
      v := case c.cle when 'maintenant' then cockpit_stats.direct_maintenant() else cockpit_stats.direct_jour() end;
      insert into cockpit_stats.direct_cache values (c.cle, clock_timestamp(), v)
        on conflict (cle) do update set calcule = excluded.calcule, valeur = excluded.valeur;
    end if;
  end loop;
  return (select coalesce(jsonb_object_agg(d.cle, d.valeur || jsonb_build_object('calcule', d.calcule)), '{}') from cockpit_stats.direct_cache d);
end
$function$
;
