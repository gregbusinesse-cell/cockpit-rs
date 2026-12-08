-- retour de v22 : remettre dans cockpit_stats.sante() la ligne d'origine
--   'cache_pct', (select round(100.0 * blks_hit / nullif(blks_hit + blks_read, 0), 2) from pg_stat_database where datname = current_database()),
-- (et retirer 'cache_pct_depuis_demarrage'), puis :
select cron.unschedule('cockpit-cache-releve');
drop table if exists cockpit_stats.cache_releves;
