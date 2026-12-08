// La couleur d'un taux parmi ceux qu'on compare : le meilleur en vert, le pire en rouge, les autres en ambre.
// `null` = pas assez de données pour juger (reste gris). `inverse` : plus c'est bas, mieux c'est (annulations).

export function tons(taux, inverse = false) {
  const juges = taux.filter((x) => x != null);
  const max = Math.max(...juges), min = Math.min(...juges);
  return taux.map((x) => {
    if (x == null || juges.length < 2 || max === min) return null;
    if (x === (inverse ? min : max)) return "ok";
    return x === (inverse ? max : min) ? "mauvais" : "moyen";
  });
}
