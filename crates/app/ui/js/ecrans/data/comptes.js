// Le tableau « Comptes de bio » de l'écran Liens (bloc `comptes` de cockpit_stats_v14_liens_comptes.sql).
// Fonctions pures, sans page : une ligne par compte (plateformes cumulées, détail par plateforme), les 11 comptes toujours
// présents même à zéro, plus une ligne Total. Les lignes du serveur : [lien, periode, clics, installs, essais, payants],
// lien = « <compte>-<plateforme> », periode = 1, 7, 30 ou 0 (tout).

export const PERIODES = [[1, "J1"], [2, "J2"], [3, "J3"], [7, "J7"], [30, "J30"], [0, "Tout"]];

export const COMPTES = [
  ["brothers", "Brothers Diet"], ["noam", "Noam"], ["adam", "Adam"], ["adam2", "Adam 2"], ["zestapps", "Zest Apps"],
  ["zest1", "Zest 1"], ["zest2", "Zest 2"], ["zest3", "Zest 3"], ["zestus", "Zest US"], ["ines", "Inès Wellness"], ["lea", "Léa"],
];

const PLATEFORMES = { insta: "Instagram", tiktok: "TikTok", youtube: "YouTube", facebook: "Facebook" };
const CH = ["clics", "installs", "essais", "payants"];
const zero = () => ({ clics: 0, installs: 0, essais: 0, payants: 0 });

/** « brothers-tiktok » devient { compte: "brothers", plateforme: "tiktok" } ; sans tiret, pas de plateforme. */
export function decouper(lien) {
  const s = String(lien ?? "");
  const i = s.lastIndexOf("-");
  return i > 0 ? { compte: s.slice(0, i), plateforme: s.slice(i + 1) } : { compte: s, plateforme: "" };
}

const ajoute = (a, l) => CH.forEach((k, i) => { a[k] += Number(l[2 + i]) || 0; });

/** Les lignes d'une période, rangées par compte. Les 11 comptes sont toujours là ; un compte inconnu n'apparaît que s'il a des chiffres.
 *  @returns {{lignes: Array, total: object}} total = somme de TOUS les liens de la période (comptes inconnus et « direct » compris) */
export function agreger(rows, periode) {
  const comptes = new Map(COMPTES.map(([id, libelle]) => [id, { id, libelle, ...zero(), plateformes: new Map() }]));
  const total = zero();
  for (const l of Array.isArray(rows) ? rows : []) {
    if (!Array.isArray(l) || l[1] !== periode) continue;
    ajoute(total, l);
    const { compte, plateforme } = decouper(l[0]);
    if (!comptes.has(compte)) comptes.set(compte, { id: compte, libelle: compte, ...zero(), plateformes: new Map(), inconnu: true });
    const c = comptes.get(compte);
    ajoute(c, l);
    const nom = PLATEFORMES[plateforme] ?? (plateforme || "Sans plateforme");
    const p = c.plateformes.get(nom) ?? { nom, ...zero() };
    ajoute(p, l);
    c.plateformes.set(nom, p);
  }
  const lignes = [...comptes.values()]
    .filter((c) => !c.inconnu || CH.some((k) => c[k]))
    .map((c) => ({ ...c, plateformes: [...c.plateformes.values()].sort((a, b) => b.installs - a.installs || b.clics - a.clics) }));
  return { lignes, total };
}

// [vert à partir de, orange à partir de] pour chaque marche d'un lien de bio ; en dessous : rouge.
export const SEUILS = { installs: [0.3, 0.1], essais: [0.1, 0.04], payants: [0.4, 0.2] };
export const tonConversion = (part, [vert, orange]) => (part >= vert ? "ok" : part >= orange ? "moyen" : "mauvais");
