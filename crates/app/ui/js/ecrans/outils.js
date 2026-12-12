// Outils : tout ce qui fait tourner l'app sans être une source du cockpit (cron et fonctions Supabase, tâches
// planifiées de Windows et de Claude, catalogue R2, Google Play), une ligne par outil : couleur, dernière exécution,
// chiffre clé, ce qui cloche, lien. Tout arrive formaté de la commande `outils`.

import { h, panneau, point, enBref, categories } from "../composants.js";
import { panneauxIA } from "./ia_couts.js";
import { charger as chargerSante, panneauIA } from "./sante.js";

const v = (nom) => `var(--${nom})`;

function ligne(l, ctx) {
  return h(
    "div",
    { class: "outil-ligne" },
    point(v(l.couleur)),
    h("div", { class: "outil-nom" }, h("b", null, l.nom), h("span", { class: "outil-chiffre" }, l.chiffre), l.detail && h("span", { class: "outil-detail", style: { color: v(l.couleur) } }, l.detail)),
    h("span", { class: "outil-quand" }, l.quand),
    l.lien ? h("button", { class: "outil-lien", title: l.lien, onclick: () => ctx.lien(l.lien) }, "Ouvrir") : h("span"),
  );
}

async function rendre(racine, ctx) {
  const [d, sante] = await Promise.all([ctx.appeler("outils", { business: ctx.business }), chargerSante(ctx)]);
  ctx.page.sousTitre(d.sousTitre);
  const [rouges, oranges, verts] = d.compte;
  const outils = [
    enBref([
      ["En panne", String(rouges), "à réparer"],
      ["À surveiller", String(oranges), "orange"],
      ["Tournent bien", String(verts), "vert"],
    ]),
    ...d.groupes.map((g) => panneau({ titre: g.titre, accessoire: h("span", { class: "accessoire-texte" }, g.source) }, h("div", { class: "outils-liste" }, g.lignes.map((l) => ligne(l, ctx))))),
  ];
  // l'IA (coûts, plafond, crédits prépayés, fournisseurs) vient de Santé : un onglet à part dans Outils
  const ia = [...(await panneauxIA(ctx, sante, () => rendre(racine, ctx))), !ctx.invite && sante.ia.length ? panneauIA(sante, ctx) : null].filter(Boolean);
  // « Tout voir », « Outils » ou « IA » : les panneaux restent dans la page, le filtre cache les autres
  const choix = categories("outils", [["Outils", outils], ["IA", ia]]);
  racine.replaceChildren(choix, ...outils, ...ia);
}

export default {
  titre: "Outils",
  sousTitre: "",
  rendre,
};
