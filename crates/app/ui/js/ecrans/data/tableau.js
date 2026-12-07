// Les tableaux de Data : colonnes triables et lignes dépliables, pour tous les onglets.
//
//   table(titre, colonnes, lignes, note)             un tableau plat ; un clic sur un en-tête trie la colonne
//   tableArbre(titre, colonnes, noeuds, note)        une hiérarchie : { cases: [...], enfants: [noeud...] }, le parent porte les totaux
//   tri(element, valeur)                             donne sa valeur de tri à une case faite de plusieurs morceaux (nombre et pourcentage)
//
// Un clic trie du meilleur au moins bon (décroissant pour un nombre, A à Z pour un nom) ; un second clic inverse.
// Les nombres se comparent comme des nombres, jamais comme du texte ; une case sans valeur reste en bas.
// Le tri et les lignes dépliées sont gardés par titre de tableau : un rendu qui se refait ne les perd pas.

import { h, bloc, enTetePanneau, segmente } from "../../composants.js";
import { colonnesChiffrees, barresDe } from "./graphique.js";

const tris = new Map(); // titre -> { col, sens }  (sens : 1 croissant, -1 décroissant)
const ouverts = new Map(); // titre -> Set des chemins dépliés

const UNITES = { "": 1, "%": 1, "€": 1, s: 1, min: 60, h: 3600, j: 86400 };

/** Donne sa valeur de tri à une case faite de plusieurs morceaux. */
export function tri(element, valeur) {
  element.dataset.tri = valeur === null || valeur === undefined ? "" : String(valeur);
  return element;
}

/** La valeur d'une case : un nombre, un texte, ou null (sans valeur : toujours en bas). */
export function valeurTri(c) {
  if (c === null || c === undefined || c === "") return null;
  if (typeof c === "number") return c;
  if (c instanceof Node && c.dataset && "tri" in c.dataset) {
    if (c.dataset.tri === "") return null;
    return Number.isFinite(+c.dataset.tri) ? +c.dataset.tri : c.dataset.tri;
  }
  const texte = (c instanceof Node ? c.textContent : String(c)).replace(/[\s  ]/g, "");
  if (!texte || texte === "n.d.") return null;
  let m = texte.match(/^([+-]?\d+(?:,\d+)?)(%|€|s|min|h|j)?$/);
  if (m) return parseFloat(m[1].replace(",", ".")) * UNITES[m[2] ?? ""];
  m = texte.match(/^(-?\d+(?:,\d+)?)%/);
  if (m) return parseFloat(m[1].replace(",", "."));
  return c instanceof Node ? c.textContent.trim() : String(c);
}

function comparer(a, b, sens) {
  const x = valeurTri(a), y = valeurTri(b);
  if (x === null || y === null) return x === y ? 0 : x === null ? 1 : -1; // le vide reste en bas dans les deux sens
  if (typeof x === "number" && typeof y === "number") return sens * (x - y);
  if (typeof x === "number") return -1; // les nombres avant les mots
  if (typeof y === "number") return 1;
  return sens * String(x).localeCompare(String(y), "fr", { sensitivity: "base", numeric: true });
}

/** Le sens du premier clic : du meilleur au moins bon, A à Z pour un nom. */
const sensInitial = (noeuds, col) => (noeuds.some((n) => typeof valeurTri(n.cases[col]) === "number") ? -1 : 1);

function trier(noeuds, etat) {
  if (!etat) return noeuds;
  return noeuds.map((n, i) => [n, i]).sort((p, q) => comparer(p[0].cases[etat.col], q[0].cases[etat.col], etat.sens) || p[1] - q[1]).map((p) => p[0]);
}

function chemins(noeuds, prefixe = "") {
  return noeuds.flatMap((n) => (n.enfants?.length ? [prefixe + String(n.cases[0]?.textContent ?? n.cases[0]), ...chemins(n.enfants, prefixe + String(n.cases[0]?.textContent ?? n.cases[0]) + "␟")] : []));
}

function construire(titre, colonnes, noeuds, grille, accessoires) {
  const etat = tris.get(titre);
  const ouvert = ouverts.get(titre) ?? new Set();
  const nom = (n) => String(n.cases[0]?.textContent ?? n.cases[0]);
  const hierarchie = noeuds.some((n) => n.enfants?.length);
  const enTete = colonnes.map((c, i) => {
    const actif = etat?.col === i;
    const fleche = h("i", { class: "fleche" }, actif ? (etat.sens === -1 ? "▼" : "▲") : "▼");
    return h("span", { class: (i ? "entete-table" : "entete-table nd-g") + (actif ? " trie" : ""), "aria-sort": actif ? (etat.sens === -1 ? "descending" : "ascending") : "none" },
      c === "" ? null : h("button", { class: "entete-tri", title: "Trier cette colonne", onclick: () => {
        tris.set(titre, { col: i, sens: actif ? -etat.sens : sensInitial(noeuds, i) });
        construire(titre, colonnes, noeuds, grille, accessoires);
      } }, i ? [fleche, c] : [c, fleche]));
  });
  const ligne = (n, prof, chemin) => {
    const enfants = n.enfants?.length ? trier(n.enfants, etat) : [];
    const ferme = enfants.length && !ouvert.has(chemin);
    const cases = n.cases.map((c, i) => {
      // une phrase se lit alignée à gauche, un chiffre à droite
      if (i) return h("span", { class: typeof c === "string" && c.length > 28 && valeurTri(c) === c ? "nd-phrase" : null }, c ?? "");
      const bascule = enfants.length
        ? h("button", { class: "bascule" + (ferme ? "" : " ouvert"), title: ferme ? "Déplier" : "Replier", "aria-expanded": String(!ferme), onclick: () => {
            const o = ouverts.get(titre) ?? new Set();
            if (o.has(chemin)) o.delete(chemin); else o.add(chemin);
            ouverts.set(titre, o);
            construire(titre, colonnes, noeuds, grille, accessoires);
          } }, "▸")
        : h("i", { class: "bascule vide" });
      return h("span", { class: "nd-g", style: { "--prof": prof }, title: typeof c === "string" ? c : null }, hierarchie ? bascule : null, c ?? "");
    });
    const rangs = [h("div", { class: "nd-ligne" + (enfants.length ? " parent" : "") + (prof ? " enfant" : ""), "data-prof": prof }, cases)];
    if (!ferme) for (const e of enfants) rangs.push(...ligne(e, prof + 1, chemin + "␟" + nom(e)));
    return rangs;
  };
  grille.replaceChildren(...enTete, ...trier(noeuds, etat).flatMap((n) => ligne(n, 0, nom(n))));
  accessoires.querySelectorAll("button").forEach((b) => { b.hidden = !hierarchie; });
}

const vues = new Map(); // titre -> { mode: "stats" | "graphiques", col }
let vueGlobale = "stats";

/** Le bouton du haut de Data : tous les tableaux en « Stats » ou en « Graphiques ». */
export function choisirVue(mode) {
  vueGlobale = mode;
  vues.clear();
}
export const vueChoisie = () => vueGlobale;

/** Les lignes d'un tableau lues comme données : nom, valeur de tri de chaque case, texte affiché. */
const lignesDe = (noeuds) => noeuds.map((n) => ({
  nom: String(n.cases[0]?.textContent ?? n.cases[0] ?? ""),
  valeurs: n.cases.map((c) => valeurTri(c)),
  textes: n.cases.map((c) => (c instanceof Node ? c.textContent : String(c ?? ""))),
}));

function dessinerBarres(titre, colonnes, noeuds, zone) {
  const lignes = lignesDe(noeuds);
  const possibles = colonnesChiffrees(colonnes, lignes);
  if (!possibles.length) return false;
  const etat = vues.get(titre) ?? { mode: "graphiques" };
  const col = possibles.includes(etat.col) ? etat.col : possibles[0];
  const choix = possibles.length > 1 && segmente(possibles.map((i) => ({ id: String(i), libelle: colonnes[i] })), String(col), (v) => {
    vues.set(titre, { mode: "graphiques", col: Number(v) });
    dessinerBarres(titre, colonnes, noeuds, zone);
  });
  zone.replaceChildren(...[choix && h("div", { class: "nd-filtres" }, choix), h("div", { class: "nd-graphe nd-gros" }, barresDe(lignes, col).map((b) => [
    h("span", { class: "nd-nom", title: b.nom }, b.nom),
    h("span", { class: "nd-piste", title: `${b.nom} : ${b.texte}` }, h("i", { style: { "--part": b.part } })),
    h("span", { class: "nd-valeur", title: `${b.nom} : ${b.texte}` }, h("b", null, b.texte)),
  ])), lignes.length > 20 && h("div", { class: "nd-note" }, "Les 20 plus grands ; toute la liste est dans Stats.")].filter(Boolean));
  return true;
}

function fabrique(titre, colonnes, noeuds, note, imposees) {
  if (!noeuds.length) return null;
  // une colonne de longues phrases prend la place qu'il lui faut
  const longue = colonnes.map((_, i) => i > 0 && noeuds.some((n) => typeof n.cases[i] === "string" && n.cases[i].length > 60));
  const largeurs = imposees ?? (colonnes.length === 2 && longue[1]
    ? "minmax(0, 1fr) minmax(0, 2fr)"
    : colonnes.map((_, i) => `minmax(0, ${longue[i] ? 3 : i ? 1 : 2}fr)`).join(" "));
  const grille = h("div", { class: "nd-table", style: { "--nd-colonnes": largeurs } });
  const refaire = () => construire(titre, colonnes, noeuds, grille, accessoires);
  const regler = (tout) => {
    ouverts.set(titre, new Set(tout ? chemins(noeuds) : []));
    refaire();
  };
  const accessoires = h("span", { class: "nd-outils" },
    h("button", { class: "nd-lien", onclick: () => regler(true) }, "Tout déplier"),
    h("button", { class: "nd-lien", onclick: () => regler(false) }, "Tout replier"));
  construire(titre, colonnes, noeuds, grille, accessoires);
  const zone = h("div", { class: "nd-zone" });
  const montrer = (mode) => {
    if (mode === "graphiques" && dessinerBarres(titre, colonnes, noeuds, zone)) {
      grille.replaceWith(zone);
      accessoires.hidden = true;
    } else {
      zone.replaceWith(grille);
      accessoires.hidden = false;
    }
  };
  const mode = vues.get(titre)?.mode ?? vueGlobale;
  const bascule = colonnesChiffrees(colonnes, lignesDe(noeuds)).length
    ? h("span", { class: "nd-vue" }, segmente([{ id: "stats", libelle: "Stats" }, { id: "graphiques", libelle: "Graphiques" }], mode, (v) => {
        vues.set(titre, { ...vues.get(titre), mode: v });
        montrer(v);
      }))
    : null;
  const b = bloc(...[enTetePanneau(titre, note && h("span", { class: "accessoire-texte" }, note), accessoires, bascule), grille]);
  b.classList.add("nd-bloc");
  if (mode === "graphiques") montrer(mode);
  return b;
}

/** Un tableau plat : une ligne par entrée (tableau de cases). Null sans ligne. */
export function table(titre, colonnes, lignes, note) {
  return fabrique(titre, colonnes, lignes.map((cases) => ({ cases })), note);
}

/** Un tableau à lignes dépliables. Chaque noeud : { cases, enfants? } ; les cases du parent sont ses totaux.
 *  `largeurs` : colonnes CSS, quand les largeurs par défaut ne suffisent pas. */
export function tableArbre(titre, colonnes, noeuds, note, largeurs) {
  return fabrique(titre, colonnes, noeuds, note, largeurs);
}

export const choisirMode = (titre, mode) => vues.set(titre, { ...vues.get(titre), mode });
export const modeDe = (titre) => vues.get(titre)?.mode ?? "stats";

/** Un tableau d'un autre écran (`stats`, déjà construit) avec son bouton « Stats | Graphiques ».
 *  `lignes` = les mêmes valeurs en texte (le nom d'abord). Sans chiffre à dessiner, seul le tableau reste. */
export function avecGraphes(titre, colonnes, lignes, stats, { sansBouton = false } = {}) {
  const noeuds = lignes.map((cases) => ({ cases }));
  if (!colonnesChiffrees(colonnes, lignesDe(noeuds)).length) return stats;
  const zone = h("div", { class: "nd-zone" });
  const corps = h("div", { class: "vue-corps" });
  const montrer = (mode) => corps.replaceChildren(mode === "graphiques" && dessinerBarres(titre, colonnes, noeuds, zone) ? zone : stats);
  montrer(modeDe(titre));
  if (sansBouton) return corps;
  const bascule = h("div", { class: "nd-vue" }, segmente([{ id: "stats", libelle: "Stats" }, { id: "graphiques", libelle: "Graphiques" }], modeDe(titre), (v) => {
    choisirMode(titre, v);
    montrer(v);
  }));
  return h("div", { class: "vue-graphes" }, bascule, corps);
}
