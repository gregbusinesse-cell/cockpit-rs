-- Cockpit v23 : Segments, Paywalls, « Depuis la 2.2.10 ». Les installs dont la première version vue est la 2.2.10 ou plus :
-- groupes `maj` (tous) et `paywall_maj` (freemium / hard), et `sources_maj` (d'où le paywall s'ouvre). Rien d'autre ne change.
-- Modifie la fonction en production par remplacement de texte, comme la v20.
-- Retour : cockpit_stats_v23_paywalls_version_retour.sql.
do $d$ declare s text; begin
  s := pg_get_functiondef('cockpit_stats.segments_calculer()'::regprocedure);
  if position('pg_temp.maj' in s) > 0 then return; end if;
  if position('  drop table if exists pg_temp.g;' in s) = 0 or position('      union all select ''design''' in s) = 0
     or position('    ''pays'', (select' in s) = 0 then
    raise exception 'segments_calculer a changé : v23 à revoir';
  end if;
  s := replace(s, '  drop table if exists pg_temp.g;',
'  drop table if exists pg_temp.maj;
  create temp table maj on commit drop as
    select a.device_id from cockpit_stats.appareil a join pg_temp.d using (device_id)
    where case when a.version ~ ''^\d{1,4}(\.\d{1,4}){1,3}$'' then string_to_array(a.version, ''.'')::int[] >= array[2, 2, 10] else false end;
  create unique index on pg_temp.maj (device_id);
  drop table if exists pg_temp.g;');
  s := replace(s, '      union all select ''design''',
'      union all select ''maj'', '''' from pg_temp.maj m where m.device_id = f.device_id
      union all select ''paywall_maj'', f.variante from pg_temp.maj m where m.device_id = f.device_id and f.variante is not null
      union all select ''design''');
  s := replace(s, '    ''pays'', (select',
'    ''sources_maj'', (select coalesce(jsonb_agg(to_jsonb(x) order by vus desc), ''[]'') from (
      select e.source, count(distinct e.device_id) vus,
        count(distinct e.device_id) filter (where d.achat_reussi and d.achat_at >= e.ts) achats
      from pg_temp.e e join pg_temp.d d using (device_id) join pg_temp.maj m using (device_id)
      where e.event = ''paywall_shown'' and e.source is not null
      group by 1 having count(distinct e.device_id) >= 5) x),
    ''pays'', (select');
  execute s;
end $d$;
revoke all on function cockpit_stats.segments_calculer() from public, anon, authenticated;
