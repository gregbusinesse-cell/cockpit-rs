-- Cockpit v30, écran « Liens » : l'app récente envoie link_attributed avec {source} (et non plus {link_source}).
-- completer_profil lit maintenant les deux, puis on remplit le lien des appareils déjà venus d'un lien.
-- Sans ça, Downloads / Essais / Convertis restaient à 0 pour les 24 liens du 06/12.
create or replace function cockpit_stats.completer_profil() returns integer
language plpgsql security definer set search_path = '' as $f$
declare v_de timestamptz; v_a timestamptz; v_n integer;
begin
  select coalesce((select valeur from cockpit_stats.etat where cle = 'profil'), '2026-11-25'::timestamptz) into v_de;
  select valeur into v_a from cockpit_stats.etat where cle = 'brut';
  if v_a is null or v_a <= v_de then return 0; end if;
  update cockpit_stats.appareil a set
    source = coalesce(a.source, e.source), pour_qui = coalesce(a.pour_qui, e.pour_qui), lien = coalesce(a.lien, e.lien)
  from (
    select device_id,
      min(left(props->>'value', 40)) filter (where event = 'onboarding_answered' and props->>'step' = 'attribution') source,
      min(left(props->>'value', 12)) filter (where event = 'onboarding_answered' and props->>'step' = 'using_for') pour_qui,
      min(left(coalesce(props->>'link_source', nullif(nullif(props->>'source', ''), 'none')), 40))
        filter (where event = 'link_attributed') lien
    from public.app_events
    where event in ('onboarding_answered', 'link_attributed') and received_at > v_de and received_at <= v_a and not is_test
    group by 1) e
  where a.device_id = e.device_id;
  get diagnostics v_n = row_count;
  insert into cockpit_stats.etat values ('profil', v_a) on conflict (cle) do update set valeur = excluded.valeur;
  return v_n;
end $f$;
revoke all on function cockpit_stats.completer_profil() from public, anon, authenticated;

-- Rattrapage : appareils déjà reconnus par l'app mais sans lien rangé.
update cockpit_stats.appareil a set lien = e.lien
from (
  select device_id, min(left(props->>'source', 40)) lien
  from public.app_events
  where event = 'link_attributed' and not is_test and coalesce(props->>'source', '') not in ('', 'none')
  group by 1) e
where a.device_id = e.device_id and a.lien is null;
