-- Retour arrière de la v40 : les lignes is_test sont de nouveau toutes écartées, build Android 509080 compris.
do $fix$
declare r record; v text;
begin
  for r in select p.oid, pg_get_functiondef(p.oid) d from pg_proc p
           where p.prokind = 'f' and (p.pronamespace = 'cockpit_stats'::regnamespace
             or (p.pronamespace = 'public'::regnamespace and p.proname like 'cockpit\_stats%')) loop
    if r.d not like '%509080%' then continue; end if;
    v := regexp_replace(r.d,
      '\((not (?:coalesce\(\w+\.is_test, false\)|\w+\.is_test|is_test)) or \((?:\w+\.)?platform = ''android'' and (?:\w+\.)?build = 509080\)\)', '\1', 'g');
    if v like '%509080%' then raise exception 'filtre non reconnu'; end if;
    execute v;
  end loop;
end $fix$;
