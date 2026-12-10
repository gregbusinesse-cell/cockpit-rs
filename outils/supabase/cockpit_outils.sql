-- L'écran Outils du Cockpit : l'état des tâches Supabase (cron), du relais PostHog, du crowdsourcing, de la recherche
-- IA, des notifications push, des liens et des traductions, et les signalements de l'app (écran À traiter).
-- Lecture seule, réservée à service_role. Fonction nouvelle (rien à sauvegarder) ; retour : cockpit_outils_retour.sql.
create or replace function public.cockpit_outils()
returns jsonb
language sql
stable
security definer
set search_path = public, cron, pg_catalog
as $$
select jsonb_build_object(
  'calcule', now(),
  'cron', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'nom', j.jobname, 'planif', j.schedule, 'actif', j.active,
      'dernier', d.dernier, 'statut', d.statut, 'message', left(d.message, 200),
      'succes24', d.succes24, 'echecs24', d.echecs24
    ) order by j.jobname), '[]'::jsonb)
    from cron.job j
    left join lateral (
      select max(r.start_time) dernier,
             (array_agg(r.status order by r.start_time desc))[1] statut,
             (array_agg(r.return_message order by r.start_time desc))[1] message,
             count(*) filter (where r.status = 'succeeded' and r.start_time > now() - interval '24 hours') succes24,
             count(*) filter (where r.status <> 'succeeded' and r.status <> 'running' and r.start_time > now() - interval '24 hours') echecs24
      from cron.job_run_details r
      where r.jobid = j.jobid and r.start_time > now() - interval '8 days'
    ) d on true
  ),
  'relais', (
    select jsonb_build_object('curseur', cursor_at, 'dernier', last_run_at, 'envoyes', last_sent, 'total', total_sent,
                              'erreur', last_error, 'essais', retries)
    from posthog_relay_state where id = 1
  ),
  'crowd', (
    select jsonb_build_object(
      'recus24', count(*) filter (where created_at > now() - interval '24 hours'),
      'traites24', count(*) filter (where reviewed_at > now() - interval '24 hours'),
      'auto24', count(*) filter (where reviewed_at > now() - interval '24 hours' and reviewer_notes like 'auto:%'),
      'publies24', count(*) filter (where reviewed_at > now() - interval '24 hours' and status = 'approved'),
      'rejetes24', count(*) filter (where reviewed_at > now() - interval '24 hours' and status = 'rejected'),
      'attente', count(*) filter (where status = 'pending'),
      'attente_vieux', count(*) filter (where status = 'pending' and created_at < now() - interval '24 hours'),
      'dernier', max(created_at))
    from product_submissions
  ),
  'ia', (
    select jsonb_build_object(
      'total7', count(*),
      'echecs7', count(*) filter (where status in ('error', 'budget')),
      'trouves7', count(*) filter (where status = 'found'),
      'introuvables7', count(*) filter (where status = 'not_found'),
      'doutes7', count(*) filter (where status = 'doubt'),
      'total24', count(*) filter (where created_at > now() - interval '24 hours'),
      'echecs24', count(*) filter (where created_at > now() - interval '24 hours' and status in ('error', 'budget')),
      'dernier', max(created_at),
      'causes', (
        select coalesce(jsonb_agg(jsonb_build_object('cause', cause, 'n', n) order by n desc), '[]'::jsonb)
        from (
          select case
                   when error_note is null then 'sans cause notée'
                   when error_note ilike '%budget%' then 'budget atteint'
                   when error_note ilike '%503%' or error_note ilike '%overloaded%' then 'Gemini saturé (503)'
                   when error_note ilike '%429%' then 'Gemini quota (429)'
                   when error_note ilike '%timeout%' or error_note ilike '%délai%' then 'délai dépassé'
                   else left(error_note, 60)
                 end cause, count(*) n
          from ai_product_lookups
          where created_at > now() - interval '7 days' and status in ('error', 'budget')
          group by 1 order by 2 desc limit 6
        ) c
      ))
    from ai_product_lookups where created_at > now() - interval '7 days'
  ),
  'push', (
    select jsonb_build_object(
      'acceptes24', count(*) filter (where status = 'accepted'),
      'echecs24', count(*) filter (where status = 'failed'),
      'sans_appareil24', count(*) filter (where status = 'skipped_no_device'),
      'fcm24', count(*) filter (where provider = 'fcm'),
      'apns24', count(*) filter (where provider = 'apns'),
      'dernier', max(created_at))
    from push_log where created_at > now() - interval '24 hours'
  ),
  'liens', jsonb_build_object(
    'clics24', (select count(*) from link_clicks where created_at > now() - interval '24 hours' and not coalesce(is_bot, false)),
    'dernier_clic', (select max(created_at) from link_clicks where created_at > now() - interval '7 days'),
    'attributions24', (select count(*) from link_attributions where created_at > now() - interval '24 hours'),
    'derniere_attribution', (select max(created_at) from link_attributions where created_at > now() - interval '7 days')
  ),
  'traductions', (
    select jsonb_build_object('n24', count(*) filter (where created_at > now() - interval '24 hours'), 'dernier', max(created_at))
    from ingredient_translations where created_at > now() - interval '7 days'
  ),
  'appels', (
    select jsonb_build_object('ok24', count(*) filter (where status_code between 200 and 299),
                              'ko24', count(*) filter (where status_code is null or status_code >= 400))
    from net._http_response where created > now() - interval '24 hours'
  ),
  'vision', (
    select jsonb_build_object('date', date, 'maj', maj, 'tracking', contenu->'sante_tracking'->>'verdict')
    from cockpit_vision order by date desc limit 1
  ),
  -- le tunnel d'hier (jour de Paris, heure de l'événement), comparé par l'écran Outils à ce que PostHog en a reçu
  'tunnel_hier', (
    select jsonb_object_agg(event, n) from (
      select event, count(*) n from app_events
      where ts >= (date_trunc('day', now() at time zone 'Europe/Paris') - interval '1 day') at time zone 'Europe/Paris'
        and ts < date_trunc('day', now() at time zone 'Europe/Paris') at time zone 'Europe/Paris'
        and event in ('onboarding_step_viewed', 'paywall_shown', 'purchase_started', 'purchase_completed')
      group by event
    ) t
  ),
  'signalements', jsonb_build_object(
    'attente', (select count(*) from reports where status = 'pending'),
    'n7', (select count(*) from reports where created_at > now() - interval '7 days'),
    'liste', (
      select coalesce(jsonb_agg(jsonb_build_object('id', id, 'code', barcode, 'produit', product_name, 'raison', reason,
                                                   'commentaire', left(comment, 400), 'quand', created_at) order by created_at desc), '[]'::jsonb)
      from (select * from reports where status = 'pending' order by created_at desc limit 30) r
    ),
    'avis_scan7', (select count(*) from scan_feedback where created_at > now() - interval '7 days' and useful = false and not coalesce(skipped, false)),
    'avis_scan', (
      select coalesce(jsonb_agg(jsonb_build_object('code', barcode, 'verdict', verdict, 'raison', reason,
                                                   'commentaire', left(comment, 400), 'quand', created_at) order by created_at desc), '[]'::jsonb)
      from (select * from scan_feedback where created_at > now() - interval '7 days' and useful = false
              and not coalesce(skipped, false) and coalesce(comment, '') <> '' order by created_at desc limit 20) f
    )
  )
);
$$;

revoke all on function public.cockpit_outils() from public, anon, authenticated;
grant execute on function public.cockpit_outils() to service_role;
