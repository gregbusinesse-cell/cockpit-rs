-- Cockpit v10 : le brut et le net calculés par RevenueCat, recopiés par l'ordinateur du propriétaire pour les invités.
-- Objets nouveaux seulement, aucune table de l'app. Retour arrière : cockpit_stats_v10_argent_retour.sql.
create table if not exists cockpit_stats.argent (
  seul boolean primary key default true check (seul),
  recu timestamptz not null default now(),
  contenu jsonb not null
);
alter table cockpit_stats.argent enable row level security;
revoke all on cockpit_stats.argent from public, anon, authenticated;

create or replace function public.cockpit_stats_argent_ecrire(p jsonb) returns void
language sql security definer set search_path = '' as $$
  insert into cockpit_stats.argent (seul, recu, contenu) values (true, now(), p)
  on conflict (seul) do update set recu = now(), contenu = excluded.contenu;
$$;

create or replace function public.cockpit_stats_argent() returns jsonb
language sql stable security definer set search_path = '' as $$
  select contenu from cockpit_stats.argent;
$$;

revoke all on function public.cockpit_stats_argent_ecrire(jsonb) from public, anon, authenticated;
revoke all on function public.cockpit_stats_argent() from public, anon, authenticated;
grant execute on function public.cockpit_stats_argent_ecrire(jsonb) to service_role;
grant execute on function public.cockpit_stats_argent() to service_role;
