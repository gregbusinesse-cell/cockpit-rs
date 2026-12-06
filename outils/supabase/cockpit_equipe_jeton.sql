-- Équipe Cockpit, accès intégré : l'installeur privé « invité Zest » lit avec un jeton (docs/sources/equipe.md).
-- S'applique après cockpit_equipe.sql et cockpit_stats_v7.sql à v11. Uniquement des objets nouveaux. Retour arrière : cockpit_equipe_jeton_retour.sql.
-- Rejouable. Le jeton lui-même n'est jamais ici : seulement son empreinte SHA-256, ajoutée à part.
create table if not exists cockpit_stats.jeton_invite (
  empreinte text primary key check (empreinte ~ '^[0-9a-f]{64}$'),
  libelle text not null default '',
  actif boolean not null default true,
  ajoute_le timestamptz not null default now());
alter table cockpit_stats.jeton_invite enable row level security;
revoke all on cockpit_stats.jeton_invite from public, anon, authenticated;

-- La porte du jeton : la liste blanche de public.cockpit_equipe_lire (à changer ensemble) plus les chiffres lus en
-- direct sur le serveur (jour, ventes des stores, segments), en lecture seule.
-- Un jeton inconnu ou coupé reçoit une erreur 42501, jamais une ligne.
create or replace function public.cockpit_equipe_lire_jeton(
  p_jeton text, quoi text, p_cles text[] default null, p_pays text default null, p_plateforme text default null,
  p_depuis date default current_date - 27, p_jusqua date default current_date + 1)
returns jsonb language plpgsql volatile security definer set search_path = ''
-- le rôle anon coupe à 3 s, New data en prend plus : le même délai que pour un membre (PostgREST l'applique à l'appel)
set statement_timeout = '8s' as $f$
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
  elsif quoi = 'live' then
    -- les chiffres du jour sans attendre l'ordinateur du propriétaire (cockpit_stats_v9_direct.sql) : des totaux ;
    -- les achats détaillés ne sortent pas par cette porte
    r := public.cockpit_stats_live(greatest(p_depuis, current_date - 40));
    r := jsonb_set(r, '{series,achats}', '[]');
  elsif quoi = 'ventes' then
    -- les totaux des stores (cockpit_stats_v7.sql)
    r := public.cockpit_stats_ventes(greatest(p_depuis, current_date - 40));
  elsif quoi = 'segments' then
    -- les segments précalculés (cockpit_stats_v8_segments.sql) : petits groupes de santé déjà masqués
    r := public.cockpit_stats_segments();
  elsif quoi = 'argent' then
    -- brut et net calculés par RevenueCat (cockpit_stats_v10_argent.sql) : des montants, aucun identifiant
    r := public.cockpit_stats_argent();
  elsif quoi = 'suivi' then
    -- l'onglet « Suivi » (cockpit_stats_v11_suivi.sql) : des comptes d'événements, onboarding sous 5 déjà masqué
    r := public.cockpit_stats_suivi();
  elsif quoi = 'direct' then
    -- « En direct » (cockpit_stats_v6_direct.sql) : des comptes, aucun identifiant
    r := cockpit_stats.direct();
  else
    raise exception 'demande inconnue' using errcode = '22023';
  end if;
  return r;
end
$f$;
revoke all on function public.cockpit_equipe_lire_jeton(text, text, text[], text, text, date, date) from public, anon, authenticated;
grant execute on function public.cockpit_equipe_lire_jeton(text, text, text[], text, text, date, date) to anon;
notify pgrst, 'reload schema';
