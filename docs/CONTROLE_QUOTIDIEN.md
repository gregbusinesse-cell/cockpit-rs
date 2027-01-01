# Contrôle quotidien Cockpit / app Zest

Chaque nuit, on vérifie que les chiffres de Cockpit (ceux qu'Adam voit) correspondent à l'app telle qu'elle est codée. Le plus récent en haut.

## 02/01/2027

Contrôle fait à partir de 00h12 (heure de Paris). Branche de l'app lue : **`unified-ios-android`** (13c3c77b, 01/01 à 19h47), plus récente que `adapty-unified` (14/12). Depuis hier, dans le code : parcours d'annulation dans l'app, annuel à moitié prix proposé à la moitié des iPhone qui répondent « trop cher », images lues chez Cloudflare.

### À retenir

1. **Cockpit est encore resté arrêté 22 heures**, du 01/01 à 02h16 (extinction du PC) au 02/01 à 00h12. Le PC a démarré à 12h37 sans le rouvrir. Adam a vu des chiffres figés, sauf En direct et New data.
2. **Adam n'a pas eu l'écran In-app à jour hier** : sa copie montrait encore le 29/12, contrairement à ce que disait le contrôle d'hier. Le calcul était bon, mais le PC s'est éteint 6 minutes après, avant l'envoi de la copie.
3. **L'écran Suivi donnait un chiffre faux** : 2 achats annulés au paywall sur 7 jours, au lieu de 3 433 (1 858 téléphones). Corrigé, voir plus bas.
4. **Moins d'achats lancés, et plus de Stripe** : sur iPhone, 52 téléphones ouvrent la page Stripe (5 la veille), surtout en France.
5. **Base de données presque pleine** : 7,7 Go sur 8 Go inclus (97 %).

| Le 01/01 (téléphones) | Ouvrent l'onboarding | Lancent un achat Apple / Google | Réussis | Lancent un achat Stripe | Réussis |
|---|---|---|---|---|---|
| iPhone | 779 | 169 | 29 | 52 | 2 |
| Android | 599 | 101 | 5 | 32 | 2 |

Achats : versions actuelles seulement (Android 515191, 520900, 523100 et 530100, iPhone 516266 et 522372), essais compris. La veille : 288 achats Apple lancés pour 41 réussis, 178 achats Google pour 5.

### Conforme

- **Étapes** : aucune page d'onboarding ou de paywall ajoutée, renommée ou supprimée depuis hier.
- **Achats du parcours d'annulation** : l'app les envoie sous un nom à part (`retention_offer_purchase_*`). Ils ne gonfleront pas les achats des paywalls.
- **Adapty arrive** : dernier événement le 02/01 à 00h08. Sur les achats, essais et renouvellements des 26 dernières heures, chaque double Adapty / RevenueCat n'est compté qu'une fois, les 4 essais Stripe compris.
- **Produits** : aucun produit inconnu en 7 jours. Premier achat de l'annuel à 39,99 € sur iPhone, le 01/01 à 22h05.
- **Calculs en base** : aucun échec en 26 heures. In-app a pris 73 secondes, Segments 93, Onboarding 39.
- **Sources** : toutes en succès après relance, sauf les ventes App Store (erreur 500 d'Apple, dernier succès le 12/12). TikTok et Instagram attendent une connexion. Publication équipe : 00h19, avec la copie In-app du 31/12. Les 4 morceaux de l'accès complet d'Adam sont présents.

### Autres écarts

1. **MRR et abonnés** viennent toujours de RevenueCat seul (328 abonnés, 3 163 $ de MRR, 180 essais). Un essai iPhone du 31/12 à 23h35 n'est connu que de RevenueCat.
2. **Nouvelle version Android chez les clients** : 2.2.15 (530100), depuis le 01/01 vers 15h00.
3. **Achats en échec** : 3 iPhone et 3 Android (9 et 2 la veille). Achats sans réponse : 19 téléphones. Web : toujours 7 annuels Stripe impayés.
4. **Pas encore lus par Cockpit** : le parcours d'annulation (`cancel_*`) et le test « trop cher » (`pw_price_offer`), qui n'ont encore rien envoyé ; les réponses à « Qu'est-ce qui t'a fait hésiter ? » (106 fois le prix, 71 passent, 70 veulent d'abord tester, 11 ont peur d'être prélevés, 4 un souci de paiement) ; le verdict caché (37 téléphones) ; la page Stripe (`web_checkout_*`) ; `purchase_still_waiting`.

### Corrigé

- **Cockpit relancé** à 00h12.
- **Suivi, Paywalls** : l'app a changé le nom du paywall d'entrée, Cockpit lisait l'ancien. Les achats annulés et en échec ont maintenant chacun leur tableau, endroit par endroit (paywall d'entrée, relance, limite de scans, famille...). Un endroit inconnu s'affichera quand même.
- **Suivi, Onboarding** : quatre réponses manquaient alors que l'app les envoie (jours de courses, heure, en rayon, proches). Le jeu du panier piégé lisait les anciens noms de cartes : il montre maintenant gauche et droite.
- **Listes périmées retirées** : « À ajouter dans l'app » (Suivi) et « Pas encore mesuré » (Segments). Chaque ligne a été vérifiée dans le code et dans les données : l'app envoie désormais tout ce qui y était. La note disant que tous les pays valent « France » est retirée aussi, c'était faux.
- Un test vérifie ces noms. 247 tests du programme et 38 tests d'écran passent.
- Nouvelle version en cours de publication.

### Questions pour Adam / Grégoire

1. **Lancer Cockpit tout seul à l'ouverture de Windows ?** Environ 160 heures d'arrêt depuis le 25/12. C'est aussi la cause de la copie In-app en retard.
2. **Base de données à 97 %** : faire le ménage, ou accepter de payer le dépassement ?
3. **Parcours d'annulation et test « trop cher »** : les ajouter à Cockpit à la sortie de la 2.2.15 iPhone, ou la page de Noam suffit ?
4. **Stripe** : 52 téléphones iPhone et 32 Android le 01/01, surtout hors États-Unis. Est-ce voulu ?
5. Toujours ouvertes : suivre les résiliations web faites depuis l'app ? Écrans In-app, Segments et Onboarding une fois par nuit, est-ce suffisant ? Annuel à 39,99 € dans Cockpit, et retirer le tableau 79,99 € contre 59,99 € ? Tableau pour « Qu'est-ce qui t'a fait hésiter ? » et le verdict caché ? MRR et abonnés à passer sur Adapty ? Test « Stripe contre Apple / Google » dans Cockpit ? Essai web du 25/12 à 14h50, test de l'équipe ? Groupes mensuel 3 jours / annuel 7 jours dans Cockpit ? Essais web annulés en quelques minutes. Essais web iPhone à compter dans « iPhone » ? Produit Stripe `prod_VVn9RSjBXI7xtP` annuel ou mensuel ? RevenueCat sur le nouveau compte Google Play. Rapports de ventes Apple (erreur 500).

## 01/01/2027

Contrôle fait à partir de 00h12 (heure de Paris). Branche de l'app lue : **`unified-ios-android`** (101e34f8, 31/12 à 22h46), plus récente que `adapty-unified` (14/12). Depuis hier, dans le code : résiliation en ligne des abonnements web (Stripe) depuis l'app, catalogue lu par Cloudflare, règles halal, traductions.

### À retenir

1. **Cockpit est encore resté arrêté 21 heures et demie**, du 31/12 à 02h48 (extinction du PC) au 01/01 à 00h14. Le PC a démarré trois fois dans la journée sans le rouvrir. Adam a vu des chiffres figés, sauf En direct et New data.
2. **L'écran In-app était figé au 29/12, il est de nouveau à jour.** Son calcul du 31/12 avait échoué (coupé à 2 minutes), et il n'y en a plus qu'un par nuit. Corrigé en base : le calcul de 02h10 a réussi en 73 secondes et l'écran montre le 31/12. La marge reste limitée (le dernier calcul réussi avant la correction prenait 80 secondes) : à surveiller.
3. **Moins de monde le 31/12** : 1 442 téléphones ouvrent l'onboarding, contre 2 041 la veille.
4. **Plus d'achats réussis** : 41 sur iPhone (23 la veille) et 5 sur Android (1 la veille).

| Le 31/12 (téléphones) | Ouvrent l'onboarding | Lancent un achat Apple / Google | Réussis | Lancent un achat Stripe | Réussis |
|---|---|---|---|---|---|
| iPhone | 832 | 287 | 41 | 5 | 0 |
| Android | 610 | 178 | 5 | 17 | 0 |

Achats : versions actuelles seulement (Android 515191, 520900 et 523100, iPhone 516266 et 522372), essais compris. Un téléphone qui a changé de version dans la journée peut compter deux fois.

### Conforme

- **Événements et étapes** : aucun nom lu par Cockpit n'a été renommé ou supprimé. Pas de nouvelle étape d'onboarding ni de paywall. Seuls nouveaux noms : les boutons de résiliation web (`subscription_web_cancel`, `subscription_web_manage`), que Cockpit ne lit pas.
- **Adapty arrive** : dernier événement le 31/12 à 23h58. Sur les achats, essais et renouvellements des 26 dernières heures, chaque double Adapty / RevenueCat n'est compté qu'une fois, Stripe compris.
- **Produits** : aucun produit inconnu dans les achats.
- **Sources** : toutes en succès après relance, sauf les ventes App Store (erreur 500 d'Apple, dernier succès le 12/12). TikTok et Instagram attendent une connexion. Publication équipe à 00h23. Les 4 morceaux de l'accès complet d'Adam sont présents.
- **Segments et Onboarding** : calculés comme prévu dans la nuit du 31/12.

### Autres écarts

1. **MRR et abonnés** viennent toujours de RevenueCat seul (320 abonnés, 3 050 $ de MRR, 153 essais). Trois lignes du 31/12 ne sont connues que de RevenueCat : un essai et un renouvellement iPhone, un renouvellement Android.
2. **Android** : 162 des 178 téléphones qui lancent un achat Google l'annulent.
3. **Web** : 7 annuels Stripe impayés, contre 6.
4. **Achats en échec** : 9 iPhone et 2 Android (18 et 6 la veille). Achats sans réponse : 20 téléphones.
5. **Pas encore lus par Cockpit** : réponses à « Qu'est-ce qui t'a fait hésiter ? » (143 fois le prix, 130 passent, 96 veulent d'abord tester, 20 ont peur d'être prélevés, 4 un souci de paiement), verdict caché (86 téléphones), test « Stripe contre Apple / Google », `purchase_still_waiting`.

### Corrigé

- **Cockpit relancé** à 00h14, déjà en 0.2.58.
- **Calcul In-app** (`cockpit_stats_v44_inapp_rapide.sql`, appliqué en base) : les tapotements répétés étaient relus en entier pour chaque pays, ils sont maintenant lus une seule fois. Sur une heure de données, l'ancienne et la nouvelle lecture donnent les mêmes lignes. Le calcul complet n'a pas été lancé à la main, pour ne pas ralentir l'app comme hier. Un retour arrière est prêt.
- **Pas de nouvelle version publiée** : la correction est en base, le programme n'a pas changé. 247 tests du programme et 37 tests d'écran passent.
- **Mac** : la 0.2.58 a échoué chez GitHub, comme les deux précédentes. Les Mac restent en 0.2.55.

### Questions pour Adam / Grégoire

1. **Lancer Cockpit tout seul à l'ouverture de Windows ?** Environ 138 heures d'arrêt depuis le 25/12.
2. **Suivre les résiliations web faites depuis l'app dans Cockpit ?** Le bouton arrivera avec la prochaine version.
3. Toujours ouvertes : écrans In-app, Segments et Onboarding une fois par nuit, est-ce suffisant ? Annuel à 39,99 € dans Cockpit (123 téléphones iPhone le 31/12), et retirer le tableau 79,99 € contre 59,99 € ? Stripe sur Android (17 téléphones, 134 la veille), est-ce voulu ? Tableau pour « Qu'est-ce qui t'a fait hésiter ? » et le verdict caché ? MRR et abonnés à passer sur Adapty ? Test « Stripe contre Apple / Google » dans Cockpit ? Essai web du 25/12 à 14h50, test de l'équipe ? Groupes mensuel 3 jours / annuel 7 jours dans Cockpit ? Essais web annulés en quelques minutes. Essais web iPhone à compter dans « iPhone » ? Produit Stripe `prod_VVn9RSjBXI7xtP` annuel ou mensuel ? RevenueCat sur le nouveau compte Google Play. Rapports de ventes Apple (erreur 500).

## 31/12/2026

Contrôle fait à partir de 00h12 (heure de Paris). Branche de l'app lue : **`unified-ios-android`** (3cc9cd86, 30/12 à 23h59), plus récente que `adapty-unified` (14/12). Depuis hier, dans le code : rappel de fin d'essai programmé dès le début de l'essai, session renouvelée avant qu'elle expire, recherche de produits allégée.

### À retenir

1. **Cockpit est encore resté arrêté 22 heures et demie**, du 30/12 à 01h44 (extinction du PC) au 31/12 à 00h14. Il ne s'est pas rouvert au démarrage de 11h01. Adam a vu des chiffres figés, sauf En direct et New data.
2. **Trois écrans ne se mettent plus à jour qu'une fois par nuit** : In-app (02h10), Segments (02h40) et Onboarding (03h10). La Bûche a décalé ces calculs le 31/12 à 00h00, car ils ralentissaient la recherche de l'app. New data passe de 5 à 15 minutes. Jusqu'à ces heures, les trois écrans montrent le calcul du 30/12 au soir.
3. **Deux nouvelles versions chez les clients**, pas marquées « test » : iPhone 2.2.14 (522372) et Android 2.2.15 (523100, depuis le 30/12 à 12h35).
4. **Android : 150 téléphones lancent un achat Google, 1 seul réussit.** La plupart annulent eux-mêmes. La 2.2.15 n'a eu son premier achat que le 31/12 à 00h19.
5. **Erreur de ma part** : deux essais de calcul lancés en base vers 00h33 ont très probablement fait échouer 25 recherches de produits dans l'app, en 5 secondes. Ils ont été annulés, rien n'est resté en base. La Bûche est prévenue.

| Le 30/12 (téléphones) | Ouvrent l'onboarding | Lancent un achat Apple / Google | Réussis | Lancent un achat Stripe | Réussis |
|---|---|---|---|---|---|
| iPhone | 1 068 | 328 | 23 | 5 | 0 |
| Android | 973 | 150 | 1 | 134 | 0 |

Achats : versions actuelles seulement (Android 515191, 520900 et 523100, iPhone 516266 et 522372), essais compris.

### Conforme

- **Événements et étapes** : aucun nom lu par Cockpit n'a été renommé ou supprimé. Pas de nouvelle étape d'onboarding ni de paywall.
- **Adapty arrive** : dernier événement le 31/12 à 00h19. Sur les achats, essais et renouvellements des 26 dernières heures, chaque double Adapty / RevenueCat n'est compté qu'une fois, Stripe compris.
- **Produits** : aucun produit inconnu dans les achats. `zest_premium_annual_3999` est maintenant proposé sur iPhone : 8 téléphones ont lancé l'achat, aucun n'a abouti.
- **Sources** : toutes en succès après relance, sauf les ventes App Store (erreur 500 d'Apple, dernier succès le 12/12). TikTok et Instagram attendent une connexion. Publication équipe à 00h29, puis à 00h47. Les 4 morceaux de l'accès complet d'Adam sont présents.

### Autres écarts

1. **MRR et abonnés** viennent toujours de RevenueCat seul (308 abonnés, 2 894 $ de MRR). Deux essais iPhone du 30/12 ne sont connus que d'Adapty.
2. **Calculs en base trop longs** : In-app a échoué 5 fois sur 24 le 30/12, Segments 1 fois sur 47 (coupés à 2 minutes). Un échec de nuit laisserait maintenant l'écran vieux d'un jour de plus : à vérifier demain. Piste : les tapotements répétés sont relus pour chaque pays. Les lire une seule fois ferait gagner du temps, mais l'essai a encore pris 83 puis 61 secondes, et l'égalité des résultats n'est pas prouvée. Rien n'est appliqué.
3. **Achats en échec** : 18 iPhone et 6 Android. Achats sans réponse : 21 téléphones, contre 33 la veille.
4. **Web** : 6 annuels Stripe impayés, contre 5. Deux paiements web ont été remboursés le 30/12 (environ 85 $ et 15 $).
5. **Pas encore lus par Cockpit** : réponses à « Qu'est-ce qui t'a fait hésiter ? » (157 fois le prix, 138 passent, 120 veulent d'abord tester, 21 ont peur d'être prélevés, 7 un souci de paiement), verdict caché (84 téléphones), test « Stripe contre Apple / Google », `web_checkout_*`, `purchase_still_waiting`.
6. **Disque du PC presque plein** : 1,8 Go libres à 01h27. Une compilation l'a fait descendre à 290 Mo, je l'ai supprimée. À zéro, Cockpit ne pourrait plus enregistrer ses chiffres.

### Corrigé

- **Cockpit relancé** à 00h14.
- **Libellés In-app, Segments, Onboarding et New data** : ils annonçaient « chaque heure », « toutes les 30 minutes » ou « toutes les 20 minutes ». Ils disent maintenant « chaque nuit » et « toutes les 15 minutes ». 247 tests du programme et 37 tests d'écran passent. **Version 0.2.58 publiée pour Windows** à 01h27, pas encore installée sur ce PC (bouton « Actualiser »).
- **Mac** : la 0.2.57 relancée à 00h19 puis la 0.2.58 ont échoué, GitHub n'ayant pas de machine disponible la première fois (même durée d'échec la seconde). Les Mac restent en 0.2.55.

### Questions pour Adam / Grégoire

1. **Écrans In-app, Segments et Onboarding une fois par nuit** : est-ce suffisant pour Adam ?
2. **Lancer Cockpit tout seul à l'ouverture de Windows ?** Le réglage présent ne marche toujours pas. Environ 117 heures d'arrêt depuis le 25/12.
3. **Annuel à 39,99 € sur iPhone** : il est en ligne (236 téléphones le 30/12). L'ajouter à Cockpit ? Ce groupe est choisi par la restriction, pas tiré au sort : le comparer directement au 79,99 € tromperait. Et faut-il retirer le tableau 79,99 € contre 59,99 € ?
4. **Stripe sur Android** : 134 téléphones le 30/12 (50 la veille), sans achat réussi. Est-ce voulu ?
5. **Libérer de la place sur le PC** : que peut-on supprimer ?
6. Toujours ouvertes : tableau pour « Qu'est-ce qui t'a fait hésiter ? » et le verdict caché ? MRR et abonnés à passer sur Adapty ? Test « Stripe contre Apple / Google » dans Cockpit ? Essai web du 25/12 à 14h50, test de l'équipe ? Groupes mensuel 3 jours / annuel 7 jours dans Cockpit ? Essais web annulés en quelques minutes. Essais web iPhone à compter dans « iPhone » ? Produit Stripe `prod_VVn9RSjBXI7xtP` annuel ou mensuel ? RevenueCat sur le nouveau compte Google Play. Rapports de ventes Apple (erreur 500).

## 30/12/2026

Contrôle fait à partir de 00h12 (heure de Paris). Branche de l'app lue : **`unified-ios-android`** (08c16a02, 29/12 à 18h41), plus récente que `adapty-unified` (14/12). Depuis hier, dans le code : sur iPhone, offre choisie selon la restriction, avec un annuel à 39,99 € ; question « Qu'est-ce qui t'a fait hésiter ? » quand on ferme le paiement ; message en cas de prélèvement web refusé.

### À retenir

1. **Cockpit est encore resté arrêté 22 heures**, du 29/12 à 02h20 au 30/12 à 00h13. Le PC a été éteint à 02h21, rallumé à 10h53 puis à 16h12, sans que Cockpit se rouvre. Adam a vu des chiffres figés, sauf En direct et New data.
2. **Les débuts montent encore** : 1 727 téléphones ouvrent l'onboarding le 29/12, contre 1 177 la veille.
3. **Prélèvements web refusés** : 5 abonnements annuels Stripe sont impayés. Leur essai a fini entre le 28/12 au matin et le 29/12 à 13h16.
4. **La 2.2.14 Android (520900) est chez les clients** depuis le 29/12 vers 20h30, et n'est pas marquée « test ».

| Le 29/12 (téléphones) | Ouvrent l'onboarding | Lancent un achat Apple / Google | Réussis | Lancent un achat Stripe | Réussis |
|---|---|---|---|---|---|
| iPhone | 849 | 244 | 23 | 3 | 0 |
| Android | 878 | 231 | 6 | 50 | 0 |

Achats : versions actuelles seulement (Android 515191 et 520900, iPhone 516266), essais compris.

### Conforme

- **Événements et étapes** : aucun nom lu par Cockpit n'a été renommé ou supprimé. Pas de nouvelle étape d'onboarding. Une nouvelle page dans le paywall, voir « Corrigé ».
- **Adapty arrive** : dernier événement le 30/12 à 00h03. Sur les achats, essais et renouvellements des 26 dernières heures, chaque double Adapty / RevenueCat n'est compté qu'une fois.
- **Produits** : premier achat Android de `zest_premium_monthly_notrial`, déjà connu. `zest_premium_annual_3999`, prévu pour la prochaine version iPhone, n'a eu aucun achat depuis 40 jours.
- **Sources** : toutes en succès après relance, sauf les ventes App Store (erreur 500 d'Apple, dernier succès le 12/12). TikTok et Instagram attendent une connexion. Publication équipe à 00h21, puis à 01h10 après la mise à jour. Les 4 morceaux de l'accès complet d'Adam sont présents.

### Autres écarts

1. **MRR et abonnés** viennent toujours de RevenueCat seul (308 abonnés, 2 923 $ de MRR). Quatre essais iPhone depuis le 24/12 ne sont connus que d'Adapty. À l'inverse, un annuel iPhone à 74,70 $ du 29/12 n'est connu que de RevenueCat.
2. **Achats en échec** le 29/12 : 16 iPhone (4 la veille) et 2 Android. Sur iPhone, 10 viennent d'une erreur de la boutique et 6 sont en attente de validation. Achats sans réponse : 33 téléphones, contre 19.
3. **Un calcul en base (« Dans l'app ») a échoué 2 fois sur 24**, à 14h29 et 22h29 : trop long, coupé à 2 minutes. Le passage suivant a réussi à chaque fois. À surveiller, le nombre de téléphones augmente.
4. **Pas encore lus par Cockpit** : les réponses à « Qu'est-ce qui t'a fait hésiter ? » (26 téléphones Android : 11 passent, 9 veulent d'abord tester, 5 le prix, 1 souci de paiement), le verdict caché après la limite de scans (84 téléphones), le test « Stripe contre Apple / Google », `web_checkout_*` et `purchase_still_waiting`.
5. **Tableau « Prix annuel : 79,99 € contre 59,99 € »** : les versions actuelles ne donnent plus que 79,99 €. Il compare donc d'anciens téléphones à des nouveaux.

### Corrigé

- **Cockpit relancé** à 00h13.
- **Suivi, Paywalls** : la nouvelle page du paywall s'affichait sous son nom de code (`exitQuestion`). Elle s'appelle maintenant « Question « Qu'est-ce qui t'a fait hésiter ? » ». Un test vérifie que chaque page du paywall de l'app a un nom. 247 tests du programme et 37 tests d'écran passent.
- **Documentation** : `blocs.md` disait encore que l'onboarding de l'app utilise les anciens noms d'étapes. Le calcul, lui, était juste.
- **Version 0.2.57 publiée pour Windows**, installée sur ce PC à 00h56. **Pas pour Mac** : GitHub n'avait pas de machine disponible, deux essais ont échoué, un troisième est parti à 01h11, résultat à vérifier. La 0.2.56 n'est jamais sortie sur Mac non plus : les Mac restent en 0.2.55. Il leur manque deux libellés, les chiffres sont les mêmes.

### Questions pour Adam / Grégoire

1. **Lancer Cockpit tout seul à l'ouverture de Windows ?** Le réglage présent ne marche pas : quatre démarrages du PC en deux jours, aucun n'a rouvert Cockpit. Il faut le remettre depuis Windows. Environ 94 heures d'arrêt depuis le 25/12.
2. **Annuel à 39,99 € sur iPhone** : à la sortie de la prochaine version, l'ajouter à Cockpit ? Ce groupe est choisi par la restriction, pas tiré au sort : le comparer directement au 79,99 € tromperait. Et faut-il retirer le tableau 79,99 € contre 59,99 € ?
3. **Réponses « Qu'est-ce qui t'a fait hésiter ? » et verdict caché** : ajouter un tableau dans Cockpit, ou la page de Noam suffit ?
4. **Stripe sur Android** : il est remonté à 50 téléphones le 29/12 (6 la veille), sans achat réussi. Est-ce voulu ?
5. **MRR et abonnés : passer sur Adapty ?** L'import de l'historique devait finir vers le 29/12 : est-il terminé ?
6. Toujours ouvertes : test « Stripe contre Apple / Google » dans Cockpit ? Essai web du 25/12 à 14h50, test de l'équipe ? Groupes mensuel 3 jours / annuel 7 jours dans Cockpit ? Essais web annulés en quelques minutes. Essais web iPhone à compter dans « iPhone » ? Produit Stripe `prod_VVn9RSjBXI7xtP` annuel ou mensuel ? RevenueCat sur le nouveau compte Google Play. Rapports de ventes Apple (erreur 500).

## 29/12/2026

Contrôle fait à partir de 00h12 (heure de Paris). Branche de l'app lue : **`unified-ios-android`** (ebcf3cbd, 28/12 à 17h50), plus récente que `adapty-unified` (14/12). Depuis hier, dans le code : 3 scans gratuits par jour dès le premier jour et nouvel écran au 4e scan ; catalogues complets téléchargés en Wi-Fi seulement.

### À retenir

1. **Cockpit est resté arrêté 20 heures**, du 28/12 à 03h53 au 29/12 à 00h13. Le PC a été éteint à 03h54, puis rallumé, et Cockpit ne s'est pas rouvert. Pendant ce temps, Adam a vu des chiffres figés, sauf ceux calculés directement en base (En direct, New data).
2. **Les débuts ont doublé le 28/12** : 1 177 téléphones ouvrent l'onboarding, contre 550 la veille.
3. **Premier paiement web réussi sur Android** : 28/12 à 14h22, mensuel sans essai, environ 16 $. Mais Stripe n'y est presque plus proposé : depuis le 27/12, la plupart des achats Android partent vers Google Play.

| Le 28/12 (téléphones) | Ouvrent l'onboarding | Lancent un achat Apple / Google | Réussis | Lancent un achat Stripe | Réussis |
|---|---|---|---|---|---|
| iPhone | 559 | 82 | 9 | 78 | 4 |
| Android | 618 | 179 | 4 | 6 | 1 |

Achats : versions actuelles seulement (Android 515191, iPhone 516266), essais compris.

### Conforme

- **Événements et étapes** : aucun nom lu par Cockpit n'a été renommé ou supprimé. Pas de nouvelle étape d'onboarding.
- **Versions** : les builds actuels ne sont pas marqués « test » chez les clients. La 2.2.14 Android (515200) n'est vue que sur 3 téléphones, tous en mode test. À surveiller à sa sortie.
- **Adapty arrive** : dernier événement le 29/12 à 00h06. Sur les achats, essais et renouvellements des 26 dernières heures, chaque double Adapty / RevenueCat n'est compté qu'une fois.
- **Produits** : aucun nouveau. Le 4e scan vendra `zest_premium_monthly_notrial`, déjà connu.
- **Sources** : toutes en succès après relance, sauf les ventes App Store (erreur 500 d'Apple, dernier succès le 12/12). TikTok et Instagram attendent une connexion. Publication équipe à 00h23. Les 4 morceaux de l'accès complet d'Adam sont présents. Aucun calcul en base n'a échoué en 24 h.

### Autres écarts

1. **MRR et abonnés** viennent toujours de RevenueCat seul (308 abonnés, 2 948 $ de MRR). Un essai iPhone de plus n'est connu que d'Adapty (28/12 à 16h13), ce qui fait trois depuis le 24/12.
2. **Achats sans réponse** (`purchase_still_waiting`) le 28/12 : 19 téléphones, contre 8 la veille, dont 13 Android. Achats en échec : 4 iPhone.
3. **Pas encore lus par Cockpit** : le test « Stripe contre Apple / Google » (`pw_pay`), les événements `web_checkout_*`, `purchase_still_waiting`, et ceux du 4e scan (`scan_limit_*`, `scan_verdict_masked*`). Ces derniers n'arrivent pas encore : l'écran n'est pas sorti.

### Corrigé

- **Cockpit relancé** à 00h13, puis passé en 0.2.56 à 00h42.
- **Tableau de bord** : « Gratuits au bout des 5 scans » devient « Gratuits bloqués par la limite de scans ». La limite est de 3 par jour après le premier jour, et le sera dès le premier jour dans la prochaine version. Le calcul ne change pas. 247 tests du programme et 36 tests d'écran passent.
- **Version 0.2.56 publiée pour Windows.** Pour Mac, GitHub n'avait pas de machine disponible : deux essais ont échoué, un troisième est parti vers 00h58, résultat à vérifier. En attendant, les Mac gardent la 0.2.55, qui n'a que l'ancien libellé.

### Questions pour Adam / Grégoire

1. **Lancer Cockpit tout seul à l'ouverture de Windows ?** Un réglage de démarrage « Cockpit » est visible, mais Cockpit ne s'est rouvert à aucun des deux démarrages du PC le 28/12 (13h27 et 17h56). Il est donc sans effet, sans doute parce que Windows ne le voit pas. À remettre depuis Windows. Environ 72 heures d'arrêt depuis le 25/12.
2. **Stripe sur Android** : est-ce bien vous qui l'avez réduit le 27/12 ?
3. **Écran du 4e scan** : ajouter dans Cockpit combien le voient, touchent « Voir mon verdict » et paient ?
4. **Test « Stripe contre Apple / Google »** : ajouter un tableau dans Cockpit, ou la page de Noam suffit ?
5. **MRR et abonnés : passer sur Adapty ?** L'import de l'historique devait finir vers le 29/12 : est-il terminé ? Rien ne le montre encore dans nos données.
6. Toujours ouvertes : essai web du 25/12 à 14h50, test de l'équipe ? Groupes mensuel 3 jours / annuel 7 jours dans Cockpit ? Essais web annulés en quelques minutes. Essais web iPhone à compter dans « iPhone » ? Produit Stripe `prod_VVn9RSjBXI7xtP` annuel ou mensuel ? RevenueCat sur le nouveau compte Google Play. Rapports de ventes Apple (erreur 500).

## 28/12/2026

Contrôle fait entre 00h11 et 00h32 (heure de Paris). Branche de l'app lue : **`unified-ios-android`** (c4ca6c4b, 26/12 à 22h40), plus récente que `adapty-unified` (14/12). L'app n'a pas changé depuis le contrôle d'hier.

### À retenir

1. **Paiement web Android : toujours aucun paiement réussi.** Depuis le 24/12, 118 téléphones Android ont ouvert la page Stripe et 78 sont revenus dans l'app, sans un seul paiement réussi vu. Sur iPhone, 5 téléphones sur 53 (dont 1 de test).
2. **Les débuts iPhone remontent** : 275 téléphones le 27/12, contre 112 la veille.
3. **Cockpit a tourné sans coupure** depuis hier 10h09, mais il était resté en 0.2.54 : le Tableau de bord n'avait donc pas la correction du paiement compté deux fois. Il est passé en 0.2.55 cette nuit.

| Le 27/12 (téléphones) | Ouvrent l'onboarding | Ouvrent la page Stripe | Reviennent | Paiement réussi vu |
|---|---|---|---|---|
| iPhone | 275 | 39 | 27 | 2 |
| Android | 273 | 12 | 9 | 0 |

### Conforme

- **Événements et étapes** : aucun nom lu par Cockpit n'a été renommé ou supprimé. Pas de nouvelle étape d'onboarding.
- **Versions** : les builds actuels (Android 515191, iPhone 516266) ne sont pas marqués « test ».
- **Adapty arrive** : dernier événement le 27/12 à 23h13. Sur les achats, essais et renouvellements des 40 dernières heures, chaque double Adapty / RevenueCat n'est compté qu'une fois.
- **Produits** : premiers essais Android sur `zest_premium_monthly_trial3` (3 le 27/12), rangé en mensuel par son nom.
- **Sources** : toutes en succès, sauf les ventes App Store (erreur 500 d'Apple, dernier succès le 12/12). TikTok et Instagram attendent une connexion. Publication équipe à 00h29, après la relance. Les 4 morceaux de l'accès complet d'Adam sont présents. Aucun calcul en base n'a échoué en 24 h.

### Autres écarts

1. **MRR et abonnés** viennent toujours de RevenueCat seul (309 abonnés, 2 965 $ de MRR). Deux essais iPhone connus d'Adapty seul (24/12 et 27/12) et un renouvellement Android du 21/12 n'y sont pas.
2. **À l'inverse, Adapty n'a pas tout** : depuis le 22/12, 8 achats ou renouvellements ne sont connus que de RevenueCat, dont deux annuels à environ 75 $. Passer le MRR sur Adapty aujourd'hui en perdrait.
3. **Achats qui échouent dans l'app** le 27/12 : 4 téléphones, dont 3 par la boutique (raison « adapty_failed »). `purchase_still_waiting` (achat sans réponse) : 8 téléphones.
4. **Pas encore lus par Cockpit** : le test « Stripe contre Apple / Google » (`pw_pay`), les événements `web_checkout_*` et `purchase_still_waiting`.

### Corrigé

- **Cockpit relancé à 00h15 et passé en 0.2.55.** Le Tableau de bord a été recalculé à 00h29 avec la correction. Par construction, il n'installe une nouvelle version qu'à son démarrage ou au bouton « Actualiser » : après chaque publication, il faut le relancer.
- **Aucun changement de code**, donc pas de nouvelle version ni de nouveaux tests cette nuit.

### Questions pour Adam / Grégoire

1. **Paiement web Android** : quelqu'un peut-il faire un essai réel sur Android, et faut-il couper Stripe sur Android en attendant ?
2. **MRR et abonnés : passer sur Adapty ?** Attendre la fin de l'import de l'historique (vers le 29/12), puis comparer les deux listes avant de changer.
3. **Lancer Cockpit tout seul à l'ouverture de Windows** : un réglage de démarrage « Cockpit » est visible ce soir, mais je n'ai pas pu confirmer que Windows le voit. L'un de vous l'a-t-il ajouté ? À vérifier au prochain redémarrage du PC.
4. **Test « Stripe contre Apple / Google »** : ajouter un tableau dans Cockpit, ou la page de Noam suffit ?
5. Toujours ouvertes : essai web du 25/12 à 14h50, test de l'équipe ? Groupes mensuel 3 jours / annuel 7 jours dans Cockpit ? Essais web annulés en quelques minutes. Essais web iPhone à compter dans « iPhone » ? Produit Stripe `prod_VVn9RSjBXI7xtP` annuel ou mensuel ? RevenueCat sur le nouveau compte Google Play. Rapports de ventes Apple (erreur 500).

## 27/12/2026

Contrôle fait entre 10h06 et 10h30 (heure de Paris) : le PC était éteint à minuit. Branche de l'app lue : **`unified-ios-android`** (c4ca6c4b, 26/12 à 22h40), plus récente que `adapty-unified` (14/12). Depuis hier : Courses avec budget, base mondiale d'ingrédients, images lues sur R2, version 2.2.14. Rien ne change dans les événements, l'onboarding ou les produits vendus.

### À retenir

1. **Cockpit est resté arrêté 31 heures**, du 26/12 à 02h55 au 27/12 à 10h09. Adam a vu des chiffres figés au 26/12 à 02h54, sauf En direct et New data.
2. **Un paiement était compté deux fois** : un renouvellement Google Play de 16 $ du 23/12. C'est corrigé.
3. **La 2.2.13 iPhone est chez les clients** depuis le 26/12 vers 17h25, avec le test « Stripe contre Apple ». Le paiement web y marche ; sur Android, toujours aucun paiement web réussi vu par l'app.

| Page de paiement Stripe, le 26/12 (appareils) | Ouvrent | Reviennent dans l'app | Paiement réussi |
|---|---|---|---|
| iPhone | 14 | 12 | 2 |
| Android | 30 | 21 | 0 |

| Ouvrent l'onboarding (téléphones par jour) | 24/12 | 25/12 | 26/12 |
|---|---|---|---|
| iPhone | 237 | 91 | 112 |
| Android | 331 | 268 | 223 |

### Conforme

- **Événements et étapes** : aucun nom lu par Cockpit n'a été renommé ou supprimé. Pas de nouvelle étape d'onboarding.
- **Versions** : les builds actuels (Android 515191, iPhone 516266) ne sont pas marqués « test ».
- **Adapty arrive** : dernier événement le 27/12 à 09h04. Tous les achats, essais et renouvellements Adapty des 48 h sont aussi chez RevenueCat et comptés une fois.
- **Produits** : aucun nouveau.
- **Sources** : toutes en succès après relance, sauf les ventes App Store (erreur 500 d'Apple, dernier succès le 12/12). TikTok et Instagram attendent une connexion. Publication équipe à 10h18. Les 4 morceaux de l'accès complet d'Adam sont présents. Aucun calcul en base n'a échoué en 35 h.

### Autres écarts

1. **MRR et abonnés** viennent toujours de RevenueCat seul (310 abonnés, 2 993 $ de MRR). Un essai iPhone du 24/12, connu d'Adapty seul, n'y est pas.
2. **RevenueCat signale des paiements Google Play en retard** : jusqu'à 20 jours après le paiement pour l'un d'eux. L'annuel de 74,70 $ payé le 19/12 est arrivé le 26/12.
3. **Pas encore lus par Cockpit** : le test « Stripe contre Apple / Google » (`pw_pay`), les événements `web_checkout_*`, et `purchase_still_waiting` (achat sans réponse, 6 fois depuis le 26/12).
4. **Version Mac 0.2.54** : la relance d'hier a échoué, elle n'est jamais sortie. La 0.2.55, sortie sur Mac, la remplace.

### Corrigé

- **Double comptage** : un achat ou un renouvellement avec le même numéro de transaction chez Adapty et RevenueCat ne compte qu'une fois, même signalé tard (avant : 3 jours d'écart au plus). Corrigé en base (v43, vérifié sur la ligne en cause) et dans la source « blocs ». Commit `886b30c`, 247 tests passent.
- **Cockpit relancé** à 10h09.
- **Version 0.2.55 publiée pour Windows et Mac** (Mac au deuxième essai, prête à 11h00). La correction en base vaut déjà pour tout le monde.

### Questions pour Adam / Grégoire

1. **Lancer Cockpit tout seul à l'ouverture de Windows ?** 52 heures d'arrêt en trois jours.
2. **MRR et abonnés : passer sur Adapty ?** L'import de l'historique RevenueCat dans Adapty doit se terminer vers le 29/12. Attendre sa fin avant de changer.
3. **Paiement web Android** : 30 appareils ouvrent la page, aucun paiement réussi vu. Quelqu'un peut-il faire un essai réel sur Android ?
4. **Test « Stripe contre Apple / Google »** : ajouter un tableau dans Cockpit, ou la page de Noam suffit ?
5. Toujours ouvertes : essai web du 25/12 à 14h50, test de l'équipe ? Groupes mensuel 3 jours / annuel 7 jours dans Cockpit ? Essais web annulés en quelques minutes. Essais web iPhone à compter dans « iPhone » ? Produit Stripe `prod_VVn9RSjBXI7xtP` annuel ou mensuel ? RevenueCat sur le nouveau compte Google Play. Rapports de ventes Apple (erreur 500).

## 26/12/2026

Contrôle fait entre 00h11 et 00h20 (heure de Paris). Branche de l'app lue : **`unified-ios-android`** (94633a2e, 25/12 à 20h15), plus récente que `adapty-unified` (14/12). Depuis hier : passage en 2.2.13 et page des chiffres de Noam, rien d'autre dans l'app.

### À retenir

1. **Cockpit est resté arrêté 21 heures**, du 25/12 à 03h01 au 26/12 à 00h12. Le PC a été éteint à 03h01, rallumé à 10h47, puis il a planté vers 20h48. Cockpit ne se relance pas avec Windows. Adam a vu des chiffres figés à 03h00.
2. **Paiement web Android : aucun essai de client le 25/12.** 48 téléphones ont ouvert la page Stripe. Le seul essai web reçu ce jour-là tombe à la même minute (14h50) qu'un essai fait depuis TestFlight, donc très probablement un test de l'équipe.
3. **Nouveaux débuts iPhone en forte baisse** (tableau). La baisse vient surtout de France. Noël, ou publicité coupée ? Rien n'indique un problème de mesure, mais la cause n'est pas vérifiée.

| Ouvrent l'onboarding (téléphones par jour) | 23/12 | 24/12 | 25/12 |
|---|---|---|---|
| iPhone | 324 | 224 | 82 |
| Android | 412 | 325 | 262 |

### Conforme

- **Événements et étapes** : tous les noms lus par Cockpit arrivent encore. Pas de nouvelle étape d'onboarding ou de paywall.
- **Build Android 515191** (2.2.12 actuelle) : ses clients ne sont plus marqués « test ». La 2.2.13 iPhone n'est vue que dans TestFlight.
- **Adapty arrive** : dernier événement le 26/12 à 00h06. Sur les achats, essais et renouvellements des 48 h, chaque double Adapty / RevenueCat n'est compté qu'une fois.
- **Produits** : premiers essais iPhone sur `zest_premium_annual_7999_trial7`, le nom contient « annual », donc rangé en annuel.
- **Sources** : toutes en succès après relance, sauf les ventes App Store (erreur 500 d'Apple, dernier succès le 12/12). TikTok et Instagram attendent une connexion. Publication équipe à 00h16. Les 4 morceaux de l'accès complet d'Adam sont présents. Aucun calcul en base n'a échoué en 24 h.

### Autres écarts

1. **Abonnements connus d'Adapty seulement** : toujours 3 depuis le 8/12, absents du MRR et du nombre d'abonnés (311 abonnés, 3 023 $ de MRR affichés).
2. **Nouveautés que Cockpit ne lit pas encore** : le test « Stripe contre Apple / Google » (`pw_pay`) a démarré le 25/12 à 15h30, avec une valeur en plus, `stripe_secours` (envoyé sur Stripe faute de produits). Aussi `web_checkout_cancelled` et `web_checkout_success`. La page des chiffres de Noam montre déjà ce test.

### Corrigé

- **Cockpit relancé** à 00h12.
- **Version Mac 0.2.54** : elle avait échoué hier (pas de machine Mac libre chez GitHub). Fabrication relancée, encore en attente à 00h16, résultat non vérifié. En attendant, le Mac d'Adam reste en 0.2.53 au mieux.
- **Aucun changement de code**, donc pas de nouvelle version ni de nouveaux tests cette nuit.

### Questions pour Adam / Grégoire

1. **Lancer Cockpit tout seul à l'ouverture de Windows ?** Les coupures d'hier viennent de là.
2. **MRR et abonnés : passer sur Adapty avant le retrait de RevenueCat ?** Le contrôle d'hier donnait le 29/12 ; je n'ai pas retrouvé cette date dans l'app cette nuit. À confirmer.
3. **Paiement Stripe et test « Stripe contre Apple / Google »** : ajouter un tableau dans Cockpit, ou la page de Noam suffit ?
4. **Baisse iPhone** : une publicité a-t-elle été coupée le 24 ou le 25/12 ?
5. **Essai web du 25/12 à 14h50** : est-ce bien un test de l'équipe ? Il est compté comme un vrai essai.
6. Réglé : la page de Noam (`paywall_stats`) compte maintenant le build 514600.
7. Toujours ouvertes : groupes mensuel 3 jours / annuel 7 jours dans Cockpit ? Essais web annulés en quelques minutes. Essais web depuis un iPhone à compter dans « iPhone » ? Produit Stripe `prod_VVn9RSjBXI7xtP` annuel ou mensuel ? RevenueCat sur le nouveau compte Google Play. Rapports de ventes Apple (erreur 500).

## 25/12/2026

Contrôle fait entre 00h12 et 01h05 (heure de Paris). Branche de l'app lue : **`unified-ios-android`** (e9bd5274, 24/12 à 18h00), plus récente que `adapty-unified` (14/12).

### À retenir

1. **La 2.2.12 Android est sortie elle aussi en mode test** (build 514600) : 107 nouveaux clients du Play Store étaient ignorés par Cockpit le 24/12. C'est corrigé et la journée est reprise. Le build suivant (515191), arrivé le 24/12 vers 20h15, est normal.
2. **Cockpit était encore arrêté**, depuis le 24/12 à 21h34. Relancé à 00h13. Adam a vu des chiffres vieux de 2 h 40.
3. **À décider avant le 29/12** : le MRR et le nombre d'abonnés affichés viennent seulement de RevenueCat, que l'app doit retirer (question 1).

| Android, 24/12 | Avant correction | Après |
|---|---|---|
| Appareils actifs | 346 | 452 |

### Conforme

- **Événements** (24 h) : aucun nom d'événement ou d'étape lu par Cockpit n'a changé ou disparu depuis hier.
- **Adapty arrive** : dernier événement le 24/12 à 22h02. Sur les achats, essais et renouvellements des 48 h, chaque double Adapty / RevenueCat n'est compté qu'une fois.
- **Produits** : rien de nouveau. Un premier essai iPhone sur `zest_premium_annual_5999_trial7`, bien rangé en annuel.
- **Sources** : toutes en succès après relance, sauf les ventes App Store (erreur 500 d'Apple, dernier succès le 12/12). TikTok et Instagram attendent une connexion. Publication équipe à 00h20. Les 4 morceaux de l'accès complet d'Adam sont présents. Tous les calculs en base passent.

### Autres écarts trouvés

1. **Abonnements connus d'Adapty seulement** : 3 depuis le 8/12 (2 Android, 1 essai iPhone du 24/12). Ils sont dans les ventes et les essais, mais pas dans le MRR ni le nombre d'abonnés. Ça va augmenter avec la prochaine version, où les achats App Store et Google Play passent par Adapty seul.
2. **Paiement web Android** : sur le build 514600, 31 appareils ont ouvert la page Stripe, l'app n'a vu aucun paiement réussir. À regarder côté app.
3. **Deux annulations web comptées deux fois le 24/12** : l'app a renvoyé à Adapty des annulations du 20 et du 23/12. Pas d'effet sur l'argent ni sur le nombre d'essais. Pas corrigé.
4. **Nouveautés de l'app que Cockpit ne lit pas encore** : le test « Stripe contre Apple / Google » de Noam (`pw_pay`, réglé à 0 % par défaut), `purchase_still_waiting` (achat sans réponse), `web_checkout_already_subscribed` (déjà abonné).

### Corrigé

- **Clients du build 514600 comptés** : même règle que la nuit dernière, 15 fonctions Cockpit en base (v42) et la source « blocs ». Les lignes du 24/12 sont reprises. 246 tests passent, et la source a été essayée sur les vraies données.
- **Cockpit relancé** à 00h13, puis passé en 0.2.54 à 00h45. Cette fois il s'est rouvert tout seul. Commit `c6a768a`.
- **Version 0.2.54 publiée pour Windows, pas encore pour Mac** : GitHub n'avait aucune machine Mac disponible, deux essais annulés. Un troisième est lancé à 01h05, résultat non vérifié. Les corrections en base valent déjà pour tout le monde.

### Questions pour Adam / Grégoire

1. **MRR et abonnés : passer sur Adapty avant le retrait de RevenueCat ?** Une note dans le code de l'app donne le 29/12. Sans changement, ces deux chiffres se figeront ou baisseront à tort.
2. **Page des chiffres de Noam** (`paywall_stats`) : elle écarte encore le build 514600. Elle appartient à l'app, pas touchée. Faut-il y ajouter la même exception ?
3. **Page de paiement Stripe** : les événements `web_checkout_*` arrivent maintenant. Ajouter le tableau (ouvrent, reviennent, paient, abandonnent) ?
4. **Lancer Cockpit tout seul à l'ouverture de Windows**, et le relancer s'il s'arrête ? 4e arrêt en 5 jours.
5. Toujours ouvertes : les groupes des tests de Noam (mensuel 3 jours / annuel 7 jours, et maintenant Stripe contre Apple / Google) à ajouter dans Cockpit ? Essais web annulés en quelques minutes. Essais web depuis un iPhone à compter dans « iPhone » ? Produit Stripe `prod_VVn9RSjBXI7xtP` annuel ou mensuel ? RevenueCat sur le nouveau compte Google Play. Rapports de ventes Apple (erreur 500).

## 24/12/2026

Contrôle fait entre 09h38 et 10h00 (heure de Paris) : le PC était éteint à minuit. Branche de l'app lue : **`unified-ios-android`** (416fb1d8, 23/12), plus récente que `adapty-unified` (14/12). La version 2.2.12 est écrite mais pas encore chez les clients.

### À retenir

1. **Cockpit ne comptait presque plus Android depuis le 20/12.** La 2.2.11 Android du Play Store a été fabriquée en mode test : tous ses clients arrivaient marqués « test » et Cockpit les écartait. C'est corrigé, et les jours passés sont repris.
2. **L'écran des paywalls et des segments était figé depuis le 20/12 à 13h12** : son calcul était trop long et échouait toutes les 30 minutes. Les contrôles précédents ne l'avaient pas vu. C'est réparé.

| Appareils Android actifs | Avant correction | Après |
|---|---|---|
| 21/12 | 146 | 616 |
| 22/12 | 64 | 626 |
| 23/12 | 52 | 554 |

### Conforme

- **Événements** (24 h) : aucun nom d'événement ou d'étape lu par Cockpit n'a changé ou disparu.
- **Produits** : les deux nouveaux de la 2.2.12 (`zest_premium_monthly_trial3`, `zest_premium_annual_7999`) contiennent « monthly » et « annual » : Cockpit les range tout seul en mensuel et annuel.
- **Adapty arrive** : dernier événement le 24/12 à 09h04. Sur les achats, renouvellements et annulations des 48 h, chaque double Adapty / RevenueCat n'est compté qu'une fois.
- **Essais web** : les 3 essais Stripe reçus depuis le 23/12 à 15h58 sont chez Adapty et chez RevenueCat. Le changement de l'app fonctionne.
- **Sources** : toutes en succès après relance, sauf les ventes App Store (erreur 500 d'Apple, dernier succès le 12/12). TikTok et Instagram attendent une connexion. Publication équipe à 09h49. Morceaux de l'accès complet d'Adam présents.

### Autres écarts trouvés

1. **Cockpit était arrêté depuis le 23/12 à 01h00** : le PC a redémarré à 01h01 et Cockpit ne se relance pas tout seul. Adam a vu des chiffres vieux de près de 33 h.
2. **Android 2.2.11 : beaucoup d'achats lancés, presque aucun abouti.** Depuis le 20/12, 307 appareils ont lancé un achat, l'app en a vu aboutir 2, et le Play Store n'a envoyé aucun nouvel achat. La plupart partent vers le paiement web. À regarder côté app.
3. **Encore sans les clients Android 2.2.11** : la partie des liens (créateurs) calculée sur la vue `analytics.events`, et l'envoi vers PostHog. Ces éléments appartiennent à l'app, pas touchés.
4. **Nouveau test de Noam** (2.2.12) : mensuel 3 jours gratuits contre annuel 7 jours. Cockpit compare les accès et les prix, pas encore ces deux groupes (question 2).
5. **Après une mise à jour, Cockpit se ferme et ne se rouvre pas.** Vu à 10h19 en passant en 0.2.53 sur le PC de Grégoire : 7 minutes plus tard il n'était toujours pas rouvert. Une réouverture de secours existe dans le code (`maj.rs`), elle n'a pas marché ; cause pas encore trouvée. Il s'était aussi arrêté vers 09h57, sans plantage ni veille, raison inconnue.

### Corrigé

- **Clients Android 2.2.11 comptés** : même règle que la page des chiffres de Noam, limitée à ce seul build. 15 fonctions Cockpit en base (v40) et la source « blocs ». Du 20 au 24/12 repris. Les 2 téléphones installés à la main sont comptés aussi (sur environ 1 400).
- **Calcul des paywalls et segments** réécrit (v41) : environ 30 s au lieu d'échouer après 2 minutes. Même résultat vérifié sur 109 appareils.
- **Cockpit relancé**, en 0.2.53 depuis 10h27. Version publiée pour Windows et Mac (la 0.2.52 n'était jamais sortie sur Mac). Commit `d17b886`, 246 tests passent.

### Questions pour Adam / Grégoire

1. **Lancer Cockpit tout seul à l'ouverture de Windows ?** C'est la 3e fois en 4 jours qu'il reste arrêté.
2. **Test de Noam (mensuel 3 jours / annuel 7 jours)** : ajouter ces deux groupes au tableau du test dans Cockpit ?
3. **Prochaine version Android** : vérifier qu'elle n'est plus fabriquée en mode test (`ZEST_TEST_BANNERS`), sinon ses clients seront de nouveau ignorés.
4. Toujours ouvertes : tableau de la page de paiement Stripe ; essais web annulés en quelques minutes ; essais web depuis un iPhone à compter dans « iPhone » ? Produit Stripe `prod_VVn9RSjBXI7xtP` annuel ou mensuel ? RevenueCat sur le nouveau compte Google Play. Rapports de ventes Apple (erreur 500).

## 23/12/2026

Contrôle fait entre 00h05 et 00h30 (heure de Paris). Branche de l'app lue : **`unified-ios-android`** (c64651d8, 22/12 à 20h42), plus récente que `adapty-unified` (14/12). Changements depuis hier : suivi détaillé de la page de paiement Stripe, corrections de plantages, Adapty prévenu avant chaque paiement web, dates des renouvellements Adapty corrigées côté serveur.

### Conforme

- **Événements** (24 h, hors tests) : `onboarding_step_viewed` 8 621, `onboarding_completed` 244, `paywall_shown` 431, `scan_completed` 481, `purchase_started` 102, `trial_started` 2, `purchase_completed` 2. Aucun nom d'événement, d'étape ou de produit lu par Cockpit n'a changé ou disparu.
- **Adapty arrive** : dernier événement reçu le 22/12 à 23h26. Un achat web sans essai (Stripe) le 22/12 à 19h38, vu par Adapty et RevenueCat : **compté une seule fois** (correction d'hier). Tous les événements App Store et Stripe d'Adapty des 48 h ont leur double RevenueCat écarté ; les événements Android (seulement chez Adapty) sont bien gardés.
- **Sources** : toutes en succès après relance, sauf les ventes App Store (erreur 500 d'Apple depuis le 12/12). Publication équipe à 00h22. Morceaux de l'accès complet d'Adam présents (avis, À traiter, fil, réglages).

### Écarts trouvés

1. **Cockpit ne tournait plus** depuis le 22/12 à 14h25 : Adam a vu des chiffres vieux de près de 10 h.
2. **Nouveaux événements `web_checkout_*`** dans l'app (ouverture de la page Stripe, retour, réussite, annulation, abandon, délai dépassé, appuis répétés). Ils ne sont pas encore en production (aucun reçu) et Cockpit ne les lit pas encore.
3. **Essais web surtout chez RevenueCat** : 8 essais Stripe en 48 h chez RevenueCat, 1 seul chez Adapty. Le changement d'hier soir dans l'app (Adapty prévenu avant le paiement) devrait corriger ça : à revérifier demain.
4. **Chiffre « argent »** (brut et net RevenueCat) : coupure réseau vers RevenueCat à 00h17, dernier succès le 22/12 à 13h55 (moins de 24 h). Se refera à la prochaine collecte.

### Corrigé

- **Cockpit relancé** (0.2.52). Collecte à 00h15, publication équipe à 00h22.
- Aucun changement de code : aucun écart sûr à corriger.

### Questions pour Adam / Grégoire

1. **Page de paiement Stripe** : faut-il un tableau dans Cockpit avec les nouveaux événements (combien ouvrent la page, combien paient, annulent, abandonnent) ? Si oui, dès que la version qui les contient sera chez les clients.
2. Toujours ouvertes : essais web annulés en quelques minutes ; essais web depuis un iPhone à compter dans « iPhone » ? Produit Stripe `prod_VVn9RSjBXI7xtP` annuel ou mensuel ? RevenueCat sur le nouveau compte Google Play. Veille du PC la nuit (2e nuit où Cockpit s'arrête). Rapports de ventes Apple (erreur 500).

## 22/12/2026

Contrôle fait entre 00h12 et 00h40 (heure de Paris). Branche de l'app lue : **`unified-ios-android`** (849421c6, 21/12 à 15h32), plus récente que `adapty-unified` (14/12). Un seul changement depuis hier : le paiement web envoie maintenant un identifiant à Adapty même sans compte connecté. Aucun nom d'événement, d'étape ou de produit n'a changé.

### Conforme

- **Événements** (24 h, hors tests) : `onboarding_step_viewed` 10 410, `onboarding_completed` 298, `paywall_shown` 506, `scan_completed` 657, `purchase_started` 68. Les événements rares absents depuis 24 h (`purchase_failed`, `post_purchase_auth_*`…) sont toujours dans le code de l'app : il n'y en a juste pas eu.
- **Adapty arrive** : dernier événement le 21/12 à 21h37 (moins de 48 h). **Premier essai jamais reçu d'Adapty** : un essai web (Stripe) le 21/12 à 05h59.
- **Sources** : toutes en succès depuis moins de 24 h, sauf les ventes App Store (erreur 500 d'Apple depuis le 12/12). Publication équipe à 00h10, il y a 3 minutes. Morceaux de l'accès complet d'Adam présents (avis, À traiter, fil, réglages). Cockpit tourne.

### Écarts trouvés

1. **Un essai web compté deux fois** : l'essai Stripe du 21/12 à 05h59 est arrivé chez Adapty (avec le compte Zest) et chez RevenueCat 9 s plus tard (avec un identifiant anonyme). Cockpit ne voyait rien en commun et gardait les deux. Avec le changement d'hier dans l'app, ça va se répéter à chaque paiement web.
2. **iPhone : 1 seul essai App Store en 24 h** (le 2e jour de suite très bas) ; les essais passent par le web : 5 essais Stripe le 21/12, dont 2 annulés dans les 7 minutes.
3. **Ventes Android** toujours absentes chez RevenueCat (depuis le 16/12).

### Corrigé

- **Doublon des paiements web** : un essai, achat ou annulation web vu par Adapty et par RevenueCat (même type, même produit, moins d'une heure d'écart) ne compte plus qu'une fois. Corrigé dans la vue en ligne (`cockpit_stats.store_events_uniques`, v39, appliquée) et dans Cockpit (`blocs.rs`), avec un test. Commit sur `controle/20261222`, fusionné dans `zest`, publié en **0.2.52** (Windows et Mac fabriqués par GitHub, environ 20 min).

### Questions pour Adam / Grégoire

1. **Essais web annulés en quelques minutes** (2 sur 5 le 21/12) : la personne annule-t-elle elle-même sur la page Stripe, ou est-ce un retour automatique ? À regarder dans Stripe.
2. Toujours ouvertes : essais web depuis un iPhone à compter dans « iPhone » ? Produit Stripe `prod_VVn9RSjBXI7xtP` annuel ou mensuel ? RevenueCat sur le nouveau compte Google Play (urgent, 6 jours sans ventes Android). Veille du PC la nuit. Rapports de ventes Apple (erreur 500).

## 21/12/2026

Contrôle fait entre 00h12 et 00h40 (heure de Paris). Branche de l'app lue : **`unified-ios-android`** (06ed48de, 20/12 à 13h46) : elle contient tout `adapty-unified`. **Nouveau : la 2.2.11 iPhone est chez les clients** (145 appareils en 24 h, pas des tests). Android reste en 2.2.10.

### À traiter en premier

1. **Aucun essai iPhone enregistré le 20/12** (5 à 8 par jour avant). Avec la 2.2.11, le paywall envoie surtout vers le **paiement web** : 11 achats lancés « web », 1 seul « App Store ». Résultat : **1 seul essai** (Stripe, annulé 4 h après), 0 achat App Store, 0 chez Adapty. La 2.2.10 iPhone n'a fait aucun essai non plus ce jour-là (15 lancés, 15 annulés). À regarder côté app : le paiement web a-t-il échoué pour les 10 autres ? L'app ne dit pas ce qu'ils sont devenus.
2. **Adapty n'a jamais envoyé un seul nouvel essai ou achat** depuis son branchement le 14/12 : seulement des renouvellements, annulations et expirations d'abonnés existants. La traduction des noms d'Adapty est pourtant prête côté serveur. Tant qu'aucun achat ne passe par Adapty, les ventes de la 2.2.11 n'arrivent que par Stripe (via RevenueCat).
3. **Ventes Android toujours absentes** depuis le 16/12 (RevenueCat pas autorisé sur le compte Google Play de My Star LLC) : 1 essai Android vu par l'app le 20/12, 0 chez RevenueCat.

### Conforme

- **Événements** : ceux du parcours principal arrivent (24 h : `onboarding_step_viewed` 11 816, `onboarding_completed` 325, `paywall_shown` 674, `scan_completed` 633, `purchase_started` 49). L'app émet toujours `trial_started` et `purchase_completed`.
- **Changements d'hier dans l'app** : plus d'écran « Ne manquez rien », plus de case « offres » au départ, plus de cadeau en quittant Zest Premium ni après 2 minutes. Aucun nom d'événement lu par Cockpit n'a changé. Les lignes « cadeau en quittant Premium » et « offre après 2 minutes » vont descendre à 0 avec la 2.2.11 : c'est voulu.
- **Produits** : les nouveaux produits de la 2.2.11 (`annual_5999_trial7`, `annual_7999_trial7`, `monthly_notrial`, `annual_winback`) sont reconnus par Cockpit (annuel, mensuel, -50 %).
- **Pas de double compte** RevenueCat + Adapty depuis le 15/12. Les seuls doublons possibles viennent de l'import du 14/12 (question déjà ouverte).
- **Sources** : toutes en succès après relance, sauf les ventes App Store (erreur 500 d'Apple depuis le 12/12). Morceaux de l'accès complet d'Adam présents (avis, À traiter, fil, réglages).

### Autres écarts trouvés

1. **Cockpit ne tournait plus** : dernière collecte et dernière publication le 20/12 à 04h23, au moment où le PC s'est mis en veille. Adam a vu des chiffres vieux de près de 20 h.
2. **Les essais payés sur le web depuis un iPhone ne comptent pas dans « iPhone »** : Cockpit les range à part (« web »). Avec la 2.2.11, une bonne partie des ventes iPhone passera par là (question 1).
3. **Le produit Stripe** (`prod_VVn9RSjBXI7xtP`) n'est pas reconnu comme annuel ou mensuel dans les tableaux des paywalls (question 2).

### Corrigé

- **Cockpit relancé** depuis le Bureau Windows, mis à jour en **0.2.51**. Collecte complète à 00h20, publication équipe à 00h23. Une deuxième copie lancée par la mise à jour a été fermée.
- Aucun changement de code : aucun écart sûr à corriger.

### Questions pour Adam / Grégoire

1. **Les essais payés sur le web depuis un iPhone** : faut-il les compter dans « iPhone » (en plus de « web ») ? Avec la 2.2.11, c'est le principal chemin de paiement iPhone.
2. **Produit Stripe `prod_VVn9RSjBXI7xtP`** : c'est l'annuel ou le mensuel ? Pour le ranger dans le bon tableau.
3. **Paiement web de la 2.2.11** : 11 lancés, 1 essai. Normal ou panne ? À vérifier dans Stripe.
4. **Grégoire, RevenueCat sur le nouveau compte Google Play : toujours urgent** (5 jours sans ventes Android).
5. **Veille du PC la nuit** : le PC s'est endormi à 04h23 et Cockpit s'est arrêté. Faut-il empêcher la veille, ou faire publier Cockpit par un autre ordinateur ?
6. Questions toujours ouvertes : lecture des rapports du nouveau compte Google Play, abonnés Adapty ou RevenueCat, testeurs payés, démarrage de Cockpit avec Windows, import Adapty du 14/12, rapports de ventes Apple.

## 20/12/2026

Contrôle fait entre 00h12 et 01h05 (heure de Paris). Branche de l'app lue : **`unified-ios-android`** (eff721d2, 19/12 au soir) : elle contient tout `adapty-unified`, et 37 commits de plus depuis hier. Les clients ont toujours la 2.2.10 (et quelques 2.2.9) ; la 2.2.11 ne tourne que sur des appareils de test.

### À traiter en premier

**Les ventes Android n'arrivent plus depuis le 16/12 à 09h57.** Ce jour-là, Zest est passée sur le compte Google Play de My Star LLC, et RevenueCat n'a pas été autorisé sur ce nouveau compte. Il ne peut donc plus vérifier les achats Android.

- L'app a vu **5 essais Android** du 17 au 19/12 ; RevenueCat et Cockpit en comptent 0.
- **Chiffres Android faux depuis le 16/12** : essais, revenu et ventes à 0 ; abonnés (59) et essais en cours (10) figés. Les totaux iPhone + Android sont donc faux aussi.
- **Risque non vérifié** : Google rembourse un achat qui n'est pas confirmé sous 3 jours. À regarder dans les commandes Google Play pour ces 5 personnes.
- **Ce n'est pas corrigé** : il faut donner un accès dans la Play Console (question 1).

### Conforme

- **Événements** : ceux du parcours principal arrivent (24 h : `onboarding_step_viewed` 12 112, `onboarding_completed` 338, `paywall_shown` 700, `scan_completed` 875, `purchase_started` 41, `trial_started` 7, `purchase_completed` 7). Depuis hier, aucun événement ajouté ni retiré dans l'app.
- **Forte hausse hier** : 306 appareils ont fini l'onboarding, contre 136 la veille. Elle est répartie sur la journée, iPhone et Android, surtout en France : rien n'indique un double compte.
- **Abonnés iPhone** : 253, lus chez RevenueCat seul. Les 6 essais iPhone d'hier sont les mêmes dans l'app et chez RevenueCat. Total affiché : 313 abonnés, 53 essais en cours, 3 071 $ de MRR brut (part Android figée, voir plus haut).
- **Adapty** : dernier événement le 19/12 à 18h36, source lue sans erreur. Sur 7 jours, aucun événement compté deux fois avec RevenueCat.
- **Produits** : les produits vendus ces 3 derniers jours sont reconnus.
- **Calculs du serveur** : aucun échec sur 24 h.

### Autres écarts trouvés

1. **Cockpit s'est arrêté à 22h25** : Adam a vu des chiffres vieux de 2 h. Cause très probable : Cockpit avait été ouvert depuis l'app Claude, et celle-ci a redémarré à 22h27. Il se ferme alors avec elle.
2. **Téléchargements Google Play arrêtés au 13/12** : Cockpit ne lit que les rapports de l'ancien compte Google Play (question 2). Les installations mesurées par l'app, elles, continuent.
3. **Ventes App Store toujours en panne** : erreur 500 d'Apple, dernier succès le 12/12 à 23h30.
4. **Création d'un autre Zest** : ses pages étaient mélangées à celles de l'onboarding dans Suivi.

### Corrigé

- **Cockpit relancé** par le Bureau Windows, sans lien avec l'app Claude. Publication encore à jour à 00h59. Les morceaux de l'accès complet d'Adam sont là (avis, À traiter, fil, réglages) ; le Plan est toujours vide sur ce PC.
- **Création d'un autre Zest** : elle a son propre tableau dans Suivi. Test ajouté ; les 244 tests Rust et les 35 tests des écrans passent. Commit 69049ea, publié en **Cockpit 0.2.51** (Windows et Mac fabriqués). Ce PC tourne encore en 0.2.50 : cliquer « Actualiser ».

### À prévoir quand la 2.2.11 sortira

- **Testeurs payés** : chacun doit scanner 100 produits. Avec la version des stores, leurs scans ne seront pas marqués comme tests et gonfleront les chiffres.
- Les réponses « Fini les doutes » et « Ressenti » données en créant un autre Zest portent le même nom que celles de l'onboarding : elles s'y ajouteront.
- Les points des jours précédents restent valables.

### Questions pour Adam / Grégoire

1. **Grégoire, d'accord pour autoriser RevenueCat sur le nouveau compte Google Play ? Urgent.** La demande t'avait été faite le 17/12. Dans la Play Console de My Star LLC, « Utilisateurs et autorisations » : inviter le compte de service de RevenueCat avec trois droits (infos de l'app, données financières, commandes et abonnements), puis « Check credentials » dans RevenueCat.
2. **D'accord pour que Cockpit lise aussi les rapports du nouveau compte Google Play ?** Il lui faut une clé avec le droit de lire les rapports.
3. **Abonnés de la prochaine version** : d'où doivent-ils venir, Adapty ou RevenueCat ? Le compte d'abonnés Adapty reste inutilisable (il affiche -2).
4. **Testeurs payés** : faut-il les écarter des chiffres ?
5. **Démarrage de Cockpit avec Windows, import Adapty du 14/12, test croix × prix, autre ordinateur qui publiait, rapports de ventes Apple** : questions toujours ouvertes.

## 19/12/2026

Contrôle fait entre 00h12 et 00h50 (heure de Paris). Branche de l'app lue : **`unified-ios-android`** (0cef3751, 18/12 au soir) : elle contient tout `adapty-unified`. Les clients ont toujours la 2.2.10 (et quelques 2.2.9) ; la 2.2.11 ne tourne que sur 6 appareils de test.

### Conforme

- **Événements** : ceux du parcours principal arrivent (24 h : `onboarding_step_viewed` 5 093, `onboarding_completed` 137, `paywall_shown` 390, `scan_completed` 490, `purchase_started` 40, `trial_started` 11, `purchase_completed` 12). Depuis hier, l'app n'a retiré aucun événement.
- **Abonnés** : 317 abonnés, 51 essais en cours et 3 137 $ de MRR brut, lus chez RevenueCat seul.
- **Adapty** : dernier événement le 18/12 à 23h13, source lue sans erreur. Sur 6 jours, aucun achat, renouvellement ou arrêt compté deux fois avec RevenueCat.
- **Produits** : ventes récentes sur `zest_premium_monthly` et `zest_premium_annual`, reconnus.
- **Calculs du serveur** : aucun échec sur 24 h.
- **Version Mac 0.2.49** : fabriquée.

### Écarts trouvés

1. **Adam voyait des chiffres vieux de 20 h.** Cette fois la cause est trouvée : le PC a été **éteint depuis le menu Démarrer le 18/12 à 03h48**, ce qui ferme Cockpit. À la réouverture de session (12h51), **Windows ne l'a pas relancé** : d'après son journal, il n'a pas essayé. L'inscription « ouvrir au démarrage » semble n'exister que dans la copie de réglages propre à l'app Claude.
2. **Nouvelle page « Pays » dans l'onboarding** (18/12) : elle remplace « Enchanté ». Cockpit ne la connaissait pas.
3. **Changements de langue** : Cockpit disait que l'app ne les envoyait pas. C'est faux : 35 en 7 jours.
4. **Ventes App Store toujours en panne** : erreur 500 d'Apple, dernier succès le 12/12 à 23h30.

### Corrigé

- **Cockpit relancé** à 00h13. Publication repartie à 00h22, encore à jour à 00h38. Les morceaux de l'accès complet d'Adam sont là (avis, À traiter, fil, réglages) ; le Plan est toujours vide sur ce PC.
- **Page « Pays »** nommée partout, avec le pays choisi et les pays demandés mais pas encore ouverts. Les 7 pays de l'app ont aussi leur nom dans Suivi.
- **Changements de langue** : la mention fausse est retirée.
- Test ajouté, 244 tests passent. Publié en **Cockpit 0.2.50**.

### À prévoir quand la 2.2.11 sortira

- **Les paywalls affichés vont beaucoup baisser** : après un scan, l'app ne montrera plus de paywall, seulement le cadeau. Aujourd'hui, la fermeture d'un scan représente 178 des 390 paywalls affichés par jour. C'est voulu.
- La page « Pays » décale d'un rang les pages suivantes : le temps que les deux versions cohabitent, certaines pages apparaîtront sur deux lignes dans l'entonnoir.
- Les points des jours précédents restent valables (`onboarding_version`, `paywall_step_viewed`, `paywall_tap`, `att_answered`, `catalog_added`, `catalog_removed`, `pw_adapty_test`, `pw_adapty_variant` pas encore lus). S'y ajoutent des mesures autour du produit introuvable (`introuvable_shown`, `notify_later`, `free_choice`) et de la caméra (`scan_camera_watchdog`).

### Questions pour Adam / Grégoire

1. **Abonnés de la prochaine version : d'où doivent-ils venir ? C'est devenu urgent.** Depuis le 17/12, la version Shorebird facture aussi avec Adapty par défaut (décision d'Adam). Cockpit lit abonnés, essais et MRR chez RevenueCat seul, et son compte d'abonnés Adapty n'est pas utilisable (il affiche -1). Sans choix avant la sortie, les nouveaux abonnés risquent de manquer.
2. **Démarrage de Cockpit avec Windows** : Grégoire, d'accord pour l'inscrire pour de bon sur ce PC ? Je ne l'ai pas fait, car c'est un réglage permanent. PC éteint, les chiffres d'Adam resteront figés dans tous les cas.
3. **Import Adapty du 14/12, test croix × prix, autre ordinateur qui publiait, rapports de ventes Apple** : questions toujours ouvertes.

## 18/12/2026

Contrôle fait entre 00h10 et 00h30 (heure de Paris). Branche de l'app lue : **`unified-ios-android`** (98bc7df4, 17/12 à minuit) : elle contient tout `adapty-unified` et 64 commits de plus depuis hier. Les clients ont toujours la 2.2.10 (et quelques 2.2.9) ; la 2.2.11 ne tourne que sur un appareil de test.

### Conforme

- **Événements** : ceux du parcours principal arrivent (24 h : `onboarding_step_viewed` 5 486, `onboarding_completed` 144, `paywall_shown` 384, `scan_completed` 485, `purchase_started` 23, `trial_started` 4, `purchase_completed` 4). Depuis hier, l'app n'a retiré ni renommé aucun événement, aucune étape d'onboarding ni de paywall.
- **Abonnés** : 318 abonnés et 47 essais en cours, lus chez RevenueCat seul. Les chiffres Adapty restent à part : pas de double compte.
- **Adapty** : dernier événement le 17/12 à 22h10 (12 en 48 h), source lue sans erreur.
- **Produits** : ventes récentes sur `zest_premium_monthly` et `zest_premium_annual`, reconnus. Les autres produits de l'app (prix testés, Famille, sans essai) sont aussi reconnus : Cockpit les range en mensuel ou annuel d'après leur nom.
- **Sources** : toutes les sources configurées ont réussi cette nuit, sauf les ventes App Store (point 2).

### Écarts trouvés

1. **Adam voyait de nouveau des chiffres vieux de 20 h.** Cockpit s'est arrêté sur ce PC le 17/12 vers 03h55. Le PC n'a pas redémarré et Windows n'a enregistré aucun plantage : Cockpit a donc été fermé. C'est la troisième nuit de suite. Cause non trouvée : aucun script de ce PC ne le ferme.
2. **Ventes App Store toujours en panne** : erreur 500 d'Apple, dernier succès le 12/12 à 23h30.
3. **Ce PC avait encore Cockpit 0.2.48** : la 0.2.49 d'hier (doublons Adapty / RevenueCat) n'était pas installée.

### Corrigé

- **Cockpit 0.2.49 installé sur ce PC et relancé** à 00h15, lancé par Windows et plus par la session. Publication repartie à 00h19, avec abonnés et indicateurs à jour. Les morceaux de l'accès complet d'Adam sont là (avis, À traiter, fil, réglages) ; le Plan est toujours vide sur ce PC.
- **Version Mac 0.2.49 relancée** sur GitHub (en attente d'une machine Mac).
- Pas de correction de code cette nuit : aucun écart sûr dans les chiffres.

### À prévoir quand la 2.2.11 sortira

- Chaque événement portera la version de l'onboarding (`onboarding_version`, ex. `z-2026-12-17`), jusqu'au paywall et à l'achat. Cockpit ne la lit pas encore : il pourra comparer les versions de l'onboarding.
- L'offre après un scan ne s'affichera plus qu'une fois, au premier scan (au lieu de chaque fois) : les paywalls affichés baisseront, c'est voulu.
- Les points d'hier restent valables (`paywall_step_viewed`, `paywall_tap`, `att_answered`, `catalog_added`, `catalog_removed`, `pw_adapty_test`, `pw_adapty_variant` pas encore lus ; `paywall_design_assigned` disparaît).

### Questions pour Adam / Grégoire

1. **Cockpit se ferme chaque nuit sur ce PC** : peut-on ajouter une tâche Windows qui le relance toutes les 15 minutes s'il est fermé ? Je ne l'ai pas fait, car c'est un réglage permanent du PC.
2. **La prochaine version facture-t-elle avec Adapty ?** Abonnés, essais et MRR viennent toujours de RevenueCat seul : il faut choisir leur source avant la sortie.
3. **Import Adapty du 14/12, test croix × prix, autre ordinateur qui publiait, rapports de ventes Apple** : les questions d'hier restent ouvertes.

## 17/12/2026

Contrôle fait entre 00h12 et 02h (heure de Paris). Branche de l'app lue : **`unified-ios-android`** (5875e4eb, 17/12 00h04) : elle contient tout `adapty-unified` et 219 commits de plus. Les clients sont toujours en 2.2.10 ; la 2.2.11 ne tourne que sur des appareils de test.

### Conforme

- **Événements** : ceux du parcours principal arrivent (24 h : `onboarding_step_viewed` 6 904, `paywall_shown` 446, `scan_completed` 591, `purchase_started` 45, `trial_started` 5, `purchase_completed` 5). Depuis hier, aucun événement retiré de l'app.
- **Étapes du paywall** : mêmes noms, y compris dans les essais de la 2.2.11.
- **Abonnés** : 317 abonnés, 51 essais et 3 164 $ de MRR brut, lus chez RevenueCat seul. Les chiffres Adapty restent à part.
- **Adapty** : dernier événement le 16/12 à 21h01, source lue sans erreur.
- **Produits** : ventes récentes sur `zest_premium_monthly`, `zest_premium_annual` et `zest_premium_annual_winback`, tous reconnus.
- **Calculs du serveur** : aucun échec sur 24 h.

### Écarts trouvés

1. **Adam voyait de nouveau des chiffres vieux de 22 h.** Cockpit s'est arrêté sur ce PC le 16/12 à 01h52, peu après le contrôle d'hier. Cause non prouvée ; il avait été relancé depuis la session du contrôle et a pu se fermer avec elle.
2. **Une résiliation et une fin d'essai comptées deux fois** (même personne, paiement refusé). RevenueCat et Adapty les datent à 32 h d'écart, et Cockpit ne rapprochait que les lignes à moins d'un jour.
3. **Ventes App Store toujours en panne** : erreur 500 d'Apple, dernier succès le 12/12 à 23h30.
4. **Version Mac toujours pas fabriquée** : GitHub n'a pas fourni de machine Mac (2 essais cette nuit, comme pour la 0.2.47 et la 0.2.48). Un Cockpit sur Mac reste en 0.2.46.

### Corrigé

- **Cockpit relancé à 00h29**, cette fois indépendamment de la session. Publication repartie, encore à jour à 01h55. Les morceaux de l'accès complet d'Adam sont là, sauf le Plan, vide sur ce PC.
- **Doublons Adapty / RevenueCat** : rapprochés jusqu'à 3 jours d'écart. Déjà actif côté serveur : plus aucun doublon depuis l'import du 14/12. Test ajouté, 243 tests passent. Commit 8959949, publié en **Cockpit 0.2.49** pour Windows.

### Reste à faire

- **Cliquer « Actualiser » sur le Cockpit de ce PC** : il tourne encore en 0.2.47. D'ici là, il lui manque la correction d'hier (achats PostHog en double) et la partie locale de celle de cette nuit, et c'est lui qui publie pour Adam.
- **Version Mac** : à relancer plus tard avec `gh run rerun 49941101328 --failed -R gregbusinesse-cell/cockpit-rs`.

### À prévoir quand la 2.2.11 sortira

- Les points d'hier restent valables (`paywall_design_assigned` disparaît, `paywall_step_viewed` et `paywall_tap` pas encore lus).
- Cockpit ignore aussi la réponse à la demande de suivi iPhone (`att_answered`), les ajouts et retraits du catalogue (`catalog_added`, `catalog_removed`) et la version de paywall choisie par Adapty (`pw_adapty_test`, `pw_adapty_variant`).
- Adapty pourra faire sauter des pages de l'onboarding et du paywall. Une étape qui tombe à 0 pourra donc être un réglage, pas une panne.

### Questions pour Adam / Grégoire

1. **La prochaine version facture-t-elle avec Adapty ?** Un build Adapty est prêt (`ios-release-adapty`). Cockpit prend abonnés, essais et MRR chez RevenueCat seul : il faut décider avant la sortie d'où ils viendront, sinon de nouveaux abonnés risquent de manquer.
2. **Import Adapty du 14/12** : faut-il ignorer les résiliations (115) et incidents de paiement (74) arrivés en bloc ? Ils gonflent toujours le 14/12.
3. **Test croix × prix** : ne garder que les appareils tirés par le serveur ? À trancher avant la 2.2.11.
4. **Quel autre ordinateur publiait jusqu'au 15/12 ?** C'est peut-être lui qui contient le Plan.
5. **Rapports de ventes Apple** : le numéro de vendeur et l'accord « Paid Apps » sont-ils toujours bons ?

## 16/12/2026

Contrôle fait entre 00h12 et 01h (heure de Paris). Branche de l'app lue : **`unified-ios-android`** (c13a5db4, 16/12 00h10) : elle contient tout `adapty-unified` et 123 commits de plus. Cette version (2.2.11) n'est pas encore chez les clients : ils ont la 2.2.10.

### Conforme

- **Événements** : tous ceux du parcours principal lus par Cockpit sont arrivés dans les dernières 24 h (ex. `onboarding_step_viewed` 10 916, `paywall_shown` 607, `scan_completed` 633, `trial_started` 12, `purchase_completed` 12).
- **Étapes du paywall** : les noms que Cockpit range à part (`gift`, `exit_gift`, `exit_offer`, `offer50`) arrivent toujours.
- **Doublons Adapty / RevenueCat** : la correction d'hier tient. Sur 3 jours, plus aucun renouvellement ni fin d'essai Adapty compté en double. Abonnés, MRR et essais affichés viennent de RevenueCat seul ; les chiffres Adapty sont rangés à part et aucun écran ne les montre.
- **Adapty** : dernier événement reçu il y a moins de 4 h, source lue sans erreur. L'app facture toujours avec RevenueCat.
- **Produits** : les ventes récentes portent sur `zest_premium_monthly`, `zest_premium_annual` et `zest_premium_annual_winback`, tous reconnus.

### Écarts trouvés

1. **Adam voyait des chiffres vieux de 23 h.** Plus aucun Cockpit ne publiait depuis le 15/12 à 01h29. Celui de ce PC était fermé depuis le 14/12 à 00h08 ; l'autre ordinateur, qui publiait à sa place sans RevenueCat, s'est arrêté aussi.
2. **Achats comptés deux fois dans PostHog.** Depuis le 15/12 à 17h59, le relais Supabase envoie aussi les achats, alors que l'app les envoie déjà. Cockpit additionnait les deux dans « PostHog, tunnel d'hier » (Outils) et dans les achats directs par porte du paywall. Les ventes et le revenu, qui viennent des stores, n'étaient pas touchés.
3. **Ventes App Store toujours en panne** : Apple répond par une erreur 500, dernier succès le 12/12 à 23h30. Les téléchargements s'arrêtent au 11/12. Les classements, eux, remarchent.
4. **Ce PC plante** : Windows a gardé la trace de plusieurs écrans bleus, et le PC s'est coupé net 3 fois le 15/12 (03h33, 12h19, 12h52). Cockpit est prévu pour s'ouvrir au démarrage, mais il ne tournait pas ; cause non trouvée.

### Corrigé

- **Cockpit relancé sur ce PC** (il s'est mis à jour en 0.2.47). Publication repartie à 00h50, avec abonnés, MRR et revenu à jour. Les morceaux de l'accès complet d'Adam sont là, sauf celui du Plan : le Plan de ce PC est vide (ses sauvegardes aussi), et celui qu'Adam voyait venait sans doute de l'autre ordinateur (question 3).
- **Achats PostHog comptés une seule fois** : la copie de l'app est écartée à partir du 15/12 à 17h59. Vérifié sur la journée du 15/12 : 11 achats réussis dans PostHog, 11 dans Supabase (achats lancés : 48 et 46). Test ajouté. Commit 316267f, publié en **Cockpit 0.2.48** (installeurs fabriqués par GitHub, à prendre avec « Actualiser »).

### Reste à faire

- **Version Mac pas fabriquée** : la 0.2.48 existe pour Windows seulement. GitHub n'avait pas de machine Mac libre (2 essais cette nuit, même échec pour la 0.2.47 hier). Un Cockpit sur Mac reste donc en 0.2.46, sans les corrections des 15 et 16/12. À relancer plus tard : `gh run rerun 49681019457 --failed`.

### À prévoir quand la 2.2.11 sortira

- « Design 1 / Design 2 attribué » (Suivi) tombera à 0 : l'app n'envoie plus `paywall_design_assigned`.
- Cockpit ignore encore les nouvelles mesures : `paywall_step_viewed`, `paywall_tap`, le nom du paywall (`paywall_version`), et la santé de l'app (`client_error_caught`, `empty_state_shown`, `image_load_failed`, `slow_load`).

### Questions pour Adam / Grégoire

1. **Test croix × prix** : l'app précise que seuls les appareils tirés par le serveur comptent dans le test. Cockpit (« Test de la semaine ») compte aussi ceux tirés hors ligne et les anciens appareils. Faut-il ne garder que ceux du serveur ? Sans effet aujourd'hui, à trancher avant la sortie de la 2.2.11.
2. **Import Adapty du 14/12** : faut-il ignorer les 121 résiliations et 74 incidents de paiement arrivés en bloc à 16h53 ? Ils gonflent toujours le 14/12.
3. **Quel autre ordinateur publiait jusqu'au 15/12 à 01h29 ?** S'il se rouvre, il peut de nouveau remplacer les chiffres complets par les siens, sans RevenueCat. Et si c'est lui qui contient le Plan, il faut le recopier sur ce PC pour qu'Adam le retrouve.
4. **Rapports de ventes Apple** : le numéro de vendeur 93981547 et l'accord « Paid Apps » sont-ils toujours bons ?

## 15/12/2026

Contrôle fait à 00h20 (23h20 UTC le 14/12). Branche de l'app lue : **`unified-ios-android`** (25dc44d2, 14/12 23h43), plus récente que `adapty-unified` (b7881a56, 14/12) et qui la contient en entier. Nouveau depuis hier : paywall de Noam (prix par pays, A/B, 5 langues), onboarding d'Adam (mascotte, contenu US).

### Conforme

- **Événements** : les 23 événements lus par Cockpit sont tous arrivés dans les dernières 48 h (ex. `onboarding_step_viewed` 15 364, `paywall_shown` 897, `scan_completed` 1 075, `trial_started` 9, `purchase_completed` 12). Un seul événement retiré de l'app (`restriction_one_only`) : Cockpit ne faisait que l'écarter, aucun effet.
- **Étapes** : onboarding toujours lu tel quel (`z_<page>`) ; étapes du paywall `gift` et `offer50` toujours là.
- **Build « onboarding seul » d'Adam** : il n'envoie aucun événement (coupé dans `supabase_events.dart`), donc ne fausse pas l'entonnoir.
- **Produits** : ventes des 3 derniers jours sur `zest_premium_monthly`, `zest_premium_annual`, `zest_premium_annual_winback` et formes Play ; reconnus. Produits du test de prix (`_5999`, `_7999_trial7`, `monthly_notrial`) reconnus aussi par les mots « monthly » / « annual ».
- **Source `adapty`** : collecte sans erreur ; ses chiffres restent dans des séries à part (`*_adapty`), jamais additionnées à RevenueCat.

### Écarts trouvés

1. **Adapty écrit dans `store_events` depuis le 14/12 à 15h53 UTC** (206 lignes, App Store, production), alors que l'app facture toujours avec RevenueCat. Ses lignes n'ont pas d'`original_transaction_id` : le dédoublonnage de Cockpit (fondé sur ce numéro) ne reconnaissait aucun doublon. Résultat : **les 3 renouvellements payants du 14/12 et 1 fin d'essai étaient comptés deux fois** (revenu, ventes, cohortes, Tableau de bord).
2. **Import d'historique Adapty** : 196 lignes sont arrivées en une minute (14/12 15h53), surtout des résiliations (126) et des incidents de paiement (76), toutes datées du 14/12. Ce sont d'anciens abonnés repris par Adapty, pas des événements du jour. Elles gonflent les résiliations du 14/12 dans Cockpit. Non corrigé : voir question 1.
3. **L'instantané d'Adam est publié par un autre ordinateur.** Le Cockpit de ce PC ne tourne plus depuis le redémarrage du 14/12 à 00h09 (dernière collecte le 13/12 à 23h07 UTC). Depuis, un autre Cockpit qui a la clé du propriétaire publie à sa place (vraisemblablement un Mac : il connaît la source Notes). Chez lui RevenueCat et Argent ne sont pas configurés : **dans ce qu'Adam voit, abonnés, MRR, essais, revenu et achats s'arrêtent au 08/12**, et les téléchargements au 10/12. Les morceaux `complet:a_traiter`, `avis`, `fil`, `plan` datent du 13/12 (dernière publication de ce PC). Les installs, l'onboarding et Adapty sont à jour.
4. **Toujours en panne** : rapports de ventes App Store (erreur 500 d'Apple, dernier succès 12/12) et classements (`itunes.apple.com` injoignable, dernier succès 12/12).

### Corrigé

- **Doublons Adapty / RevenueCat** : une ligne Adapty est écartée si RevenueCat a le même type, le même produit et la même personne (compte ou identifiant d'achat) à un jour près. Fait dans la vue serveur (`outils/supabase/cockpit_stats_v37_adapty_doublons.sql`, appliquée en ligne, retour arrière `_retour.sql`) et dans la lecture Rust des blocs (`sans_doublons_adapty`, avec un test). Vérifié : plus aucun renouvellement Adapty en double.
- Commit 97688f9, publié en **Cockpit 0.2.47** (installeurs fabriqués par GitHub, pris au prochain « Actualiser »).

### Questions pour Adam / Grégoire

1. **Import Adapty du 14/12** : faut-il ignorer dans Cockpit les 195 résiliations / incidents de paiement arrivés en bloc à 15h53 (à mon avis oui : ce sont des états anciens) ? Je n'ai rien supprimé ni filtré en attendant.
2. **Qui publie l'instantané depuis le 14/12 ?** Un Cockpit autre que celui de Grégoire (sans RevenueCat) publie en propriétaire. Adam, est-ce ton Mac ? Si oui, il faut soit y retirer la clé `SUPABASE_KEY` (il redevient invité), soit y configurer RevenueCat. Et Grégoire : relancer Cockpit sur ce PC (il ne s'est pas rouvert après le redémarrage).
3. **Adapty branché sur les notifications App Store** : est-ce voulu avant la bascule ? Si Adapty reçoit désormais les notifications d'Apple à la place de RevenueCat, RevenueCat peut cesser d'en recevoir ; à surveiller demain (RevenueCat a encore reçu des événements à 22h46 UTC).
4. Restent ouvertes : rapports de ventes Apple (numéro de vendeur 93981547 / accord « Paid Apps »), et les questions du 12/12 (PostHog, `trial_started`, `BILLING_PROVIDER=adapty` dans Codemagic : dans `codemagic.yaml` il n’est forcé que pour le build de l’app séparée d’Adam).

## 14/12/2026

Contrôle fait à 00h15 (23h15 UTC le 13/12). Branche de l'app lue : `adapty-unified` (215bd5b6, 10/12), toujours plus récente que `unified-ios-android`. Ni l'app ni le code de Cockpit n'ont changé depuis hier.

### Conforme

- **Événements** : les 21 événements lus par Cockpit sont tous arrivés dans les dernières 48 h (ex. `onboarding_step_viewed` 15 986, `paywall_shown` 982, `scan_completed` 1 261, `trial_started` 12, `purchase_completed` 12). Aucun chiffre figé.
- **Produits** : ventes de production des 3 derniers jours sur `zest_premium_monthly`, `zest_premium_annual`, `zest_premium_annual_winback` et leurs formes Play. Tous reconnus par Cockpit.
- **Pas de double comptage** : toujours aucune vente Adapty (0 ligne `provider = 'adapty'`), MRR / abonnés / essais viennent de RevenueCat seul. La source `adapty` tourne sans erreur.
- **Fraîcheur** : `adapty`, `revenuecat`, `posthog`, `playconsole`, `supabase`, `argent`, `blocs` ont un succès de moins de 24 h.
- **Publication équipe** : faite à 23h16 UTC, juste avant le contrôle. Les morceaux `complet:` existent (5 maintenant : `a_traiter`, `avis`, `fil`, `plan`, `reglages`).

### Écarts trouvés

1. **App Store Connect en échec depuis 24 h.** Dernier succès le 12/12 à 22h30 UTC, puis 45 échecs de suite. Testé à la main : avis et versions répondent bien ; ce sont les **rapports de ventes** d'Apple qui renvoient une erreur 500 pour toutes les dates (journaliers, hebdo, mensuels, même des jours déjà lus). Panne côté Apple ou compte vendeur (93981547), pas un bug de Cockpit. Conséquences : les téléchargements App Store de Cockpit s'arrêtent au 11/12 ; les avis continuent d'être enregistrés.
2. **Classements bientôt à plus de 24 h.** `itunes.apple.com` est injoignable depuis ce PC (connexion qui expire vers le serveur Akamai, alors qu'App Store Connect et apps.apple.com répondent). Dernier succès le 12/12 à 23h46 UTC. Problème de réseau local, pas de code.
3. **Détail sans effet** : un appareil a son horloge au 24/12 (31 événements datés dans le futur). Négligeable.

### Corrigé

- Rien : aucun écart sûr côté code. Ce compte rendu est le seul commit (docs seules : pas de nouvelle version construite).

### Questions pour Adam / Grégoire

1. **Rapports de ventes Apple en erreur 500.** Le numéro de vendeur 93981547 est-il toujours le bon (transfert de l'app vers la LLC, nouvel accord « Paid Apps » à signer dans App Store Connect) ? Si rien n'a changé, c'est Apple : on attend.
2. Les questions 1 à 3 du 12/12 (PostHog qui va se taire, `trial_started` qui sous-compte, `BILLING_PROVIDER=adapty` dans Codemagic) restent ouvertes.

## 13/12/2026

Branche de l'app lue : `adapty-unified` (215bd5b6, 10/12), toujours plus récente que `unified-ios-android`. L'app n'a pas changé depuis le contrôle d'hier.

### Conforme

- **Événements** : les 20 événements lus par Cockpit sont tous arrivés dans les dernières 48 h (ex. `onboarding_step_viewed` 15 597, `paywall_shown` 1 005, `scan_completed` 1 375, `trial_started` 15, `purchase_completed` 16). Aucun chiffre figé.
- **Produits** : ventes de production des 3 derniers jours sur `zest_premium_monthly`, `zest_premium_annual`, `zest_premium_annual_winback` et leurs formes Play. Tous reconnus par Cockpit.
- **Ventes au jour du paiement** (changement Cockpit du 12/12) : la colonne `purchased_at` existe et la fonction en ligne l'utilise bien.
- **Pas de double comptage** : toujours aucune vente Adapty, MRR / abonnés / essais viennent de RevenueCat seul.
- **Fraîcheur** : toutes les sources configurées ont un succès de moins de 24 h (`adapty`, `revenuecat`, `posthog`, `playconsole`, `supabase`, `argent`, `blocs`, `classements` de nouveau OK). Seule `asc` a eu une erreur 500 d'Apple à 23h10 UTC, mais un succès à 22h30 : passager.
- **Publication équipe** : faite 10 secondes avant le contrôle. Les 4 morceaux `complet:` existent. `complet:fil` date du 10/12 car son contenu n'a pas bougé (republié seulement s'il change) : normal.
- **Réglage d'hier** : `graine.json` contient bien `trial_started`.

### Écarts trouvés

- Aucun nouveau.
- Toujours vrai : Adapty ne facture pas (0 ligne `provider = 'adapty'` dans `store_events`), la source `adapty` tourne sans erreur et ne trouve rien.

### Corrigé

- Rien à corriger. Ce compte rendu est le seul commit (docs seules : pas de nouvelle version construite).

### Questions pour Adam / Grégoire

- Les questions 1 à 3 du 12/12 (PostHog qui va se taire, `trial_started` qui sous-compte, `BILLING_PROVIDER=adapty` dans Codemagic) restent ouvertes.

## 12/12/2026

Branche de l'app lue : `adapty-unified` (215bd5b6, 10/12), plus récente que `unified-ios-android`.

### Conforme

- **Événements lus par les fonctions SQL Cockpit** : tous ceux de l'entonnoir et du paywall sont encore émis dans les dernières 48 h (`onboarding_step_viewed`, `onboarding_tap`, `onboarding_answered`, `onboarding_reached_paywall`, `onboarding_completed`, `paywall_shown`, `paywall_step`, `paywall_left`, `paywall_close_tapped`, `paywall_plan_selected`, `paywall_continued_free`, `purchase_started/completed/cancelled/failed`, `winback_*`, `premium_exit_offer`, `session_started`, `scan_completed`, `link_attributed`, `restrictions_set`).
- **Étapes de l'onboarding** : Cockpit les lit telles quelles (`z_<page>`), donc un écran ajouté ou renommé apparaît tout seul. 97 % des vues récentes ont bien ce format, le reste vient d'anciennes versions.
- **Étapes du paywall** : celles que Cockpit range à part (`gift`, `exit_gift`, `offer50`) sont toujours envoyées.
- **Produits** : les ventes de production du mois portent sur `zest_premium_monthly`, `zest_premium_annual`, `zest_premium_annual_winback` (et leurs formes Play `:monthly`, `:yearly`). Cockpit les reconnaît par les mots « monthly » et « annual », sans liste figée : les nouveaux produits du test de la semaine (`zest_premium_annual_5999`, `_7999_trial7`…) seront aussi reconnus.
- **Pas de double comptage** : aucune série Adapty n'existe dans Cockpit et aucun écran ne les additionne. MRR, abonnés et essais viennent de RevenueCat seul.
- **Publication pour l'équipe** : faite il y a moins d'une minute au moment du contrôle. Les 4 morceaux `complet:` (accès complet d'Adam) existent.

### Écarts trouvés

1. **Essais jamais comptés dans les installs.** Le réglage Zest de Cockpit attendait l'événement `trial_start`, qui n'a jamais existé : l'app envoie `trial_started`. Résultat : la colonne « essai » des installs valait 0 sur les 23 437 installs suivies. Les essais venant des stores (`essais`, `ventes_essais`) n'étaient pas touchés.
2. **Collecte en panne pendant 44 h.** Du 10/12 à 17h20 au 12/12 à 13h10 (heure UTC), toutes les sources réseau de Cockpit ont échoué (« error sending request »). Pendant ce temps, les chiffres d'Adam sont restés figés au 10/12. Le réseau est revenu ; à 13h20 UTC, toutes les sources avaient de nouveau un succès de moins de 24 h, sauf deux :
   - `classements` : iTunes ne répond pas, dernier succès le 10/12 ;
   - `tiktok` : le téléchargement de yt-dlp depuis GitHub échoue.
3. **Adapty ne facture pas encore.** L'app est toujours sur RevenueCat : `BILLING_PROVIDER` vaut `revenuecat` par défaut, dans le code comme dans `codemagic.yaml`. `store_events` n'a aucune ligne `provider = 'adapty'`. La source Cockpit `adapty` tourne sans erreur et ne trouve simplement rien. C'est normal tant qu'aucun build Adapty n'est en production.

### Corrigé

- Écart 1 : dans `graine.json` (le réglage local du PC, hors dépôt), l'événement d'essai de Zest passe de `trial_start` à `trial_started`. Une sauvegarde est gardée à côté (`graine.avant-controle-20261212.json`). Cockpit relit ce fichier au prochain démarrage de l'app : les colonnes « essai » et « essais payés » des installs se rempliront alors (à partir des 40 derniers jours relus par PostHog).
- Aucun changement de code ; ce compte rendu est le seul commit. Pas de nouvelle version publiée.

### Questions pour Adam / Grégoire

1. **PostHog va se taire.** Dans `adapty-unified`, l'app n'envoie plus à PostHog qu'une courte liste : achats, `scan_failed` et les événements du funnel comme `trial_started`. `onboarding_step_viewed`, `paywall_shown` et `scan_completed` n'y arriveront plus quand cette version sera publiée. Dans Cockpit, les installs, les paywalls vus et l'usage lus dans PostHog baisseront alors jusqu'à 0. Faut-il, d'ici là, faire lire ces trois chiffres à Cockpit dans Supabase (`app_events`, qui les reçoit tous), ou garder ces événements dans la liste envoyée à PostHog ?
2. **`trial_started` sous-compte les essais.** Sur 7 jours : 46 dans PostHog, contre environ 120 essais déclarés par les stores. Le chiffre « essai » des installs restera donc en dessous de la réalité. Est-ce acceptable, ou faut-il que l'app envoie `trial_started` sur tous les chemins d'achat ?
3. **Adapty en production.** La variable `BILLING_PROVIDER=adapty` est-elle prévue dans le groupe Codemagic « Zest » ? Tant qu'elle n'y est pas, rien n'est facturé par Adapty.
4. **Panne de 44 h.** Le PC était-il hors ligne (ou en veille) du 10/12 au soir au 12/12 midi ? Si Cockpit doit tourner en continu pour Adam, il faut empêcher la veille ou faire publier depuis une autre machine.
