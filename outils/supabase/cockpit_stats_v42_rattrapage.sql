-- Rattrapage de la v42 : ajoute aux tables de Cockpit les lignes du build Android 514600 reçues avant la correction.
-- Même méthode que cockpit_stats_v40_rattrapage.sql (repères « rattrapage_v42 » et « rattrapage_v42_fin »).
-- 1. AVANT la v42, dans la même transaction qu'elle :
--    select pg_advisory_xact_lock(hashtext('cockpit_stats.rafraichir'));
--    insert into cockpit_stats.etat select 'rattrapage_v42_fin', valeur from cockpit_stats.etat where cle = 'brut';
--    insert into cockpit_stats.etat values ('rattrapage_v42', '2026-12-24 09:00+00');
-- 2. Ce bloc, jusqu'à ce que les deux repères soient égaux :
do $lot$
declare
  v text; n int; v_de timestamptz; v_a timestamptz;
  c_filtre constant text := '(not is_test or (platform = ''android'' and build in (509080, 514600)))';
  c_manque constant text := '(is_test and platform = ''android'' and build = 514600)';
begin
  perform pg_advisory_xact_lock(hashtext('cockpit_stats.rafraichir'));
  select valeur into v_de from cockpit_stats.etat where cle = 'rattrapage_v42';
  select least(valeur, v_de + interval '24 hours') into v_a from cockpit_stats.etat where cle = 'rattrapage_v42_fin';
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

  update cockpit_stats.etat set valeur = v_a where cle = 'rattrapage_v42';
  raise notice '% lignes reprises jusqu''au %', n, v_a;
end $lot$;
