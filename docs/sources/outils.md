# Outils (écran Outils, hors registre)

Fichier : `crates/noyau/src/sources/outils.rs`. Ce n'est pas une source du `Collecteur` : rien n'est écrit en base. La commande `outils` (`crates/app/src/ecrans/outils.rs`) appelle ces lectures à l'ouverture de l'écran et garde le résultat une minute, comme les onglets Suivi et Liens de Data.

| Lecture | D'où | Clé, accès |
|---|---|---|
| `supabase` | RPC `public.cockpit_outils()` ([`outils/supabase/cockpit_outils.sql`](../../outils/supabase/cockpit_outils.sql), retour `cockpit_outils_retour.sql`) : `cron.job` et `cron.job_run_details` (8 jours), `posthog_relay_state`, `product_submissions` (24 h, notes `auto:`), `ai_product_lookups` (7 jours, causes regroupées depuis `error_note`), `push_log`, `link_clicks` et `link_attributions`, `ingredient_translations`, `net._http_response`, le dernier `cockpit_vision` (et son `sante_tracking`), `reports` et `scan_feedback` | `SUPABASE_KEY` (service_role), fonction réservée à service_role |
| `taches_windows` | `Get-ScheduledTask` de la racine du Planificateur, par PowerShell, gardées celles dont la commande vise le dossier personnel hors `AppData` ; journal = le `.log` des arguments, sinon le plus récent du dossier de travail | Windows seulement, sinon rien |
| `taches_claude` | `~/.claude/scheduled-tasks/<id>/SKILL.md` (description) ; dernière trace = le fichier le plus récent posé à côté (`last_run.json`…) ; masquées sans trace ni changement depuis 30 jours | aucune |
| `catalogue` | `<catalogueUrl>/manifest.json` (config du business, graine `catalogueUrl`) | public |
| `posthog::tunnel_hier` | HogQL sur PostHog (`crates/noyau/src/sources/posthog.rs`) : pour hier (jour de Paris), événements et personnes de chaque étape de `TUNNEL` (`onboarding_step_viewed`, `paywall_shown`, `purchase_started`, `purchase_completed`), et le dernier événement reçu sur 48 h. Comparé au `tunnel_hier` de `cockpit_outils()` (les mêmes événements dans `app_events`, par heure de l'événement `ts`) | `POSTHOG_PERSONAL_API_KEY`, `POSTHOG_PROJECT_ID` |
| `play` | API Google Play Developer v3 : `reviews` (la dernière semaine, seule fenêtre de l'API), pistes lues dans une édition ouverte puis supprimée sans validation | compte de service `~/.googleplay/<id>-play-api.json` ou `~/.playconsole/<id>-play-api.json`, sinon les clés Play existantes ; portée `androidpublisher` ; la clé ne sort jamais du disque |

Couleurs : vert si ça tourne, orange à surveiller, rouge en panne, gris en pause ou sans trace. Les seuils sont dans `ecrans/outils.rs` (relais : plus de 15 min sans passage = rouge, plus de 2 h de retard = orange ; recherche IA : plus de 30 % d'échecs sur 7 jours = rouge ; catalogue : plus de 30 h = orange, 54 h = rouge ; cron : dernier passage en échec ou plus lancé depuis 26 h = rouge ; PostHog : dernier événement reçu il y a plus de 2 h = orange, 24 h = rouge, et par étape, écart avec Supabase de plus de 5 % = orange, 20 % = rouge).

Pas de Codemagic : aucun jeton d'API Codemagic n'est enregistré sur ce PC. Pour l'ajouter : un jeton dans le trousseau (`<business>.CODEMAGIC_TOKEN`) et une ligne de plus ici.
