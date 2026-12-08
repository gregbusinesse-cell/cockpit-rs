// Les règles de la page Paywall, sans écran : l'évolution, le meilleur et le pire paywall, la marche qui perd le plus.

// assez de vues pour juger un paywall
export const ASSEZ = 30;

/** « +12 % » contre la période d'avant ; rien quand elle est vide (rien à comparer). */
export function evolution(valeur, avant) {
  if (!avant) return null;
  const p = Math.round((100 * (valeur - avant)) / avant);
  return { texte: `${p > 0 ? "+" : ""}${p} %`, ton: p > 0 ? "positif" : p < 0 ? "negatif" : "neutre" };
}

/** Les paywalls du meilleur au pire taux d'abonnés ; vert et rouge seulement entre ceux assez vus. */
export function classer(lignes) {
  const taux = (x) => (x.vus ? x.payes / x.vus : 0);
  const triees = [...lignes].sort((a, b) => (b.vus >= ASSEZ) - (a.vus >= ASSEZ) || taux(b) - taux(a));
  const juges = triees.filter((x) => x.vus >= ASSEZ);
  const [meilleur, pire] = juges.length > 1 && taux(juges[0]) > taux(juges.at(-1)) ? [juges[0], juges.at(-1)] : [];
  return triees.map((x) => ({ ...x, ton: x === meilleur ? "ton-ok" : x === pire ? "ton-mauvais" : "" }));
}

/** La marche qui perd la plus grande part : « lances » (vu puis paiement lancé) ou « payes » (paiement lancé puis abonné). */
export function pireMarche(t) {
  if (t.vus < ASSEZ || !t.lances) return null;
  return t.lances / t.vus <= t.payes / t.lances ? "lances" : "payes";
}
