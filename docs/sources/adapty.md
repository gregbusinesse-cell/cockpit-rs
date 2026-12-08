# Adapty

Fichier : `crates/noyau/src/sources/adapty.rs`. Cadence : 30 min. Clé : `SUPABASE_KEY` (service_role, trousseau, par business). Adresse : `supabaseUrl` de la config du business.

Les achats Adapty lus depuis la table `store_events` Supabase, avec `provider = 'adapty'`. Coexiste avec RevenueCat v2 : les deux sources tournent en parallèle, et chaque écran peut afficher les deux sources ou les sommer.

Prérequis :
- Migration `2026_12_08_store_events_provider.sql` appliquée sur Supabase (ajoute colonne `provider` à `store_events`).
- Webhook Adapty configuré pour écrire dans `store_events` avec `provider = 'adapty'` et ids préfixés `adapty:`.

## Ce qu'il faut

- Dans la config du business : `supabase_url` (déjà en place pour la plupart).
- La clé Supabase `SUPABASE_KEY` (service_role), lue du trousseau par business.
- Aucun secret autre, la clé n'est pas mise dans le dépôt.

Sans adresse Supabase ou sans clé, le business est sauté. Aucun business suivi : `NonConfigure` « aucun business avec une adresse Supabase ».

## Les données lues

```
SELECT * FROM store_events WHERE provider = 'adapty' ORDER BY event_at ASC
```

Colonnes :
- `rc_event_id` : identifiant unique, préfixé `adapty:`
- `type` : INITIAL_PURCHASE, RENEWAL, CANCELLATION, EXPIRATION, PRODUCT_CHANGE, BILLING_ISSUE…
- `period_type` : TRIAL, INTRO, NORMAL, PROMOTIONAL
- `user_id` : UUID du compte Supabase
- `app_user_id` : chaîne du client
- `product_id` : identifiant du produit
- `store` : APP_STORE, PLAY_STORE, STRIPE
- `environment` : PRODUCTION, SANDBOX
- `price_usd`, `currency`, `price_local` : prix
- `offer_code` : code promo si applicable
- `is_trial_conversion` : vrai si achat après essai
- `event_at` : heure UTC de l'événement
- `received_at` : heure de réception

## Ce qui est écrit

**Métriques (séries)** : mêmes métriques que RevenueCat, avec un suffixe `_adapty` pour distinguer les deux sources.
- `mrr_brut_adapty`, `mrr_net_adapty` (MRR en dollars, net = brut × 0,72)
- `abonnes_adapty` (abonnements actifs)
- `essais_actifs_adapty` (essais en cours)
- `revenu_adapty` (revenu encaissé du jour)
- `achats_adapty` (premières transactions payantes)

**Fil** : achats (ACHAT) au fur et à mesure, sans identité du client.

## Ce que la source fait

Pour chaque business : lire `store_events` avec `provider = 'adapty'` depuis `DEPUIS` (08/12/2026) ou 90 jours au premier passage. 1 appel par passage.

## Comparaison RevenueCat / Adapty (transition)

Pendant 72 h après activation :
- Cockpit affiche les deux sources (Cockpit écran « Comparaison ») avec un filtre par `provider`.
- Toute discordance majeure (différence de MRR > 10 %) notifie Grégoire.
- Revenu aujourd'hui provient d'Adapty une fois en prod, sinon RevenueCat.

## Ce qui peut casser

- Migration `provider` non appliquée : `store_events` n'a pas de colonne `provider`, la requête échoue.
- Webhook Adapty arrêté ou mal configuré : aucune nouvelle ligne en `store_events`.
- Adresse Supabase vide ou clé absente : business sauté (` NonConfigure`).
- Rôle `service_role` pas présent : 403.

## Différences avec RevenueCat

- Adapty lit directement SQL (`store_events`) plutôt qu'une API.
- Pas d'appel graphique, pas de limite de débit RevenueCat (25 req/min).
- Les séries de RevenueCat (dollars, précision des prix) continuent de s'appliquer.
- Les deux sources sont indépendantes : aucun dédoublonnage, chacune écrit son total.
