-- Cockpit : remboursements et résiliations, demandes envoyées à l'équipe par jour, mesures des alertes.
-- S'applique après cockpit_stats.sql. Fonctions nouvelles uniquement (plus la porte public.cockpit_stats_lire, qui est
-- à Cockpit). Lecture seule sur les tables existantes. Retour arrière : cockpit_stats_retour.sql (le schéma entier).

create or replace function cockpit_stats.remboursements(p_pays text, p_plateforme text, p_depuis date, p_jusqua date)
returns jsonb language sql stable security definer set search_path = '' set statement_timeout = '15s' as $f$
with s as (
  select type, cancel_reason, period_type, store, coalesce(country_code, '??') pays, coalesce(product_id, '?') offre,
         price_usd, event_at, purchased_at, transaction_id, rc_event_id,
         coalesce(original_transaction_id, coalesce(user_id::text, app_user_id, rc_event_id) || coalesce(product_id, '')) abo
  from public.store_events where environment = 'PRODUCTION'),
debuts as (select abo, min(coalesce(purchased_at, event_at)) debut from s group by 1),
p as (
  select s.*, d.debut from s join debuts d using (abo)
  where (event_at at time zone 'Europe/Paris')::date between p_depuis and p_jusqua
    and cockpit_stats.pays_ok(p_pays, pays)
    and (p_plateforme is null or store = case p_plateforme when 'ios' then 'APP_STORE' else 'PLAY_STORE' end)),
e as (
  select case when type = 'CANCELLATION' and (cancel_reason = 'CUSTOMER_SUPPORT' or coalesce(price_usd, 0) < 0) then 'remboursement'
              when type = 'CANCELLATION' then 'resiliation'
              when type = 'EXPIRATION' then 'expiration'
              else 'paiement_refuse' end cat,
         store, pays, offre, coalesce(cancel_reason, 'NON_PRECISEE') raison,
         case when period_type = 'TRIAL' then 'essai' else 'payant' end periode,
         greatest(-coalesce(price_usd, 0), 0) rendu,
         extract(epoch from event_at - case when type = 'CANCELLATION' and coalesce(price_usd, 0) < 0
                                            then coalesce(purchased_at, debut) else debut end) / 3600 h
  from p where type in ('CANCELLATION', 'EXPIRATION', 'BILLING_ISSUE')),
d as (
  select cat, x.dim, x.cle, count(*) n, round(sum(rendu), 2) usd
  from e cross join lateral (values
    ('tous', 'tous'), ('store', store), ('pays', pays), ('offre', offre), ('raison', raison), ('periode', periode),
    ('delai', case when h < 1 then '0' when h < 24 then '1' when h < 48 then '2' when h < 72 then '3' when h < 168 then '4' else '5' end)
  ) x(dim, cle)
  group by 1, 2, 3),
payes as (
  select count(distinct coalesce(transaction_id, rc_event_id)) n, coalesce(round(sum(price_usd), 2), 0) usd
  from p where type in ('INITIAL_PURCHASE', 'RENEWAL', 'NON_RENEWING_PURCHASE') and period_type <> 'TRIAL' and price_usd > 0)
select jsonb_build_object(
  'lignes', (select coalesce(jsonb_agg(jsonb_build_array(cat, dim, cle, n, usd)), '[]') from d),
  'paiements', (select n from payes), 'encaisse_usd', (select usd from payes),
  'abonnements', (select count(distinct abo) from p where type = 'INITIAL_PURCHASE'),
  'demandes_apple', (select count(*) from public.store_events where type = 'CONSUMPTION_REQUEST'),
  'depuis', (select min(event_at) from public.store_events));
$f$;

-- Un mail part à l'équipe pour chaque ligne de ces tables (déclencheurs notify-team) : on ne compte que des lignes.
create or replace function cockpit_stats.demandes_equipe(p_depuis date) returns jsonb
language sql stable security definer set search_path = '' set statement_timeout = '10s' as $f$
with t as (
  select 'reports' source, created_at from public.reports
  union all select 'product_submissions', created_at from public.product_submissions
  union all select 'recipe_reports', created_at from public.recipe_reports
  union all select 'health_pro_requests', created_at from public.health_pro_requests
  union all select 'engagement_prize_claims', created_at from public.engagement_prize_claims
  union all select 'restaurant_photo_submissions', created_at from public.restaurant_photo_submissions
  union all select 'recipe_share_submissions', created_at from public.recipe_share_submissions),
j as (
  select (created_at at time zone 'Europe/Paris')::date jour, source, count(*) n
  from t where created_at >= (p_depuis::timestamp at time zone 'Europe/Paris') group by 1, 2)
select jsonb_build_object(
  'jours', (select coalesce(jsonb_agg(jsonb_build_array(jour, source, n) order by jour), '[]') from j),
  'envois_suivis', (select jsonb_build_object('depuis', min(created_at),
      'envoyes', count(*) filter (where status = 'sent'), 'autres', count(*) filter (where status <> 'sent'))
    from public.mail_journal));
$f$;

-- Les faits que Cockpit compare à ses seuils. Rien de lourd : le stockage vient du relevé de usage-watch (deux fois
-- par jour), pas d'un parcours de storage.objects.
create or replace function cockpit_stats.sante() returns jsonb
language sql stable security definer set search_path = '' set statement_timeout = '15s' as $f$
with nettoie as (select 1),
cron_ko as (
  select j.jobname fonction, count(*) n, max(d.start_time) dernier, min(d.start_time) premier,
    (array_agg(left(d.return_message, 200) order by d.start_time desc))[1] message
  from cron.job j join cron.job_run_details d using (jobid)
  where d.start_time > now() - interval '24 hours' and d.status = 'failed'
    and d.start_time > coalesce((select max(o.start_time) from cron.job_run_details o
          where o.jobid = j.jobid and o.status = 'succeeded' and o.start_time > now() - interval '24 hours'), '-infinity')
  group by 1),
brut as (
  select 'ai-product-lookup (recherche IA de produits)' fonction, updated_at at,
         case when status = 'error' then coalesce(error_note, 'erreur sans message') end err
  from public.ai_product_lookups where updated_at > now() - interval '24 hours'
  union all
  select 'recipe-share-analyze (analyse de recettes)', created_at, case when not ok then coalesce(error, 'erreur sans message') end
  from public.recipe_analysis_usage where created_at > now() - interval '24 hours'
  union all
  select 'push-send (notifications)', created_at,
         case when status = 'failed' and coalesce(error, '') not like 'UNREGISTERED%' then coalesce(error, 'échec') end
  from public.push_log where created_at > now() - interval '24 hours'
  union all
  select 'push-queue (file de notifications)', created_at, case when status = 'error' and error <> 'no_delivery' then error end
  from public.push_queue where created_at > now() - interval '24 hours'
  union all
  select 'appels des tâches planifiées (pg_net)', created,
         case when status_code >= 400 then 'HTTP ' || status_code end
  from net._http_response where created > now() - interval '24 hours'),
propre as (
  select fonction, at, left(regexp_replace(regexp_replace(err, '[^ @]+@[^ @]+', '(adresse)', 'g'), '[0-9]{7,}|[0-9a-f-]{20,}', '…', 'g'), 220) err
  from brut),
fonctions as (
  select fonction, count(*) total, count(err) erreurs,
    count(err) filter (where at > now() - interval '1 hour') erreurs_1h,
    min(at) filter (where err is not null) premier, max(at) filter (where err is not null) dernier,
    max(at) filter (where err is null) dernier_succes,
    mode() within group (order by err) filter (where err is not null) message
  from propre group by 1)
select jsonb_build_object(
  'base_mo', pg_database_size(current_database()) / 1048576,
  'base_hier_mo', (select db_mb from public.ops_health_log where day < current_date order by day desc limit 1),
  'cache_pct', (select round(100.0 * blks_hit / nullif(blks_hit + blks_read, 0), 2) from pg_stat_database where datname = current_database()),
  'connexions', (select count(*) from pg_stat_activity),
  'connexions_max', current_setting('max_connections')::int,
  'usage', (select jsonb_build_object('releve', created_at, 'stockage_octets', metrics->'storage_bytes', 'mau', metrics->'mau_30d')
            from public.usage_history order by created_at desc limit 1),
  'ia', (select jsonb_build_object('actif', b.enabled, 'jour_max_usd', b.daily_usd, 'mois_max_usd', b.monthly_usd,
           'jour_usd', (select coalesce(sum(usd), 0) from public.ai_spend where at >= date_trunc('day', now())),
           'mois_usd', (select coalesce(sum(usd), 0) from public.ai_spend where at >= date_trunc('month', now())))
         from public.ai_budget_settings b limit 1),
  'crons', (select coalesce(jsonb_agg(to_jsonb(c)), '[]') from cron_ko c),
  'fonctions', (select coalesce(jsonb_agg(to_jsonb(f)), '[]') from fonctions f where erreurs > 0),
  'reseau_app_1h', (select coalesce(sum(least(n, 30)), 0) from (select count(*) n from public.app_events where event = 'network_error' and received_at > now() - interval '1 hour' and not is_test group by coalesce(device_id::text, user_id::text, '?')) t),
  'mails', (select jsonb_build_object('at', ran_at, 'sain', healthy, 'problemes', report->'problems')
            from public.mail_watch_runs order by ran_at desc limit 1),
  'cumuls_calcul', (select valeur from cockpit_stats.etat where cle = 'calcul'));
$f$;

revoke all on function cockpit_stats.remboursements(text, text, date, date) from public, anon, authenticated;
revoke all on function cockpit_stats.demandes_equipe(date) from public, anon, authenticated;
revoke all on function cockpit_stats.sante() from public, anon, authenticated;

create or replace function public.cockpit_stats_lire(
  quoi text, p_pays text default null, p_plateforme text default null,
  p_depuis date default current_date - 27, p_jusqua date default current_date + 1)
returns jsonb language sql stable security definer set search_path = '' as $f$
  select case quoi
    when 'tableau' then cockpit_stats.exporter(p_pays, p_plateforme, p_depuis, p_jusqua)
      || jsonb_build_object('remboursements', cockpit_stats.remboursements(p_pays, p_plateforme, p_depuis, p_jusqua),
                            'courrier', cockpit_stats.demandes_equipe(p_depuis))
    when 'series' then cockpit_stats.series(p_depuis)
    when 'sante' then cockpit_stats.sante()
  end
$f$;
revoke all on function public.cockpit_stats_lire(text, text, text, date, date) from public, anon, authenticated;
grant execute on function public.cockpit_stats_lire(text, text, text, date, date) to service_role;
