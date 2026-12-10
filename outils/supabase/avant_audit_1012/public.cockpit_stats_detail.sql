-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION public.cockpit_stats_detail(p_depuis date, p_installs_depuis date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '25s'
AS $function$
with p as (select (now() at time zone 'Europe/Paris')::date auj),
ronds as (
  select (e.ts at time zone 'Europe/Paris')::date jour, coalesce(e.platform, '?') pf, count(*) ronds,
    count(*) filter (where e.ts <= now() - make_interval(days => p.auj - (e.ts at time zone 'Europe/Paris')::date))
      ronds_a_cette_heure
  from p, public.app_events e
  where e.event = 'scan_completed' and e.received_at >= (p_depuis::timestamp at time zone 'Europe/Paris') and not e.is_test
    and e.ts >= (p_depuis::timestamp at time zone 'Europe/Paris') and e.ts < now() + interval '1 day'
  group by 1, 2),
appareils as (
  select a.device_id, a.install_at, (a.install_at at time zone 'Europe/Paris')::date jour, a.paywall_vu, a.achat_reussi,
         a.user_id, a.pays, a.version, a.build
  from cockpit_stats.appareil a
  where p_installs_depuis is not null and a.nouveau and a.plateforme in ('ios', 'android')
    and a.install_at >= (p_installs_depuis::timestamp at time zone 'Europe/Paris')),
scans as (
  select a.device_id,
    bool_or(e.ts >= a.install_at + interval '1 day' and e.ts < a.install_at + interval '2 days') j1,
    bool_or(e.ts >= a.install_at + interval '7 days' and e.ts < a.install_at + interval '8 days') j7,
    bool_or(e.ts >= a.install_at + interval '14 days' and e.ts < a.install_at + interval '15 days') j14,
    bool_or(e.ts >= a.install_at + interval '30 days' and e.ts < a.install_at + interval '31 days') j30
  from public.app_events e join appareils a on a.device_id = e.device_id
  where p_installs_depuis is not null and e.event = 'scan_completed' and not e.is_test
    and e.received_at >= (p_installs_depuis::timestamp at time zone 'Europe/Paris')
  group by 1),
accueil as (
  select distinct e.device_id
  from public.app_events e
  where p_installs_depuis is not null and e.event = 'onboarding_answered' and not e.is_test
    and e.received_at >= (p_installs_depuis::timestamp at time zone 'Europe/Paris') and e.props->>'step' = 'welcome'),
installs as (
  select a.jour, case when a.paywall_vu then 16 when w.device_id is not null then 1 else 0 end loin,
    a.paywall_vu paywall, false essai, a.achat_reussi direct, s.device_id is not null rond,
    coalesce(s.j1, false) j1, coalesce(s.j7, false) j7, coalesce(s.j14, false) j14, coalesce(s.j30, false) j30,
    case when a.achat_reussi then coalesce(a.user_id::text, '') else '' end client,
    coalesce(a.pays, '') pays, coalesce(a.version, '') version, coalesce(a.build::text, '') build, a.install_at
  from appareils a left join scans s using (device_id) left join accueil w using (device_id)),
portes as (
  select (e.ts at time zone 'Europe/Paris')::date jour, coalesce(e.props->>'source', '') porte,
    count(*) filter (where e.event = 'paywall_shown') vues, 0 essais,
    count(*) filter (where e.event = 'purchase_completed') directs
  from public.app_events e
  where p_installs_depuis is not null and e.event in ('paywall_shown', 'purchase_completed') and not e.is_test
    and e.received_at >= (p_installs_depuis::timestamp at time zone 'Europe/Paris')
    and e.ts >= (p_installs_depuis::timestamp at time zone 'Europe/Paris') and e.ts < now() + interval '1 day'
  group by 1, 2)
select jsonb_build_object(
  -- « ronds r » : to_jsonb(ronds) désignerait la colonne, pas la ligne
  'ronds', (select coalesce(jsonb_agg(to_jsonb(r)), '[]') from ronds r),
  'installs', (select coalesce(jsonb_agg(to_jsonb(installs) - 'install_at' order by install_at), '[]') from installs),
  'portes', (select coalesce(jsonb_agg(to_jsonb(portes) order by jour, porte), '[]') from portes));
$function$
;
