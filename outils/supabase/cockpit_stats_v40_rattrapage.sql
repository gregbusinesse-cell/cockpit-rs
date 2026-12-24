-- Rattrapage de la v40 : ajoute aux tables de Cockpit les lignes du build Android 509080 reçues avant la correction.
-- Chaque appel traite 24 h et avance un repère (etat « rattrapage_v40 »), jusqu'à « rattrapage_v40_fin » posé juste
-- avant la v40 : une ligne n'est jamais comptée deux fois. À relancer jusqu'à ce que les deux repères soient égaux.
-- Ne touche pas au curseur « brut » : c'est integrer() lui-même, restreint aux lignes manquées, sous un nom temporaire.
-- 1. AVANT la v40, dans la même transaction qu'elle :
--    select pg_advisory_xact_lock(hashtext('cockpit_stats.rafraichir'));
--    insert into cockpit_stats.etat select 'rattrapage_v40_fin', valeur from cockpit_stats.etat where cle = 'brut';
--    insert into cockpit_stats.etat values ('rattrapage_v40', '2026-12-20 00:00+00');
-- 2. Ce bloc, une fois par tranche :
do $lot$
declare
  v text; n int; v_de timestamptz; v_a timestamptz;
  c_filtre constant text := '(not is_test or (platform = ''android'' and build = 509080))';
  c_manque constant text := '(is_test and platform = ''android'' and build = 509080)';
begin
  perform pg_advisory_xact_lock(hashtext('cockpit_stats.rafraichir'));
  select valeur into v_de from cockpit_stats.etat where cle = 'rattrapage_v40';
  select least(valeur, v_de + interval '24 hours') into v_a from cockpit_stats.etat where cle = 'rattrapage_v40_fin';
  if v_a <= v_de then return; end if;

  v := pg_get_functiondef('cockpit_stats.integrer(integer)'::regprocedure);
  v := replace(v, 'FUNCTION cockpit_stats.integrer(', 'FUNCTION pg_temp.rattraper(');
  v := replace(v, c_filtre, c_manque);
  v := replace(v, 'select valeur into v_de from cockpit_stats.etat where cle = ''brut'';', format('v_de := %L;', v_de));
  v := replace(v, 'v_a := least(now() - interval ''2 minutes'', v_de + make_interval(hours => p_heures));', format('v_a := %L;', v_a));
  v := replace(v, 'insert into cockpit_stats.etat values (''brut'', v_a) on conflict (cle) do update set valeur = excluded.valeur;', '');
  if v like '%''brut''%' or v like '%make_interval(hours%' or v like '%not is_test%' then raise exception 'integrer : texte attendu introuvable'; end if;
  execute v;
  execute 'select pg_temp.rattraper()' into n;

  v := pg_get_functiondef('cockpit_stats.completer_profil()'::regprocedure);
  v := replace(v, 'FUNCTION cockpit_stats.completer_profil(', 'FUNCTION pg_temp.rattraper_profil(');
  v := replace(v, c_filtre, c_manque);
  v := replace(v, 'select coalesce((select valeur from cockpit_stats.etat where cle = ''profil''), ''2026-11-25''::timestamptz) into v_de;', format('v_de := %L;', v_de));
  v := replace(v, 'select valeur into v_a from cockpit_stats.etat where cle = ''brut'';', format('v_a := %L;', v_a));
  v := replace(v, 'insert into cockpit_stats.etat values (''profil'', v_a) on conflict (cle) do update set valeur = excluded.valeur;', '');
  if v like '%''brut''%' or v like '%''profil''%' or v like '%not is_test%' then raise exception 'completer_profil : texte attendu introuvable'; end if;
  execute v;
  execute 'select pg_temp.rattraper_profil()';

  update cockpit_stats.etat set valeur = v_a where cle = 'rattrapage_v40';
  raise notice '% lignes reprises jusqu''au %', n, v_a;
end $lot$;
