# Format VISION — Rapport quotidien Claude

Le rapport quotidien généré par Claude minuit+1 chaque nuit, stocké dans Supabase table `cockpit_vision`.

## Structure JSON

```json
{
  "date": "2026-12-08",
  "synopsis": "3 lignes max, synthèse de la journée : ce qui s'est bien passé, ce qui a dégringolé, action concrète",
  "onboarding": {
    "titre": "Onboarding",
    "marche": {
      "titre": "Ça marche",
      "points": [
        "Point 1 en vert : métrique + comparaison avec hier (ex: Completion +5% vs hier)"
      ]
    },
    "moins": {
      "titre": "Ça marche moins",
      "points": [
        "Point en rouge : métrique + écart (ex: Abandon écran 3 -8% vs hier)"
      ]
    },
    "actions": [
      "Action 1 : verbe à l'infinitif, raison brève (ex: Revoir UX écran 2, 32% d'abandon détecté)"
    ]
  },
  "paywall": {
    "titre": "Paywall",
    "marche": {
      "titre": "Ça marche",
      "points": [
        "Conversion winback +12% vs hier (142 → 159)"
      ]
    },
    "moins": {
      "titre": "Ça marche moins",
      "points": [
        "Taux essai -3pp vs hier (28% → 25%)"
      ]
    },
    "actions": [
      "Vérifier le déploiement Adapty du 7/12"
    ]
  },
  "in_app": {
    "titre": "In-app",
    "marche": {
      "titre": "Ça marche",
      "points": [
        "Rétention J1 stable à 42%"
      ]
    },
    "moins": {
      "titre": "Ça marche moins",
      "points": [
        "Scans/jour payants -15% (3.2 → 2.7)"
      ]
    },
    "actions": [
      "Analyser chute scans payants"
    ]
  },
  "historique": [
    {
      "date": "2026-12-07",
      "synopsis": "Jour d'avant...",
      "expanded": false
    }
  ]
}
```

## Champs

| Champ | Type | Exemple | Notes |
|-------|------|---------|-------|
| `date` | ISO string | `"2026-12-08"` | Clé unique dans la table, format `yyyy-MM-dd` |
| `synopsis` | string | "Conversion stagnante, rétention OK." | 3 lignes max, synthèse brute sans emojis |
| `onboarding.titre` | string | `"Onboarding"` | Constant |
| `onboarding.marche.titre` | string | `"Ça marche"` | Constant, **français** |
| `onboarding.marche.points` | array<string> | `["Completion +5% vs hier"]` | 1-3 points max, chiffres + comparaison |
| `onboarding.moins.titre` | string | `"Ça marche moins"` | Constant |
| `onboarding.moins.points` | array<string> | | 1-3 points max, rouge |
| `onboarding.actions` | array<string> | `["Revoir UX écran 2"]` | Actions concrètes, verbe infinitif |
| `paywall.*` | object | | Structure identique à `onboarding` |
| `in_app.*` | object | | Structure identique à `onboarding` |
| `historique` | array<object> | | Jours précédents, collapsed=false par défaut, `expanded=true` pour le jour ouvert |
| `historique[i].date` | string | `"2026-12-07"` | |
| `historique[i].synopsis` | string | | Court résumé du jour |
| `historique[i].expanded` | bool | `false` | UI : jour replié ou ouvert au premier chargement |

## Règles d'écriture

1. **Synthèse** : 3 lignes max. Français courant, pas de jargon. Exemples :
   - Bon : "Rétention stable, conversion essai en hausse, mais les payants scannent 15% moins."
   - Mauvais : "KPI J1 OK, paywall conv ↑, in-app scans ↓15%."

2. **Points verts/rouges** : Chiffre + comparaison jour-sur-jour ou par rapport à la semaine d'avant. Exemples :
   - Bon : "Rétention J1 42% (+2pp vs hier)"
   - Bon : "Essai annuel +18% vs la semaine (142 → 168)"
   - Mauvais : "Rétention J1" (pas de chiffre)
   - Mauvais : "+2pp" (pas de contexte)

3. **Actions** : Une par ligne. Verbe à l'infinitif + raison brève. Exemples :
   - Bon : "Augmenter fréquence push, rétention J7 -5pp détecté"
   - Bon : "Vérifier déploiement RevenueCat du 7/12"
   - Mauvais : "Rétention J7 basse" (pas d'action)
   - Mauvais : "On devrait considérer augmenter les notifications" (trop mou)

4. **Pas de rouge gratuit** : Un point rouge doit avoir une action associée. Si pas d'action possible (métrique externe), laisser rouge mais noter dans les actions "À monitorer : X".

5. **Historique** : Jusqu'à 7-14 derniers jours, le plus récent en haut, collapsed par défaut. L'utilisateur déplie pour voir les anciens rapports.

6. **Toujours français** : Toute l'UI et les rapports en français. Jamais d'anglais sauf dans les noms de métriques techniques.

## Clés Cockpit (Supabase)

Table : `cockpit_vision`

```sql
CREATE TABLE cockpit_vision (
  date DATE PRIMARY KEY,
  contenu JSONB NOT NULL,
  cree_le TIMESTAMPTZ DEFAULT now(),
  maj TIMESTAMPTZ DEFAULT now()
);
```

Cockpit lit le contenu depuis `contenu` JSONB qui contient la structure JSON ci-dessus.

## Exemples de synopsis

**Jour normal** :
> Essais en hausse (+12%), rétention stable, scans payants stables. Continuer le suivi.

**Jour difficile** :
> Conversion paywall en chute (-8pp), essais annulés +20%. À investiguer immédiatement.

**Jour excellent** :
> Tous les KPIs en hausse : onboarding +15%, paywall +10%, rétention J1 +3pp. Effet du déploiement Adapty du 7/12 confirmé.

## Génération

Agent Claude planifié : tous les jours minuit+1 (UTC).
- Lit les 24 dernières heures de données depuis Cockpit (PostHog, RevenueCat, Supabase)
- Compare avec J-1 et J-7
- Génère le JSON selon ce format
- Insère dans `cockpit_vision` (upsert sur date)

Cockpit affiche l'onglet VISION en charge du `contenu` JSON et renou elle le à chaque heure.

## Format v2 (10/12/2026)

Ajouts lus par `crates/app/ui/js/ecrans/vision.js`, tous facultatifs et compatibles avec l'ancien format :

- `chiffres_cles` : 4 à 6 objets `{libelle, valeur, avant, tendance, repere, source_nom, source_url}` affichés en haut.
- Blocs `acquisition` et `retention`, même forme que `onboarding` / `paywall` / `in_app`.
- Un point (dans `marche.points`, `moins.points`, `actions`, `données_a_ajouter`) est une chaîne **ou** un objet
  `{texte, chiffre, tendance, source_nom, source_url}` ; la source devient un lien cliquable.
- `tendance` : `{sens: "hausse"|"baisse"|"stable", texte: "+17 %", bon: true|false|null}` → flèche verte (bon), rouge (mauvais) ou grise. Une chaîne commençant par + ou − est aussi acceptée.
- `actions_classées[]` : `{action, impact, effort, chiffre, pourquoi, source_nom, source_url}` (l'ancien champ `source` texte reste lu).
- `données_douteuses` : liste de chaînes, affichée seulement si non vide.

Une section sans contenu n'est jamais dessinée. Le bandeau « périmé » apparaît 26 h après la dernière écriture.
Exemple réel : `docs/EXEMPLE_RAPPORT.json`. Pratiques et sources : `docs/PLAYBOOK_VISION.json`.
Requêtes et script RevenueCat : `~/.claude/tools/vision/requetes.sql`, `rc_vision.py` (hors dépôt, aucune clé dedans).
