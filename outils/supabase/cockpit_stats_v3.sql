-- Cockpit : croisements (source d'acquisition, lien, pour qui, plateforme), courbes par jour et pays réels des stores.
-- S'applique après cockpit_stats.sql et cockpit_stats_v2.sql. Ne touche qu'aux objets de cockpit_stats ; lecture seule
-- ailleurs. Retour arrière : cockpit_stats_retour.sql.

alter table cockpit_stats.appareil add column if not exists source text;     -- « comment il a connu Zest »
alter table cockpit_stats.appareil add column if not exists pour_qui text;
alter table cockpit_stats.appareil add column if not exists lien text;       -- lien suivi (créateur, campagne)

-- Lit les deux événements de profil reçus depuis le dernier passage (index event, received_at).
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
      min(left(props->>'link_source', 40)) filter (where event = 'link_attributed') lien
    from public.app_events
    where event in ('onboarding_answered', 'link_attributed') and received_at > v_de and received_at <= v_a and not is_test
    group by 1) e
  where a.device_id = e.device_id;
  get diagnostics v_n = row_count;
  insert into cockpit_stats.etat values ('profil', v_a) on conflict (cle) do update set valeur = excluded.valeur;
  return v_n;
end $f$;

-- Courbes jour par jour, depuis les cumuls seulement.
create or replace function cockpit_stats.courbes(p_pays text, p_plateforme text, p_depuis date, p_jusqua date)
returns jsonb language sql stable security definer set search_path = '' set statement_timeout = '10s' as $f$
with x as (
  select jour, case when mesure = 'actifs' then 'actifs' else cle end serie, sum(appareils)::bigint n
  from cockpit_stats.cumul_jour
  where jour between p_depuis and p_jusqua and cockpit_stats.pays_ok(p_pays, pays)
    and (p_plateforme is null or plateforme = p_plateforme)
    and (mesure = 'actifs' or (mesure = 'evenement' and cle in
        ('scan_completed', 'paywall_shown', 'purchase_started', 'purchase_completed', 'recipe_opened', 'notification_opened')))
  group by 1, 2
  union all
  select cohorte, 'installs', sum(n)::bigint from cockpit_stats.cumul_cohorte
  where mesure = 'seg' and cle = 'tous' and sous = 'installs' and cohorte between p_depuis and p_jusqua
    and cockpit_stats.pays_ok(p_pays, pays) and (p_plateforme is null or plateforme = p_plateforme)
  group by 1)
select coalesce(jsonb_agg(jsonb_build_array(jour, serie, n) order by jour), '[]') from x;
$f$;

-- Le pays réel, celui du compte du store : seulement pour ce qui passe par un achat.
create or replace function cockpit_stats.pays_des_stores(p_plateforme text, p_depuis date, p_jusqua date)
returns jsonb language sql stable security definer set search_path = '' set statement_timeout = '10s' as $f$
with s as (
  select coalesce(country_code, '??') pays, type, period_type, cancel_reason, price_usd,
         coalesce(original_transaction_id, coalesce(user_id::text, app_user_id, rc_event_id) || coalesce(product_id, '')) abo,
         coalesce(transaction_id, rc_event_id) tx
  from public.store_events
  where environment = 'PRODUCTION' and (event_at at time zone 'Europe/Paris')::date between p_depuis and p_jusqua
    and (p_plateforme is null or store = case p_plateforme when 'ios' then 'APP_STORE' else 'PLAY_STORE' end)),
g as (
  select pays,
    count(distinct abo) filter (where type = 'INITIAL_PURCHASE' and period_type = 'TRIAL') essais,
    count(distinct abo) filter (where type = 'CANCELLATION' and period_type = 'TRIAL') essais_resilies,
    count(distinct tx) filter (where type in ('INITIAL_PURCHASE','RENEWAL','NON_RENEWING_PURCHASE') and period_type <> 'TRIAL' and price_usd > 0) paiements,
    coalesce(round(sum(price_usd) filter (where type in ('INITIAL_PURCHASE','RENEWAL','NON_RENEWING_PURCHASE') and period_type <> 'TRIAL'), 2), 0) usd,
    count(*) filter (where type = 'CANCELLATION' and (cancel_reason = 'CUSTOMER_SUPPORT' or price_usd < 0)) remboursements
  from s group by 1)
select coalesce(jsonb_agg(to_jsonb(g) order by essais + paiements desc), '[]') from g;
$f$;

revoke all on function cockpit_stats.completer_profil() from public, anon, authenticated;
revoke all on function cockpit_stats.courbes(text, text, date, date) from public, anon, authenticated;
revoke all on function cockpit_stats.pays_des_stores(text, date, date) from public, anon, authenticated;

create or replace function public.cockpit_stats_lire(
  quoi text, p_pays text default null, p_plateforme text default null,
  p_depuis date default current_date - 27, p_jusqua date default current_date + 1)
returns jsonb language sql stable security definer set search_path = '' as $f$
  select case quoi
    when 'tableau' then cockpit_stats.exporter(p_pays, p_plateforme, p_depuis, p_jusqua)
      || jsonb_build_object('remboursements', cockpit_stats.remboursements(p_pays, p_plateforme, p_depuis, p_jusqua),
                            'courrier', cockpit_stats.demandes_equipe(p_depuis),
                            'courbes', cockpit_stats.courbes(p_pays, p_plateforme, p_depuis, p_jusqua),
                            'stores', cockpit_stats.pays_des_stores(p_plateforme, p_depuis, p_jusqua))
    when 'series' then cockpit_stats.series(p_depuis)
    when 'sante' then cockpit_stats.sante()
  end
$f$;
revoke all on function public.cockpit_stats_lire(text, text, text, date, date) from public, anon, authenticated;
grant execute on function public.cockpit_stats_lire(text, text, text, date, date) to service_role;
