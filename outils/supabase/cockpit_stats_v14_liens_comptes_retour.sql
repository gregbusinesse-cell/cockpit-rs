-- Retour de v14 : retire le bloc `comptes` du cache (l'écran masque alors le tableau par compte). Pour la fonction, rejouer la v13.
update cockpit_stats.liens_cache set contenu = contenu - 'comptes';
notify pgrst, 'reload schema';
