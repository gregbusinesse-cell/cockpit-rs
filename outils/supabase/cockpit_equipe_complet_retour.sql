-- Retour arrière de cockpit_equipe_complet.sql : les deux portes telles qu'en ligne le 10 déc. 2026, sans niveau.
-- La colonne niveau est retirée en dernier (Adam redevient un membre lecture s'il reste dans la liste).

create or replace function public.cockpit_equipe_lire(
  quoi text, p_cles text[] default null, p_pays text default null, p_plateforme text default null,
  p_depuis date default current_date - 27, p_jusqua date default current_date + 1)
returns jsonb language plpgsql security definer set search_path = '' as $f$
declare r jsonb;
begin
  if not coalesce(cockpit_stats.est_membre(), false) then
    raise exception 'acces refuse' using errcode = '42501';
  end if;
  if quoi = 'manifeste' then
    select jsonb_build_object(
      'publie', (select max(publie) from cockpit_stats.instantane_etat),
      'parts', coalesce(jsonb_agg(jsonb_build_object('business', business, 'cle', cle, 'empreinte', empreinte)
                                  order by business, cle), '[]'))
      into r from cockpit_stats.instantane where cle not like 'complet:%';
  elsif quoi = 'parts' then
    select coalesce(jsonb_agg(jsonb_build_object('business', business, 'cle', cle, 'empreinte', empreinte,
                                                 'contenu', contenu)), '[]')
      into r from cockpit_stats.instantane
      where business || '/' || cle = any (coalesce(p_cles, '{}')) and cle not like 'complet:%';
  elsif quoi = 'tableau' then
    r := public.cockpit_stats_lire('tableau', p_pays, p_plateforme,
                                   greatest(p_depuis, current_date - 366), least(p_jusqua, current_date + 1));
    r := jsonb_set(r, '{etapes}', coalesce((
      select jsonb_agg(e) from jsonb_array_elements(r -> 'etapes') e
      where e ->> 0 not like 'restriction:%' or (e ->> 3)::numeric >= 5), '[]'));
  elsif quoi = 'direct' then
    r := cockpit_stats.direct();
  else
    raise exception 'demande inconnue' using errcode = '22023';
  end if;
  return r;
end
$f$;
-- (la porte à jeton garde son filtre 'complet:%' : sans danger, et utile si des morceaux complets restent en base)
delete from cockpit_stats.instantane where cle like 'complet:%';
drop function if exists cockpit_stats.niveau_membre();
alter table cockpit_stats.membre drop constraint if exists membre_niveau_valide;
alter table cockpit_stats.membre drop column if exists niveau;
