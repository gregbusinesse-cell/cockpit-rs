// La recherche des chiffres dans la palette, sans DOM (testée par metriques.test.mjs).
//
//   normaliser(texte) -> sans accents ni casse
//   trouver(entrees, requete, max) -> les entrées où chaque mot tapé apparaît, dans n'importe quel ordre
//     entree : { titre, groupe, chemin, sorte, ... } ; un mot se cherche dans le titre, puis dans le groupe et le chemin.
//     Les entrées dont le titre porte tous les mots passent devant, les cartes avant les lignes de tableau.

export function normaliser(t) {
  return String(t ?? "").normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();
}

// un mot tapé trouve aussi ses équivalents, en français et en anglais (déjà normalisés)
const SYNONYMES = [
  ["essai", "essais", "trial", "trials"],
  ["paye", "payes", "payee", "payees", "payant", "payants", "paid", "paying", "payer", "paiement", "paiements", "payment", "payments"],
  // « conversion » trouve aussi ce qui devient payant (« Essai devenu payant », « Essai fini puis payé »)
  ["conversion", "conversions", "conv", "converti", "convertis", "convert", "converted", "devenu", "devenus", "devenue", "payant", "payants", "paye", "payes", "paid"],
  ["desabonnement", "desabonnements", "churn", "resiliation", "resiliations", "resilie", "resilies", "resilient", "annulation", "annulations", "annule", "annules", "cancel", "cancellation", "cancelled", "canceled"],
  ["revenu", "revenus", "revenue", "revenues", "income"],
  ["vente", "ventes", "sale", "sales"],
  ["achat", "achats", "purchase", "purchases", "buy"],
  ["abonnement", "abonnements", "abo", "abos", "abonne", "abonnes", "subscription", "subscriptions", "subscriber", "subscribers"],
  ["install", "installs", "installation", "installations", "telechargement", "telechargements", "download", "downloads"],
  ["utilisateur", "utilisateurs", "user", "users", "personne", "personnes"],
  ["actif", "actifs", "active", "actives"],
  ["retention", "retenu", "retained", "reviennent"],
  ["remboursement", "remboursements", "rembourse", "refund", "refunds", "refunded"],
  ["vue", "vues", "vu", "view", "views", "impression", "impressions"],
  ["ecran", "ecrans", "screen", "screens"],
  ["plantage", "plantages", "crash", "crashes"],
  ["pays", "country", "countries"],
  ["cout", "couts", "cost", "costs", "depense", "depenses", "spend"],
  ["jour", "jours", "day", "days", "daily", "quotidien"],
  ["semaine", "semaines", "week", "weeks", "weekly", "hebdo"],
  ["mois", "month", "months", "monthly", "mensuel"],
  ["taux", "rate", "rates", "ratio"],
  ["clic", "clics", "click", "clicks"],
  ["lien", "liens", "link", "links"],
  ["recherche", "recherches", "search", "searches"],
  ["inscription", "inscriptions", "signup", "signups"],
  ["notification", "notifications", "notif", "notifs", "push"],
  ["partage", "partages", "share", "shares"],
  ["abandon", "abandons", "dropoff", "drop"],
  ["temps", "time", "duree", "duration"],
  ["erreur", "erreurs", "error", "errors", "echec", "echecs", "failed", "failure"],
  ["nouveau", "nouveaux", "nouvelle", "nouvelles", "new"],
];

const SORTES = { carte: 0, bref: 0, chiffre: 0, ligne: 1, colonne: 2, panneau: 2, point: 3 };

function mots(texte) {
  return normaliser(texte).split(/[^\p{L}\p{N}%€]+/u).filter(Boolean);
}

/** Le mot tapé et ses équivalents ; un début de mot (« conv », « tri ») ouvre déjà son groupe. */
function variantes(mot) {
  const v = new Set([mot]);
  for (const g of SYNONYMES) if (g.some((s) => s === mot || (mot.length >= 3 && s.startsWith(mot)))) g.forEach((s) => v.add(s));
  return [...v];
}

/** Vrai si le mot (avec ses variantes) apparaît dans le texte : au début d'un mot, ou tel quel n'importe où. */
function contient(texte, jetons, mot, vars) {
  return texte.includes(mot) || jetons.some((j) => vars.some((v) => (v.length <= 2 ? j === v : j.startsWith(v))));
}

export function trouver(entrees, requete, max = 40) {
  const tapes = mots(requete);
  if (!tapes.length) return [];
  const cherches = tapes.map((m) => [m, variantes(m)]);
  const exact = normaliser(requete).trim();
  const gardes = [];
  entrees.forEach((e, rang) => {
    const titre = normaliser(e.titre);
    const jTitre = mots(e.titre);
    const tout = normaliser([e.titre, e.groupe, e.chemin].join(" "));
    const jTout = mots(tout);
    if (!cherches.every(([m, v]) => contient(tout, jTout, m, v))) return;
    const dansTitre = cherches.every(([m, v]) => contient(titre, jTitre, m, v));
    const score = (titre.includes(exact) ? 0 : 1) + (dansTitre ? 0 : 2);
    gardes.push({ e, score, sorte: SORTES[e.sorte] ?? 3, rang });
  });
  gardes.sort((a, b) => a.score - b.score || a.sorte - b.sorte || a.rang - b.rang);
  return gardes.slice(0, max).map((g) => g.e);
}
