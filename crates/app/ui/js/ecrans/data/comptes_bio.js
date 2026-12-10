// Le tableau des liens de bio (Vidéos et Liens) : une ligne par lien, le meilleur d'abord ; le sélecteur J1, J7, J30,
// Tout. Les chiffres viennent de la commande `liens`, calculés par comptes.js. Les 24 liens sont toujours là.

import { h, segmente, rendu } from "../../composants.js";
import { nb, tableArbre, tri } from "./nouveau.js";
import { parLien, PERIODES } from "./comptes.js";

const choix = { periode: 0 };

export const selecteurPeriode = (periode, quandChoisi) => segmente(PERIODES.map(([id, libelle]) => ({ id: String(id), libelle })), String(periode),
  (v) => quandChoisi(Number(v)));

const nombre = (n) => tri(n ? h("span", null, nb(n)) : h("small", { class: "nd-peu" }, "0"), n);

export function tableau(titre, lignes) {
  return tableArbre(titre, ["Compte", "Lien", "Clics", "Premières ouvertures", "Essais", "Payants"],
    lignes.map((c) => ({ cases: [c.nom, c.lien, nombre(c.clics), nombre(c.installs), nombre(c.essais), nombre(c.payants)] })),
    null, "minmax(0, 2fr) minmax(0, 2fr) repeat(4, minmax(0, 1fr))");
}

/** Le tableau de l'écran Vidéos ; `relire` redessine l'écran après un choix de période. */
export async function tableau_comptes(ctx, relire) {
  const donnees = await ctx.appeler("liens", { business: ctx.business });
  return [
    h("div", { class: "nd-filtres" }, selecteurPeriode(choix.periode, (v) => { choix.periode = v; rendu.calme = true; relire(); })),
    tableau("Liens de bio", parLien(donnees?.comptes, choix.periode).equipe),
  ];
}
