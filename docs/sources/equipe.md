# Équipe : les invités voient les chiffres du propriétaire

Ce n'est pas une source de collecte. Code : `crates/noyau/src/equipe/` (`mod.rs` : session, lecture, publication ; `partage.rs` : liste blanche), écran `ui/js/ecrans/equipe.js`, commandes `ecrans/equipe.rs`. Serveur : `outils/supabase/cockpit_equipe.sql`, retour arrière `cockpit_equipe_retour.sql`.

## Les deux modes

| | Propriétaire | Invité |
|---|---|---|
| Reconnu à | ni jeton ni session d'équipe | un jeton `equipe.jeton` (accès intégré) ou une session `equipe.session` (e-mail et jeton de rafraîchissement) dans le gestionnaire d'identifiants ; le jeton passe devant |
| Base | `cockpit.sqlite` | `invite.sqlite`, à côté : la base du propriétaire n'est jamais touchée |
| Collecte | oui | coupée (`Collecteur::couper`) |
| Clés | les siennes | aucune ; seule la clé publique anon (`equipe/cle_publique.txt`) |
| Écrans | tous | Accueil, Data, Santé, Équipe (niveau `lecture`) ; tous sauf Réglages (niveau `complet`, § Accès complet). Les autres commandes sont refusées (`ecrans::INVITE`, `INVITE_COMPLET`) |

## Accès complet (10 déc. 2026, Adam)

Un membre par e-mail a un niveau (`cockpit_stats.membre.niveau`) : `lecture` (défaut, l'accès décrit plus haut) ou
`complet`. Un membre `complet` voit tous les écrans sauf les Réglages : Accueil avec Plan et À traiter, Data avec le
Tableau de bord, Vision, Vidéos et Veille, Santé, SAV, Apps de potes, Équipe. Tout se lit ; les actions qui écrivent chez
une source (répondre au SAV, suivre un compte, relancer, pause) restent sur l'ordinateur du propriétaire et répondent
« Action réservée au Cockpit du propriétaire ». Il lit aussi `live`, `ventes`, `segments`, `argent` et `suivi`, comme
l'installeur privé.

- Propriétaire : après l'instantané de base, `equipe/complet.rs` publie des morceaux `complet:<table>` : `a_traiter`,
  `plan`, `avis`, `sav_*`, `video_analyse`, `veille_*` en entier, le fil hors types de base (messages, avis, retours),
  et les réglages `data.blocs.*` (Tableau de bord), `equipe.vision.*`, `equipe.inapp.*` et `equipe.onboarding.*` (Vision, In-app et Onboarding lus avec sa
  clé, au plus toutes les 30 min). Jamais une clé, un jeton, une session.
- Serveur (`outils/supabase/cockpit_equipe_complet.sql`, retour `cockpit_equipe_complet_retour.sql`) : le manifeste
  rend `niveau` ; les morceaux `complet:%` ne sortent que pour un membre `complet`, jamais par la porte à jeton.
- Invité : la part complète s'écrit seulement si le manifeste dit `complet` ; sinon ses tables sont vidées. Un changement
  de niveau recharge l'app.

```sql
update cockpit_stats.membre set niveau = 'complet' where email = 'adresse';  -- ou 'lecture' pour revenir
```

Membres au 10 déc. : adamfydpro@gmail.com `complet` ; noamrivet.pro@gmail.com et gregbusinesse@gmail.com `lecture`.

## Accès intégré (installeur privé « invité Zest »)

Rien à saisir : l'app s'ouvre sur l'Accueil. `powershell -ExecutionPolicy Bypass -File outils\construire_invite.ps1` construit l'installeur et le pose sur le Bureau (`Cockpit-Zest-invite-setup.exe`).

- Le jeton (32 octets aléatoires) vit dans `%USERPROFILE%\.cockpit-cles\invite-zest.jeton`, hors du dépôt ; il entre dans le binaire par la variable `COCKPIT_JETON_INVITE` à la compilation, dans un dossier de compilation à part (`%LOCALAPPDATA%\cockpit-invite-build`). Les releases, publiques, sont fabriquées par GitHub (`publier.yml`) sans cette variable : elles ne le contiennent jamais.
- **Qui a le fichier a l'accès** (lecture seule) : ne le donner qu'aux personnes prévues.
- Au lancement, le jeton est rangé dans le gestionnaire d'identifiants : après une mise à jour par la release publique (qui ne l'embarque pas), le poste reste invité. La release doit être construite avec ce code.
- Sur le PC du propriétaire (clé `SUPABASE_KEY` au coffre), le jeton n'est ni rangé ni suivi.
- Le serveur ne garde que l'empreinte SHA-256 (`cockpit_stats.jeton_invite`). Script : `outils/supabase/cockpit_equipe_jeton.sql`, retour arrière `cockpit_equipe_jeton_retour.sql`. Porte : `public.cockpit_equipe_lire_jeton` (rôle anon), la liste blanche de `cockpit_equipe_lire` (changer les deux ensemble) plus `live` (jour en cours, ventes, scans : chaque minute, sans dépendre de l'ordinateur du propriétaire), `direct`, `segments` (recalculés toutes les 30 min sur le serveur), `suivi` (toutes les heures) et `argent` (brut et net RevenueCat, recopiés par l'ordinateur du propriétaire). Un invité par e-mail ne les a que par l'instantané du propriétaire.

Couper tous les postes à leur lecture suivante (leur base se vide) :

```sql
update cockpit_stats.jeton_invite set actif = false;
```

Redonner un accès : supprimer le fichier du jeton, reconstruire, ajouter l'empreinte affichée par le script, réinstaller sur chaque poste.

## Code par e-mail

Connexion : Réglages, onglet Équipe (proposé au premier lancement), e-mail puis code à usage unique (Supabase Auth, `/auth/v1/otp` puis `/auth/v1/verify`). La connexion et la déconnexion redémarrent l'app. L'invité relit à l'ouverture, toutes les minutes et sur ↻ ; la barre du haut dit « Mis à jour il y a X » (l'âge de la dernière publication).

## Serveur

Objets nouveaux seulement : tables `cockpit_stats.membre`, `cockpit_stats.instantane`, `cockpit_stats.instantane_etat` (RLS, aucun droit pour anon ni authenticated), fonction `cockpit_stats.est_membre()`, et deux portes :

| Fonction | Qui | Rend |
|---|---|---|
| `public.cockpit_equipe_lire` | authenticated, membre | `manifeste`, `parts`, `tableau` (New data), `direct` (En direct) ; sinon erreur 42501 |
| `public.cockpit_equipe_publier` | service_role | écrit les morceaux changés, retire les disparus |

Membre = compte non anonyme, non banni, adresse confirmée, présente et active dans `membre`, **et session ouverte par un code e-mail** (`amr` = `otp`). Ce dernier point compte : le projet confirme les inscriptions par mot de passe sans vérifier l'adresse.

Gérer les membres (SQL, adresse en minuscules) :

```sql
insert into cockpit_stats.membre (email) values ('adresse');
update cockpit_stats.membre set actif = false where email = 'adresse';  -- coupe à la lecture suivante, la base de l'invité se vide
```

Mesures du 30 nov. 2026 : manifeste 1 ms, tableau 28 jours environ 310 ms.

## Ce qui est publié (liste blanche)

Après les collectes, au plus toutes les minutes, seuls les morceaux dont l'empreinte change partent. Seuls les business reliés à ce projet Supabase, si la clé `SUPABASE_KEY` est dans le coffre.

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

## Temps réel (5 déc. 2026)

| Quoi | Fraîcheur | Coût côté Supabase |
|---|---|---|
| En direct (haut de New data) : actifs 5 et 30 min, jour en cours, derniers gestes, stores | relu toutes les 5 s ; l'app envoie par paquets (30 s au plus) | calcul partagé (`cockpit_stats.direct_cache`) : « maintenant » au plus toutes les 5 s (11 ms), « aujourd'hui » toutes les 30 s (36 ms), quel que soit le nombre de postes |
| New data (cumuls) | cron `cockpit-stats-horaire` toutes les 15 min depuis le 31/12 (2 s en moyenne, 10 s au plus sur 3 jours) ; la page se redessine toutes les 3 min | une lecture de 2 à 3 s par poste qui regarde la page |
| Autres écrans d'un invité | publication du propriétaire et relecture : toutes les minutes ; dépend du Cockpit du propriétaire allumé ; chaque source garde sa propre cadence de collecte | manifeste 1 ms |

En direct et New data viennent de Supabase directement : ils marchent même quand le Cockpit du propriétaire est éteint.

## Connecter une personne

Le plus simple : lui envoyer l'installeur privé (§ Accès intégré). Sinon, par e-mail :

1. Le propriétaire ajoute son adresse dans `cockpit_stats.membre` (SQL ci-dessus).
2. La personne installe Cockpit (lien de la dernière release GitHub), choisit Équipe, tape son adresse puis le code reçu par e-mail. Aucune clé à saisir, lecture seule.
3. Chaque poste a sa propre session : plusieurs personnes et plusieurs PC en même temps.

Mac : pas de version web ; il faut compiler sur un Mac (`cargo tauri build` dans `crates/app`), l'installeur publié est Windows seulement.
