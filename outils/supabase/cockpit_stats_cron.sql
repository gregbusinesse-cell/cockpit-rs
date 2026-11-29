-- Le passage horaire, à appliquer après le premier remplissage.
select cron.schedule('cockpit-stats-horaire', '43 * * * *', 'select cockpit_stats.rafraichir()');
