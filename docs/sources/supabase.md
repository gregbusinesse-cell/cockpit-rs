# Supabase

Fichier : `crates/noyau/src/sources/supabase.rs`. Cadence : 1 min (`cockpit_stats_live`, v9 : séries du jour, actifs et installs comptés sur les événements reçus, scans et ventes). Clé : `SUPABASE_KEY` (service_role, trousseau, par business). Adresse : `supabaseUrl` de la config du business. Lecture seule.

## La porte

`POST {supabaseUrl}/rest/v1/rpc/cockpit_stats_lire` avec `quoi` = `series`, `tableau` ou `sante`, et `POST …/rpc/cockpit_stats_detail` (`p_depuis`, `p_installs_depuis`) pour les ronds (les scans), les installs détaillés et les portes, et `POST …/rpc/cockpit_stats_ventes` (`p_depuis`) pour les totaux des stores. Ces fonctions sont exécutables par `service_role` seulement ; `anon` et `authenticated` n'ont aucun accès au schéma `cockpit_stats`.

## Côté base (`outils/supabase/`)

| Fichier | Rôle |
|---|---|
| `cockpit_stats.sql` | Schéma, tables de cumuls, calculs, lecture. Objets nouveaux uniquement. |
| `cockpit_stats_cron.sql` | pg_cron `cockpit-stats-horaire` (nom gardé, passe toutes les 20 min). |
| `cockpit_stats_v7.sql` | Ventes des stores par jour, boutique et pays ; `cockpit_stats_detail` corrigée (scans) et avec Android. Retour : `cockpit_stats_v7_retour.sql`. |
| `cockpit_stats_v8_segments.sql` | Segments précalculés toutes les 30 min (cron `cockpit-stats-segments`) : global, restrictions, chemins, paywalls, usage, pays du store ; petits groupes de santé masqués. |
| `cockpit_stats_v9_direct.sql` | `cockpit_stats_live` : le jour en cours sans attendre le cron. |
| `cockpit_stats_v10_argent.sql` | Brut et net de RevenueCat recopiés par l'ordinateur du propriétaire (source Argent) pour les invités. |
| `cockpit_stats_v12_liens.sql` | Onglet « Liens » : clics humains (`link_clicks`) et installations, paywall vu, essais, payants, relances (événements `link_source` + `person_offer_outcomes`) par lien et par pays, tous les liens, équipe et tests retirés des installations ; cron `cockpit-stats-liens` toutes les heures ; porte `cockpit_equipe_liens(p_jeton)` (membre ou jeton invité, nouvelle, les portes existantes ne changent pas). Retour : `cockpit_stats_v12_liens_retour.sql`. |
| `cockpit_stats_v19_inapp.sql` | Onglet « In-app » : actifs (jour, 7 j, 30 j), nouveaux (premier jour d'après `days_since_first_open`), rétention J1 à J30 sur les cohortes de 7 jours, sessions (`session_summary` : durée, scans, numéro, temps par section), fonctionnalités (événements regroupés par préfixe), formulaires (paires début/fin), rage (`analytics.rage_taps`), parcours lâchés (`flow_abandoned`), erreurs, écrans quittés tout de suite (`screen_time`) ; pour hier, avant-hier et le même jour la semaine d'avant, global et par pays du téléphone (au moins 20 actifs sur 7 jours, États-Unis toujours). Équipe et tests retirés. Cache `cockpit_stats.inapp_cache`, cron `cockpit-stats-inapp` toutes les heures (16 s), lu par `public.cockpit_stats_inapp()` (service_role). Pas de porte invité. Retour : `cockpit_stats_v19_inapp_retour.sql`. |
| `cockpit_stats_v20_offres_paywalls.sql` | Argent, « Par offre » : `public.cockpit_stats_offres(p_depuis, p_jusqua)` range les ventes de `store_events` par offre réelle (mensuel ou annuel au prix normal, annuel −50 % de relance après le paywall, codes promo, site web Stripe), en euros, jours de Paris (service_role). Segments : groupes `design` (da1 / da2, d'après `paywall_shown` et `paywall_step`) et `paywall4` (accès gratuit ou non × design), ajoutés à `cockpit_stats.segments_calculer()`. Retour : `cockpit_stats_v20_offres_paywalls_retour.sql`. |
| `cockpit_stats_v21_inapp_comparaisons.sql` | In-app : KPI aussi à 30 jours, 90 jours, 6 mois et 1 an avant hier (bulles de comparaison du panneau « Ils reviennent ? »). Retour : `cockpit_stats_v21_inapp_comparaisons_retour.sql`. |
| `cockpit_stats_v23_paywalls_version.sql` | Segments, filtre « Depuis la 2.2.10 » : groupes `maj` et `paywall_maj` (installs dont la première version vue est la 2.2.10 ou plus) et `sources_maj`, ajoutés à `cockpit_stats.segments_calculer()`. Retour : `cockpit_stats_v23_paywalls_version_retour.sql`. |
| `cockpit_stats_v25_paywalls_offres.sql` | Segments, Paywalls : `offres_paywall` (mensuel, annuel, famille, -50 % : achats lancés et annulés vus par l'app, essais et payés vus par les stores), pour `tout` et `maj`, ajoutés à `cockpit_stats.segments_calculer()`. Retour : `cockpit_stats_v25_paywalls_offres_retour.sql`. |
| `cockpit_stats_v26_paywalls_parcours.sql` | Segments, Paywalls : `parcours_paywall` [{v, parcours (`page`, `croix`, `app`, `sortie`), rang, etape, n}], les gestes sur la page des abonnements et les trois chemins vers le -50 % ; remplace `cadeau` de la v25. Retour : `cockpit_stats_v26_paywalls_parcours_retour.sql`. |
| `cockpit_stats_v13_liens_attribues.sql` | Redéfinit seulement `cockpit_stats.liens_calculer()` : lit aussi l'événement `link_attributed {source}` de l'app (en plus de `link_source`, `none` et vide = pas de lien) et ajoute au cache le bloc `attribution {avec_lien, sans_lien}` (personnes, équipe et tests retirés). Même cache, même cron. À jouer dans le SQL editor après la v12. Retour : `cockpit_stats_v13_liens_attribues_retour.sql`. |
| `cockpit_stats_v14_liens_comptes.sql` | Redéfinit `cockpit_stats.liens_calculer()` (= v13 + bloc `comptes`) : lignes `[lien, periode, clics, installs, essais, payants]` pour J1, J2, J3, J7, J30 et Tout (0). Clics humains par `created_at`, installs/essais/payants = personnes dont la 1re attribution tombe dans la période. À jouer après la v13. Retour : `cockpit_stats_v14_liens_comptes_retour.sql`. |
| `cockpit_stats_v17_liens_vrais.sql` | Redéfinit `liens_calculer()` (= v14) : les clics ne comptent que de vrais visiteurs, sans les robots, les liens `test-*`, le navigateur de Claude, les scripts (agent sans moteur) ni le scan Google-Safety et ses faux navigateurs Windows. Rien n'est effacé de `link_clicks`. Indépendant de la v16. Retour : `cockpit_stats_v17_liens_vrais_retour.sql`. |
| `cockpit_stats_v18_liens_downloads.sql` | Redéfinit `liens_calculer()` (= v17) : bloc `downloads` `{periodes: [[periode, total, avec]], jours: [[jour, total, avec]]}` (appareils neufs de `cockpit_stats.appareil`, hors équipe, 30 jours pour le détail) et `comptes` compté sur ces mêmes appareils. Les autres blocs restent pour les anciennes versions de l'app. Retour : `cockpit_stats_v18_liens_downloads_retour.sql`. |
| `cockpit_stats_v15_segments_pays.sql` | Segments : un pays réel par ligne, fin du regroupement « autres ». Pas encore jouée. Retour : `cockpit_stats_v15_segments_pays_retour.sql`. |
| `cockpit_stats_v16_ventes_pays.sql` | `cockpit_stats_ventes` rend le code pays réel du store (Argent par pays et filtre). À jouer seulement quand tous les postes ont la nouvelle version, sinon leur filtre « Autres » se vide. Pas encore jouée. Retour : `cockpit_stats_v16_ventes_pays_retour.sql`. |
| `cockpit_stats_v11_suivi.sql` | Onglet « Suivi » : événements des 7 derniers jours comptés par page, source ou étape (jamais le texte d'une réponse), appareils de l'équipe retirés, cases d'onboarding sous 5 appareils masquées ; cron `cockpit-stats-suivi` toutes les heures. Retour : `cockpit_stats_v11_suivi_retour.sql`. |
| `cockpit_stats_retour.sql` | Retour arrière complet. |

- `integrer` ne lit que les événements reçus depuis le dernier passage (index `event, received_at`, 30 ms pour une heure de brut, mesuré par `explain analyze`).
- `cumuler_jour` refait les cumuls des seuls jours touchés (environ 2 s pour un jour chargé) ; `cumuler_cohortes` les cohortes des 45 derniers jours, toutes les 3 h (environ 1 s aujourd'hui).
- Rétention du brut (existante, `analytics.app_events_maintenance`) : 90 jours, 14 jours pour `tap_zone`. `cumul_jour` et `cumul_cohorte` ne sont jamais purgées ; les tables intermédiaires `appareil*` (pseudonymes) le sont après 100 jours.
- Restrictions (données de santé) : la lecture masque toute case de moins de 5 personnes.
- Les cohortes ne comptent que les appareils dont la première session a été vue (mesures depuis le 25 nov.).
- Les achats RevenueCat anonymes ne portent presque jamais le compte : ils sont rattachés à l'appareil dont l'app a signalé un achat réussi à moins de 3 minutes sur la même plateforme. Les cartes d'abonnement (essais, paiements, résiliations) viennent de `store_events`, sans rattachement.

À surveiller en grandissant : le retour jour par jour croise chaque appareil avec 31 jours et ses segments ; au-delà de quelques centaines de milliers d'appareils, ne recalculer que les cohortes touchées.

## Ce que la source écrit

- `serie` : `actifs`, `installs`, `essais`, `ronds` (événements `scan_completed`), leurs `_j7`, au total et par store, à partir du 26 nov. 2026 (`DEPUIS`). À partir de ce jour, la source PostHog n'écrit plus ces métriques, ni les actifs par heure, ni son fil d'essais, pour un business qui a une `supabaseUrl`.
- `install` et `porte`, à partir de `DEPUIS` et sur 80 jours au plus : iPhone et Android, paywall vu, achat sans essai, scan fait, retours J1 à J30, pays, version, build ; portes = `paywall_shown` et `purchase_completed` par `source`. Les lignes d'avant `DEPUIS` déjà données par PostHog sont figées.
- Les ronds sont relus au plus tous les quarts d'heure, installs et portes au plus toutes les heures (réglages `supabase.detail.<business>` et `supabase.installs.<business>`). Un échec des ronds, des installs ou des ventes n'empêche pas le reste de s'écrire, puis fait échouer le passage : Santé le montre.
- La première semaine (26 nov. au 2 déc.), les `_j7` laissés par PostHog sont retirés : pas d'écart plutôt qu'un écart faux.
- `serie` : les totaux des stores (`ventes_net_eur`, `ventes_brut_eur`, `ventes_rembourse_eur`, `ventes_nb`, `ventes_essais`), au total, par store, et par pays du store (suffixe `@FR`, `@US`, `@CH`, `@BE`, `@autres`), sur 40 jours depuis `DEPUIS`, relus à chaque passage. Brut : achats et renouvellements payés ; remboursés le jour du remboursement ; avant commissions et TVA ; une autre devise que l'euro est convertie au taux moyen des ventes en euros des 30 derniers jours. Aujourd'hui, le revenu et les achats affichés viennent de là (net) ; les jours passés restent ceux de RevenueCat. Avec un pays choisi, revenu, achats et essais viennent de là et les autres séries sont vides : installs, actifs et scans n'ont pas de pays fiable (celui de New data est celui de l'appareil).
- `fil` : essais, achats et renouvellements des 3 derniers jours (formule, prix, pays, aucune identité).

## Écran New data

La commande `new_data` lit `tableau` à la demande (gardé 5 min en mémoire), avec les graphiques `churn`, `ltv_per_paying_customer` et `refund_rate` de RevenueCat. C'est une exception à la règle « les écrans ne parlent jamais au réseau » : pays × plateforme × période font trop de combinaisons pour les ranger d'avance.

## Alertes (30 nov.)

`outils/supabase/cockpit_stats_v2.sql` (remboursements, mails a l equipe, faits de sante, environ 240 ms) et `cockpit_stats_v3.sql` (source d acquisition, courbes, pays des stores). La source relit les faits toutes les 15 min ; `noyau::alertes` les compare aux seuils (reglage `alertes.seuils`, panneau Alertes de Santé), garde la liste (`alertes.etat`) et notifie les nouvelles. Depuis le 8 déc. : sous Windows la notification d'une alerte est un toast « rappel » qui reste en bas à droite jusqu'à ce qu'on le ferme (bouton « Voir dans Santé ») ; une alerte qui disparaît entre dans `alertes.etat.historique` avec son début et sa fin (30 jours, 100 au plus) ; la barre du haut met un triangle ⚠ sur l'onglet Santé tant qu'une alerte non cochée « Réglé » dure (`etat().alertes`, `Etat::a_regler`). Lectures en mémoire (`cache_pct`) : sur la dernière heure depuis v22 (`cockpit_stats_v22_cache_heure.sql`) ; le cumul depuis le démarrage du serveur gardait de vieux pics. Non lisibles : egress, credits Serper, plafond Gemini, quotas des fonctions, journaux des fonctions.

Ordre d application : cockpit_stats.sql, cron, v2, v3, v4, v5 (v5 : bugs et frictions, s appuie sur analytics.team_devices et analytics.rage_taps du depot de l app ; le retour arriere supprime le tout).
