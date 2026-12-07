// Le tableau « Liens de bio » (Vidéos et Liens) : une ligne par lien tracké, les anciens liens regroupés, ligne Total, et le
// sélecteur J1, J2, J3, J7, J30, Tout qui filtre tout le tableau. Les chiffres viennent de la commande `liens` (bloc `comptes`,
// SQL v14), calculés par comptes.js. Jamais de bloc vide : les 24 liens sont toujours là, à zéro s'il le faut.

import { h, segmente, rendu } from "../../composants.js";
import { nb, dec, tableArbre, tri, note, MINIMUM } from "./nouveau.js";
import { parLien, PERIODES, SEUILS, tonConversion } from "./comptes.js";

const choix = { periode: 0 };

/** « 12 (34 %) » : le nombre, puis sa part de l'étape d'avant ; grisé sous MINIMUM d'étape d'avant. */
export function etape(n, base, seuils) {
  if (!base) return tri(n ? h("span", null, nb(n)) : h("small", { class: "nd-peu" }, "0"), n);
  const peu = base < MINIMUM;
  const ton = peu || !seuils ? null : tonConversion(n / base, seuils);
  return tri(h("span", { class: peu ? "nd-peu" : ton && `ton-${ton}-texte`, title: peu ? `Peu de données : ${nb(base)} à l'étape d'avant` : null },
    nb(n), h("small", null, ` ${dec((100 * n) / base, 0)} %`)), n);
}

/** Les nœuds du tableau. `s` = réponse de la commande `liens` si l'appelant l'a déjà ; `relire` redessine l'écran après un choix de période. */
export async function tableau_comptes(ctx, relire, s) {
  const donnees = s ?? (await ctx.appeler("liens", { business: ctx.business }));
  const rows = donnees?.comptes;
  const { lignes, anciens, totalAnciens, total } = parLien(rows, choix.periode);
  const cases = (c, nom, lien) => [nom, lien, tri(h("span", null, nb(c.clics)), c.clics), etape(c.installs, c.clics, SEUILS.installs), etape(c.essais, c.installs, SEUILS.essais), etape(c.payants, c.essais, SEUILS.payants)];
  const liste = [
    ...lignes.map((c) => ({ cases: cases(c, c.nom, c.lien) })),
    anciens.length && { cases: cases(totalAnciens, "Anciens liens et tests", ""), enfants: anciens.map((c) => ({ cases: cases(c, c.nom, "") })) },
    { cases: cases(total, h("b", null, "Total"), "") },
  ].filter(Boolean);
  const periodes = segmente(PERIODES.map(([id, libelle]) => ({ id: String(id), libelle })), String(choix.periode),
    (v) => { choix.periode = Number(v); rendu.calme = true; relire(); });
  return [
    h("div", { class: "nd-filtres" }, periodes),
    tableArbre("Liens de bio", ["Compte", "Lien", "Clics", "Installs", "Essais", "Convertis"], liste,
      "chaque pourcentage compte l'étape d'avant (installs sur clics, essais sur installs, convertis sur essais) ; JN = les N derniers jours, Tout = depuis le premier lien ; vert = bon, orange = moyen, rouge = faible",
      "minmax(0, 2fr) minmax(0, 2fr) repeat(4, minmax(0, 1fr))"),
    !rows?.length && note("Pas encore de chiffres par lien : ils arrivent après la mise à jour v14 du serveur et le prochain calcul (toutes les heures)."),
  ].filter(Boolean);
}
