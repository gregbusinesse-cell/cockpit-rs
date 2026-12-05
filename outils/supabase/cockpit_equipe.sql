-- Équipe Cockpit : les invités lisent les chiffres du propriétaire (docs/sources/equipe.md).
-- Uniquement des objets nouveaux. Retour arrière : cockpit_equipe_retour.sql. Rejouable.
create table if not exists cockpit_stats.membre (
  email text primary key check (email = lower(btrim(email)) and position('@' in email) > 1),
  actif boolean not null default true,
  ajoute_le timestamptz not null default now());
create table if not exists cockpit_stats.instantane (
  business text not null, cle text not null, empreinte text not null, contenu jsonb not null,
  maj timestamptz not null default now(),
  primary key (business, cle));
create table if not exists cockpit_stats.instantane_etat (business text primary key, publie timestamptz not null);
alter table cockpit_stats.membre enable row level security;
alter table cockpit_stats.instantane enable row level security;
alter table cockpit_stats.instantane_etat enable row level security;
revoke all on cockpit_stats.membre, cockpit_stats.instantane, cockpit_stats.instantane_etat from public, anon, authenticated;

-- Vrai seulement pour une session ouverte par un code reçu par e-mail (revendication amr = otp : la boîte est prouvée,
-- même si le projet confirmait les inscriptions sans vérifier), d'un compte non anonyme, non banni, dont l'adresse
-- confirmée est dans la liste et active.
create or replace function cockpit_stats.est_membre() returns boolean
language sql stable security definer set search_path = '' as $f$
  select coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) = false
    and exists (
      select 1 from jsonb_array_elements(case when jsonb_typeof(auth.jwt() -> 'amr') = 'array'
                                              then auth.jwt() -> 'amr' else '[]'::jsonb end) a
      where a ->> 'method' in ('otp', 'magiclink'))
    and exists (
      select 1 from auth.users u join cockpit_stats.membre m on m.email = lower(u.email) and m.actif
      where u.id = auth.uid() and u.email_confirmed_at is not null and not coalesce(u.is_anonymous, false)
        and u.deleted_at is null and (u.banned_until is null or u.banned_until < now()))
$f$;
revoke all on function cockpit_stats.est_membre() from public, anon, authenticated;

-- La seule porte des invités. quoi = 'manifeste' (les morceaux et leurs empreintes), 'parts' (leur contenu),
-- 'tableau' (New data), 'direct' (En direct). Un non-membre reçoit une erreur 42501, jamais une ligne.
create or replace function public.cockpit_equipe_lire(
  quoi text, p_cles text[] default null, p_pays text default null, p_plateforme text default null,
  p_depuis date default current_date - 27, p_jusqua date default current_date + 1)
returns jsonb language plpgsql volatile security definer set search_path = '' as $f$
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
      into r from cockpit_stats.instantane;
  elsif quoi = 'parts' then
    select coalesce(jsonb_agg(jsonb_build_object('business', business, 'cle', cle, 'empreinte', empreinte,
                                                 'contenu', contenu)), '[]')
      into r from cockpit_stats.instantane where business || '/' || cle = any (coalesce(p_cles, '{}'));
  elsif quoi = 'tableau' then
    r := public.cockpit_stats_lire('tableau', p_pays, p_plateforme,
                                   greatest(p_depuis, current_date - 366), least(p_jusqua, current_date + 1));
    -- données de santé : les étapes par restriction de moins de 5 personnes disparaissent aussi pour un invité
    r := jsonb_set(r, '{etapes}', coalesce((
      select jsonb_agg(e) from jsonb_array_elements(r -> 'etapes') e
      where e ->> 0 not like 'restriction:%' or (e ->> 3)::numeric >= 5), '[]'));
  elsif quoi = 'direct' then
    -- « En direct » (cockpit_stats_v6_direct.sql) : des comptes, aucun identifiant
    r := cockpit_stats.direct();
  else
    raise exception 'demande inconnue' using errcode = '22023';
  end if;
  return r;
end
$f$;
revoke all on function public.cockpit_equipe_lire(text, text[], text, text, date, date) from public, anon, authenticated;
grant execute on function public.cockpit_equipe_lire(text, text[], text, text, date, date) to authenticated;

-- La publication, réservée au Cockpit du propriétaire (clé service_role). p_parts : les morceaux qui ont changé ;
-- p_cles : toutes les clés de l'instantané, les autres sont retirées. Rend les empreintes gardées.
create or replace function public.cockpit_equipe_publier(p_business text, p_parts jsonb, p_cles text[])
returns jsonb language plpgsql volatile security definer set search_path = '' as $f$
begin
  insert into cockpit_stats.instantane as i (business, cle, empreinte, contenu)
    select p_business, x ->> 'cle', x ->> 'empreinte', x -> 'contenu' from jsonb_array_elements(p_parts) x
  on conflict (business, cle) do update
    set empreinte = excluded.empreinte, contenu = excluded.contenu, maj = now()
    where i.empreinte <> excluded.empreinte;
  delete from cockpit_stats.instantane where business = p_business and not (cle = any (p_cles));
  insert into cockpit_stats.instantane_etat values (p_business, now())
    on conflict (business) do update set publie = excluded.publie;
  return (select coalesce(jsonb_object_agg(cle, empreinte), '{}') from cockpit_stats.instantane where business = p_business);
end
$f$;
revoke all on function public.cockpit_equipe_publier(text, jsonb, text[]) from public, anon, authenticated;
grant execute on function public.cockpit_equipe_publier(text, jsonb, text[]) to service_role;
