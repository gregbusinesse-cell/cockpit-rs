# Contrôle quotidien Cockpit / app Zest

Chaque nuit, on vérifie que les chiffres de Cockpit (ceux qu'Adam voit) correspondent à l'app telle qu'elle est codée. Le plus récent en haut.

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
