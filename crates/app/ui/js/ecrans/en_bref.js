// « En bref » : les trois chiffres qui comptent en haut d'un écran, calculés seulement avec ce que l'écran a déjà lu (rien d'inventé).
// Fonctions pures (testées avec node) : elles rendent trois [titre, valeur, aide], zéro compris.

const n = (v) => (Array.isArray(v) ? v.length : 0);
const nb = (v) => Math.round(Number(v) || 0).toLocaleString("fr-FR");

export function brefSav(d) {
  const retours = (d?.retours ?? []).filter((r) => !r.traite).length;
  const taches = (d?.groupes ?? []).reduce((t, g) => t + (g.taches ?? []).filter((x) => !x.faite).length, 0);
  return [
    ["Conversations", nb(n(d?.fils)), "les fils d'aide à lire"],
    ["Retours à lire", nb(retours), "avis et messages pas encore traités"],
    ["Tâches à faire", nb(taches), "hors messages"],
  ];
}

export function brefVeille(d) {
  const videos = d?.videos ?? [];
  return [
    ["Vidéos affichées", nb(videos.length), "des autres comptes"],
    ["Cartons", nb(videos.filter((v) => v.outlier).length), "des vidéos qui marchent bien plus que d'habitude"],
    ["Mots-clés suivis", nb((d?.mots ?? []).filter((m) => m.actif).length), "ceux qui sont actifs"],
  ];
}

export function brefVideos(d) {
  const comptes = d?.comptes ?? [];
  return [
    ["Comptes suivis", nb(comptes.length), "nos comptes"],
    ["Comptes en pause", nb(comptes.filter((c) => !c.actif).length), "plus relevés"],
    ["Vidéos affichées", nb(n(d?.videos)), "avec les filtres choisis"],
  ];
}

export function brefApps(d) {
  const lignes = d?.lignes ?? [];
  const classee = (l) => (l.rangs ?? []).some((r) => r.classee);
  return [
    ["Apps suivies", nb(lignes.length), "les nôtres et celles des potes"],
    ["Dans le top 200", nb(lignes.filter(classee).length), "classées dans au moins un pays"],
    ["Nos apps classées", nb(lignes.filter((l) => l.aNous && classee(l)).length), "dans le top 200"],
  ];
}

/** Les trois chiffres des liens de bio (bloc `comptes`, periode 0 = tout). */
export function brefLiens(total) {
  const t = total ?? {};
  return [
    ["Clics", nb(t.clics), "sur les liens de bio"],
    ["Installations", nb(t.installs), "venues d'un lien"],
    ["Abonnés payants", nb(t.payants), "venus d'un lien"],
  ];
}

export function brefNouveau({ installs, essais, payants } = {}) {
  return [
    ["Installations", nb(installs), "sur la période choisie"],
    ["Essais gratuits", nb(essais), "parmi ces installations"],
    ["Ont payé", nb(payants), "parmi ces installations"],
  ];
}

/** `c(événement)` rend la case { n } du serveur : absente = 0, n null = moins de 5 (jamais deviné). */
export function brefSuivi(c) {
  const dit = (x) => (!x ? "0" : x.n === null ? "moins de 5" : nb(x.n));
  return [
    ["Onboarding fini", dit(c("onboarding_completed")), "sur 7 jours"],
    ["Arrivés au paywall", dit(c("onboarding_reached_paywall")), "sur 7 jours"],
    ["Essais démarrés", dit(c("trial_started")), "sur 7 jours"],
  ];
}

export function brefSante(d) {
  const sources = d?.sources ?? [];
  const jours = d?.cout?.jours ?? [];
  const cout = jours[jours.length - 1];
  return [
    ["Sources qui marchent", `${nb(sources.filter((x) => x.etat?.couleur === "succes").length)} sur ${nb(sources.length)}`, "les données arrivent bien"],
    ["Alertes", nb(n(d?.alertes)), "à régler, détail juste en dessous"],
    ["Coût IA du jour", cout?.valeur == null ? "pas relevé" : cout.valeur.toLocaleString("fr-FR", { minimumFractionDigits: 2, maximumFractionDigits: 2 }) + " €", "texte et voix"],
  ];
}
