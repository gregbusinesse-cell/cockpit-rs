-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION cockpit_stats.rafraichir()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '120s'
AS $function$
declare v_n integer; v_j record; v_jours integer := 0; v_depuis date;
begin
  if not pg_try_advisory_xact_lock(hashtext('cockpit_stats.rafraichir')) then
    return jsonb_build_object('deja_en_cours', true);
  end if;
  v_n := cockpit_stats.integrer(12);
  perform cockpit_stats.completer_profil();
  for v_j in select cle, substr(cle, 6)::date j from cockpit_stats.etat where cle like 'jour:%' order by cle desc limit 6 loop
    perform cockpit_stats.cumuler_jour(v_j.j);
    delete from cockpit_stats.etat where cle = v_j.cle;
    v_jours := v_jours + 1;
  end loop;
  -- les cohortes des 45 derniers jours bougent (retour J30, essais qui arrivent à terme)
  v_depuis := (now() at time zone 'Europe/Paris')::date - 45;
  -- le calcul le plus lourd : toutes les trois heures suffit
  if not exists (select 1 from cockpit_stats.etat where cle = 'cohortes' and valeur > now() - interval '170 minutes') then
    perform cockpit_stats.cumuler_cohortes(v_depuis);
    insert into cockpit_stats.etat values ('cohortes', now()) on conflict (cle) do update set valeur = now();
  end if;
  delete from cockpit_stats.appareil_jour where jour < current_date - 100;
  delete from cockpit_stats.appareil_etape where vu_at < now() - interval '100 days';
  delete from cockpit_stats.appareil where vu_at < now() - interval '100 days';
  insert into cockpit_stats.etat values ('calcul', now()) on conflict (cle) do update set valeur = now();
  return jsonb_build_object('evenements', v_n, 'jours', v_jours);
end $function$
;
