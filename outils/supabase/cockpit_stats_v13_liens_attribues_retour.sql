-- Retour de v13 : remet liens_calculer() comme en v12 (rejouer cockpit_stats_v12_liens.sql, partie fonction).
-- Ici : on vide juste le bloc attribution du cache pour que l'écran n'affiche plus que les lignes de v12.
update cockpit_stats.liens_cache set contenu = contenu - 'attribution';
notify pgrst, 'reload schema';
