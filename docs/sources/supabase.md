# Supabase

Fichier : `crates/noyau/src/sources/supabase.rs`. Cadence : 5 min. Clé : `SUPABASE_KEY` (service_role, trousseau, par business). Adresse : `supabaseUrl` de la config du business. Lecture seule.

## La porte

`POST {supabaseUrl}/rest/v1/rpc/cockpit_stats_lire` avec `quoi` = `series` ou `tableau`. La fonction est exécutable par `service_role` seulement ; `anon` et `authenticated` n'ont aucun accès au schéma `cockpit_stats`.

## Côté base (`outils/supabase/`)

| Fichier | Rôle |
|---|---|
| `cockpit_stats.sql` | Schéma, tables de cumuls, calculs, lecture. Objets nouveaux uniquement. |
| `cockpit_stats_cron.sql` | pg_cron `cockpit-stats-horaire` (nom gardé, passe toutes les 20 min). |
| `cockpit_stats_retour.sql` | Retour arrière complet. |

- `integrer` ne lit que les événements reçus depuis le dernier passage (index `event, received_at`, 30 ms pour une heure de brut, mesuré par `explain analyze`).
- `cumuler_jour` refait les cumuls des seuls jours touchés (environ 2 s pour un jour chargé) ; `cumuler_cohortes` les cohortes des 45 derniers jours, toutes les 3 h (environ 1 s aujourd'hui).
- Rétention du brut (existante, `analytics.app_events_maintenance`) : 90 jours, 14 jours pour `tap_zone`. `cumul_jour` et `cumul_cohorte` ne sont jamais purgées ; les tables intermédiaires `appareil*` (pseudonymes) le sont après 100 jours.
- Restrictions (données de santé) : la lecture masque toute case de moins de 5 personnes.
- Les cohortes ne comptent que les appareils dont la première session a été vue (mesures depuis le 25 nov.).
- Les achats RevenueCat anonymes ne portent presque jamais le compte : ils sont rattachés à l'appareil dont l'app a signalé un achat réussi à moins de 3 minutes sur la même plateforme. Les cartes d'abonnement (essais, paiements, résiliations) viennent de `store_events`, sans rattachement.

À surveiller en grandissant : le retour jour par jour croise chaque appareil avec 31 jours et ses segments ; au-delà de quelques centaines de milliers d'appareils, ne recalculer que les cohortes touchées.

## Ce que la source écrit

- `serie` : `actifs`, `installs`, `essais`, leurs `_j7`, au total et par store, à partir du 26 nov. 2026 (`DEPUIS`). À partir de ce jour, la source PostHog n'écrit plus ces métriques, ni les actifs par heure, ni son fil d'essais, pour un business qui a une `supabaseUrl`.
- La première semaine (26 nov. au 2 déc.), les `_j7` laissés par PostHog sont retirés : pas d'écart plutôt qu'un écart faux.
- `fil` : essais, achats et renouvellements des 3 derniers jours (formule, prix, pays, aucune identité).

## Écran New data

La commande `new_data` lit `tableau` à la demande (gardé 5 min en mémoire), avec les graphiques `churn`, `ltv_per_paying_customer` et `refund_rate` de RevenueCat. C'est une exception à la règle « les écrans ne parlent jamais au réseau » : pays × plateforme × période font trop de combinaisons pour les ranger d'avance.

## Alertes (30 nov.)

`outils/supabase/cockpit_stats_v2.sql` (remboursements, mails a l equipe, faits de sante, environ 240 ms) et `cockpit_stats_v3.sql` (source d acquisition, courbes, pays des stores). La source relit les faits toutes les 15 min ; `noyau::alertes` les compare aux seuils (reglage `alertes.seuils`, panneau Alertes de Santé), garde la liste (`alertes.etat`) et notifie les nouvelles. Non lisibles : egress, credits Serper, plafond Gemini, quotas des fonctions, journaux des fonctions.

Ordre d application : cockpit_stats.sql, cron, v2, v3 (le retour arriere supprime le tout).
