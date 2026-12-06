// Les lignes du tableau « Essais et ventes par pays » (Data > Segments) : un pays réel par ligne, du plus gros au plus petit,
// et toujours les États-Unis, même à zéro (ils démarrent). Fonction pure : testable avec node.
// Pas de drapeau : Windows n'affiche pas les drapeaux emoji (deux lettres à la place).

const noms = (() => {
  try { return new Intl.DisplayNames(["fr"], { type: "region" }); } catch { return null; }
})();

/** « FR » devient « France » ; l'ancien regroupement « autres » et les codes inconnus restent lisibles. */
export function nomPays(code) {
  const c = String(code ?? "").toUpperCase();
  if (!c || c === "??") return "Pays inconnu";
  if (c === "AUTRES") return "Autres pays";
  try { return noms?.of(c) ?? c; } catch { return c; }
}

const volume = (x) => (Number(x.essais) || 0) + (Number(x.ventes) || 0);

/** @param {Array<{pays: string, essais?: number, essais_resilies?: number, conversions?: number, ventes?: number, rembourse?: number}>} liste
 *  @returns {Array<{pays: string, nom: string, essais: number, essais_resilies: number, conversions: number, ventes: number}>} */
export function lignesPays(liste) {
  const parPays = new Map();
  for (const x of Array.isArray(liste) ? liste : []) {
    const code = String(x?.pays ?? "??").toUpperCase();
    const a = parPays.get(code) ?? { pays: code, essais: 0, essais_resilies: 0, conversions: 0, ventes: 0, rembourse: 0 };
    for (const k of ["essais", "essais_resilies", "conversions", "ventes", "rembourse"]) a[k] += Number(x?.[k]) || 0;
    parPays.set(code, a);
  }
  if (!parPays.has("US")) parPays.set("US", { pays: "US", essais: 0, essais_resilies: 0, conversions: 0, ventes: 0, rembourse: 0 });
  return [...parPays.values()]
    .filter((x) => x.pays === "US" || volume(x) > 0 || x.essais_resilies || x.conversions || x.rembourse)
    .sort((a, b) => volume(b) - volume(a) || (a.pays === "US" ? -1 : b.pays === "US" ? 1 : a.pays.localeCompare(b.pays)))
    .map((x) => ({ ...x, nom: nomPays(x.pays) }));
}
