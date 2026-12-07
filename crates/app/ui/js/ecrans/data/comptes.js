// Le tableau « Liens de bio » (bloc `comptes` de cockpit_stats_v14_liens_comptes.sql).
// Fonctions pures, sans page : une ligne par lien tracké, les 24 toujours là même à zéro, les anciens liens à part et un
// Total. Les lignes du serveur : [source, periode, clics, installs, essais, payants], periode = 1, 2, 3, 7, 30 ou 0 (tout).

export const PERIODES = [[1, "J1"], [2, "J2"], [3, "J3"], [7, "J7"], [30, "J30"], [0, "Tout"]];

// [plateforme, compte, code court, source] : les mêmes codes et sources que la fonction serveur `go`, qui range les clics.
export const LIENS = [
  ["Instagram", "brothers.diet", "z26zvb", "brothers-insta"],
  ["TikTok", "brothers.diet", "zx5k9s", "brothers-tiktok"],
  ["YouTube", "Brothers Diet", "zuugsd", "brothers-youtube"],
  ["Facebook", "Brothers Diet", "zw3zx3", "brothers-facebook"],
  ["TikTok", "noam.diet", "zabwaq", "noam-tiktok"],
  ["TikTok", "adam.brothersdiet", "zxxv5k", "adam-tiktok"],
  ["TikTok", "adam.diet2", "z2b53c", "adam2-tiktok"],
  ["Instagram", "zest.apps", "zmwhkd", "zestapps-insta"],
  ["TikTok", "zest.apps", "ze6kqy", "zestapps-tiktok"],
  ["Instagram", "zest.en.france", "zxppyk", "zest1-insta"],
  ["TikTok", "zest.fr", "z7g85j", "zest1-tiktok"],
  ["YouTube", "@zest_fr", "zpn7aj", "zest1-youtube"],
  ["TikTok", "i.love.zest", "zn38zz", "zest2-tiktok"],
  ["YouTube", "@zestapp_fr", "zxhx9s", "zest2-youtube"],
  ["TikTok", "zestappfr", "z2n65w", "zest3-tiktok"],
  ["YouTube", "@zestappfr", "ze9vf8", "zest3-youtube"],
  ["Instagram", "zestapp.us", "zx6wrv", "zestus-insta"],
  ["TikTok", "zestusapp", "zhq6ay", "zestus-tiktok"],
  ["YouTube", "Zest Nutrition", "zp2kta", "zestus-youtube"],
  ["Facebook", "Zest Nutrition", "z4qthm", "zestus-facebook"],
  ["Instagram", "inesswellness", "zckf53", "ines-insta"],
  ["TikTok", "ines.hayes.us", "zpppa9", "ines-tiktok"],
  ["Instagram", "lea.mangesain", "zx7yys", "lea-insta"],
  ["TikTok", "levrai.pere.noel", "zm6xhh", "lea-tiktok"],
];

export const DOMAINE = "zestzerostress.com";

const CH = ["clics", "installs", "essais", "payants"];
const zero = () => ({ clics: 0, installs: 0, essais: 0, payants: 0 });
const ajoute = (a, l) => CH.forEach((k, i) => { a[k] += Number(l[2 + i]) || 0; });

/** Les lignes d'une période, rangées par lien.
 *  @returns {{lignes: Array, anciens: Array, totalAnciens: object, total: object}}
 *  lignes = les 24 liens dans l'ordre de LIENS ; anciens = les autres sources avec des chiffres ; total = tout. */
export function parLien(rows, periode) {
  const lignes = LIENS.map(([plateforme, compte, code, source]) => ({ nom: `${plateforme} · ${compte}`, lien: `${DOMAINE}/${code}`, source, ...zero() }));
  const connus = new Map(lignes.map((l) => [l.source, l]));
  const anciens = new Map();
  const totalAnciens = zero();
  const total = zero();
  for (const l of Array.isArray(rows) ? rows : []) {
    if (!Array.isArray(l) || l[1] !== periode) continue;
    ajoute(total, l);
    let c = connus.get(l[0]);
    if (!c) {
      ajoute(totalAnciens, l);
      c = anciens.get(l[0]) ?? { nom: String(l[0]), ...zero() };
      anciens.set(l[0], c);
    }
    ajoute(c, l);
  }
  return {
    lignes,
    anciens: [...anciens.values()].filter((c) => CH.some((k) => c[k])).sort((a, b) => b.installs - a.installs || b.clics - a.clics),
    totalAnciens,
    total,
  };
}

// [vert à partir de, orange à partir de] pour chaque marche d'un lien de bio ; en dessous : rouge.
export const SEUILS = { installs: [0.3, 0.1], essais: [0.1, 0.04], payants: [0.4, 0.2] };
export const tonConversion = (part, [vert, orange]) => (part >= vert ? "ok" : part >= orange ? "moyen" : "mauvais");
