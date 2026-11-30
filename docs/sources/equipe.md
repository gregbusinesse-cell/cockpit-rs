# Équipe : les invités voient les chiffres du propriétaire

Ce n'est pas une source de collecte. Code : `crates/noyau/src/equipe/` (`mod.rs` : session, lecture, publication ; `partage.rs` : liste blanche), écran `ui/js/ecrans/equipe.js`, commandes `ecrans/equipe.rs`. Serveur : `outils/supabase/cockpit_equipe.sql`, retour arrière `cockpit_equipe_retour.sql`.

## Les deux modes

| | Propriétaire | Invité |
|---|---|---|
| Reconnu à | pas de session d'équipe | une session `equipe.session` dans le gestionnaire d'identifiants (e-mail et jeton de rafraîchissement) |
| Base | `cockpit.sqlite` | `invite.sqlite`, à côté : la base du propriétaire n'est jamais touchée |
| Collecte | oui | coupée (`Collecteur::couper`) |
| Clés | les siennes | aucune ; seule la clé publique anon (`equipe/cle_publique.txt`) |
| Écrans | tous | Accueil, Data, Santé, Équipe. Les autres commandes sont refusées (`ecrans::INVITE`) |

Connexion : Réglages, onglet Équipe (proposé au premier lancement), e-mail puis code à usage unique (Supabase Auth, `/auth/v1/otp` puis `/auth/v1/verify`). La connexion et la déconnexion redémarrent l'app. L'invité relit à l'ouverture, toutes les 5 minutes et sur ↻ ; la barre du haut dit « Mis à jour il y a X » (l'âge de la dernière publication).

## Serveur

Objets nouveaux seulement : tables `cockpit_stats.membre`, `cockpit_stats.instantane`, `cockpit_stats.instantane_etat` (RLS, aucun droit pour anon ni authenticated), fonction `cockpit_stats.est_membre()`, et deux portes :

| Fonction | Qui | Rend |
|---|---|---|
| `public.cockpit_equipe_lire` | authenticated, membre | `manifeste`, `parts`, `tableau` (New data) ; sinon erreur 42501 |
| `public.cockpit_equipe_publier` | service_role | écrit les morceaux changés, retire les disparus |

Membre = compte non anonyme, non banni, adresse confirmée, présente et active dans `membre`, **et session ouverte par un code e-mail** (`amr` = `otp`). Ce dernier point compte : le projet confirme les inscriptions par mot de passe sans vérifier l'adresse.

Gérer les membres (SQL, adresse en minuscules) :

```sql
insert into cockpit_stats.membre (email) values ('adresse');
update cockpit_stats.membre set actif = false where email = 'adresse';  -- coupe à la lecture suivante, la base de l'invité se vide
```

Mesures du 30 nov. 2026 : manifeste 1 ms, tableau 28 jours environ 310 ms.

## Ce qui est publié (liste blanche)

Après les collectes, au plus toutes les 5 minutes, seuls les morceaux dont l'empreinte change partent. Seuls les business reliés à ce projet Supabase, si la clé `SUPABASE_KEY` est dans le coffre.

| Table | Colonnes publiées | Filtre |
|---|---|---|
| `business` | id, nom, lettre, teinte, ordre, config | dans `config` : appStoreId, pays, genre, objectifMensuelEUR, evenements, supabaseUrl |
| `serie` | business, metrique, jour, heure, valeur, maj (arrondi au jour) | 400 jours |
| `fil` | id (remplacé par une empreinte), business, at, type, texte (nettoyé), lien (vidéos et rangs) | 60 jours, types ESSAI, ACHAT, VIDEO, RANG, VERSION |
| `compte` | id, business, plateforme, handle, actif, ajoute_le | |
| `compte_releve` | compte, at, abonnes, videos, likes | 120 jours, un par heure |
| `video` | id, business, compte, legende, titre, format, publiee_le, duree_s, url, verdict, plateforme | légende et titre nettoyés, pas `fiche` |
| `video_releve` | video, at, vues, likes, commentaires, partages, enregistrements, watch_moyen_s, completion, abonnes | 90 jours, un par jour (un par heure sur 3 jours) |
| `app` | id, nom, editeur, icone, genre, note, nb_notes, version, business, suivie | les nôtres et les concurrentes |
| `rang` | app, pays, genre, liste, at, position | 35 jours, dernier passage du jour |
| `porte` | business, jour, porte, vues, essais, directs | |
| `install` | business, jour, loin, paywall, essai, direct, rond, j1, j7, j14, j30, valeurs, état de paiement, **nombre** | des comptes, aucun client ; dans `valeurs` : loin, pays, zone, version, build, produit, source |
| `collecte` | source, debut, fin, etat, erreur (phrase fixe), lignes | dernier passage et dernier succès par source |
| `reglage` | `alertes.etat` seulement | les messages des tâches et fonctions en échec sont remplacés |
| (indicateurs) | churn, LTV à 30 jours, taux de remboursement | RevenueCat, pour New data |

Jamais publiés : clés, jetons, cookies, sessions, `sav_*`, `avis`, `a_traiter`, `plan`, `paiement` (hors son état dans les comptes d'installs), `veille_*`, `video_analyse`, les autres réglages. Les textes libres passent par `partage::nettoie` (e-mails, jetons, identifiants, chemins). New data garde le masquage des restrictions (données de santé) sous 5 personnes, appliqué en plus aux étapes pour un invité.

Côté invité, seules ces tables et colonnes sont écrites : un morceau reçu ne choisit jamais le SQL. Les installs sont redéployés en lignes avec des clients inventés, pour que les écrans calculent les mêmes chiffres.
