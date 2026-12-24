-- Cockpit v40 (contrôle du 24/12/2026) : compter les vrais clients de la 2.2.11 Android.
-- Le build 509080 du Play Store a été compilé avec ZEST_TEST_BANNERS : toutes ses lignes arrivent avec is_test = true
-- et Cockpit les écartait depuis le 20/12 (environ 500 appareils par jour). Même exception, limitée à CE build, que la
-- page des chiffres de l'app (migration 2026_12_23_paywall_stats_android_2211_et_doublons.sql du dépôt Zest).
-- Côté Rust : VRAIS_CLIENTS dans crates/noyau/src/sources/blocs.rs.
-- Les fonctions sont modifiées sur place, tout ou rien. À rejouer si l'une d'elles est recréée depuis un ancien fichier.
-- Retour : cockpit_stats_v40_android_2211_retour.sql. Rattrapage du passé : cockpit_stats_v40_rattrapage.sql.
do $fix$
declare r record; v text; n int := 0;
begin
  for r in select p.oid, p.proname, pg_get_functiondef(p.oid) d from pg_proc p
           where p.prokind = 'f' and (p.pronamespace = 'cockpit_stats'::regnamespace
             or (p.pronamespace = 'public'::regnamespace and p.proname like 'cockpit\_stats%')) loop
    if r.d not like '%is_test%' or r.d like '%509080%' then continue; end if;
    v := regexp_replace(r.d, 'not coalesce\((\w+)\.is_test, false\)',
      '(not coalesce(\1.is_test, false) or (\1.platform = ''android'' and \1.build = 509080))', 'g');
    v := regexp_replace(v, 'not (\w+)\.is_test', '(not \1.is_test or (\1.platform = ''android'' and \1.build = 509080))', 'g');
    v := regexp_replace(v, 'not is_test', '(not is_test or (platform = ''android'' and build = 509080))', 'g');
    if (length(v) - length(replace(v, '509080', ''))) / 6 <> (length(v) - length(replace(v, 'is_test', ''))) / 7 then
      raise exception '% : un filtre is_test n''a pas été reconnu', r.proname;
    end if;
    execute v;
    n := n + 1;
  end loop;
  if n <> 15 then raise exception '% fonctions modifiées, 15 attendues', n; end if;
end $fix$;
