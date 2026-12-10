-- Définition en base le 10/12/2026 avant l audit des chiffres (pg_get_functiondef).
CREATE OR REPLACE FUNCTION cockpit_stats.sante()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
 SET statement_timeout TO '15s'
AS $function$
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
  'cache_pct', (select coalesce(
      (select round(100.0 * (s.blks_hit - r.hit) / nullif((s.blks_hit - r.hit) + (s.blks_read - r.lu), 0), 2)
         from cockpit_stats.cache_releves r
         where r.at <= now() - interval '5 minutes' and s.blks_hit >= r.hit
         order by case when r.at <= now() - interval '50 minutes' then r.at end desc nulls last, r.at asc limit 1),
      round(100.0 * s.blks_hit / nullif(s.blks_hit + s.blks_read, 0), 2))
    from pg_stat_database s where s.datname = current_database()),
  'cache_pct_depuis_demarrage', (select round(100.0 * blks_hit / nullif(blks_hit + blks_read, 0), 2) from pg_stat_database where datname = current_database()),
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
$function$
;
