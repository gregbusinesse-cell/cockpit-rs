-- Cockpit v33, onglet « Onboarding » : les réponses écran par écran (demandé par Adam le 10 déc. 2026, Loom).
-- Pour chaque écran à question, combien de personnes ont choisi chaque réponse, avec les mêmes filtres que l'entonnoir
-- (store, pays, restriction, version). Source : les touchers onboarding_tap que l'app envoie déjà (step, element, label).
-- Remplace seulement la fonction de calcul de la v32 (même table, même RPC, même cron). Retour : v33_..._retour.sql.
create or replace function cockpit_stats.onboarding_calculer() returns integer
language plpgsql security definer set search_path = '' set statement_timeout = '240s' as $f$
declare
  -- l'onboarding Zest (écrans z_) est sorti en store le 7 déc. 2026 ; on garde 90 jours
  v_de timestamptz := greatest(now() - interval '90 days', timestamptz '2026-12-07 00:00+01');
  v_n integer;
begin
  if not pg_try_advisory_xact_lock(hashtext('cockpit_stats.onboarding')) then return 0; end if;
  drop table if exists pg_temp.ob_ev, pg_temp.ob_dev, pg_temp.ob_vu, pg_temp.ob_rep;

  create temp table ob_ev on commit drop as
    select x.device_id dev, x.event, x.received_at, x.country, x.app_version, x.props
    from public.app_events x
    where x.event in ('onboarding_step_viewed', 'onboarding_reached_paywall', 'onboarding_tap')
      and x.received_at >= v_de and not x.is_test and x.device_id is not null
      and x.props->>'install_source' in ('app_store', 'play_store')
      and not exists (select 1 from analytics.team_devices t where t.device_id = x.device_id);

  -- les écrans vus (z_<page>), plus « paywall » pour l'arrivée au paywall
  create temp table ob_vu on commit drop as
    select dev, substr(props->>'step_id', 3) etape, min((props->>'step_index')::int) rang
    from pg_temp.ob_ev
    where event = 'onboarding_step_viewed' and props->>'step_id' like 'z\_%' and coalesce(props->>'step_index', '') ~ '^\d+$'
    group by 1, 2;
  insert into pg_temp.ob_vu
    select distinct e.dev, 'paywall', 1000 from pg_temp.ob_ev e
    where e.event = 'onboarding_reached_paywall' and exists (select 1 from pg_temp.ob_vu v where v.dev = e.dev);

  create temp table ob_dev on commit drop as
    select e.dev,
      min(e.props->>'install_source') boutique,
      coalesce(mode() within group (order by e.country) filter (where e.country is not null), '?') pays,
      coalesce((array_agg(e.props->>'label' order by e.received_at desc)
        filter (where e.event = 'onboarding_tap' and e.props->>'element' = 'restriction' and e.props->>'label' is not null))[1], '-') restriction,
      coalesce((array_agg(e.app_version order by e.received_at) filter (where e.event = 'onboarding_step_viewed'))[1], '?') version
    from pg_temp.ob_ev e
    where exists (select 1 from pg_temp.ob_vu v where v.dev = e.dev)
    group by e.dev;
  select count(*) into v_n from pg_temp.ob_dev;

  -- les réponses de chacun, écran par écran (dernier état) : sur les écrans à plusieurs choix, un toucher coche et le
  -- suivant décoche, donc une réponse touchée un nombre impair de fois est cochée ; ailleurs, la dernière réponse compte.
  create temp table ob_rep on commit drop as
  with t as (
    select dev, substr(props->>'step', 3) etape, props->>'element' el, props->>'label' lab, received_at
    from pg_temp.ob_ev
    where event = 'onboarding_tap' and props->>'step' like 'z\_%' and coalesce(props->>'label', '') <> ''
      and props->>'element' not in ('skip', 'cta', 'restriction', 'restriction_one_only', 'trap', 'shelf', 'no_more_other')),
  multi as (
    select dev, etape, lab from t where el in ('why', 'no_more', 'feel') group by 1, 2, 3 having count(*) % 2 = 1),
  dernier as (
    select distinct on (dev, etape, el) dev, etape, el, lab from t
    where el not in ('why', 'no_more', 'feel') order by dev, etape, el, received_at desc)
  select distinct dev, etape, lab from multi
  union
  select d.dev, d.etape, case d.el
      when 'days' then (array['Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche'])[j.v::int + 1]
      when 'hours' then lpad((split_part(d.lab, ':', 2)::int / 60)::text, 2, '0') || ' h'
      when 'people' then d.lab || case when d.lab = '1' then ' personne' else ' personnes' end
      when 'weeks' then d.lab || ' semaines'
      when 'trap_card' then case d.lab when 'compatible' then 'A pris le bon produit' else 'Est tombé dans le piège' end
      else d.lab end
  from dernier d
  left join lateral unnest(case when d.el = 'days' then string_to_array(d.lab, ',') else array[null] end) j(v) on true
  where (d.el <> 'days' or j.v ~ '^[0-6]$') and (d.el <> 'hours' or d.lab ~ '^\d+:\d+$');

  insert into cockpit_stats.onboarding_cache (seul, calcule, contenu)
  with
    -- l'ordre des écrans : le rang le plus courant (l'enum ZP), le paywall en dernier
    etapes as (
      select etape, percentile_disc(0.5) within group (order by rang) rang, count(*) n from pg_temp.ob_vu group by etape),
    et as (select etape, rang, row_number() over (order by rang, n desc) - 1 i from etapes),
    dimb as (select boutique v, row_number() over (order by count(*) desc) - 1 i from pg_temp.ob_dev group by 1),
    dimp as (select pays v, row_number() over (order by count(*) desc) - 1 i from pg_temp.ob_dev group by 1),
    dimr as (select restriction v, row_number() over (order by count(*) desc) - 1 i from pg_temp.ob_dev group by 1),
    dimv as (select version v, row_number() over (order by string_to_array(regexp_replace(version, '[^0-9.]', '', 'g'), '.')::int[] desc nulls last) - 1 i
             from pg_temp.ob_dev where version ~ '^\d+(\.\d+)*' group by 1
             union all select '?', 999 where exists (select 1 from pg_temp.ob_dev where version !~ '^\d+(\.\d+)*')),
    groupe as (
      select d.dev, b.i ib, p.i ip, r.i ir, v.i iv from pg_temp.ob_dev d
      join dimb b on b.v = d.boutique join dimp p on p.v = d.pays join dimr r on r.v = d.restriction join dimv v on v.v = d.version),
    departs as (select ib, ip, ir, iv, count(*) n from groupe group by 1, 2, 3, 4),
    cube as (select g.ib, g.ip, g.ir, g.iv, et.i ie, count(*) n from groupe g join pg_temp.ob_vu u using (dev) join et using (etape)
             group by 1, 2, 3, 4, 5),
    -- le dernier écran vu par chacun : c'est là qu'il est parti (le paywall pour ceux qui sont allés au bout).
    -- Un écran sauté (noMoreReply, specialty, hours, since selon les réponses) n'est donc pas compté comme une perte.
    fin as (select u.dev, max(et.i) ie from pg_temp.ob_vu u join et using (etape) group by u.dev),
    fins as (select g.ib, g.ip, g.ir, g.iv, f.ie, count(*) n from groupe g join fin f using (dev) group by 1, 2, 3, 4, 5),
    -- les réponses, classées de la plus choisie à la moins choisie
    lib as (select lab v, row_number() over (order by count(*) desc, lab) - 1 i from pg_temp.ob_rep group by 1),
    reps as (select g.ib, g.ip, g.ir, g.iv, et.i ie, l.i il, count(*) n from groupe g join pg_temp.ob_rep r using (dev)
             join et using (etape) join lib l on l.v = r.lab group by 1, 2, 3, 4, 5, 6)
  select true, now(), jsonb_build_object(
    'depuis', v_de,
    'appareils', v_n,
    'etapes', (select jsonb_agg(etape order by i) from et),
    'boutiques', (select jsonb_agg(v order by i) from dimb),
    'pays', (select jsonb_agg(v order by i) from dimp),
    'restrictions', (select jsonb_agg(v order by i) from dimr),
    'versions', (select jsonb_agg(v order by i) from dimv),
    -- [store, pays, restriction, version, appareils qui ont commencé]
    'departs', coalesce((select jsonb_agg(jsonb_build_array(ib, ip, ir, iv, n)) from departs), '[]'),
    -- [store, pays, restriction, version, écran, appareils qui l'ont vu]
    'vus', coalesce((select jsonb_agg(jsonb_build_array(ib, ip, ir, iv, ie, n)) from cube), '[]'),
    -- [store, pays, restriction, version, dernier écran vu, appareils]
    'fins', coalesce((select jsonb_agg(jsonb_build_array(ib, ip, ir, iv, ie, n)) from fins), '[]'),
    'libelles', coalesce((select jsonb_agg(v order by i) from lib), '[]'),
    -- [store, pays, restriction, version, écran, réponse, appareils qui l'ont choisie]
    'reponses', coalesce((select jsonb_agg(jsonb_build_array(ib, ip, ir, iv, ie, il, n)) from reps), '[]'))
  on conflict (seul) do update set calcule = now(), contenu = excluded.contenu;
  return v_n;
end
$f$;
revoke all on function cockpit_stats.onboarding_calculer() from public, anon, authenticated;
select cockpit_stats.onboarding_calculer();
