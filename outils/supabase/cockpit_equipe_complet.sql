-- Accès complet d'un membre de l'équipe (10 déc. 2026, Adam) : docs/sources/equipe.md § Accès complet.
-- Retour arrière : cockpit_equipe_complet_retour.sql. Rejouable.
--
-- * cockpit_stats.membre.niveau : 'lecture' (défaut, l'accès d'avant) ou 'complet'.
-- * Les morceaux dont la clé commence par 'complet:' (SAV, avis, À traiter, plan, veille, Vision, In-app…) ne sortent
--   que pour un membre 'complet' ; jamais par la porte à jeton (installeur privé).
-- * Un membre 'complet' lit aussi live, ventes, segments, argent et suivi, comme l'installeur privé.
-- À jouer AVANT de lancer un Cockpit propriétaire qui publie la part complète.

alter table cockpit_stats.membre add column if not exists niveau text not null default 'lecture';
do $$ begin
  alter table cockpit_stats.membre add constraint membre_niveau_valide check (niveau in ('lecture', 'complet'));
exception when duplicate_object then null; end $$;

create or replace function cockpit_stats.niveau_membre() returns text
language sql stable security definer set search_path = '' as $f$
  select case when cockpit_stats.est_membre() then
    (select m.niveau from auth.users u join cockpit_stats.membre m on m.email = lower(u.email) and m.actif
     where u.id = auth.uid()) end
$f$;
revoke all on function cockpit_stats.niveau_membre() from public, anon, authenticated;

create or replace function public.cockpit_equipe_lire(
  quoi text, p_cles text[] default null, p_pays text default null, p_plateforme text default null,
  p_depuis date default current_date - 27, p_jusqua date default current_date + 1)
returns jsonb language plpgsql security definer set search_path = '' as $f$
declare r jsonb; v_niveau text;
begin
  v_niveau := cockpit_stats.niveau_membre();
  if v_niveau is null then
    raise exception 'acces refuse' using errcode = '42501';
  end if;
  if quoi = 'manifeste' then
    select jsonb_build_object(
      'niveau', v_niveau,
      'publie', (select max(publie) from cockpit_stats.instantane_etat),
      'parts', coalesce(jsonb_agg(jsonb_build_object('business', business, 'cle', cle, 'empreinte', empreinte)
                                  order by business, cle), '[]'))
      into r from cockpit_stats.instantane
      where v_niveau = 'complet' or cle not like 'complet:%';
  elsif quoi = 'parts' then
    select coalesce(jsonb_agg(jsonb_build_object('business', business, 'cle', cle, 'empreinte', empreinte,
                                                 'contenu', contenu)), '[]')
      into r from cockpit_stats.instantane
      where business || '/' || cle = any (coalesce(p_cles, '{}'))
        and (v_niveau = 'complet' or cle not like 'complet:%');
  elsif quoi = 'tableau' then
    r := public.cockpit_stats_lire('tableau', p_pays, p_plateforme,
                                   greatest(p_depuis, current_date - 366), least(p_jusqua, current_date + 1));
    -- données de santé : les étapes par restriction de moins de 5 personnes disparaissent aussi pour un invité
    r := jsonb_set(r, '{etapes}', coalesce((
      select jsonb_agg(e) from jsonb_array_elements(r -> 'etapes') e
      where e ->> 0 not like 'restriction:%' or (e ->> 3)::numeric >= 5), '[]'));
  elsif quoi = 'direct' then
    r := cockpit_stats.direct();
  elsif v_niveau = 'complet' and quoi = 'live' then
    r := public.cockpit_stats_live(greatest(p_depuis, current_date - 40));
  elsif v_niveau = 'complet' and quoi = 'ventes' then
    r := public.cockpit_stats_ventes(greatest(p_depuis, current_date - 40));
  elsif v_niveau = 'complet' and quoi = 'segments' then
    r := public.cockpit_stats_segments();
  elsif v_niveau = 'complet' and quoi = 'argent' then
    r := public.cockpit_stats_argent();
  elsif v_niveau = 'complet' and quoi = 'suivi' then
    r := public.cockpit_stats_suivi();
  else
    raise exception 'demande inconnue' using errcode = '22023';
  end if;
  return r;
end
$f$;
revoke all on function public.cockpit_equipe_lire(text, text[], text, text, date, date) from public, anon, authenticated;
grant execute on function public.cockpit_equipe_lire(text, text[], text, text, date, date) to authenticated;

-- La porte à jeton (installeur privé) ne rend jamais la part complète.
create or replace function public.cockpit_equipe_lire_jeton(
  p_jeton text, quoi text, p_cles text[] default null, p_pays text default null, p_plateforme text default null,
  p_depuis date default current_date - 27, p_jusqua date default current_date + 1)
returns jsonb language plpgsql security definer set search_path = '' set statement_timeout = '8s' as $f$
declare r jsonb;
begin
  if not coalesce(length(p_jeton) between 40 and 200 and exists (
      select 1 from cockpit_stats.jeton_invite j
      where j.actif and j.empreinte = encode(sha256(convert_to(p_jeton, 'UTF8')), 'hex')), false) then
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
    -- données de santé : les étapes par restriction de moins de 5 personnes disparaissent aussi pour un invité
    r := jsonb_set(r, '{etapes}', coalesce((
      select jsonb_agg(e) from jsonb_array_elements(r -> 'etapes') e
      where e ->> 0 not like 'restriction:%' or (e ->> 3)::numeric >= 5), '[]'));
  elsif quoi = 'live' then
    -- les chiffres du jour sans attendre l'ordinateur du propriétaire (cockpit_stats_v9_direct.sql) : des totaux ;
    -- les achats détaillés ne sortent pas par cette porte
    r := public.cockpit_stats_live(greatest(p_depuis, current_date - 40));
    r := jsonb_set(r, '{series,achats}', '[]');
  elsif quoi = 'ventes' then
    r := public.cockpit_stats_ventes(greatest(p_depuis, current_date - 40));
  elsif quoi = 'segments' then
    r := public.cockpit_stats_segments();
  elsif quoi = 'argent' then
    r := public.cockpit_stats_argent();
  elsif quoi = 'suivi' then
    r := public.cockpit_stats_suivi();
  elsif quoi = 'direct' then
    r := cockpit_stats.direct();
  else
    raise exception 'demande inconnue' using errcode = '22023';
  end if;
  return r;
end
$f$;

-- Adam : accès complet (adresse de connexion au Cockpit).
insert into cockpit_stats.membre (email, niveau) values ('adamfydpro@gmail.com', 'complet')
  on conflict (email) do update set niveau = 'complet', actif = true;
