// L'onboarding de Data > Segments, un parcours à la fois : Général, Grossesse, puis un par restriction. Fonctions pures (node).
//
// Comment les parcours sont détectés : le serveur (cockpit_stats_v8_segments.sql) classe chaque install dans un groupe
//   - `chemin|general`, `chemin|grossesse`, `chemin|avant_choix` : le chemin choisi dans l'onboarding (écran de choix) ;
//   - `restriction|<nom>` : chaque restriction déclarée (diabète, allergies, régimes, etc.) ;
// et donne, par groupe, les écrans vus DANS L'ORDRE DU PARCOURS (rang médian du `step_index`). On garde cet ordre : pas de tri par « L'ont vu ».

export const MIN_VUS = 30; // sous ce nombre de personnes, un taux est grisé

const NOMS = { "chemin|general": "Général", "chemin|grossesse": "Grossesse", "chemin|avant_choix": "Arrêtés avant le choix", "restriction|aucune": "Aucune restriction" };

const joli = (cle) => {
  const t = String(cle ?? "").replace(/^g_/, "").replace(/_/g, " ").replace(/([a-zé])([A-Z])/g, "$1 $2").toLowerCase();
  return t.charAt(0).toUpperCase() + t.slice(1);
};

export const nomParcours = (type, cle) => NOMS[`${type}|${cle}`] ?? joli(cle);

/** Les boutons : Général d'abord, Grossesse, puis les restrictions du plus gros au plus petit. Un parcours sans écran ni assez d'installs n'a pas de bouton.
 *  @returns {Array<{id: string, libelle: string, installs: number}>} */
export function parcoursDisponibles(groupes, etapes, minimum = 30) {
  const ayantDesEcrans = new Set((etapes ?? []).map((e) => `${e.type}|${e.cle}`));
  const garde = (groupes ?? []).filter((g) => ["chemin", "restriction"].includes(g.type) && g.cle !== "avant_choix"
    && (Number(g.installs) || 0) >= minimum && ayantDesEcrans.has(`${g.type}|${g.cle}`));
  const rang = (g) => (g.type === "chemin" && g.cle === "general" ? 0 : g.type === "chemin" && g.cle === "grossesse" ? 1 : 2);
  return garde
    .sort((a, b) => rang(a) - rang(b) || (Number(b.installs) || 0) - (Number(a.installs) || 0))
    .map((g) => ({ id: `${g.type}|${g.cle}`, libelle: nomParcours(g.type, g.cle), installs: Number(g.installs) || 0 }));
}

/** Le ton d'un taux de passage d'un écran au suivant : vert 90 % et plus, orange 75 à 90, rouge en dessous ; neutre sans base. */
export function tonPassage(passage, base = Infinity) {
  if (passage == null || base < MIN_VUS) return "neutre";
  return passage >= 0.9 ? "ok" : passage >= 0.75 ? "moyen" : "mauvais";
}

/** Les écrans d'un parcours dans l'ordre, avec le taux de passage depuis l'écran précédent (vus / vus d'avant, plafonné à 100 %).
 *  Un écran vu par moins de 5 % du plus vu vient d'un autre chemin : écarté.
 *  @returns {Array<{etape: string, vus: number, part: number, passage: number|null, chute: number|null, ton: string, arretes: number}>} */
export function ecransDuParcours(etapes, type, cle) {
  const liste = (etapes ?? []).filter((e) => e.type === type && e.cle === cle);
  const max = Math.max(0, ...liste.map((e) => Number(e.vus) || 0));
  const gardees = liste.filter((e) => (Number(e.vus) || 0) >= max * 0.05 && (Number(e.vus) || 0) > 0);
  return gardees.map((e, i) => {
    const vus = Number(e.vus) || 0;
    const avant = i > 0 ? Number(gardees[i - 1].vus) || 0 : 0;
    const passage = i > 0 && avant > 0 ? Math.min(1, vus / avant) : null;
    return { etape: e.etape, vus, part: max ? vus / max : 0, passage, chute: passage == null ? null : 1 - passage, ton: tonPassage(passage, avant), arretes: Number(e.arretes) || 0 };
  });
}

/** Les trois chiffres « en bref » d'un parcours : personnes qui entrent, qui finissent, écran où le plus s'arrêtent. */
export function enBref(ecrans) {
  if (!ecrans.length) return { entrent: 0, finissent: 0, pire: null };
  const pire = ecrans.filter((e) => e.passage != null && e.vus >= MIN_VUS).sort((a, b) => a.passage - b.passage)[0] ?? null;
  return { entrent: ecrans[0].vus, finissent: ecrans[ecrans.length - 1].vus, pire };
}
