-- Cockpit, onglet « New data » : cumuls pré-calculés à partir de public.app_events.
-- Uniquement des objets NOUVEAUX. Rien d'existant n'est modifié. Retour arrière : cockpit_stats_retour.sql.
-- Aucun accès pour anon ni authenticated. La seule porte est public.cockpit_stats_lire, réservée à service_role.
--
-- Le brut (app_events) est purgé par la maintenance existante (90 jours, 14 jours pour tap_zone) : les tables
-- cumul_jour et cumul_cohorte ne sont jamais purgées et survivent. Les tables appareil* sont des intermédiaires
-- pseudonymes (device_id), gardées 100 jours : au-delà, les cumuls d'une cohorte sont figés.

create schema if not exists cockpit_stats;
revoke all on schema cockpit_stats from public, anon, authenticated;

create table if not exists cockpit_stats.etat (cle text primary key, valeur timestamptz not null);

create table if not exists cockpit_stats.appareil (
  device_id uuid primary key,
  install_at timestamptz,
  nouveau boolean not null default false,        -- première session vue : install datée avec certitude
  pays text, plateforme text, build integer, version text,
  variante text, restrictions text[], chemin text,
  ob_fini boolean not null default false,
  paywall_vu boolean not null default false,
  achat_lance boolean not null default false,
  achat_annule boolean not null default false,
  achat_echoue boolean not null default false,
  achat_reussi boolean not null default false,
  continue_gratuit boolean not null default false,
  notif_demande_at timestamptz, notif_statut text, notif_reponse_at timestamptz,
  user_id uuid,
  achat_at timestamptz,                          -- premier achat réussi vu par l'app
  essai_app boolean not null default false,
  vu_at timestamptz not null,
  touche_at timestamptz not null default now()
);
create index if not exists appareil_install on cockpit_stats.appareil (install_at);
create index if not exists appareil_user on cockpit_stats.appareil (user_id);

create table if not exists cockpit_stats.appareil_jour (
  device_id uuid not null, jour date not null, premiere timestamptz not null,
  secondes integer not null default 0,
  primary key (device_id, jour)
);

create table if not exists cockpit_stats.appareil_etape (
  device_id uuid not null, rang integer not null, etape text not null, vu_at timestamptz not null,
  primary key (device_id, rang, etape)
);

create table if not exists cockpit_stats.cumul_jour (
  jour date not null, pays text not null, plateforme text not null,
  mesure text not null, cle text not null, sous text not null,
  n bigint not null, appareils bigint not null, somme numeric not null default 0,
  primary key (jour, pays, plateforme, mesure, cle, sous)
);

create table if not exists cockpit_stats.cumul_cohorte (
  cohorte date not null, pays text not null, plateforme text not null,
  mesure text not null, cle text not null, sous text not null,
  n bigint not null, somme numeric not null default 0,
  primary key (cohorte, pays, plateforme, mesure, cle, sous)
);

alter table cockpit_stats.etat enable row level security;
alter table cockpit_stats.appareil enable row level security;
alter table cockpit_stats.appareil_jour enable row level security;
alter table cockpit_stats.appareil_etape enable row level security;
alter table cockpit_stats.cumul_jour enable row level security;
alter table cockpit_stats.cumul_cohorte enable row level security;
revoke all on all tables in schema cockpit_stats from public, anon, authenticated;

-- ───────────────────────── 1. Intégration incrémentale du brut ─────────────────────────
-- Lit seulement les événements reçus depuis le dernier passage (au plus p_heures à la fois).
create or replace function cockpit_stats.integrer(p_heures integer default 12) returns integer
language plpgsql security definer set search_path = '' as $f$
declare
  v_de timestamptz; v_a timestamptz; v_n integer := 0;
begin
  select valeur into v_de from cockpit_stats.etat where cle = 'brut';
  if v_de is null then
    select min(received_at) - interval '1 second' into v_de from public.app_events where not is_test;
    if v_de is null then return 0; end if;
  end if;
  v_a := least(now() - interval '2 minutes', v_de + make_interval(hours => p_heures));
  if v_a <= v_de then return 0; end if;

  drop table if exists pg_temp.lot;
  create temp table lot on commit drop as
    select received_at, ts, user_id, device_id, event, platform, app_version, build, country, props
    from public.app_events
    where received_at > v_de and received_at <= v_a and not is_test and device_id is not null;
  select count(*) into v_n from pg_temp.lot;

  insert into cockpit_stats.appareil as x (device_id, install_at, nouveau, pays, plateforme, build, version, variante,
      restrictions, ob_fini, paywall_vu, achat_lance, achat_annule, achat_echoue, achat_reussi, continue_gratuit,
      notif_demande_at, notif_statut, notif_reponse_at, user_id, achat_at, essai_app, vu_at, touche_at)
  select l.device_id,
    coalesce(
      min(ts) filter (where event = 'session_started' and props->>'is_first_session' = 'true'),
      min(ts - make_interval(days => (props->>'days_since_first_open')::int))
        filter (where event = 'session_started' and props->>'days_since_first_open' ~ '^\d{1,4}$')),
    coalesce(bool_or(event = 'session_started' and props->>'is_first_session' = 'true'), false),
    (array_agg(country order by ts desc) filter (where country is not null))[1],
    (array_agg(platform order by ts desc) filter (where platform is not null))[1],
    (array_agg(build order by ts) filter (where build is not null))[1],
    (array_agg(app_version order by ts) filter (where app_version is not null))[1],
    (array_agg(coalesce(props->>'paywall_variant', props->>'ctx_paywall_variant') order by ts)
      filter (where coalesce(props->>'paywall_variant', props->>'ctx_paywall_variant') is not null))[1],
    (select case when r.v is null then null else
        (select array_agg(distinct t) from unnest(string_to_array(r.v, ',')) t where t <> '') end
      from (select (array_agg(
          case when jsonb_typeof(m.props->'restrictions') = 'array'
               then (select string_agg(e, ',') from jsonb_array_elements_text(m.props->'restrictions') e)
               else m.props->>'restrictions' end order by m.ts desc)
          filter (where m.event in ('restrictions_set','onboarding_completed') and m.props ? 'restrictions'))[1] as v
        from pg_temp.lot m where m.device_id = l.device_id and m.event in ('restrictions_set','onboarding_completed')) r),
    bool_or(event = 'onboarding_completed'),
    bool_or(event = 'paywall_shown'),
    bool_or(event = 'purchase_started'),
    bool_or(event = 'purchase_cancelled'),
    bool_or(event = 'purchase_failed'),
    bool_or(event = 'purchase_completed'),
    bool_or(event = 'paywall_continued_free'),
    min(ts) filter (where event = 'notif_permission_asked'),
    (array_agg(props->>'status' order by ts desc) filter (where event = 'notif_permission_result'))[1],
    min(ts) filter (where event = 'notif_permission_result' and props->>'status' in ('granted','authorized','provisional')),
    (array_agg(user_id order by ts desc) filter (where user_id is not null))[1],
    min(ts) filter (where event = 'purchase_completed'),
    coalesce(bool_or(event = 'purchase_completed' and props->>'trial_days' ~ '^[1-9]'), false),
    max(ts), now()
  from pg_temp.lot l group by l.device_id
  on conflict (device_id) do update set
    install_at = case when x.nouveau then x.install_at when excluded.nouveau then excluded.install_at
                      else coalesce(x.install_at, excluded.install_at) end,
    nouveau = x.nouveau or excluded.nouveau,
    pays = coalesce(excluded.pays, x.pays), plateforme = coalesce(excluded.plateforme, x.plateforme),
    build = coalesce(x.build, excluded.build), version = coalesce(x.version, excluded.version),
    variante = coalesce(x.variante, excluded.variante),
    restrictions = coalesce(excluded.restrictions, x.restrictions),
    ob_fini = x.ob_fini or excluded.ob_fini, paywall_vu = x.paywall_vu or excluded.paywall_vu,
    achat_lance = x.achat_lance or excluded.achat_lance, achat_annule = x.achat_annule or excluded.achat_annule,
    achat_echoue = x.achat_echoue or excluded.achat_echoue, achat_reussi = x.achat_reussi or excluded.achat_reussi,
    continue_gratuit = x.continue_gratuit or excluded.continue_gratuit,
    notif_demande_at = least(x.notif_demande_at, excluded.notif_demande_at),
    notif_statut = coalesce(excluded.notif_statut, x.notif_statut),
    notif_reponse_at = least(x.notif_reponse_at, excluded.notif_reponse_at),
    user_id = coalesce(excluded.user_id, x.user_id),
    achat_at = least(x.achat_at, excluded.achat_at), essai_app = x.essai_app or excluded.essai_app,
    vu_at = greatest(x.vu_at, excluded.vu_at), touche_at = now();

  insert into cockpit_stats.appareil_jour as x (device_id, jour, premiere, secondes)
  select device_id, (ts at time zone 'Europe/Paris')::date, min(ts),
    coalesce(sum(least((props->>'seconds')::numeric, 3600)) filter (where event = 'screen_time' and props->>'seconds' ~ '^\d+(\.\d+)?$'), 0)::int
  from pg_temp.lot where ts > now() - interval '100 days' and ts < now() + interval '1 day'
  group by 1, 2
  on conflict (device_id, jour) do update set
    premiere = least(x.premiere, excluded.premiere), secondes = x.secondes + excluded.secondes;

  insert into cockpit_stats.appareil_etape as x (device_id, rang, etape, vu_at)
  select device_id, (props->>'step_index')::int, props->>'step_id', min(ts)
  from pg_temp.lot
  where event = 'onboarding_step_viewed' and props->>'step_index' ~ '^\d{1,3}$' and props->>'step_id' like 'g\_%'
  group by 1, 2, 3
  on conflict (device_id, rang, etape) do update set vu_at = least(x.vu_at, excluded.vu_at);

  update cockpit_stats.appareil a set chemin = case
      when exists (select 1 from cockpit_stats.appareil_etape e where e.device_id = a.device_id and e.etape = 'g_pWelcome') then 'grossesse'
      when exists (select 1 from cockpit_stats.appareil_etape e where e.device_id = a.device_id and e.etape = 'g_gWelcome') then 'general'
      else 'avant_choix' end
  where a.device_id in (select distinct device_id from pg_temp.lot where event = 'onboarding_step_viewed');

  -- jours dont les cumuls sont à refaire (le jour de l'événement, jamais plus vieux que 3 jours après coup)
  insert into cockpit_stats.etat (cle, valeur)
  select 'jour:' || j::text, now() from (
    select distinct (ts at time zone 'Europe/Paris')::date j from pg_temp.lot
    where ts > received_at - interval '3 days' and ts < received_at + interval '1 day') s
  on conflict (cle) do update set valeur = now();

  insert into cockpit_stats.etat values ('brut', v_a) on conflict (cle) do update set valeur = excluded.valeur;
  drop table pg_temp.lot;
  return v_n;
end $f$;

-- ───────────────────────── 2. Cumuls par jour d'événement ─────────────────────────
create or replace function cockpit_stats.cumuler_jour(p_jour date) returns void
language plpgsql security definer set search_path = '' as $f$
declare
  v_de timestamptz := (p_jour::timestamp at time zone 'Europe/Paris');
  v_a timestamptz := ((p_jour + 1)::timestamp at time zone 'Europe/Paris');
begin
  -- Un jour dont le brut a commencé à être purgé garde ses cumuls tels quels.
  if p_jour < current_date - 13 then return; end if;

  drop table if exists pg_temp.j;
  create temp table j on commit drop as
    select ts, device_id, session_id, event, screen, build, props,
           coalesce(country, '??') pays, coalesce(platform, '?') plateforme
    from public.app_events
    where received_at >= v_de and received_at < v_a + interval '3 days'
      and ts >= v_de and ts < v_a and not is_test;
  create index on pg_temp.j (event);

  delete from cockpit_stats.cumul_jour where jour = p_jour;

  insert into cockpit_stats.cumul_jour (jour, pays, plateforme, mesure, cle, sous, n, appareils, somme)
  select p_jour, pays, plateforme, mesure, left(coalesce(cle, '?'), 120), left(coalesce(sous, ''), 120),
         count(*), count(distinct device_id), coalesce(sum(val), 0)
  from (
    select pays, plateforme, device_id, 'actifs'::text mesure, 'tous'::text cle, ''::text sous, null::numeric val from pg_temp.j
    union all
    select pays, plateforme, device_id, 'evenement', event, '', null from pg_temp.j where event <> 'tap_zone'
    union all
    select pays, plateforme, device_id, 'ecran', coalesce(props->>'section', 'autre'),
           regexp_replace(coalesce(screen, '?'), '/[0-9a-f-]{8,}|/[0-9]+', '/:id', 'g'),
           case when props->>'seconds' ~ '^\d+(\.\d+)?$' then least((props->>'seconds')::numeric, 3600) end
      from pg_temp.j where event = 'screen_time'
    union all
    select pays, plateforme, device_id, 'sortie_rapide', coalesce(props->>'section', 'autre'), '', null
      from pg_temp.j where event = 'screen_time' and props->>'quick_exit' = 'true'
    union all
    select pays, plateforme, device_id, 'accueil', coalesce(props->>'card', props->>'step', props->>'tab', props->>'section'), event, null
      from pg_temp.j where event in ('home_card_tapped','home_progress_step_tapped','home_tab_changed','home_saved_item_tapped','home_contribution_tapped')
    union all
    select pays, plateforme, device_id, 'scan', coalesce(props->>'verdict', 'inconnu'), '', null from pg_temp.j where event = 'scan_completed'
    union all
    -- boutons : les éléments nommés (accueil, onboarding), puis les zones nommées à partir de la prochaine version
    select pays, plateforme, device_id, 'bouton', coalesce(nullif(props->>'label', ''), props->>'element'),
           coalesce(props->>'step', screen), null
      from pg_temp.j where event in ('ui_tap','onboarding_tap') and coalesce(nullif(props->>'label', ''), props->>'element') is not null
    union all
    select pays, plateforme, device_id, 'zone_nommee', props->>'label',
           regexp_replace(coalesce(screen, '?'), '/[0-9a-f-]{8,}|/[0-9]+', '/:id', 'g'), null
      from pg_temp.j where event = 'tap_zone' and coalesce(props->>'label', '') <> '' and props->>'tappable' is distinct from 'false'
    union all
    select pays, plateforme, device_id, 'a_cote',
           regexp_replace(coalesce(screen, '?'), '/[0-9a-f-]{8,}|/[0-9]+', '/:id', 'g'), coalesce(props->>'label', ''), null
      from pg_temp.j where event = 'tap_zone' and props->>'tappable' = 'false'
    union all
    select pays, plateforme, device_id, 'taps', regexp_replace(coalesce(screen, '?'), '/[0-9a-f-]{8,}|/[0-9]+', '/:id', 'g'), '', null
      from pg_temp.j where event = 'tap_zone'
    union all
    select pays, plateforme, device_id, 'paywall_source', props->>'source', coalesce(build::text, ''), null
      from pg_temp.j where event = 'paywall_shown'
    union all
    select pays, plateforme, device_id, 'paywall_sortie', coalesce(props->>'plan_selected', '?'), '',
           case when props->>'seconds_on_paywall' ~ '^\d+(\.\d+)?$' then least((props->>'seconds_on_paywall')::numeric, 3600) end
      from pg_temp.j where event = 'paywall_exit'
    union all
    select pays, plateforme, device_id, 'paywall_etape',
           coalesce(props->>'design', '?') || ' · ' || coalesce(props->>'entry', '?'),
           coalesce(props->>'step', '?') || '|' || coalesce(props->>'exit', '?'),
           case when props->>'ms' ~ '^\d+(\.\d+)?$' then least((props->>'ms')::numeric, 3600000) end
      from pg_temp.j where event = 'paywall_step'
    union all
    select pays, plateforme, device_id, 'achat', event,
           case when event in ('purchase_cancelled','purchase_failed') then coalesce(props->>'error_readable', props->>'reason', '?')
                else coalesce(props->>'package_type', '?') end, null
      from pg_temp.j where event in ('purchase_started','purchase_cancelled','purchase_failed','purchase_completed')
    union all
    select pays, plateforme, device_id, 'relance', event, '', null from pg_temp.j
      where event like 'winback\_%' or event like 'quiz\_winback%'
    union all
    select pays, plateforme, device_id, 'permission', coalesce(props->>'endroit', ''), coalesce(props->>'status', 'demandee'), null
      from pg_temp.j where event in ('notif_permission_asked','notif_permission_result')
    union all
    select pays, plateforme, device_id, 'session', 'fin', '',
           case when props->>'duration_s' ~ '^\d+(\.\d+)?$' then least((props->>'duration_s')::numeric, 14400) end
      from pg_temp.j where event = 'session_summary'
    union all
    -- notifications ouvertes : le temps d'écran passé ensuite dans la même session, et l'achat dans la session
    select o.pays, o.plateforme, o.device_id, 'notif_ouverte', coalesce(o.props->>'type', '?'), coalesce(o.props->>'source', ''),
           (select coalesce(sum(least((s.props->>'seconds')::numeric, 3600)), 0) from pg_temp.j s
             where s.event = 'screen_time' and s.session_id = o.session_id and s.ts >= o.ts and s.props->>'seconds' ~ '^\d+(\.\d+)?$')
      from pg_temp.j o where o.event = 'notification_opened'
    union all
    select o.pays, o.plateforme, o.device_id, 'notif_achat', coalesce(o.props->>'type', '?'), '', null
      from pg_temp.j o where o.event = 'notification_opened' and exists (
        select 1 from pg_temp.j a where a.event = 'purchase_completed' and a.device_id = o.device_id and a.ts >= o.ts)
    union all
    -- notifications locales réellement affichées : la seule preuve de réception que l'app remonte
    select pays, plateforme, device_id, 'locale_affichee', 'appareils_avec_notif_affichee', '', null
      from pg_temp.j where event = 'notif_health' and coalesce(props->>'shown_ids', '') <> ''
  ) s
  group by 1, 2, 3, 4, 5, 6;
  drop table pg_temp.j;
end $f$;

-- ───────────────────────── 3. Cumuls par cohorte d'installation ─────────────────────────
create or replace function cockpit_stats.cumuler_cohortes(p_depuis date) returns void
language plpgsql security definer set search_path = '' as $f$
declare
  v_depuis date := greatest(p_depuis, current_date - 95);
  v_auj date := (now() at time zone 'Europe/Paris')::date;
begin
  drop table if exists pg_temp.c;
  create temp table c on commit drop as
    select a.*, (a.install_at at time zone 'Europe/Paris')::date cohorte,
           coalesce(a.pays, '??') p, coalesce(a.plateforme, '?') pf
    from cockpit_stats.appareil a
    -- uniquement les installs dont la première session a été vue : les anciennes fausseraient tous les taux
    where a.nouveau and a.install_at >= (v_depuis::timestamp at time zone 'Europe/Paris');
  create index on pg_temp.c (device_id);

  -- Achats vus par les stores, rattachés à un appareil. Les achats anonymes de RevenueCat ne portent presque jamais
  -- le compte : à défaut, on prend l'appareil dont l'app a signalé un achat réussi à moins de 3 minutes, sur la même
  -- plateforme (le plus proche).
  drop table if exists pg_temp.abo;
  create temp table abo on commit drop as
  with t as (
    select coalesce(original_transaction_id, coalesce(user_id::text, app_user_id, rc_event_id) || coalesce(product_id, '')) id,
      (array_agg(user_id) filter (where user_id is not null))[1] uid, min(coalesce(purchased_at, event_at)) debut,
      case max(store) when 'APP_STORE' then 'ios' when 'PLAY_STORE' then 'android' end pf,
      coalesce(bool_or(period_type = 'TRIAL' and type = 'INITIAL_PURCHASE'), false) essai,
      coalesce(bool_or(period_type = 'TRIAL' and type = 'INITIAL_PURCHASE' and expiration_at < now() - interval '1 day'), false) essai_mur,
      coalesce(bool_or(type in ('INITIAL_PURCHASE','RENEWAL','NON_RENEWING_PURCHASE') and period_type <> 'TRIAL' and coalesce(price_usd, 0) > 0), false) paye,
      coalesce(sum(price_usd) filter (where type in ('INITIAL_PURCHASE','RENEWAL','NON_RENEWING_PURCHASE') and period_type <> 'TRIAL'), 0) usd
    from public.store_events where environment = 'PRODUCTION' group by 1),
  r as (
    select t.*, coalesce(
      (select c.device_id from pg_temp.c c where t.uid is not null and c.user_id = t.uid limit 1),
      (select c.device_id from pg_temp.c c where c.achat_at between t.debut - interval '3 minutes' and t.debut + interval '3 minutes'
         and c.plateforme = t.pf order by abs(extract(epoch from c.achat_at - t.debut)) limit 1)) device_id
    from t)
  select device_id, bool_or(essai) essai, bool_or(essai_mur) essai_mur, bool_or(paye) paye,
         bool_or(essai_mur and paye) mur_paye, sum(usd) usd
  from r where device_id is not null group by 1;

  drop table if exists pg_temp.seg;
  create temp table seg on commit drop as
    select device_id, 'tous'::text s from pg_temp.c
    union all select device_id, 'variante:' || coalesce(variante, 'inconnue') from pg_temp.c
    union all select device_id, 'chemin:' || coalesce(chemin, 'avant_choix') from pg_temp.c
    union all select device_id, 'version:' || coalesce(version, '?') || ' (' || coalesce(build::text, '?') || ')' from pg_temp.c
    union all select device_id, 'restriction:' || r from pg_temp.c, unnest(coalesce(restrictions, array['aucune'])) r;
  -- croisements (cockpit_stats_v3.sql ajoute les colonnes de profil)
  insert into pg_temp.seg
    select device_id, 'plateforme:' || pf from pg_temp.c
    union all select device_id, 'source:' || coalesce(source, 'non répondu') from pg_temp.c
    union all select device_id, 'lien:' || lien from pg_temp.c where lien is not null
    union all select device_id, 'pourqui:' || coalesce(pour_qui, 'non répondu') from pg_temp.c
    union all select device_id, 'croise:' || coalesce(variante, 'inconnue') || '|' || pf from pg_temp.c;
  create index on pg_temp.seg (device_id);

  delete from cockpit_stats.cumul_cohorte where cohorte >= v_depuis;

  -- entonnoir complet par segment
  insert into cockpit_stats.cumul_cohorte (cohorte, pays, plateforme, mesure, cle, sous, n, somme)
  select c.cohorte, c.p, c.pf, 'seg', s.s, i.k, count(*) filter (where i.oui), coalesce(sum(i.v) filter (where i.oui), 0)
  from pg_temp.c c
  join pg_temp.seg s using (device_id)
  left join pg_temp.abo b on b.device_id = c.device_id
  cross join lateral (values
    ('installs', true, 0::numeric),
    ('onboarding_fini', c.ob_fini, 0),
    ('paywall_vu', c.paywall_vu, 0),
    ('achat_lance', c.achat_lance, 0),
    ('achat_annule', c.achat_annule, 0),
    ('achat_echoue', c.achat_echoue, 0),
    ('achat_reussi', c.achat_reussi, 0),
    ('continue_gratuit', c.continue_gratuit, 0),
    ('essai', c.essai_app or coalesce(b.essai, false), 0),
    ('achat_rattache_au_store', b.device_id is not null, 0),
    ('essai_arrive_a_terme', coalesce(b.essai_mur, false), 0),
    ('payant_apres_essai_termine', coalesce(b.mur_paye, false), 0),
    ('payant', coalesce(b.paye, false), 0),
    ('revenu_usd', coalesce(b.usd, 0) > 0, coalesce(b.usd, 0))
  ) i(k, oui, v)
  group by 1, 2, 3, 5, 6;

  -- étapes de l'onboarding : atteintes, passées à la suivante, secondes passées (plafonnées à 10 min)
  insert into cockpit_stats.cumul_cohorte (cohorte, pays, plateforme, mesure, cle, sous, n, somme)
  select c.cohorte, c.p, c.pf, 'etape', coalesce(c.chemin, 'avant_choix'),
         lpad(e.rang::text, 3, '0') || '|' || e.etape, count(*), 0
  from pg_temp.c c join cockpit_stats.appareil_etape e using (device_id)
  group by 1, 2, 3, 5, 6;

  insert into cockpit_stats.cumul_cohorte (cohorte, pays, plateforme, mesure, cle, sous, n, somme)
  select c.cohorte, c.p, c.pf, 'etape_duree', coalesce(c.chemin, 'avant_choix'),
         lpad(e.rang::text, 3, '0') || '|' || e.etape, count(*),
         sum(least(extract(epoch from e.suivant - e.vu_at), 600))
  from pg_temp.c c join (
    select device_id, rang, etape, vu_at, lead(vu_at) over (partition by device_id order by rang, vu_at) suivant
    from cockpit_stats.appareil_etape where device_id in (select device_id from pg_temp.c)) e using (device_id)
  where e.suivant is not null and e.suivant >= e.vu_at
  group by 1, 2, 3, 5, 6;

  -- retour jour par jour (J1 à J30), seulement quand le jour est entièrement passé
  insert into cockpit_stats.cumul_cohorte (cohorte, pays, plateforme, mesure, cle, sous, n, somme)
  select c.cohorte, c.p, c.pf, 'retour', s.s, lpad(g.n::text, 2, '0'),
         count(aj.device_id), coalesce(sum(aj.secondes), 0)
  from pg_temp.c c
  join pg_temp.seg s using (device_id)
  cross join generate_series(0, 30) g(n)
  left join cockpit_stats.appareil_jour aj on aj.device_id = c.device_id and aj.jour = c.cohorte + g.n
  where c.cohorte + g.n < v_auj and s.s not like 'version:%'
  group by 1, 2, 3, 5, 6;

  -- notifications : de la demande au premier envoi, chaque marche
  insert into cockpit_stats.cumul_cohorte (cohorte, pays, plateforme, mesure, cle, sous, n, somme)
  select c.cohorte, c.p, c.pf, 'notif', 'chemin_envoi', i.k, count(*) filter (where i.oui), coalesce(sum(i.v) filter (where i.oui), 0)
  from pg_temp.c c
  cross join lateral (
    select
      exists (select 1 from public.push_devices d where d.user_id = c.user_id) jeton,
      exists (select 1 from public.push_devices d where d.user_id = c.user_id and d.enabled and d.invalid_at is null) jeton_valide,
      exists (select 1 from public.push_log l where l.user_id = c.user_id) tentative,
      exists (select 1 from public.push_log l where l.user_id = c.user_id and l.status = 'accepted') envoyee,
      exists (select 1 from public.push_log l where l.user_id = c.user_id and l.opened_at is not null) ouverte
  ) q
  cross join lateral (select c.notif_statut in ('granted','authorized','provisional') oui) a
  cross join lateral (values
    ('0_installs', true, 0::numeric),
    ('1_demandee', c.notif_demande_at is not null, 0),
    ('2_acceptee', coalesce(a.oui, false), coalesce(greatest(extract(epoch from c.notif_reponse_at - c.install_at), 0), 0)),
    ('3_refusee', c.notif_statut = 'denied', 0),
    ('4_compte_connu', coalesce(a.oui, false) and c.user_id is not null, 0),
    ('5_jeton_enregistre', coalesce(a.oui, false) and q.jeton, 0),
    ('6_jeton_valide', coalesce(a.oui, false) and q.jeton_valide, 0),
    ('7_envoi_tente', coalesce(a.oui, false) and q.tentative, 0),
    ('8_acceptee_par_apple_google', coalesce(a.oui, false) and q.envoyee, 0),
    ('9_ouverte', coalesce(a.oui, false) and q.ouverte, 0)
  ) i(k, oui, v)
  group by 1, 2, 3, 6;

  drop table pg_temp.c; drop table pg_temp.abo; drop table pg_temp.seg;
end $f$;

-- ───────────────────────── Le passage horaire ─────────────────────────
create or replace function cockpit_stats.rafraichir() returns jsonb
language plpgsql security definer set search_path = '' set statement_timeout = '120s' as $f$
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
end $f$;

revoke all on function cockpit_stats.integrer(integer) from public, anon, authenticated;
revoke all on function cockpit_stats.cumuler_jour(date) from public, anon, authenticated;
revoke all on function cockpit_stats.cumuler_cohortes(date) from public, anon, authenticated;
revoke all on function cockpit_stats.rafraichir() from public, anon, authenticated;

-- ───────────────────────── La lecture ─────────────────────────
-- Ne lit que les cumuls, plus deux petites tables jamais purgées (store_events, push_log).
-- p_pays : null = tous, 'FR', 'US', 'CH', 'BE' ou 'autres'. p_plateforme : null, 'ios' ou 'android'.
create or replace function cockpit_stats.pays_ok(p_pays text, v text) returns boolean
language sql immutable set search_path = '' as $f$
  select p_pays is null or case when p_pays = 'autres' then v not in ('FR','US','CH','BE') else v = p_pays end
$f$;

create or replace function cockpit_stats.exporter(p_pays text, p_plateforme text, p_depuis date, p_jusqua date)
returns jsonb language sql stable security definer set search_path = '' set statement_timeout = '15s' set enable_nestloop = off as $f$
with
cj as (
  select * from cockpit_stats.cumul_jour
  where jour between p_depuis and p_jusqua and cockpit_stats.pays_ok(p_pays, pays)
    and (p_plateforme is null or plateforme = p_plateforme)),
cc as (
  select * from cockpit_stats.cumul_cohorte
  where cohorte between p_depuis and p_jusqua and cockpit_stats.pays_ok(p_pays, pays)
    and (p_plateforme is null or plateforme = p_plateforme)),
jours as (
  select mesure, cle, sous, sum(n)::bigint n, sum(appareils)::bigint appareils, round(sum(somme)) somme
  from cj group by 1, 2, 3),
-- les restrictions sont des données de santé : toute case de moins de 5 personnes disparaît
seg as (
  select cle, sous, sum(n)::bigint n, round(sum(somme), 2) somme from cc where mesure = 'seg' group by 1, 2),
seg_ok as (
  select cle, sous, n, somme from (
    select s.*, max(n) filter (where sous = 'installs') over (partition by cle) base from seg s) s
  where cle not like 'restriction:%' or (base >= 5 and (n >= 5 or n = 0))),
-- base d'un jour de retour : les installs des cohortes pour qui ce jour est passé
base_i as (
  select cle, cohorte, pays, plateforme, n from cc where mesure = 'seg' and sous = 'installs'),
retour as (
  select r.cle, r.sous, sum(r.n)::bigint n, coalesce(sum(i.n), 0)::bigint base, sum(r.somme)::bigint secondes
  from cc r join base_i i using (cle, cohorte, pays, plateforme)
  where r.mesure = 'retour' group by 1, 2),
cohortes as (
  select r.cohorte, r.sous, sum(r.n)::bigint n, sum(i.n)::bigint base
  from cc r join base_i i using (cle, cohorte, pays, plateforme)
  where r.mesure = 'retour' and r.cle = 'tous' group by 1, 2),
-- abonnements : un par transaction d'origine, production seulement
ab as (
  select coalesce(original_transaction_id, user_id::text || coalesce(product_id, ''), rc_event_id) id,
    min(event_at) debut, max(store) magasin, max(country_code) pays,
    coalesce(bool_or(period_type = 'TRIAL' and type = 'INITIAL_PURCHASE'), false) essai,
    max(expiration_at) filter (where period_type = 'TRIAL') fin_essai,
    count(distinct coalesce(transaction_id, rc_event_id)) filter (where type in ('INITIAL_PURCHASE','RENEWAL','NON_RENEWING_PURCHASE')
       and period_type <> 'TRIAL' and coalesce(price_usd, 0) > 0) paiements,
    coalesce(sum(price_usd) filter (where type in ('INITIAL_PURCHASE','RENEWAL','NON_RENEWING_PURCHASE') and period_type <> 'TRIAL'), 0) usd,
    min(event_at) filter (where type = 'CANCELLATION') resilie_at,
    coalesce(bool_or(type = 'CANCELLATION' and period_type = 'TRIAL'), false) resilie_essai,
    coalesce(bool_or(type = 'CANCELLATION' and (cancel_reason = 'CUSTOMER_SUPPORT' or coalesce(price_usd, 0) < 0)), false) rembourse,
    coalesce(bool_or(type = 'EXPIRATION'), false) expire
  from public.store_events where environment = 'PRODUCTION' group by 1),
-- seuls les abonnements dont le début a été vu comptent : un renouvellement isolé n'a pas d'histoire
abf as (
  select ab.* from ab where (debut at time zone 'Europe/Paris')::date between p_depuis and p_jusqua
    and (essai or exists (select 1 from public.store_events s where s.environment = 'PRODUCTION'
          and s.type = 'INITIAL_PURCHASE' and coalesce(s.original_transaction_id, s.user_id::text || coalesce(s.product_id, ''), s.rc_event_id) = ab.id))
    and cockpit_stats.pays_ok(p_pays, coalesce(pays, '??'))
    and (p_plateforme is null or magasin = case p_plateforme when 'ios' then 'APP_STORE' else 'PLAY_STORE' end)),
pl as (
  select l.template_key, l.status, l.opened_at, l.user_id, l.error
  from public.push_log l
  where l.created_at >= (p_depuis::timestamp at time zone 'Europe/Paris')
    and l.created_at < ((p_jusqua + 1)::timestamp at time zone 'Europe/Paris')
    and l.status <> 'dry_run' and l.template_key <> 'test_diagnostic'
    and (p_plateforme is null or exists (select 1 from public.push_devices d where d.id = l.device_id and d.platform = p_plateforme))),
push as (
  select template_key, count(distinct user_id) destinataires,
    count(*) filter (where status = 'accepted') envoyees,
    count(*) filter (where status = 'failed') echecs,
    count(*) filter (where status = 'failed' and error like 'UNREGISTERED%') desinstalles,
    count(*) filter (where status = 'skipped_no_device') sans_appareil,
    count(*) filter (where opened_at is not null) ouvertes,
    count(*) filter (where opened_at is not null and exists (
      select 1 from public.store_events s where s.user_id = pl.user_id and s.environment = 'PRODUCTION'
        and s.type = 'INITIAL_PURCHASE' and s.event_at between pl.opened_at and pl.opened_at + interval '24 hours')) achats_24h
  from pl group by 1),
offres as (
  select coalesce(variant, 'sans variante') variante, count(shown_at) montrees, count(notified_at) notifiees,
    count(opened_at) ouvertes, count(purchased_at) achetees, count(dismissed_at) refusees
  from public.winback_offers
  where (coalesce(shown_at, notified_at) at time zone 'Europe/Paris')::date between p_depuis and p_jusqua group by 1)
select jsonb_build_object(
  'calcul', (select valeur from cockpit_stats.etat where cle = 'calcul'),
  'brut_jusqua', (select valeur from cockpit_stats.etat where cle = 'brut'),
  'debut_mesures', (select min(jour) from cockpit_stats.cumul_jour),
  'debut_stores', (select min(event_at) from public.store_events),
  'pays', (select coalesce(jsonb_object_agg(pays, n), '{}') from (
      select pays, sum(n)::bigint n from cockpit_stats.cumul_cohorte
      where mesure = 'seg' and cle = 'tous' and sous = 'installs' and cohorte between p_depuis and p_jusqua group by 1) x),
  'jours', (select coalesce(jsonb_agg(jsonb_build_array(mesure, cle, sous, n, appareils, somme)), '[]') from jours),
  'segments', (select coalesce(jsonb_agg(jsonb_build_array(cle, sous, n, somme)), '[]') from seg_ok),
  'etapes', (select coalesce(jsonb_agg(jsonb_build_array(cle, sous, mesure, n, s)), '[]') from (
      select cle, sous, mesure, sum(n)::bigint n, round(sum(somme)) s from cc where mesure in ('etape','etape_duree') group by 1, 2, 3) x),
  'retour', (select coalesce(jsonb_agg(jsonb_build_array(cle, sous, n, base, secondes)), '[]') from retour
      where cle not like 'restriction:%' or (base >= 5 and (n >= 5 or n = 0))),
  'cohortes', (select coalesce(jsonb_agg(jsonb_build_array(cohorte, sous, n, base)), '[]') from cohortes),
  'notif_chemin', (select coalesce(jsonb_object_agg(sous, jsonb_build_array(n, s)), '{}') from (
      select sous, sum(n)::bigint n, round(sum(somme)) s from cc where mesure = 'notif' group by 1) x),
  'push', (select coalesce(jsonb_agg(to_jsonb(push) order by envoyees desc), '[]') from push),
  'offres', (select coalesce(jsonb_agg(to_jsonb(offres)), '[]') from offres),
  'abonnements', (select jsonb_build_object(
      'total', count(*),
      'essais', count(*) filter (where essai),
      'essais_a_terme', count(*) filter (where essai and fin_essai < now() - interval '1 day'),
      'essais_en_cours', count(*) filter (where essai and paiements = 0 and not coalesce(fin_essai < now() - interval '1 day', false)),
      'essais_payants', count(*) filter (where essai and fin_essai < now() - interval '1 day' and paiements > 0),
      'essais_resilies', count(*) filter (where essai and resilie_essai),
      'directs', count(*) filter (where not essai and paiements > 0),
      'paiements_1', count(*) filter (where paiements >= 1),
      'paiements_2', count(*) filter (where paiements >= 2),
      'paiements_3', count(*) filter (where paiements >= 3),
      'paiements_4', count(*) filter (where paiements >= 4),
      'payants_resilies', count(*) filter (where paiements > 0 and resilie_at is not null),
      'rembourses', count(*) filter (where rembourse),
      'expires', count(*) filter (where expire),
      'usd', coalesce(round(sum(usd), 2), 0),
      'resiliation_heures', (select coalesce(jsonb_object_agg(b, n), '{}') from (
          select case when h < 1 then '0' when h < 24 then '1' when h < 48 then '2'
                      when h < 72 then '3' when h < 168 then '4' else '5' end b, count(*) n
          from (select extract(epoch from resilie_at - debut) / 3600 h from abf where resilie_at is not null) y group by 1) z)
    ) from abf));
$f$;

-- Les chiffres du jour pour le reste de Cockpit : actifs, installs, essais, et les achats pour le fil (sans identité).
create or replace function cockpit_stats.series(p_depuis date) returns jsonb
language sql stable security definer set search_path = '' set statement_timeout = '15s' as $f$
with p as (select (now() at time zone 'Europe/Paris')::date auj),
a as (
  select aj.jour, coalesce(ap.plateforme, '?') pf, count(*) actifs,
    count(*) filter (where ap.nouveau and (ap.install_at at time zone 'Europe/Paris')::date = aj.jour) installs,
    count(*) filter (where aj.premiere <= now() - make_interval(days => p.auj - aj.jour)) actifs_a_cette_heure,
    count(*) filter (where ap.nouveau and (ap.install_at at time zone 'Europe/Paris')::date = aj.jour
       and ap.install_at <= now() - make_interval(days => p.auj - aj.jour)) installs_a_cette_heure
  from p, cockpit_stats.appareil_jour aj join cockpit_stats.appareil ap using (device_id)
  where aj.jour >= p_depuis group by 1, 2),
e as (
  select (event_at at time zone 'Europe/Paris')::date jour,
         case store when 'APP_STORE' then 'ios' when 'PLAY_STORE' then 'android' else '?' end pf,
         count(*) essais,
         count(*) filter (where event_at <= now() - make_interval(days => p.auj - (event_at at time zone 'Europe/Paris')::date)) essais_a_cette_heure
  from p, public.store_events where environment = 'PRODUCTION' and type = 'INITIAL_PURCHASE' and period_type = 'TRIAL'
  group by 1, 2)
select jsonb_build_object(
  'calcul', (select valeur from cockpit_stats.etat where cle = 'calcul'),
  'jours', (select coalesce(jsonb_agg(to_jsonb(a)), '[]') from a),
  'essais', (select coalesce(jsonb_agg(to_jsonb(e)), '[]') from e where jour >= p_depuis),
  'achats', (select coalesce(jsonb_agg(to_jsonb(f)), '[]') from (
      select md5(rc_event_id) id, event_at, type, period_type, product_id, price_local, currency, country_code
      from public.store_events
      where environment = 'PRODUCTION' and type in ('INITIAL_PURCHASE','RENEWAL') and event_at > now() - interval '3 days'
      order by event_at desc limit 200) f));
$f$;

revoke all on function cockpit_stats.pays_ok(text, text) from public, anon, authenticated;
revoke all on function cockpit_stats.exporter(text, text, date, date) from public, anon, authenticated;
revoke all on function cockpit_stats.series(date) from public, anon, authenticated;

-- La seule porte vers l'extérieur (PostgREST ne sert que le schéma public) : réservée à la clé service_role.
create or replace function public.cockpit_stats_lire(
  quoi text, p_pays text default null, p_plateforme text default null,
  p_depuis date default current_date - 27, p_jusqua date default current_date + 1)
returns jsonb language sql stable security definer set search_path = '' as $f$
  select case quoi
    when 'tableau' then cockpit_stats.exporter(p_pays, p_plateforme, p_depuis, p_jusqua)
    when 'series' then cockpit_stats.series(p_depuis)
  end
$f$;
revoke all on function public.cockpit_stats_lire(text, text, text, date, date) from public, anon, authenticated;
grant execute on function public.cockpit_stats_lire(text, text, text, date, date) to service_role;
