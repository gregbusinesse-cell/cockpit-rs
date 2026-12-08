-- v22 (8 déc.) : `cache_pct` de cockpit_stats.sante() mesuré sur la dernière heure, plus depuis le démarrage du serveur.
-- Un relevé de pg_stat_database toutes les 10 min (gardé 2 jours) ; sante() compare au relevé d'il y a environ 1 h
-- (à défaut le plus ancien de plus de 5 min, puis le cumul). Le cumul reste lisible : `cache_pct_depuis_demarrage`.
-- Appliqué sur la base par les migrations cockpit_cache_pct_fenetre_1h, cockpit_sante_cache_pct_recent et
-- cockpit_sante_cache_pct_repli (remplacement de la ligne `cache_pct` dans la définition en place).
create table if not exists cockpit_stats.cache_releves (at timestamptz primary key default now(), hit bigint not null, lu bigint not null);
revoke all on cockpit_stats.cache_releves from public, anon, authenticated;
select cron.schedule('cockpit-cache-releve', '*/10 * * * *', $$
  insert into cockpit_stats.cache_releves(hit, lu) select blks_hit, blks_read from pg_stat_database where datname = current_database();
  delete from cockpit_stats.cache_releves where at < now() - interval '2 days';
$$);
-- dans cockpit_stats.sante(), la clé 'cache_pct' devient :
--   'cache_pct', (select coalesce(
--       (select round(100.0 * (s.blks_hit - r.hit) / nullif((s.blks_hit - r.hit) + (s.blks_read - r.lu), 0), 2)
--          from cockpit_stats.cache_releves r
--          where r.at <= now() - interval '5 minutes' and s.blks_hit >= r.hit
--          order by case when r.at <= now() - interval '50 minutes' then r.at end desc nulls last, r.at asc limit 1),
--       round(100.0 * s.blks_hit / nullif(s.blks_hit + s.blks_read, 0), 2))
--     from pg_stat_database s where s.datname = current_database()),
--   'cache_pct_depuis_demarrage', (select round(100.0 * blks_hit / nullif(blks_hit + blks_read, 0), 2) from pg_stat_database where datname = current_database()),
