# Brancher trois sources dans Cockpit (08/12/2026)

Branche : `claude/sources-adapty-gemini-play`.

**Objectif** : brancher Adapty, Gemini (5 clés), Play Console (nouveau compte) SANS retirer les anciennes sources.

## État actuel (08/12 matin)

✅ **Adapty** (Supabase → store_events avec provider = 'adapty')
- Squelette source Rust créé : `crates/noyau/src/sources/adapty.rs`
- Registre mis à jour : source ajoutée à `sources::toutes()` dans `mod.rs`
- Documentation : `docs/sources/adapty.md`
- **Reste à faire** : terminer l'implémentation (parser, écrire séries, fil)

✅ **Gemini** (5 clés par usage)
- Documentation complète : `docs/sources/gemini-cles.md`
- Structure des clés définie :
  - GEMINI_KEY_PRODUIT → zest-app-produit
  - GEMINI_KEY_MENU → zest-app-menu
  - GEMINI_KEY_VOYAGE → zest-app-voyage
  - GEMINI_KEY_RECETTE → zest-app-recette-reseaux
  - GEMINI_KEY_DIVERS → zest-app-divers
- Repli : GEMINI_KEY (ancienne clé, tous les usages)
- **Reste à faire** : modifier `firebase/cout.rs` pour supporter les 5 clés en place d'une

✅ **Play Console** (ancien + nouveau compte)
- Documentation complète : `docs/sources/play-console-2accounts.md`
- Ancien compte : ID développeur 7596416315018037239, app `fr.zest.app` (existant)
- Nouveau compte : My Star LLC, ID 7736636460627668831, mystar.llc.us@gmail.com
- Structure : `play_bucket` (ancien), `play_bucket_nouveau` (nouveau)
- **Reste à faire** : modifier `play_console.rs` pour lire deux comptes en parallèle

## Prérequis Supabase (pour Adapty)

La migration Adapty **doit être appliquée avant que Cockpit fonctionne** :
- SQL : `supabase/pending/2026_12_08_store_events_provider.sql`
- Ajoute colonne `provider text not null default 'revenuecat'` à `store_events`
- Index : `store_events_provider_idx` sur (provider, event_at)

Webhook Adapty doit être configuré pour écrire dans `store_events` avec `provider = 'adapty'` et ids préfixés `adapty:`.

## Actions attendues de Grégoire

### 1. Adapty (Supabase)

Optionnel dans cette première phase, car la source est en lecture seule et coexiste avec RevenueCat.

1. Appliquer la migration Supabase : `2026_12_08_store_events_provider.sql`
2. Configurer le webhook Adapty (côté Zest app) pour écrire dans `store_events` avec `provider = 'adapty'`
3. Cockpit lira automatiquement les événements Adapty du business configuré avec `supabase_url`

### 2. Gemini (5 clés)

1. Créer les 5 clés Gemini dans Google Cloud (ou demander à l'équipe) :
   - Projet `zest-app-produit` : créer clé, copier, enregistrer dans Supabase `secrets` : `GEMINI_KEY_PRODUIT`
   - Projet `zest-app-menu` : même chose → `GEMINI_KEY_MENU`
   - Projet `zest-app-voyage` : même chose → `GEMINI_KEY_VOYAGE`
   - Projet `zest-app-recette-reseaux` : même chose → `GEMINI_KEY_RECETTE`
   - Projet `zest-app-divers` : même chose → `GEMINI_KEY_DIVERS`

2. Vérifier que chaque projet a `generativelanguage.googleapis.com` activé avec un quota JSON suffisant

3. Cockpit lira les 5 clés du Trousseau au prochain passage Firebase (15 min)

Ancienne clé `GEMINI_KEY` reste en repli si une clé neuve manque.

### 3. Play Console (nouveau compte)

1. Vérifier que le compte « Zest Zero Stress » (My Star LLC, ID 7736636460627668831) est activé et que les premiers rapports sont générés
2. Dans Play Console, nouveau compte :
   - Télécharger les rapports, Statistiques
   - Copier l'URI Cloud Storage : `gs://pubsite_prod_rev_<uuid>/stats/installs`
3. Créer ou récupérer la clé JSON du compte de service du nouveau compte
4. Mettre la clé locale : `~/.googleplay/<business>-play-publisher-nouveau.json`
5. Ajouter à la graine du business dans Cockpit : `play_bucket_nouveau: "gs://pubsite_prod_rev_<uuid>/stats/installs"`
6. Vérifier la permission « rapports groupés » du compte de service

Cockpit lira les deux comptes au prochain passage Play Console (3 h).

## Code à terminer

### Adapty (40 % des 90 %)

Fichier : `crates/noyau/src/sources/adapty.rs`

À faire :
1. Parser la réponse Supabase `store_events` (JSON avec colonnes : type, user_id, app_user_id, product_id, store, price_usd, currency, is_trial_conversion, event_at)
2. Mapper les types d'événement (INITIAL_PURCHASE → ACHAT, RENEWAL → RENOUVELLEMENT, CANCELLATION → RÉSILIATION, etc.)
3. Écrire les séries pour chaque métrique (MRR_BRUT, ABONNES, ESSAIS_ACTIFS, REVENU, ACHATS) avec suffixe `_adapty`
4. Écrire le fil des achats (ACHAT) avec formule, prix, pays
5. Gérer les deux stores (APP_STORE, PLAY_STORE) comme RevenueCat
6. Tests unitaires (`crates/noyau/src/sources/adapty/tests.rs`)

Complexité : moyenne. S'inspirer de `revenuecat.rs` pour la structure, mais beaucoup plus simple car les données viennent du webhook (pré-traitées), pas d'API à paginer.

### Gemini (20 % - modification localisée)

Fichier : `crates/noyau/src/sources/firebase/cout.rs`

À faire :
1. Lire 5 clés Gemini du Trousseau au lieu d'une : GEMINI_KEY_PRODUIT, GEMINI_KEY_MENU, etc.
2. Repli sur GEMINI_KEY si une clé manque
3. Calculer le coût total comme avant (tokens → euros) ; pas de distinction par usage pour l'instant
4. Tests pour chaque clé, repli, valeurs nulles

Complexité : faible. C'est une boucle avec repli, le calcul reste identique.

### Play Console (30 % - modification localisée)

Fichier : `crates/noyau/src/sources/play_console.rs`

À faire :
1. Lire deux clés de compte de service : `<business>-play-publisher.json` et `<business>-play-publisher-nouveau.json`
2. Lire deux buckets de la config : `play_bucket` (ancien) et `play_bucket_nouveau` (nouveau)
3. Pour chaque compte, générer un JWT, un jeton, lister les rapports, les télécharger
4. Écrire les séries avec le suffixe approprié : `telechargements.play_store_ancien`, `telechargements.play_store_nouveau`, ou `telechargements.play_store` (somme, compat arrière)
5. Tests pour chaque compte, absence d'une clé, absence d'un bucket

Complexité : faible. C'est une boucle sur les deux comptes, avec les mêmes appels.

## Tests à lancer après

```bash
cargo test --lib                     # Tests unitaires
cargo clippy --workspace --all-targets  # Linter
cargo check --target x86_64-pc-windows-gnu  # Vérifier Windows depuis Mac
```

## Commits

- Commit 1 : Adapty squelette + registre + doc
- Commit 2 : Gemini (5 clés) doc + firebase/cout.rs modifié
- Commit 3 : Play Console (2 comptes) doc + play_console.rs modifié

Chaque commit : fichiers listés un par un, pas de `git add -A`.

Ligne finale : `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` (Cockpit utilise Opus, pas Haiku)

## Marche d'action suggérée

1. **Terminer Adapty** : c'est l'implémentation la plus importante et la plus testée
2. **Modifier Gemini** : c'est le plus rapide (quelques lignes)
3. **Modifier Play Console** : pareil

Une fois tous les trois compilent et les tests passent, Grégoire les active en fournissant les secrets et configs.
