# Data, 3 blocs

Fichiers : `crates/noyau/src/sources/blocs.rs` (lecture), `crates/noyau/src/sources/blocs/calcul.rs` (calcul pur), `blocs/tests.rs`. Cadence : 30 min. Clé : `SUPABASE_KEY` (service_role, trousseau, par business), adresse `supabaseUrl`. Lecture seule : aucune fonction ni table créée en base.

## Ce qui est lu

Par PostgREST (`GET /rest/v1/...`, pages de 1 000 lignes, triées par `received_at`) :

| Table | Filtre | Profondeur |
|---|---|---|
| `app_events` groupe `onboarding` | `onboarding_step_viewed` avec `step` en `z_*` (l'onboarding actuel de l'app, depuis la 2.2.10) ou `g_*` (les versions d'avant) | 15 j |
| `app_events` groupe `fin_onboarding` | `onboarding_reached_paywall`, `onboarding_completed` | 15 j |
| `app_events` groupe `sessions` | `session_started` (tier, `days_since_install` ou `days_since_first_open`) | 22 j (rétention J7 sur deux semaines) |
| `app_events` groupe `resumes` | `session_summary` (durée) | 15 j |
| `app_events` groupe `paywall` | `paywall_shown` (source × variante), `paywall_step`, `premium_exit_offer`, `purchase_completed`, `subscription_success`, `winback_*` | 15 j |
| `app_events` groupe `usage` | scans, quota, recherche IA (`lookup_found` / `lookup_not_found`), photos, listes, recettes, accueil, recherche catalogue | 15 j |
| `store_events` | `environment=PRODUCTION`, essais et annulations | 30 j |
| `product_submissions` | `user_id`, `created_at`, `reviewed_at` | 15 j |

Toujours `is_test=false`, sauf les builds Android 509080 (2.2.11) et 514600 (2.2.12) du Play Store : sortis en mode test, ils marquent leurs vrais clients `is_test=true` ; ils sont comptés (`VRAIS_CLIENTS`, même règle dans `outils/supabase/`, `cockpit_stats_v40_android_2211.sql` et `cockpit_stats_v42_android_2212.sql`). La mémoire est incrémentale : le premier passage lit tout (environ 220 pages), les suivants ne relisent que les 5 dernières minutes et la suite, dédoublonnées.

## Ce qui est calculé

Une semaine glissante (7 × 24 h jusqu'à maintenant) contre les 7 jours d'avant, pour le global (`*`) et chaque pays du téléphone qui a au moins 20 actifs (États-Unis toujours). Chaque chiffre est `{v, a, n, na, u, s}` : valeur, valeur d'avant, bases, unité (`%`, `nb`, `dec`, `s`, `h`), sens (1 plus c'est haut mieux c'est, -1 l'inverse). L'écran colore en vert ou rouge, neutre si la base d'avant est sous 30.

- **Onboarding** : débuts (appareils dont le premier écran `z_*` ou `g_*` tombe dans la semaine), % arrivés au paywall, % finis, entonnoir écran par écran (écrans vus par au moins 3 % des débuts, dans l'ordre médian de `step_index`), abandon par écran (part de ceux qui ont vu l'écran et s'y sont arrêtés, ni paywall ni fin).
- **Paywall** : vus, achats, conversion ; les 4 paywalls (`flow_da1` / `flow_da2` × `freemium` / `hard`) avec leur conversion, achats de relance (`*winback*`) exclus ; les trois chemins de la relance -50 % : bouton en bas à gauche (`winback_widget_*`), pop-up seconde offre (`paywall_step` gift, offer50, payment50 ou `premium_exit_offer`), la personne y va d'elle-même (`winback_page_viewed` sans bouton ni pop-up) ; essais (`store_events` INITIAL_PURCHASE en TRIAL, fenêtre reculée de 3 jours) et % annulés par la personne (CANCELLATION, raison UNSUBSCRIBE) ; suivi de relance par étiquette (`winback_etiquettes`) : appareils ayant vu, lancé l'achat et payé, groupés par étiquette (`transaction_abandonnee` = paywall_close ou scan_abandon, `notif_3min` = expiring_notification, `relance_autre` = autres sources).
- **In-app** : actifs, rétention J1 à J7, scans par actif, % de verdicts « compatible », Courses (personnes, listes créées, produits ajoutés), Recettes (ouvrent, lancent le mode cuisine), Accueil (classement, quiz, note Zest, profils ajoutés, recherches), recherches qui trouvent, temps moyen d'une session, % des gratuits qui épuisent leurs scans du jour, scans par jour des payants, recherche IA (% trouvé, délai médian), crowdsourcing (photos, photographes, fiches envoyées, délai médian de revue, en attente) ; 14 jours d'actifs, scans et paywalls.

Le résultat est le réglage `data.blocs.<business>` (JSON), lu par la commande `blocs` (écran Data > Tableau de bord). Sans réglage, la commande fait le calcul tout de suite et l'enregistre.

## Limites connues

- Les appareils de l'équipe ne sont pas retirés : `analytics.team_devices` n'est pas exposé par l'API.
- PostHog n'est pas utilisé : l'app n'y envoie presque plus rien.

Essai : `cargo run -p noyau --example essai -- blocs`. Tests : `cargo test -p noyau blocs`.
