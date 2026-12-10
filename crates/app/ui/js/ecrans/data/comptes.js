// Les chiffres de l'écran « Liens » (blocs `comptes` et `downloads` de cockpit_stats_v18_liens_downloads.sql).
// Fonctions pures, sans page : une ligne par lien de l'équipe, les 24 toujours là même à zéro, les comptes UGC à part.
// Les lignes du serveur : [source, periode, clics, installs, essais, payants], periode = 1, 7, 30 ou 0 (tout).

export const PERIODES = [[1, "J1"], [7, "J7"], [30, "J30"], [0, "Tout"]];

// [plateforme, compte, code court, source] : les mêmes codes et sources que la fonction serveur `go`, qui range les clics.
// La colonne Lien montre l'adresse de la bio, zestzerostress.com/<source> ; le code court mène au même compte.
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
// d'anciennes sources du même compte : leurs clics vont au lien d'aujourd'hui
export const ALIAS = { "ig-zestapps": "zestapps-insta" };
export const PREFIXE_UGC = "ugc-";

const CH = ["clics", "installs", "essais", "payants"];
const zero = () => ({ clics: 0, installs: 0, essais: 0, payants: 0 });
const ajoute = (a, l) => CH.forEach((k, i) => { a[k] += Number(l[2 + i]) || 0; });
const meilleurs_d_abord = (a, b) => b.installs - a.installs || b.clics - a.clics;

export const somme = (liste) => liste.reduce((t, c) => { CH.forEach((k) => { t[k] += c[k]; }); return t; }, zero());

/** Les lignes d'une période, rangées par lien, le meilleur d'abord.
 *  @returns {{equipe: Array, ugc: Array, anciens: object, total: object}}
 *  equipe = les 24 liens ; ugc = les sources « ugc-… » ; anciens = la somme des autres sources, qui ne sont plus listées ;
 *  total = toutes les sources de link_clicks. */
export function parLien(rows, periode) {
  const equipe = LIENS.map(([plateforme, compte, , source]) => ({ nom: `${plateforme} · ${compte}`, lien: `${DOMAINE}/${source}`, source, ...zero() }));
  const connus = new Map(equipe.map((l) => [l.source, l]));
  const ugc = new Map();
  const anciens = zero();
  for (const l of Array.isArray(rows) ? rows : []) {
    if (!Array.isArray(l) || l[1] !== periode) continue;
    const source = ALIAS[String(l[0])] ?? String(l[0]);
    let c = connus.get(source);
    if (!c && source.startsWith(PREFIXE_UGC)) {
      c = ugc.get(source) ?? { nom: source.slice(PREFIXE_UGC.length), lien: "", source, ...zero() };
      ugc.set(source, c);
    }
    ajoute(c ?? anciens, l);
  }
  const total = somme([...equipe, ...ugc.values(), anciens]);
  return { equipe: equipe.sort(meilleurs_d_abord), ugc: [...ugc.values()].sort(meilleurs_d_abord), anciens, total };
}

/** Les téléchargements d'une période, avec et sans lien. Null tant que le serveur ne les calcule pas. */
export function telechargements(d, periode) {
  if (!Array.isArray(d?.periodes)) return null;
  const [, total = 0, avec = 0] = d.periodes.find((p) => p[0] === periode) ?? [];
  return { total, avec, sans: total - avec };
}
