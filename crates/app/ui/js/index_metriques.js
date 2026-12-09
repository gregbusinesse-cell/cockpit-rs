// L'index des chiffres de la palette : chaque écran qui montre des données (et chaque onglet, chaque section de Data) est
// dessiné hors de la page avec les données du moment, puis on y relève ce qu'il affiche. Ainsi l'index dit exactement ce
// que montrent les écrans, sans liste à tenir à jour.
//
//   indexer({ ecrans, invite, titreEcran, contexte }) -> Promise<[entree]>
//     contexte(extra) -> le ctx d'un rendu hors page ; extra = { appeler, indexation: true, onglet, section }
//     entree : { titre, groupe, valeur, sorte, chemin, ecran, onglet, section }
//   surligner(racine, entree)   fait défiler jusqu'à l'entrée dans l'écran affiché et l'éclaire un instant
//
// Relevé : cartes (kpi), « en bref », petits chiffres, tuiles, barres (nom et valeur), tableaux (le tableau, ses colonnes,
// ses lignes), titres de panneaux et points du rapport Vision. Un écran rendu hors page ne touche ni aux minuteries ni à
// l'état de l'écran affiché (ctx.indexation).

import { rendu, sobre } from "./composants.js";
import { normaliser } from "./metriques.js";

// les sections de Data qu'on parcourt ; « En direct » relit toutes les 5 s, il reste hors de l'index
const SECTIONS = {
  segments: ["./ecrans/data/segments.js", "SECTIONS"],
  nouveau: ["./ecrans/data/nouveau.js", "SECTIONS", ["direct"]],
  suivi: ["./ecrans/data/suivi.js", "SECTIONS"],
  inapp: ["./ecrans/data/inapp.js", "PANNEAUX"],
};

async function lieux(ecrans, invite) {
  const ids = new Set(ecrans.map((e) => e.id));
  const liste = [];
  if (ids.has("app")) liste.push({ ecran: "app" });
  if (ids.has("data")) {
    const { ONGLETS } = await import("./ecrans/data.js");
    for (const o of ONGLETS) {
      if (invite && o.id === "blocs") continue;
      const s = SECTIONS[o.id];
      if (!s) {
        liste.push({ ecran: "data", onglet: o.id, ongletLibelle: o.libelle });
        continue;
      }
      const [chemin, nom, exclues = []] = s;
      for (const [id, libelle] of (await import(chemin))[nom]) {
        if (!exclues.includes(id)) liste.push({ ecran: "data", onglet: o.id, ongletLibelle: o.libelle, section: id, sectionLibelle: libelle });
      }
    }
  }
  if (ids.has("vision")) liste.push({ ecran: "vision" });
  if (ids.has("sante")) liste.push({ ecran: "sante" });
  return liste;
}

export async function indexer({ ecrans, invite, titreEcran, contexte }) {
  const liste = await lieux(ecrans, invite);
  // une même commande avec les mêmes arguments n'est lue qu'une fois par passage ; sans toast : l'erreur va à la console
  const lues = new Map();
  const appeler = (cmd, args = {}) => {
    const cle = cmd + JSON.stringify(args);
    if (!lues.has(cle)) lues.set(cle, window.__TAURI__.core.invoke(cmd, args));
    return lues.get(cle);
  };
  // les chiffres qui roulent gardent leur dernière valeur affichée, pas celle d'un rendu hors page
  const memoire = new Map(rendu.memoire);
  const calme = rendu.calme;
  const entrees = [];
  try {
    for (const lieu of liste) {
      const module = (await import(`./ecrans/${lieu.ecran}.js`)).default;
      const racine = document.createElement("div");
      rendu.calme = true;
      try {
        await module.rendre(racine, contexte({ appeler, indexation: true, onglet: lieu.onglet ?? null, section: lieu.section ?? null }));
      } catch (e) {
        console.error("index des chiffres", lieu, e);
        continue;
      }
      const chemin = [titreEcran(lieu.ecran), lieu.ongletLibelle, lieu.sectionLibelle].filter(Boolean).join(" › ");
      for (const { el, ...r } of relever(racine)) entrees.push({ ...r, chemin, ecran: lieu.ecran, onglet: lieu.onglet ?? null, section: lieu.section ?? null });
    }
  } finally {
    rendu.memoire.clear();
    for (const [cle, valeur] of memoire) rendu.memoire.set(cle, valeur);
    rendu.calme = calme;
  }
  return entrees;
}

// ───────── le relevé ─────────

const LONGUEUR_MAX = 140;

/** Le texte lisible d'un élément : sans le chiffre qui sort d'un roulement ni les flèches de tri. */
function texte(el) {
  if (!el) return "";
  const copie = el.cloneNode(true);
  copie.querySelectorAll(".sortant, .fleche").forEach((x) => x.remove());
  const t = copie.textContent.replace(/\s+/g, " ").trim();
  return t.length > LONGUEUR_MAX ? t.slice(0, LONGUEUR_MAX - 1) + "…" : t;
}

/** Le titre du conteneur le plus proche (panneau, tableau, groupe de cartes, bloc Vision), précédé du titre de section. */
function groupeDe(el, racine) {
  let conteneur = "";
  let haut = el;
  for (let n = el.parentElement; n && n !== racine; n = n.parentElement) {
    haut = n;
    if (conteneur) continue;
    const tete = n.matches(".bloc, .panneau")
      ? n.querySelector(":scope > .entete-panneau > .surtitre")
      : n.matches(".ia-groupe")
        ? n.querySelector(":scope > .surtitre")
        : n.matches(".vision-bloc")
          ? n.querySelector(":scope > .vision-titre")
          : null;
    if (tete && !tete.contains(el)) conteneur = texte(tete);
  }
  let section = "";
  for (let p = haut.previousElementSibling; p && !section; p = p.previousElementSibling) {
    if (p.matches(".titre-data")) section = texte(p.querySelector(".titre"));
    else if (p.matches(".bl-titre")) section = texte(p);
  }
  return [...new Set([section, conteneur].filter(Boolean))].join(" › ");
}

/** La valeur à côté d'un nom de barre (`.nd-nom`, puis la piste, puis `.nd-valeur`). */
function valeurVoisine(nom) {
  for (let n = nom.nextElementSibling, i = 0; n && i < 3; n = n.nextElementSibling, i++) {
    if (n.matches(".nd-nom")) return "";
    if (n.matches(".nd-valeur")) return texte(n.querySelector("b") ?? n);
  }
  return "";
}

/** Tout ce qu'affiche `racine` : [{ titre, groupe, valeur, sorte, el }], sans doublon. */
export function relever(racine) {
  const trouves = [];
  const vus = new Set();
  const garder = (el, titre, valeur, sorte, groupe = groupeDe(el, racine)) => {
    if (!titre) return;
    const cle = sorte + "|" + normaliser(groupe) + "|" + normaliser(titre);
    if (vus.has(cle)) return;
    vus.add(cle);
    trouves.push({ titre, groupe, valeur, sorte, el });
  };
  for (const el of racine.querySelectorAll(".kpi")) garder(el, texte(el.querySelector(".surtitre")), texte(el.querySelector(".valeur")), "carte");
  for (const el of racine.querySelectorAll(".bref-case")) garder(el, texte(el.querySelector(".titre")), texte(el.querySelector(".valeur")), "bref");
  for (const el of racine.querySelectorAll(".mini-chiffre")) garder(el, texte(el.querySelector(".surtitre")), texte(el.querySelector(".valeur")), "chiffre");
  for (const el of racine.querySelectorAll(".tuile")) garder(el, texte(el.querySelector(".libelle")), texte(el.querySelector(".valeur")), "chiffre");
  for (const el of racine.querySelectorAll(".nd-nom")) garder(el, texte(el), valeurVoisine(el), "ligne");
  for (const table of racine.querySelectorAll(".nd-table")) {
    const groupe = groupeDe(table, racine);
    const colonnes = [...table.querySelectorAll(":scope > .entete-table")].map(texte);
    colonnes.forEach((c, i) => i && garder(table.children[i], c, "", "colonne", groupe));
    for (const ligne of table.querySelectorAll(":scope > .nd-ligne")) {
      const [nom, ...cases] = [...ligne.children].map(texte);
      const valeur = cases.map((c, i) => (c && colonnes[i + 1] ? `${colonnes[i + 1]} ${c}` : c)).filter(Boolean).slice(0, 3).join(", ");
      garder(ligne, nom, valeur, "ligne", groupe);
    }
  }
  for (const el of racine.querySelectorAll(".entete-table")) if (!el.closest(".nd-table")) garder(el, texte(el), "", "colonne");
  for (const el of racine.querySelectorAll(".entete-panneau > .surtitre, .ia-groupe > .surtitre, .titre-data > .titre, .bl-titre, .vision-titre")) {
    const cadre = el.closest(".bloc, .panneau, .ia-groupe, .vision-bloc, .titre-data") ?? el;
    garder(cadre, texte(el), "", "panneau");
  }
  for (const el of racine.querySelectorAll(".vision-synopsis .vision-point")) garder(el, texte(el), "", "point");
  return trouves;
}

// ───────── surligner ─────────

/** Fait défiler l'écran affiché jusqu'à l'entrée et l'éclaire un instant (classe `metrique-vue`, app.css). */
export function surligner(racine, m) {
  const cle = (r) => normaliser(r.groupe) + "|" + normaliser(r.titre);
  const trouves = relever(racine);
  const r = trouves.find((x) => x.sorte === m.sorte && cle(x) === cle(m)) ?? trouves.find((x) => normaliser(x.titre) === normaliser(m.titre));
  if (!r) return;
  // une catégorie filtrée (« Tout voir | Argent | … ») ou un historique replié la cacheraient
  if (r.el.closest(".cat-cachee")) [...racine.querySelectorAll(".segmente button")].find((b) => b.textContent.trim() === "Tout voir")?.click();
  for (let d = r.el.closest("details"); d; d = d.parentElement?.closest("details")) d.open = true;
  // une ligne de tableau n'a pas de boîte à elle (display: contents) : on défile jusqu'à sa première case
  const cible = r.el.matches(".nd-ligne") ? r.el.firstElementChild : r.el;
  cible?.scrollIntoView({ block: "center", behavior: sobre() ? "auto" : "smooth" });
  r.el.classList.remove("metrique-vue");
  void r.el.offsetWidth;
  r.el.classList.add("metrique-vue");
  // les cases d'une ligne de tableau font remonter leur fin d'animation jusqu'à elle
  const fin = (e) => {
    if (e.animationName !== "metrique-vue") return;
    r.el.classList.remove("metrique-vue");
    r.el.removeEventListener("animationend", fin);
  };
  r.el.addEventListener("animationend", fin);
}
