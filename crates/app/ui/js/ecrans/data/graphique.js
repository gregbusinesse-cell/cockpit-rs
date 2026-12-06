// La vue « Graphiques » d'un tableau de Data : des barres horizontales d'une colonne à la fois. Fonctions pures (testées avec node).

/** Les colonnes qu'on peut dessiner : celles (hors la 1re, le nom) qui ont au moins un nombre. */
export function colonnesChiffrees(colonnes, lignes) {
  return colonnes.map((_, i) => i).filter((i) => i > 0 && lignes.some((l) => typeof l.valeurs[i] === "number" && Number.isFinite(l.valeurs[i])));
}

/** Les barres d'une colonne : du plus grand au plus petit, au plus `max` ; `part` = longueur de la barre (0 à 1).
 *  @param {Array<{nom: string, valeurs: Array, textes: Array<string>}>} lignes */
export function barresDe(lignes, colonne, max = 20) {
  const toutes = lignes
    .filter((l) => typeof l.valeurs[colonne] === "number" && Number.isFinite(l.valeurs[colonne]))
    .map((l) => ({ nom: l.nom, valeur: l.valeurs[colonne], texte: l.textes[colonne] }));
  toutes.sort((a, b) => b.valeur - a.valeur);
  const garde = toutes.slice(0, max);
  const haut = Math.max(0, ...garde.map((x) => x.valeur));
  return garde.map((x) => ({ ...x, part: haut > 0 ? Math.max(0, x.valeur) / haut : 0 }));
}
