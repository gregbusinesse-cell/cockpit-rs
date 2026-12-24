-- Retour arrière de la v42 : le build Android 514600 est de nouveau écarté, le 509080 (v40) reste compté.
do $fix$
declare r record;
begin
  for r in select pg_get_functiondef(p.oid) d from pg_proc p
           where p.prokind = 'f' and (p.pronamespace = 'cockpit_stats'::regnamespace
             or (p.pronamespace = 'public'::regnamespace and p.proname like 'cockpit\_stats%')) loop
    if r.d not like '%build in (509080, 514600)%' then continue; end if;
    execute replace(r.d, 'build in (509080, 514600)', 'build = 509080');
  end loop;
end $fix$;
