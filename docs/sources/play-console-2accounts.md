# Play Console - Ancien + Nouveau compte (depuis 08/12/2026)

Depuis le 08/12/2026, Zest est suivi sur **deux comptes Play Console** :
- **Ancien** : ID développeur `7596416315018037239`, app `fr.zest.app` (compte historique)
- **Nouveau** : « Zest Zero Stress » sur compte « My Star LLC », ID développeur `7736636460627668831` (nouveau compte, en vérification de documents)

Cockpit lit les deux en parallèle, sans dédoublonner.

Fichier : `crates/noyau/src/sources/play_console.rs`. Cadence : 3 h.

## Configuration

Chaque business peut suivre les deux comptes. La config du business dans Cockpit a maintenant :

| Champ | Rôle |
|---|---|
| `play_package` | Paquet Android, `fr.zest.app` (identique sur les deux comptes) |
| `play_bucket_ancien` | Bucket Cloud Storage pour l'**ancien** compte (si suivi) |
| `play_bucket_nouveau` | Bucket Cloud Storage pour le **nouveau** compte (si suivi) |

Ou configuration simplifiée :
- `play_bucket` → suit l'ancien compte (compatibilité arrière)
- `play_bucket_nouveau` → suit aussi le nouveau (en plus du bucket classique)

## Les rapports

```
gs://pubsite_prod_rev_<ancien>/stats/installs/installs_fr.zest.app_AAAAMM_overview.csv
gs://pubsite_prod_rev_<nouveau>/stats/installs/installs_fr.zest.app_AAAAMM_overview.csv
```

Chaque bucket a ses propres rapports. Cockpit les lit tous les 3 h, 4 mois d'historique chacun.

## Les jetons

Deux comptes de service (clés JSON), chacun avec la permission « Afficher les informations de l'application et télécharger les rapports groupés » :

| Compte | Clé locale |
|---|---|
| Ancien | `~/.googleplay/<business>-play-publisher.json` |
| Nouveau | `~/.googleplay/<business>-play-publisher-nouveau.json` (optionnel ; repli sur l'ancienne si absente) |

Sous Windows : `%USERPROFILE%\.googleplay\…`

Les clés ne vont jamais dans le dépôt. Cockpit les lit au lancement et les tient en mémoire.

## Ce qui est écrit

**Métriques (séries)** : téléchargements Play par jour, répartis par compte :

- `telechargements.play_store` → somme des **deux** comptes (compat arrière)
- `telechargements.play_store_ancien` → rapports du compte ancien seul
- `telechargements.play_store_nouveau` → rapports du compte nouveau seul (si configuré)

Le total `telechargements` s'écrit si au moins un compte est configuré.

## Transition Play Console (08/12 — 15/12)

1. **Tant que le nouveau compte est en vérification de documents** : Cockpit lit seulement l'ancien (`play_bucket`). Aucun changement.

2. **Une fois le nouveau compte activé et les rapports publiés** (un jour ou deux après activation) :
   - Ajouter `play_bucket_nouveau` à la config du business.
   - Cockpit lit les deux à partir du prochain passage (3 h).

3. **Finde surveillance (72 h après première donnée du nouveau compte)** :
   - Vérifier que les deux sources sont en accord (MRR, achats).
   - Basculer les écrans vers `telechargements.play_store_nouveau` si plus à jour.
   - Garder les deux pour l'historique au moins 30 jours.

4. **Fin définitive** : supprimer la config du compte ancien (garder les historiques pour analyse).

## Ce que la source fait

Pour chaque business, pour chaque compte configuré :
1. Lire la clé du compte de service (ancien ou nouveau).
2. Générer un JWT et l'échanger contre un jeton d'accès Google.
3. Lister les rapports du bucket (`stats/installs/installs_<paquet>_AAAAMM_overview.csv`).
4. Télécharger et parser les 4 derniers mois.
5. Écrire les séries avec le suffixe approprié (`play_store_ancien`, `play_store_nouveau` ou `play_store` pour l'ancien).

Appels par passage : 2 JWT (ancien + nouveau), 2 listes d'objets, jusqu'à 8 téléchargements (4 par compte).

## Ce qui peut casser

- **Clé absente** : le compte est sauté ; si les deux manquent, `NonConfigure` « aucun compte Play configuré ».
- **Paquet manquant** : l'accès au bucket est refusé, les deux comptes échouent.
- **Bucket inexistant** : pas d'erreur, 0 lignes si c'est le premier report (normal).
- **403** : permission « rapports groupés » manquante au compte de service, ou elle vient d'être donnée (Google met 24 h à la propager).
- **Rapports générés tard** : les rapports du jour en cours manquent toujours ; les données ont 1—2 jours de retard.

## Clés à fournir

Grégoire doit fournir pour le **nouveau** compte :
1. Projet Google Cloud ID (zest-app-nouveau ? ou autre).
2. Clé JSON du compte de service du nouveau compte (ou demander à l'équipe Google Cloud).
3. URL Cloud Storage du bucket : `gs://pubsite_prod_rev_<uuid>/stats/installs/`

Puis :
1. Copier la clé JSON locale : `~/.googleplay/<business>-play-publisher-nouveau.json`
2. Ajouter à la graine du business : `play_bucket_nouveau: "gs://pubsite_prod_rev_<uuid>/stats/installs"`
3. Vérifier que le compte de service a la permission « rapports groupés ».

Cockpit capture automatiquement au prochain passage Play Console (dans 3 h).
