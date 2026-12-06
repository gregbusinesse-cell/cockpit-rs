// La logique du graphique « Rang sur 30 jours » (Apps de potes), sans page : testable avec node.
// Les points viennent de `apps.rs` : x et y en fractions (0 à gauche, 0 en haut = meilleur rang), `horsTop` pour un jour hors top 200
// (posé tout en bas : la ligne reste continue et relie tous les jours).

/** Une seule ligne continue à travers tous les jours, y compris hors top. */
export function trace(points) {
  return (points ?? []).map((p) => `${p.x * 100},${p.y * 100}`).join(" ");
}

/** Le point le plus proche d'une position horizontale (fraction 0 à 1) ; -1 s'il n'y a aucun point. */
export function plusProche(points, fx) {
  let meilleur = -1;
  let ecart = Infinity;
  (points ?? []).forEach((p, i) => {
    const e = Math.abs(p.x - fx);
    if (e < ecart) { ecart = e; meilleur = i; }
  });
  return meilleur;
}

/** Le texte de la bulle : « 3 nov. : 12e » ou « 3 nov. : hors top 200 ». */
export function texteBulle(p) {
  return p ? `${p.jour} : ${p.rang}` : "";
}

/** Le rang à écrire en gros : celui du serveur, sinon celui du dernier point. */
export function rangActuel(courbe) {
  if (courbe?.actuel) return courbe.actuel;
  const pts = courbe?.points ?? [];
  return pts.length ? pts[pts.length - 1].rang : "";
}
