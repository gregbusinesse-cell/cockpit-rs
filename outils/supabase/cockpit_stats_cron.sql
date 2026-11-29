-- Le passage régulier (toutes les 20 min), à appliquer après le premier remplissage.
select cron.schedule('cockpit-stats-horaire', '3,23,43 * * * *', 'select cockpit_stats.rafraichir()');
