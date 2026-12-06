// Le tableau « Brut et net » : les montants de RevenueCat au total, par boutique, pays, offre et durée (commande
// `argent`). Rien n'est affiché tant que RevenueCat n'a pas été lu.

import { h, bloc, enTetePanneau } from "../../composants.js";

export async function tableauArgent(ctx, periode) {
  const v = await ctx.appeler("argent", { business: ctx.business, periode });
  if (!v) return [];
  const colonnes = `minmax(0, 2fr) repeat(${v.entetes.length - 1}, minmax(0, 1fr))`;
  return [
    bloc(
      enTetePanneau(v.titre),
      h("div", { class: "nd-table", style: { "--nd-colonnes": colonnes } },
        v.entetes.map((c, i) => h("span", { class: i ? "entete-table" : "entete-table nd-g" }, c)),
        v.lignes.map((l) => l.groupe
          ? h("span", { class: "nd-g nd-groupe" }, h("b", null, l.cases[0]))
          : l.cases.map((c, i) => h("span", { class: i ? null : "nd-g" }, c)))),
      v.notes.map((n) => h("div", { class: "nd-note" }, n)),
    ),
  ];
}
