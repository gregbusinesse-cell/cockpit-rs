# Gemini - 5 clés par usage (depuis 08/12/2026)

Depuis le 08/12/2026, l'app Zest utilise **5 clés Gemini séparées**, une par usage, sur 5 comptes de facturation Google différents au sein de « My Star LLC App ».

Fichier : `crates/noyau/src/sources/firebase/cout.rs`. Ce n'est pas une source du registre : ce sont les prix avec lesquels la source Firebase convertit en euros ce qu'elle lit dans `aiLoad`.

## Les 5 clés

Chaque clé est un secret Supabase, lue par la source Firebase lors du calcul du coût IA :

| Clé Supabase | Usage | Projet Google Cloud | URL API |
|---|---|---|---|
| `GEMINI_KEY_PRODUIT` | Scan de produits | `zest-app-produit` | `generativelanguage.googleapis.com` |
| `GEMINI_KEY_MENU` | Analyse de menus | `zest-app-menu` | `generativelanguage.googleapis.com` |
| `GEMINI_KEY_VOYAGE` | Voyage (voyage.adapte) | `zest-app-voyage` | `generativelanguage.googleapis.com` |
| `GEMINI_KEY_RECETTE` | Recettes et intégrations | `zest-app-recette-reseaux` | `generativelanguage.googleapis.com` |
| `GEMINI_KEY_DIVERS` | Autres usages | `zest-app-divers` | `generativelanguage.googleapis.com` |

Ancienne clé (repli) : `GEMINI_KEY` (reste en place pour compatibilité).

## Compte de facturation

Tous les 5 projets sont facturés sous « **My Star LLC App** » (nouveau compte Google Cloud créé 08/12/2026, associé à `mystar.llc.us@gmail.com`).

Ancien compte de facturation : `Zest Production` (redirigé progressivement, reste actif jusqu'à la migration complète). Cockpit surveille les deux.

## Ce qui change dans Firebase

La source Firebase (`crates/noyau/src/sources/firebase/mod.rs`) lit l'historique `aiLoad` de Firestore comme avant. Mais les coûts sont maintenant **répartis par usage** :

- Chaque clé est lue une fois, au premier appel (lors du calcul du coût du jour ou de la semaine).
- Si une clé manque, l'usage correspondant ne contribue pas au coût (repli à 0 €).
- Le coût total est la somme des 5 usages.

| Métrique | Calcul |
|---|---|
| `cout_texte` | Tokens IA → euros (Claude Haiku 5.5, mix 80/20 entrée/sortie, taux EUR fixe 0,92) |
| `cout_voix` | Caractères TTS → euros (moteurs : Voxtral 3, Kokoro, Gemini Flash) |
| `cout_ia` | `cout_texte + cout_voix` |

## Lecture des clés par Cockpit

La source Firebase lit les clés dans cet ordre (repli automatique) :
1. **`GEMINI_KEY_PRODUIT`** → `zest-app-produit`
2. **`GEMINI_KEY_MENU`** → `zest-app-menu`
3. **`GEMINI_KEY_VOYAGE`** → `zest-app-voyage`
4. **`GEMINI_KEY_RECETTE`** → `zest-app-recette-reseaux`
5. **`GEMINI_KEY_DIVERS`** → `zest-app-divers`
6. Repli : **`GEMINI_KEY`** (ancienne clé, tous les usages)

Chaque clé est stockée dans le Trousseau du système (service `cockpit`, compte `<business>.GEMINI_KEY_*`).

## Coûts et surveillance

- Chaque clé a sa **limite de débit** propre dans Google Cloud (quota API).
- Cockpit affiche le coût total et peut déceler une panne par clé (429, 403, quota dépassé).
- Les coûts sont recopiés en euros dans Supabase (`cockpit_stats_v10_argent.sql`) pour les invités.

## Action pour Grégoire

1. **Créer les 5 clés Gemini** (ou demander à l'équipe Google Cloud) :
   - App settings > API keys > Create API key
   - Lier chaque clé au projet correspondant
   - Copier chaque clé secrète dans Supabase `secrets` : `GEMINI_KEY_PRODUIT`, `GEMINI_KEY_MENU`, etc.

2. **Vérifier la quota des 5 projets** : chaque projet doit avoir `generativelanguage.googleapis.com` activé avec un quota JSON suffisant.

3. **Cockpit capture automatiquement** : au prochain passage Firebase (15 min), il lira les 5 clés du Trousseau et calculera les coûts par usage.

## Transition (08/12 — 15/12)

- Anciennes clés restent en repli (`GEMINI_KEY`).
- Coûts calculés avec les 5 clés neuves, si présentes.
- Pas de changement dans l'UI : un seul chiffre `cout_ia`, somme des 5.
- Si une clé manque, son coût vaut 0 € (l'usage n'est pas suivi pour l'instant).

## Modèle tarifaire Claude (depuis 08/12)

Modèle de base : **Claude Haiku 5.5** (ancien modèle, inchangé par rapport à octobre).

Mais avec 5 comptes de facturation Google séparés (Gemini Flash), le coût observé peut différer du taux fixe `EUR_PAR_USD` (0,92) si Google applique des réductions par volume ou des réajustements de devise. Cockpit reste au taux fixe ; la vraie facture Google peut diverger.

## Ce qui peut casser

- Une clé vaut `nil` ou vide : l'usage correspondant contribue 0 € (non une erreur).
- Un projet Google Cloud sans quota JSON : 403.
- Toutes les 5 clés manquantes : repli à l'ancienne `GEMINI_KEY`, elle-même potentiellement vide.
- Firestore arrêté : `aiLoad` inexistant ou vide.
