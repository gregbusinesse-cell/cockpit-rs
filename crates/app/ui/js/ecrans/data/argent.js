// Le tableau « Brut et net » : les montants de RevenueCat au total, par boutique, pays, offre et durée (commande
// `argent`). Rien n'est affiché tant que RevenueCat n'a pas été lu. Chaque découpage est un parent dépliable.

import { h } from "../../composants.js";
import { tableArbre } from "./tableau.js";

export async function tableauArgent(ctx, periode) {
  const v = await ctx.appeler("argent", { business: ctx.business, periode });
  if (!v) return [];
  // une ligne « groupe » ouvre un découpage ; les lignes qui suivent en sont les enfants
  const noeuds = [];
  for (const l of v.lignes) {
    if (l.groupe || !noeuds.length) noeuds.push({ cases: l.groupe ? [l.cases[0], ...v.entetes.slice(1).map(() => "")] : l.cases, enfants: [] });
    if (!l.groupe && noeuds.length && noeuds[noeuds.length - 1].cases !== l.cases) noeuds[noeuds.length - 1].enfants.push({ cases: l.cases });
  }
  const tableau = tableArbre(v.titre, v.entetes, noeuds.map((n) => (n.enfants.length ? n : { cases: n.cases })));
  return [tableau, v.notes.map((n) => h("div", { class: "nd-note" }, n))];
}
