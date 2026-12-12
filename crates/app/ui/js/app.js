// La racine du Cockpit : barre du haut, écrans, raccourcis, palette, rafraîchissement.
//
// Un écran est un module ecrans/<id>.js qui exporte par défaut :
//   { titre, sousTitre, rendre(racine, ctx), defile?: false, business?: false }
// rendre (synchrone ou async) remplit `racine`, le contenu sous l'en-tête : construire, puis racine.replaceChildren(...) d'un coup.
// Il est rappelé, en mode calme, à chaque nouvelle version de la base, au changement de business et toutes les 30 s.
//
// ctx :
//   appeler(cmd, args)       une commande Rust ; l'erreur s'affiche en toast puis se relance
//   lien(url), image(cle)    ouvrir une adresse ; l'url d'une image du cache (`icone:<appId>`, `avatar:<compte>`)
//   fichier(chemin)          l'url d'un fichier du cache rendu par une commande (une vidéo)
//   aller(ecran)             changer d'écran
//   montrer(genre, id)       ouvrir l'écran qui montre une vidéo, une app ou une tâche, sur elle (comme la palette)
//   business                 l'id du business choisi, null pour « Tous »
//   businesses               [{ id, nom, lettre, teinte, appStoreId }]
//   sources, enCours, pause  les sources et leur dernier passage, les ids en cours, la collecte en pause
//   plateforme               "macos", "windows" ou "linux"
//   version, maintenant      la version de la base, l'heure du rendu (Date)
//   rafraichi                faux au premier rendu, vrai ensuite
//   choix                    ce que la palette a choisi de montrer ({ genre: "video" | "app" | "tache", id }, ou { genre: "metrique", onglet, section }), au seul rendu qui suit, sinon null
//   indexation               vrai pour un rendu hors page de l'index des chiffres (index_metriques.js) : ne rien garder, aucune minuterie
//   page.sousTitre(texte), page.outils(...noeuds)   l'en-tête de la page
//   abonner(fn) -> arrêt     fn(ctx) remplace le re-rendu complet tant que l'écran est affiché

import { appeler, ecouter, lien, image, fichier, fenetre, toast } from "./pont.js";
import { h, remplacer, icone, marque, avatar, point, surtitre, segmente, glisseur, entree, rendu, sobre, jeton, nombreJeton } from "./composants.js";
import * as F from "./format.js";
import { ouvrirPalette } from "./palette.js";
import { trouver } from "./metriques.js";
import { indexer, surligner } from "./index_metriques.js";

let ECRANS = [
  { id: "app", titre: "Accueil" },
  { id: "data", titre: "Data" },
  { id: "retention", titre: "Rétention" },
  { id: "onboarding", titre: "Onboarding" },
  { id: "vision", titre: "Vision" },
  { id: "videos", titre: "Vidéos" },
  { id: "sante", titre: "Santé" },
  { id: "outils", titre: "Outils" },
  { id: "aTraiter", titre: "SAV" },
  { id: "apps", titre: "Apps de potes" },
  { id: "reglages", titre: "Réglages" },
  { id: "equipe", titre: "Équipe" },
];
// un invité ne voit que les écrans nourris par les données partagées ; les autres sortent de la liste
const ECRANS_INVITE = ["app", "data", "sante", "equipe"];
// un membre « complet » (Adam) voit tous les écrans, sauf les Réglages : les clés restent chez le propriétaire
const ECRANS_COMPLET = ["app", "data", "retention", "onboarding", "vision", "videos", "sante", "outils", "aTraiter", "apps", "equipe"];
let invite = false;
let complet = false;
let NAVIGATION = 9;
let GAUCHE = 9;
const HORLOGE = 30_000;

const etat = { ecran: "app", business: null, fenetre: null, version: -1, choix: null };
let mac = true;
let courant = null;
let fermerPalette = null;
let file = Promise.resolve();
let rafraichissementPrevu = false;

function rang(id) {
  return ECRANS.findIndex((e) => e.id === id);
}

function raccourci(touche) {
  return mac ? "⌘" + touche : "Ctrl+" + touche;
}

function signaler(e) {
  console.error(e);
  if (!e?.affichee) toast(e?.message ?? String(e));
}

function enFile(tache) {
  file = file.then(tache).catch(signaler);
  return file;
}

function regler(cle, valeur) {
  appeler("regler", { cle, valeur }).catch(signaler);
}

// barre du haut

const barre = {};

function construireBarre() {
  barre.choix = h("button", { class: "bouton-capsule verre capsule choix-business", onclick: () => menuBusiness() });
  barre.items = ECRANS.slice(0, NAVIGATION).map((e, i) =>
    h("button", { class: "item-nav", title: `${e.titre} (${raccourci(i + 1)})`, onclick: () => aller(e.id) }, e.titre),
  );
  barre.compteur = h("span", { class: "compteur" });
  barre.attention = h("span", { class: "attention", title: "Une alerte de santé est en cours : voir Santé, Alertes. La cocher « Réglé » retire ce triangle.", "aria-label": "Attention, une alerte de santé" }, "⚠");
  // une pilule par groupe : le verre de chaque groupe isole son empilement
  const gauche = h("div", { class: "groupe gauche verre capsule" }, barre.items.slice(0, GAUCHE));
  const droite = h("div", { class: "groupe droite verre capsule" }, barre.items.slice(GAUCHE));
  barre.pilules = [glisseur(gauche), glisseur(droite)];
  if (NAVIGATION === GAUCHE) droite.style.display = "none";
  barre.navigation = h(
    "nav",
    { class: NAVIGATION === GAUCHE ? "navigation sans-droite" : "navigation", "data-tauri-drag-region": true },
    gauche,
    h("div", { class: "marque", "data-tauri-drag-region": true }, marque(), "Cockpit"),
    droite,
  );
  barre.points = h("span", { class: "points" });
  barre.texteSources = h("span", { class: "tag" });
  barre.bulle = h("div", { class: "bulle verre" });
  barre.actualiser = h("button", { class: "bouton-capsule verre capsule rond", onclick: () => actualiserApp() }, icone("relancer"));
  const outils = [
    (barre.sources = h("button", { class: "bouton-capsule verre capsule bande-sources", onclick: () => aller("sante") }, barre.points, barre.texteSources, barre.bulle)),
    h("button", { class: "bouton-capsule verre capsule", title: `Rechercher (${raccourci("K")})`, onclick: () => palette() }, icone("loupe")),
    barre.actualiser,
    (barre.musique = h("button", { class: "bouton-capsule verre capsule rond", hidden: true, onclick: () => basculerMusique() })),
    h("button", { class: "bouton-capsule verre capsule rond", title: `Réglages (${raccourci(",")})`, onclick: () => aller("reglages") }, icone("reglages")),
  ];
  // le dernier bouton d'un invité mène à l'Équipe : il n'a rien d'autre à régler
  if (invite) outils[outils.length - 1] = h("button", { class: "bouton-capsule verre capsule", onclick: () => aller("equipe") }, h("span", { class: "tag" }, "Équipe"));
  if (!mac) {
    outils.push(boutonsFenetre());
  }
  return h(
    "header",
    { class: "barre-haut", "data-tauri-drag-region": true },
    h("div", { class: "tiers gauche", "data-tauri-drag-region": true }, barre.choix),
    barre.navigation,
    h("div", { class: "tiers droite", "data-tauri-drag-region": true }, outils),
  );
}

// musique de fond : `musique.mp3` posé dans le dossier des données de cette machine (docs/ecrans.md § Musique), en boucle,
// coupée quand la fenêtre est cachée ; le bouton la coupe ou la remet, le choix est gardé (réglage `musique`)
const VOLUME_MUSIQUE = 0.35;
const musique = { audio: null, coupee: false };

async function lancerMusique() {
  const chemin = await appeler("musique");
  if (!chemin) return;
  musique.audio = h("audio", { src: fichier(chemin), loop: true, preload: "auto" });
  musique.audio.volume = VOLUME_MUSIQUE;
  document.body.append(musique.audio);
  musique.coupee = etat.fenetre.reglages.musique === "coupee";
  barre.musique.hidden = false;
  dessinerMusique();
  majMusique();
  document.addEventListener("visibilitychange", majMusique);
  // sans geste de l'utilisateur, la WebView peut refuser le son : le premier clic la lance
  document.addEventListener("pointerdown", majMusique, { once: true });
}

// l'icône n'est redessinée qu'au changement : redessinée pendant un clic, elle l'annulerait
function dessinerMusique() {
  barre.musique.title = musique.coupee ? "Remettre la musique" : "Couper la musique";
  barre.musique.replaceChildren(icone(musique.coupee ? "silence" : "musique"));
}

function majMusique() {
  if (musique.coupee || document.hidden) musique.audio.pause();
  else musique.audio.play().catch((e) => { if (e.name !== "NotAllowedError") signaler(e); });
}

function basculerMusique() {
  musique.coupee = !musique.coupee;
  regler("musique", musique.coupee ? "coupee" : null);
  dessinerMusique();
  majMusique();
}

function boutonsFenetre() {
  const w = fenetre();
  const geste = (promesse) => promesse.catch(signaler);
  return h(
    "div",
    { class: "fenetre" },
    h("button", { title: "Réduire", onclick: () => geste(w.minimize()) }, icone("reduire")),
    h("button", { title: "Agrandir", onclick: () => geste(appeler("agrandir")) }, icone("agrandir")),
    h("button", { class: "fermer", title: "Fermer", onclick: () => geste(w.close()) }, icone("fermer")),
  );
}

function businessChoisi() {
  return etat.fenetre.businesses.find((b) => b.id === etat.business) ?? null;
}

function majBarre() {
  const f = etat.fenetre;
  const b = businessChoisi();
  barre.choix.replaceChildren(avatar(b, { mini: true }), b ? b.nom : "Tous", h("span", { class: "chevrons" }, icone("chevrons")));

  const r = rang(etat.ecran);
  barre.items.forEach((el, i) => el.classList.toggle("actif", i === r));
  barre.pilules[0].aller(r < GAUCHE ? barre.items[r] : null);
  barre.pilules[1].aller(r >= GAUCHE && r < NAVIGATION ? barre.items[r] : null);
  barre.compteur.textContent = F.entier(f.aTraiter);
  if (f.aTraiter > 0 && (!invite || complet)) barre.items[rang("aTraiter")].append(barre.compteur);
  else barre.compteur.remove();
  if (f.alertes > 0 && rang("sante") >= 0) barre.items[rang("sante")].append(barre.attention);
  else barre.attention.remove();

  const enCours = new Set(f.enCours);
  const maintenant = Date.now();
  const fins = f.sources.map((s) => s.passage && Date.parse(s.passage.fin)).filter(Boolean);
  const derniere = fins.length ? Math.max(...fins) : null;
  barre.points.replaceChildren(...f.sources.map((s) => point(etatSource(s, enCours).couleur, { mini: true, enCours: enCours.has(s.id) })));
  barre.texteSources.textContent = derniere ? "Collecte " + F.ilYa(derniere, maintenant) : "Aucune collecte";
  if (invite) {
    const publie = f.invite.publie ? "Mis à jour " + F.ilYa(Date.parse(f.invite.publie), maintenant) : "Pas encore de chiffres";
    barre.texteSources.textContent = f.invite.erreur ? publie + ", lecture en échec" : publie;
  }
  barre.sources.setAttribute("aria-label", "Santé des sources, " + barre.texteSources.textContent);
  remplacer(
    barre.bulle,
    surtitre("Sources"),
    f.sources.length === 0 && h("div", { class: "derniere" }, "Aucune source branchée."),
    invite && f.invite.erreur && h("div", { class: "erreur" }, f.invite.erreur),
    f.sources.map((s) => {
      const e = etatSource(s, enCours);
      return [
        h("div", { class: "source" }, point(e.couleur, { mini: true, enCours: enCours.has(s.id) }), h("span", { class: "nom" }, s.nom), h("span", { class: "etat", style: { "--c": e.couleur } }, e.texte)),
        e.panne && s.passage.erreur && h("div", { class: "erreur" }, s.passage.erreur),
      ];
    }),
    derniere && h("div", { class: "derniere" }, "Dernier passage " + F.ilYa(derniere, maintenant) + (f.pause ? ", collecte en pause" : "")),
  );

  // la flèche ne tourne qu'après un clic dessus, jusqu'à ce que toutes les sources aient été relues (3 min au plus) ;
  // les collectes de fond, toutes les quelques minutes, ne la font plus tourner
  const clic = Number(sessionStorage.getItem("actualisation") || 0);
  const enAttente = clic > 0 && Date.now() - clic < 3 * 60 * 1000;
  if (clic && (!enAttente || (f.enCours.length === 0 && Date.now() - clic > 5000))) sessionStorage.removeItem("actualisation");
  const tourne = enAttente && (f.enCours.length > 0 || Date.now() - clic <= 5000);
  barre.actualiser.classList.toggle("tourne", tourne);
  barre.actualiser.title = tourne ? "Collecte en cours" : "Mettre à jour Cockpit et recharger";
}

function etatSource(s, enCours) {
  if (enCours.has(s.id)) return { texte: "…", couleur: "var(--texte)" };
  if (!s.passage) return { texte: "jamais lue", couleur: "var(--tertiaire)" };
  if (s.passage.etat === "ok") return { texte: "ok", couleur: "var(--succes)" };
  if (s.passage.etat === "non_configure") return { texte: "à régler", couleur: "var(--tertiaire)" };
  return { texte: "panne", couleur: "var(--danger)", panne: true };
}

function menuBusiness() {
  const r = barre.choix.getBoundingClientRect();
  const fermer = () => {
    menu.remove();
    document.removeEventListener("mousedown", dehors, true);
    document.removeEventListener("keydown", echap, true);
  };
  const dehors = (e) => {
    if (!menu.contains(e.target)) fermer();
  };
  const echap = (e) => {
    if (e.key === "Escape") {
      e.stopPropagation();
      fermer();
    }
  };
  const item = (b, texte, faire) =>
    h("button", { class: b !== undefined && (b?.id ?? null) === etat.business ? "actif" : null, onclick: () => (fermer(), faire()) }, b !== undefined && avatar(b, { mini: true }), texte);
  const menu = h(
    "div",
    { class: "menu verre", style: { left: r.left + "px", top: r.bottom + nombreJeton("--e-m") + "px" } },
    item(null, "Tous les business", () => choisirBusiness(null)),
    etat.fenetre.businesses.map((b) => item(b, b.nom, () => choisirBusiness(b.id))),
    h("hr"),
    !invite && item(undefined, "Réglages…", () => aller("reglages")),
  );
  document.body.append(menu);
  document.addEventListener("mousedown", dehors, true);
  document.addEventListener("keydown", echap, true);
  if (!sobre()) {
    menu.animate([{ opacity: 0, transform: `scale(${jeton("--appui")})` }, { opacity: 1, transform: "none" }], {
      duration: nombreJeton("--duree-survol"),
      easing: jeton("--ressort-survol"),
    });
  }
}

// écrans

function contexte(rafraichi) {
  const f = etat.fenetre;
  return {
    appeler,
    lien,
    image: (cle) => image(f.miniatures, cle),
    fichier,
    aller,
    montrer: (genre, id) => montrerTrouve({ genre, id }),
    invite,
    complet,
    business: etat.business,
    businesses: f.businesses,
    sources: f.sources,
    enCours: f.enCours,
    pause: f.pause,
    plateforme: f.plateforme,
    version: f.version,
    maintenant: new Date(),
    rafraichi,
    choix: etat.choix,
    page: courant.page,
    abonner: (fn) => {
      courant.abonnes.add(fn);
      return () => courant.abonnes.delete(fn);
    },
  };
}

function construirePage(module) {
  const sousTitre = h("div", { class: "sous-titre" }, module.sousTitre);
  const outils = h("div", { class: "outils" });
  const contenu = h("div", { class: module.defile === false ? "contenu fixe" : "contenu" });
  const choix =
    module.business !== false && etat.fenetre.businesses.length > 1
      ? segmente(
          [{ id: null, libelle: "Tous" }, ...etat.fenetre.businesses.map((b) => ({ id: b.id, libelle: b.nom, avatar: avatar(b, { mini: true }) }))],
          etat.business,
          choisirBusiness,
        )
      : null;
  const el = h(
    "section",
    { class: "ecran" },
    h(
      "div",
      { class: "page" },
      h("header", { class: "entete" }, h("div", { class: "titres" }, h("h1", { class: "titre" }, module.titre), sousTitre), h("div", { class: "outils" }, outils, choix)),
      contenu,
    ),
  );
  // Une seule ligne de boutons par écran (8 déc, Grégoire) : quand le contenu a sa rangée de boutons (« Tout voir | … »), les
  // réglages de l'en-tête (pays, boutique…) la rejoignent, calés à droite, au lieu de faire une deuxième ligne en haut à droite.
  let enTete = [];
  const fin = h("div", { class: "barre-unique-fin" });
  const ranger = () => {
    const rangee = [...contenu.children].find((el) => el.classList.contains("nd-filtres") || el.classList.contains("barre-unique"));
    if (rangee && enTete.length) {
      rangee.classList.add("barre-unique");
      if (fin.parentNode !== rangee || rangee.lastElementChild !== fin) rangee.append(fin);
      fin.replaceChildren(...enTete);
      outils.replaceChildren();
    } else {
      fin.remove();
      outils.replaceChildren(...enTete);
    }
  };
  new MutationObserver(ranger).observe(contenu, { childList: true });
  return {
    el,
    contenu,
    page: {
      sousTitre: (texte) => (sousTitre.textContent = texte),
      outils: (...noeuds) => {
        enTete = noeuds.flat(Infinity).filter(Boolean);
        ranger();
      },
    },
  };
}

async function rendreCourant(rafraichi) {
  const c = courant;
  rendu.calme = rafraichi;
  const ctx = contexte(rafraichi);
  etat.choix = null;
  if (rafraichi && c.abonnes.size) {
    for (const fn of c.abonnes) await fn(ctx);
  } else {
    await c.module.rendre(c.contenu, ctx);
  }
  if (!rafraichi && c === courant) [...c.contenu.children].forEach((el, i) => entree(el, i));
}

function bascule(ancien, nouveau, avance) {
  if (!ancien) return;
  if (sobre()) return ancien.remove();
  const sens = avance ? 1 : -1;
  const decal = 2 * nombreJeton("--glisse") * sens;
  const reduit = nombreJeton("--reduit");
  const flou = `blur(${jeton("--flou")})`;
  const opts = { duration: nombreJeton("--duree-navigation"), easing: jeton("--ressort-navigation") };
  ancien.style.pointerEvents = "none";
  nouveau.animate([{ opacity: 0, transform: `translateX(${decal}px) scale(${reduit})`, filter: flou }, { opacity: 1, transform: "none", filter: "none" }], opts);
  ancien
    .animate([{ opacity: 1, transform: "none", filter: "none" }, { opacity: 0, transform: `translateX(${-decal}px) scale(${1 / reduit})`, filter: flou }], { ...opts, fill: "forwards" })
    .finished.then(() => ancien.remove());
}

function aller(id) {
  if (rang(id) < 0 || id === courant?.id) return;
  return enFile(async () => {
    if (id === courant?.id) return;
    const module = (await import(`./ecrans/${id}.js`)).default;
    const avance = !courant || rang(id) >= rang(courant.id);
    const ancien = courant?.el;
    etat.ecran = id;
    if (rang(id) < NAVIGATION) regler("ecran", id);
    courant = { id, module, abonnes: new Set(), ...construirePage(module) };
    document.querySelector(".zone").append(courant.el);
    majBarre();
    bascule(ancien, courant.el, avance);
    await rendreCourant(false);
  });
}

function choisirBusiness(id) {
  if (id === etat.business) return;
  etat.business = id;
  regler("business", id);
  majBarre();
  const actuel = courant;
  enFile(async () => {
    if (courant !== actuel) return;
    const nouvelle = construirePage(courant.module);
    courant.el.replaceWith(nouvelle.el);
    nouvelle.contenu.replaceChildren(...courant.contenu.childNodes);
    Object.assign(courant, nouvelle);
    await rendreCourant(true);
  });
}

// rafraîchissement

async function lireEtat() {
  etat.fenetre = await appeler("etat");
  rendu.miniatures = etat.fenetre.miniatures;
}

function rafraichir(force) {
  if (rafraichissementPrevu) return;
  rafraichissementPrevu = true;
  enFile(async () => {
    rafraichissementPrevu = false;
    await lireEtat();
    // le niveau d'accès a changé à la dernière lecture (accès complet donné ou retiré) : on redessine toute l'app
    if (invite && (etat.fenetre.invite?.niveau === "complet") !== complet) return location.reload();
    majBarre();
    if (force || etat.fenetre.version !== etat.version) {
      etat.version = etat.fenetre.version;
      await rendreCourant(true);
    }
  });
}

/** La flèche : installe la nouvelle version de Cockpit s'il y en a une (l'app se relance, côté Rust),
 *  sinon relance la collecte et recharge la page. */
function actualiserApp() {
  if (barre.actualiser.disabled) return;
  barre.actualiser.disabled = true;
  barre.actualiser.classList.add("tourne");
  sessionStorage.setItem("actualisation", String(Date.now()));
  appeler("mise_a_jour")
    .catch(signaler)
    .then(() => appeler("relancer", { source: null }).catch(signaler))
    .finally(() => location.reload());
}

/** La fenêtre « Nouvelle version » : reste affichée jusqu'au clic, une seule à la fois. */
function proposerMaj(version) {
  const deja = document.querySelector(".maj-dispo");
  if (deja) { deja.querySelector(".maj-version").textContent = version; return; }
  const bouton = h("button", { class: "maj-bouton", onclick: () => { bouton.disabled = true; bouton.textContent = "Mise à jour…"; actualiserApp(); } }, "Mettre à jour");
  document.body.append(h("div", { class: "maj-dispo", role: "alertdialog" },
    h("div", null, h("b", null, "Nouvelle version de Cockpit"), h("span", null, "Version ", h("span", { class: "maj-version" }, version), " prête. Cockpit se relance tout seul.")),
    bouton));
}

function relancer(source = null) {
  appeler("relancer", { source }).then(() => rafraichir(false), signaler);
}

function mettreEnPause(oui) {
  appeler("pause", { oui }).then(() => rafraichir(false), signaler);
}

// palette

// ce que trouve la base : le genre donne l'icône et l'écran qui le montre
const TROUVES = { video: "videos", app: "apps", tache: "aTraiter" };

function montrerTrouve(t) {
  const ecran = TROUVES[t.genre];
  etat.choix = { genre: t.genre, id: t.id };
  if (courant?.id === ecran) enFile(() => rendreCourant(true));
  else aller(ecran);
}

// les chiffres des écrans, relevés hors page (index_metriques.js) ; relus au plus toutes les 2 minutes ou au changement de business
const FRAICHEUR_INDEX = 2 * 60_000;
let index = { business: undefined, quand: 0, entrees: null, enCours: null };

function indexMetriques() {
  const business = etat.business;
  if ((index.business !== business || Date.now() - index.quand > FRAICHEUR_INDEX) && !index.enCours) {
    const enCours = indexer({
      ecrans: ECRANS,
      // un membre « complet » a aussi le Tableau de bord
      invite: invite && !complet,
      titreEcran: (id) => ECRANS.find((e) => e.id === id)?.titre ?? id,
      contexte: (extra) => ({ ...contexte(true), choix: null, aller() {}, montrer() {}, page: { sousTitre() {}, outils() {} }, abonner: () => () => {}, ...extra }),
    })
      .then((entrees) => {
        if (business === etat.business) index = { ...index, business, quand: Date.now(), entrees };
        return entrees;
      })
      .finally(() => {
        if (index.enCours === enCours) index.enCours = null;
      });
    index.enCours = enCours;
  }
  return index.entrees && index.business === business ? Promise.resolve(index.entrees) : index.enCours;
}

function montrerMetrique(m) {
  etat.choix = { genre: "metrique", onglet: m.onglet, section: m.section };
  const fait = courant?.id === m.ecran ? enFile(() => rendreCourant(true)) : aller(m.ecran);
  Promise.resolve(fait).then(() => enFile(async () => courant?.id === m.ecran && surligner(courant.contenu, m)));
}

function chercher(texte) {
  // un index en panne n'empêche pas les autres résultats ; l'erreur va à la console, comme celles de la palette
  const metriques = indexMetriques().then(
    (entrees) => trouver(entrees, texte).map((m) => ({ icone: m.ecran, titre: m.titre, detail: [m.chemin, m.groupe, m.valeur].filter(Boolean).join(" · "), faire: () => montrerMetrique(m) })),
    (e) => (console.error(e), []),
  );
  const base = invite && !complet
    ? []
    : appeler("chercher", { business: etat.business, requete: texte }).then((trouves) =>
        trouves.map((t) => ({ icone: TROUVES[t.genre], titre: t.titre, detail: t.detail, faire: () => montrerTrouve(t) })),
      );
  return Promise.all([metriques, base]).then(([a, b]) => [...a, ...b]);
}

function palette() {
  // ⌘K referme une palette ouverte
  if (fermerPalette?.()) return;
  // relit l'index des chiffres s'il a vieilli, pendant qu'on tape
  indexMetriques().catch((e) => console.error(e));
  const f = etat.fenetre;
  fermerPalette = ouvrirPalette({
    resultats: () => [
      ...ECRANS.map((e, i) => ({ icone: e.id, titre: e.titre, detail: i < NAVIGATION ? raccourci(i + 1) : raccourci(","), faire: () => aller(e.id) })),
      { icone: "relancer", titre: "Tout relancer", detail: raccourci("R"), faire: () => relancer() },
      ...(invite ? [] : f.sources).map((s) => ({ icone: "relancer", titre: "Relancer " + s.nom, detail: "Source", faire: () => relancer(s.id) })),
      ...(invite ? [] : [f.pause
        ? { icone: "lecture", titre: "Reprendre la collecte", detail: "Collecte", faire: () => mettreEnPause(false) }
        : { icone: "pause", titre: "Mettre la collecte en pause", detail: "Collecte", faire: () => mettreEnPause(true) }]),
      ...(f.businesses.length > 1 ? [{ avatar: null, titre: "Afficher tous les business", detail: "Business", faire: () => choisirBusiness(null) }] : []),
      ...f.businesses.map((b) => ({ avatar: b, titre: "Afficher " + b.nom, detail: "Business", faire: () => choisirBusiness(b.id) })),
    ],
    chercher,
  });
}

// raccourcis : ⌘ sur Mac, Ctrl ailleurs ; Ctrl+R et F5 ne rechargent jamais la page

function clavier(e) {
  if (e.key === "F5") {
    e.preventDefault();
    relancer();
    return;
  }
  if (!(mac ? e.metaKey : e.ctrlKey) || e.altKey) return;
  const chiffre = /^(?:Digit|Numpad)([1-9])$/.exec(e.code);
  const touche = e.key.toLowerCase();
  if (chiffre && +chiffre[1] <= NAVIGATION) aller(ECRANS[+chiffre[1] - 1].id);
  else if (touche === "k") palette();
  else if (touche === "r") relancer();
  else if (touche === ",") aller(invite ? "equipe" : "reglages");
  else return;
  e.preventDefault();
}

async function demarrer() {
  await lireEtat();
  etat.version = etat.fenetre.version;
  mac = etat.fenetre.plateforme === "macos";
  invite = !!etat.fenetre.invite;
  complet = invite && etat.fenetre.invite.niveau === "complet";
  if (invite) {
    ECRANS = (complet ? ECRANS_COMPLET : ECRANS_INVITE).map((id) => ECRANS.find((e) => e.id === id));
    NAVIGATION = complet ? 9 : 3;
    GAUCHE = complet ? 9 : 3;
  }
  document.documentElement.classList.add(mac ? "mac" : "pc");
  const r = etat.fenetre.reglages;
  // l'Accueil s'ouvre toujours sur Total (App Store + Play Store) ; le choix d'un store ne dure que jusqu'à la fermeture
  if (r.boutique) await appeler("ecrire_reglage", { cle: "boutique", valeur: null });
  etat.business = etat.fenetre.businesses.some((b) => b.id === r.business) ? r.business : null;
  const ecran = rang(r.ecran) >= 0 && rang(r.ecran) < NAVIGATION ? r.ecran : "app";
  document.body.append(h("div", { class: "lueur" }), h("div", { class: "racine" }, construireBarre(), h("main", { class: "zone" })));
  document.addEventListener("keydown", clavier);
  lancerMusique().catch(signaler);
  await aller(ecran);
  // l'index des chiffres de la palette se prépare tout de suite, pour qu'un premier ⌘K trouve déjà les données
  indexMetriques().catch((e) => console.error(e));
  // premier lancement sur un PC qui n'est pas celui du propriétaire : proposer de rejoindre une équipe
  if (!invite && !r.ecran && !(await appeler("equipe_etat")).proprietaire) await aller("equipe");
  await ecouter("cockpit", () => rafraichir(false));
  await ecouter("ecran", (id) => aller(id));
  // une nouvelle version publiée pendant que l'app tourne : on la propose, un clic l'installe et relance
  await ecouter("maj-dispo", proposerMaj);
  appeler("maj_dispo").then((v) => v && proposerMaj(v), signaler);
  setInterval(() => rafraichir(true), HORLOGE);
}

demarrer().catch(signaler);
