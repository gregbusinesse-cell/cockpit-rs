-- Cockpit v42 (contrôle du 25/12/2026) : compter aussi les vrais clients de la 2.2.12 Android, build 514600.
-- Comme le 509080 (v40), ce build du Play Store est sorti en mode test : toutes ses lignes arrivent avec is_test = true.
-- 107 appareils le 24/12, tous neufs, tous install_source = play_store. Le build suivant (515191) est normal.
-- Reprend les 15 fonctions de la v40 sur place, tout ou rien. À rejouer, après la v40, si l'une d'elles est recréée.
-- Côté Rust : VRAIS_CLIENTS dans crates/noyau/src/sources/blocs.rs.
-- Retour : cockpit_stats_v42_android_2212_retour.sql. Rattrapage du passé : cockpit_stats_v42_rattrapage.sql.
do $fix$
declare r record; v text; n int := 0;
begin
  for r in select p.oid, p.proname, pg_get_functiondef(p.oid) d from pg_proc p
           where p.prokind = 'f' and (p.pronamespace = 'cockpit_stats'::regnamespace
             or (p.pronamespace = 'public'::regnamespace and p.proname like 'cockpit\_stats%')) loop
    if r.d not like '%build = 509080%' then continue; end if;
    v := replace(r.d, 'build = 509080', 'build in (509080, 514600)');
    if (length(v) - length(replace(v, '514600', ''))) / 6 <> (length(v) - length(replace(v, 'is_test', ''))) / 7 then
      raise exception '% : un filtre is_test n''a pas été reconnu', r.proname;
    end if;
    execute v;
    n := n + 1;
  end loop;
  if n <> 15 then raise exception '% fonctions modifiées, 15 attendues', n; end if;
end $fix$;
