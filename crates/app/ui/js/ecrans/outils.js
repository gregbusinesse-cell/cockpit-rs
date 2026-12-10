// Outils : tout ce qui fait tourner l'app sans être une source du cockpit (cron et fonctions Supabase, tâches
// planifiées de Windows et de Claude, catalogue R2, Google Play), une ligne par outil : couleur, dernière exécution,
// chiffre clé, ce qui cloche, lien. Tout arrive formaté de la commande `outils`.

import { h, panneau, point, enBref } from "../composants.js";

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
  const d = await ctx.appeler("outils", { business: ctx.business });
  ctx.page.sousTitre(d.sousTitre);
  const [rouges, oranges, verts] = d.compte;
  racine.replaceChildren(
    enBref([
      ["En panne", String(rouges), "à réparer"],
      ["À surveiller", String(oranges), "orange"],
      ["Tournent bien", String(verts), "vert"],
    ]),
    ...d.groupes.map((g) => panneau({ titre: g.titre, accessoire: h("span", { class: "accessoire-texte" }, g.source) }, h("div", { class: "outils-liste" }, g.lignes.map((l) => ligne(l, ctx))))),
  );
}

export default {
  titre: "Outils",
  sousTitre: "",
  rendre,
};
