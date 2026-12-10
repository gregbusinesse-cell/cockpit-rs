// Data : toute la data de l'app sur la période (l'argent, l'acquisition, la conversion, l'arbre des installs, la
// rétention, l'usage). Un build choisi remplace la période : la conversion, l'arbre et la rétention de ses installs.
// Tout arrive écrit par la commande `data` ; l'arbre lit la sienne.

import { h, grilleKpi, rangee, bloc, panneau, enTetePanneau, pastille, courbe, barres, ligneFil, vide, segmente, rendu } from "../composants.js";
import * as F from "../format.js";
import { etat } from "./app/etat.js";
import { choixBoutique, choixPays, piluleMenu, carteKpi, taux } from "./app/outils.js";
import { arbre } from "./data/arbre.js";
import { nouveau } from "./data/nouveau.js";
import { segments } from "./data/segments.js";
import { suivi } from "./data/suivi.js";
import { liens_page } from "./data/liens.js";
import { inapp } from "./data/inapp.js";
import { blocs } from "./data/blocs.js";
import { tableauArgent } from "./data/argent.js";
import { choisirVue, vueChoisie } from "./data/tableau.js";
import { categories } from "../composants.js";

let dernier = null;
let onglet = "blocs";
export const ONGLETS = [
  { id: "blocs", libelle: "Tableau de bord" },
  { id: "segments", libelle: "Segments" },
  { id: "nouveau", libelle: "New data" },
  { id: "inapp", libelle: "In-app" },
  { id: "suivi", libelle: "Suivi" },
  { id: "liens", libelle: "Liens" },
  { id: "argent", libelle: "Argent" },
];

function choisirOnglet(id) {
  if (!dernier) return;
  onglet = id;
  rendu.calme = true;
  rendre(dernier.racine, dernier.ctx);
}

async function rendre(racine, ctx) {
  // la palette ouvre une donnée : son onglet, et sa section pour ce seul rendu
  let sectionChoisie = null;
  if (ctx.choix?.genre === "metrique") {
    if (ONGLETS.some((o) => o.id === ctx.choix.onglet)) onglet = ctx.choix.onglet;
    sectionChoisie = ctx.choix.section;
    ctx = { ...ctx, choix: null };
  }
  // un rendu hors page pour l'index de la palette (ctx.indexation) dessine l'onglet demandé sans toucher à celui affiché
  const indexe = !!ctx.indexation;
  if (!indexe) dernier = { racine, ctx };
  let actif = indexe ? ctx.onglet : onglet;
  // « Tableau de bord » lit Supabase avec la clé du propriétaire : un invité ne l'a pas
  // un membre « complet » le reçoit tout calculé du propriétaire (docs/sources/equipe.md § Accès complet)
  if (ctx.invite && !ctx.complet && actif === "blocs") {
    actif = "segments";
    if (!indexe) onglet = actif;
  }
  const onglets = () => segmente(ONGLETS.filter((o) => !ctx.invite || ctx.complet || o.id !== "blocs"), actif, choisirOnglet);
  // « Stats » = les tableaux, « Graphiques » = les mêmes en barres ; chaque tableau a aussi son propre bouton.
  const vues = () => segmente([{ id: "stats", libelle: "Stats" }, { id: "graphiques", libelle: "Graphiques" }], vueChoisie(), (v) => {
    choisirVue(v);
    rendu.calme = true;
    rendre(racine, ctx);
  });
  // Une seule ligne de boutons, en haut et sur toute la largeur (8 déc, Grégoire) : les onglets de Data, puis les choix de
  // l'onglet ouvert (qui changent avec lui), puis « Stats | Graphiques ». Rien dans l'en-tête à droite, jamais de deuxième ligne.
  ctx.page.outils();
  const PAGES = {
    blocs: ["Onboarding, paywall et in-app : la semaine contre la semaine d'avant", blocs, false],
    segments: ["Global, par pays, puis par segment", segments, true],
    suivi: ["Tout ce que l'app sait mesurer, même à zéro", suivi, true],
    inapp: ["L'usage dans l'app, comparé à la veille et à la semaine d'avant", inapp, true],
    liens: ["Ce que ramène chaque lien", liens_page, false],
    nouveau: ["Ce que l'app mesure dans Supabase", nouveau, true],
  };
  if (PAGES[actif]) {
    const [texte, page, avecVues] = PAGES[actif];
    ctx.page.sousTitre(texte);
    const contenu = await page(sectionChoisie ? { ...ctx, section: sectionChoisie } : ctx, () => rendre(racine, ctx));
    if (indexe || onglet === actif) racine.replaceChildren(...uneLigne([onglets()], contenu, avecVues ? [vues()] : []));
    return;
  }
  const vue = await ctx.appeler("data", { business: ctx.business, periode: etat.periode, build: etat.build });
  if (!indexe) dernier = { racine, ctx };
  // un build absent de ce business retombe sur la période
  etat.build = vue.build;
  ctx.page.sousTitre(vue.sousTitre);
  const reglages = [
    choixPays(ctx, vue.pays, vue.paysVus),
    choixBoutique(ctx, vue.boutique),
    segmente(vue.periodes, vue.periode, (p) => choisir(p, null)),
  ];
  const ancien = actif === "ancien";
  const arbreSection = ancien || vue.build ? [titreSection("Arbre des installs", vue.arbre.texte), await arbre(ctx, vue.arbre)] : [];
  const avertissement = h("div", { class: "nd-note" }, "Ancien suivi PostHog, gardé comme archive : les versions récentes de l'app ne l'alimentent presque plus, ces chiffres ne décrivent donc plus les nouveaux utilisateurs. Les mesures à jour sont dans New data.");
  // le brut et le net de RevenueCat, avec ses propres découpages par boutique et par pays
  const net = ancien || vue.build ? [] : await tableauArgent(ctx, etat.periode);
  let contenu;
  if (vue.build) contenu = [conversion(vue.conversion), arbreSection, retention(vue.retention)];
  else if (ancien) contenu = [avertissement, conversion(vue.conversion), arbreSection, retention(vue.retention), section(vue.usage)];
  else {
    const revenu = argent(vue.argent).flat(Infinity).filter(Boolean);
    const acquisition = section(vue.acquisition);
    contenu = [categories("argent", [["Revenu", revenu], ["Brut et net", net], ["Acquisition", acquisition]]), revenu, net, acquisition];
  }
  racine.replaceChildren(...uneLigne([onglets(), ...reglages], contenu, [vues()]));
}

/** La ligne unique de boutons : `avant`, puis les rangées de filtres de premier niveau du contenu (classe `nd-filtres`, sorties
 *  du contenu pour ne jamais faire de deuxième ligne), puis `apres` calé à droite. */
function uneLigne(avant, contenu, apres) {
  const liste = contenu.flat(Infinity).filter(Boolean);
  const filtres = liste.filter((el) => el.classList?.contains("nd-filtres"));
  const reste = liste.filter((el) => !filtres.includes(el));
  const fin = apres.length ? [h("div", { class: "barre-unique-fin" }, ...apres)] : [];
  return [h("div", { class: "barre-unique" }, ...avant, ...filtres, ...fin), ...reste];
}

function choisir(periode, build) {
  if (!dernier) return;
  etat.periode = periode ?? etat.periode;
  etat.build = build;
  rendu.calme = true;
  rendre(dernier.racine, dernier.ctx);
}

function choixBuild(vue) {
  const libelle = vue.build ? `Build ${vue.build}` : "Tous les builds";
  return piluleMenu(libelle, "Voir les installs d'un seul build", () => [
    { libelle: "Tous les builds", actif: vue.build == null, faire: () => choisir(null, null) },
    ...vue.builds.map((b) => ({ libelle: b.libelle, actif: b.numero === vue.build, faire: () => choisir(null, b.numero) })),
  ]);
}

function titreSection(titre, texte) {
  return h("div", { class: "titre-data" }, h("span", { class: "titre" }, titre), h("span", { class: "texte" }, texte));
}

/** Le titre de la section et ses cartes. */
function section(s) {
  // jamais de carte vide : sans valeur, elle disparaît, et la section avec elle s'il n'en reste aucune
  const kpis = (s?.kpis ?? []).filter((c) => c.valeur != null);
  if (!kpis.length) return [];
  const grille = grilleKpi(...kpis.map((c) => carteKpi(c, `data.${s.titre}.${c.titre}`)));
  if (kpis.length === 3) grille.classList.add("trois");
  return [titreSection(s.titre, s.texte), grille];
}

function argent(a) {
  return [
    section(a.section),
    objectif(a.objectif),
    rangee(
      [2, 1],
      [
        h(
          "div",
          { class: "pile" },
          bloc(enTetePanneau("MRR"), courbe({ series: [{ nom: "MRR", valeurs: a.mrr.valeurs, couleur: "var(--accent)" }], etiquettes: a.mrr.etiquettes, format: (v) => F.entier(v) + " €", hauteur: "var(--t-graphique-haut)" })),
          bloc(enTetePanneau(a.titreAchats), barres(a.achats.valeurs, { courante: a.achats.courante, axe: a.achats.axe, aide: (i) => a.achats.aides[i], hauteur: "var(--t-graphique-haut)" })),
        ),
        bloc(
          enTetePanneau("Achats et essais", h("span", { class: "accessoire-texte" }, a.ventes.compte)),
          a.ventes.evenements.length ? h("div", { class: "fil" }, a.ventes.evenements.map((e) => ligneFil(e, { jour: true }))) : vide("Aucun achat ni essai dans le fil sur la période."),
        ),
      ],
      { meneur: 0 },
    ),
  ];
}

function objectif(o) {
  if (!o) return null;
  return panneau(
    { titre: o.titre, accessoire: pastille(o.pourcent, { couleur: "var(--accent)" }), classe: "objectif" },
    h("div", { class: "objectif-ligne" }, h("span", { class: "objectif-mrr" }, o.mrr), h("span", { class: "objectif-de" }, "de MRR"), h("div", { class: "espace" }), h("span", { class: "objectif-reste" }, o.reste)),
    h("div", { class: "objectif-jauge verre capsule" }, h("i", { style: { "--part": Math.min(Math.max(o.part, 0), 1) } })),
    o.rythme && h("div", { class: "objectif-rythme" }, o.rythme),
  );
}

function conversion(c) {
  return [section(c.section), c.portes?.length ? portes(c.portes) : null];
}

function portes(lignes) {
  return bloc(
    enTetePanneau("Portes du paywall", h("span", { class: "accessoire-texte" }, "d'où il s'ouvre")),
    lignes.length
      ? h(
          "div",
          { class: "table-portes" },
          ["Porte", "Vues", "Essais", "Directs", "Conv."].map((t) => h("span", { class: "entete-table" }, t)),
          lignes.map((p) => [h("span", { class: "nom" }, p.nom), h("span", null, p.vues), h("span", null, p.essais), h("span", null, p.directs), taux(p.conversion)]),
        )
      : vide("Aucune vue du paywall sur la période."),
  );
}

function retention(r) {
  return [
    section(r.section),
    r.cohortes.length > 0 && bloc(
      enTetePanneau("Cohortes", h("span", { class: "accessoire-texte" }, r.sousTitre)),
      r.cohortes.length
        ? h(
            "div",
            { class: "table-cohortes" },
            ["Jour", "Installs", "J1", "J7", "J14", "J30"].map((t) => h("span", { class: "entete-table" }, t)),
            r.cohortes.map((c) => {
              const jour = { class: c.ouverte ? "jour ouverte" : "jour", title: c.ouverte ? "Cohorte ouverte, J1 pas encore atteint" : null };
              return [h("span", jour, c.jour), h("span", jour, c.installs), c.cases.map((k) => h("span", { class: "case-cohorte", style: { "--opacite": k.opacite } }, k.texte))];
            }),
          )
        : vide("La source PostHog n'a pas encore calculé les cohortes."),
    ),
  ];
}

export default {
  titre: "Data",
  sousTitre: "",
  rendre,
};
