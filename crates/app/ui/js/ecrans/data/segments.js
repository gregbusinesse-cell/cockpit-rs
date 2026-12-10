// « Segments » : la vue globale, puis les pays des stores, puis l'onboarding, les paywalls, l'usage et les restrictions
// des installs des 30 derniers jours (commande `segments`, cockpit_stats_v8_segments.sql). Que des totaux précalculés ;
// jamais de bloc vide : ce qui n'a pas de chiffre n'est pas affiché. Les cases « moins de 5 » sont masquées au serveur.

import { h, bloc, enTetePanneau, segmente, rendu, kpi, grilleKpi } from "../../composants.js";
import { piluleMenu, menuChoix } from "../app/outils.js";
import { tableauArgent } from "./argent.js";
import { tri } from "./tableau.js";
import { compteur, jauge } from "./anime.js";
import { tons } from "./tons.js";
import { lignesPays } from "./pays.js";
import { parcoursDisponibles, ecransDuParcours, enBref, nomParcours } from "./parcours.js";
import { nb, dec, euros, duree, lisible, table, barre, barresH, cartes, note, ECRANS_OB, MINIMUM } from "./nouveau.js";

// assez d'installs pour classer des groupes entre eux
const A_CLASSER = 100;
const choix = { section: "global", groupe: "tous|", versions: "maj" };
export const SECTIONS = [["global", "Vue globale"], ["pays", "Par pays"], ["onboarding", "Onboarding"], ["paywalls", "Paywalls"], ["app", "Dans l'app"], ["restrictions", "Restrictions"], ["manque", "Pas encore mesuré"]];
const GROUPES = { "tous|": "Tous les installs", "chemin|general": "Chemin général", "chemin|grossesse": "Chemin grossesse", "chemin|avant_choix": "Arrêté avant le choix du chemin",
  "paywall|freemium": "Avec accès gratuit (freemium)", "paywall|hard": "Hard paywall", "offre|gratuit": "Gratuits", "offre|abonne": "Abonnés ou en essai",
  "classement|inscrit": "Inscrits au classement", "classement|non_inscrit": "Pas au classement", "store|ios": "iPhone", "store|android": "Android" };
const QUESTIONS = [["g_feel", "Ce qui pèse le plus (douleur principale)"], ["g_worry", "Objectifs choisis (chemin grossesse ou général, plusieurs réponses)"], ["g_gWorry", "Objectifs choisis, second écran (plusieurs réponses)"], ["g_source", "Comment ils ont connu Zest"], ["g_whom", "Pour qui"], ["z_feel", "Ce qui pèse le plus (2.2.10)"], ["z_no_more", "Fini les doutes (2.2.10)"]];
const SOURCES = { auto: "Fin d'onboarding", flow_da1: "Nouveau paywall, design 1 « Choisis ton plan »", flow_da2: "Nouveau paywall, design 2 « personnalisé »",daily: "Rappel du jour", user: "Ouvert par la personne", manage: "Gestion de l'abonnement", "gate:scans_illimites": "Limite de scans atteinte", "gate:scan_menu": "Scan de menu", scan_close: "Fermeture d'un scan", first_scan: "Premier scan", family: "Famille" };
const POUR_QUI = { me: "Pour soi", family: "Pour la famille", child: "Pour un enfant", relative: "Pour un proche" };

const nom = (type, cle) => GROUPES[`${type}|${cle}`] ?? (type === "restriction" ? (cle === "aucune" ? "Aucune restriction" : lisible(cle)) : lisible(cle));
/** « 12,3 % (45/366) » ; « moins de 5 » quand le serveur a masqué la case ; grisé sous 30. */
function t(n, base) {
  if (base == null || n === null) return h("small", null, "moins de 5");
  if (!base) return "";
  const peu = base < MINIMUM;
  return h("span", { class: peu ? "nd-peu" : null, title: peu ? "Trop peu de données pour conclure" : null },
    h("b", null, dec((100 * n) / base) + " %"), h("small", null, ` ${nb(n)}/${nb(base)}`));
}
const compte = (n) => (n === null ? "moins de 5" : nb(n));
const date = (v) => new Date(v).toLocaleDateString("fr-FR", { day: "numeric", month: "short" });

function globale(s, g) {
  const a = g("tous", "");
  if (!a) return [];
  const marches = [["Installs", a.installs], ["Onboarding fini", a.ob_fini], ["Paywall vu", a.paywall], ["Achat lancé", a.lances], ["Achat réussi dans l'app", a.achats], ["A payé (stores)", a.payants]];
  return [
    cartes(
      ["Installs", nb(a.installs), `depuis le ${date(s.premier ?? s.depuis)}`],
      ["Onboarding fini", dec((100 * a.ob_fini) / a.installs) + " %", nb(a.ob_fini) + " installs"],
      ["Essais (stores)", dec((100 * a.essais) / a.installs) + " %", `${nb(a.essais)} installs en essai`],
      a.essais_finis > 0 && ["Essai fini puis payé", dec((100 * a.essais_payes) / a.essais_finis) + " %", `${nb(a.essais_payes)} sur ${nb(a.essais_finis)} essais terminés`],
      a.base_j1 > 0 && ["Retour J1", dec((100 * a.j1) / a.base_j1) + " %", `${nb(a.j1)} sur ${nb(a.base_j1)}`],
      a.base_j7 >= MINIMUM && ["Retour J7", dec((100 * a.j7) / a.base_j7) + " %", `${nb(a.j7)} sur ${nb(a.base_j7)}`],
      a.minutes_med != null && ["Temps dans l'app", dec(a.minutes_med) + " min", "médiane par install, depuis l'install"],
    ),
    barresH("De l'install au paiement", marches.map(([titre, n]) => [titre, n / a.installs, dec((100 * n) / a.installs) + " %", nb(n), false])),
    table("iPhone et Android", ["Store", "Installs", "Onboarding fini", "Paywall vu", "Essai", "A payé"],
      ["ios", "android"].map((c) => g("store", c)).filter(Boolean).map((x) => [nom("store", x.cle), nb(x.installs), t(x.ob_fini, x.installs), t(x.paywall, x.installs), t(x.essais, x.installs), t(x.payants, x.installs)])),
  ];
}

function pays(s) {
  const l = s.pays ?? [];
  const tries = lignesPays(l); // un pays réel par ligne, du plus gros au plus petit, les États-Unis toujours là
  return [
    note(`Pays du store (celui du compte qui paie), le seul fiable. Essais et ventes depuis le 27 nov. à midi (jours entiers à partir du 28). Les montants brut et net par pays sont dans le tableau au-dessus.`),
    table("Essais et ventes par pays", ["Pays", "Essais démarrés", "Essais résiliés", "Essais devenus payants", "Ventes"],
      tries.map((x) => [x.nom, nb(x.essais), nb(x.essais_resilies), nb(x.conversions), nb(x.ventes)])),
    tries.some((x) => x.pays === "US" && (x.essais || x.ventes)) ? null : note("États-Unis : aucun essai ni vente vu par les stores sur la période (la ligne reste affichée à zéro)."),
    note("Installs, onboarding et usage par pays : pas disponibles. L'app envoie « FR » pour tout le monde (bug en cours de correction) ; ces vues arriveront avec la prochaine version de l'app."),
  ];
}

/** Les boutons de parcours : Général, Grossesse, puis une restriction par bouton (voir parcours.js). */
function boutonsParcours(s, relire) {
  const dispo = parcoursDisponibles(s.groupes, s.etapes, MINIMUM);
  if (!dispo.some((x) => x.id === choix.groupe)) choix.groupe = dispo[0]?.id ?? "chemin|general";
  const el = dispo.length
    ? menuChoix(dispo.map((x) => ({ id: x.id, libelle: x.libelle })), choix.groupe, (v) => { choix.groupe = v; rendu.calme = true; relire(); }, "Parcours de l'onboarding")
    : null;
  const [type, cle] = choix.groupe.split("|");
  return { type, cle, el: el && h("div", { class: "nd-filtres" }, el) };
}

const TON = { ok: "ton-ok", moyen: "ton-moyen", mauvais: "ton-mauvais", neutre: "" };

/** L'entonnoir d'un parcours : une barre par écran, dans l'ordre ; le taux de passage depuis l'écran d'avant en gros, coloré. */
function entonnoir(ecrans) {
  if (!ecrans.length) return null;
  return bloc(
    enTetePanneau("Où les gens abandonnent", h("span", { class: "accessoire-texte" }, "chaque barre = les personnes qui voient l'écran ; le pourcentage = celles qui sont passées de l'écran d'avant à celui-ci")),
    h("div", { class: "nd-graphe nd-gros" }, ecrans.map((e) => [
      h("span", { class: "nd-nom", title: ECRANS_OB[e.etape] ?? lisible(e.etape) }, ECRANS_OB[e.etape] ?? lisible(e.etape)),
      h("span", { class: `nd-piste ${TON[e.ton]}` }, h("i", { style: { "--part": e.part } })),
      h("span", { class: `nd-valeur ${TON[e.ton]}` }, h("b", null, e.passage == null ? "départ" : dec(100 * e.passage, 0) + " %"), h("small", null, `${nb(e.vus)} personnes`)),
    ])),
  );
}

function onboarding(s, g, relire) {
  const c = boutonsParcours(s, relire);
  const ecrans = ecransDuParcours(s.etapes, c.type, c.cle);
  const bref = enBref(ecrans);
  const a = g(c.type, c.cle);
  const etapes = s.etapes.filter((e) => e.type === c.type && e.cle === c.cle);
  const max = Math.max(0, ...etapes.map((e) => e.vus));
  const gardees = etapes.filter((e) => e.vus >= max * 0.05); // dans l'ordre du parcours, comme le serveur les donne
  const reponses = (pas) => {
    const l = s.reponses.filter((r) => r.type === c.type && r.cle === c.cle && r.pas === pas);
    return l.map((r) => [pas === "g_whom" ? POUR_QUI[r.reponse] ?? r.reponse : r.reponse, r.total ? r.n / r.total : 0, dec((100 * r.n) / (r.total || 1), 0) + " %", `${nb(r.n)} personnes`, r.total < MINIMUM]);
  };
  return [
    c.el,
    note(ecrans.length ? `Parcours « ${nomParcours(c.type, c.cle)} » : ses écrans dans l'ordre où la personne les voit.` : "Pas encore d'écran vu pour ce parcours."),
    // en bref : les 3 chiffres qui comptent
    cartes(
      ["Entrent dans ce parcours", nb(bref.entrent), a ? `${nb(a.installs)} installs dans le groupe` : null],
      ["Arrivent au dernier écran", bref.entrent ? dec((100 * bref.finissent) / bref.entrent, 0) + " %" : "0 %", `${nb(bref.finissent)} personnes`],
      ["Écran où le plus partent", bref.pire ? ECRANS_OB[bref.pire.etape] ?? lisible(bref.pire.etape) : "aucun", bref.pire ? `${dec(100 * bref.pire.chute, 0)} % ne passent pas` : "pas assez de données"],
    ),
    entonnoir(ecrans),
    table("Écran par écran (détail)", ["Écran", "L'ont vu", "S'arrêtent là", "Temps médian", "Ont passé", "Revenus en arrière"],
      gardees.map((e) => [ECRANS_OB[e.etape] ?? lisible(e.etape), barre(e.vus, max), e.arretes === 0 ? "aucun" : t(e.arretes, e.vus), e.secondes == null ? "" : duree(+e.secondes), e.passes === 0 ? "" : compte(e.passes), e.retours === 0 ? "" : compte(e.retours)]),
      "« s'arrêtent là » : dernier écran vu par une install qui n'a pas fini"),
    QUESTIONS.map(([pas, titre]) => barresH(titre, reponses(pas), "les huit réponses les plus données")),
  ];
}

const VERSIONS = [["maj", "Depuis la 2.2.10"], ["tout", "Toutes les versions"]];
const RELECTURE = 60000; // ms : la page des paywalls se relit seule tant qu'elle est ouverte
let minuteur;
const OFFRES = { mensuel: "Mensuel (3 jours gratuits)", annuel: "Annuel", famille: "Famille", moins50: "Annuel -50 %" };

// une case à comparer : `n` sur `base` ; `inverse` : plus c'est bas, mieux c'est
const part = (n, base, inverse = false) => ({ n, base, inverse });
const juge = (c) => (!c?.neutre && c?.base >= MINIMUM && c.n != null ? c.n / c.base : null);

/** Un tableau dont les parts s'animent et se colorent : par colonne, le meilleur en vert, le pire en rouge. */
function tableColoree(titre, colonnes, lignes, aide) {
  const couleurs = colonnes.map((_, i) => tons(lignes.map((l) => juge(l[i])), lignes.some((l) => l[i]?.inverse)));
  return table(titre, colonnes, lignes.map((l, rang) => l.map((c, i) => {
    if (c === null || typeof c !== "object") return c;
    const cle = `pw.${titre}.${l[0]}.${colonnes[i]}`;
    if ("nombre" in c) return tri(h("span", null, compteur(cle, c.nombre, nb)), c.nombre);
    if (c.n === null || !c.base) return t(c.n, c.base);
    if (c.n > c.base) return nb(c.n); // les stores voient des achats que l'app n'a pas vus partir
    const ton = couleurs[i][rang], peu = c.base < MINIMUM;
    return tri(h("span", { class: peu ? "pw-case nd-peu" : "pw-case", title: peu ? "Trop peu de données pour conclure" : null },
      h("span", { class: ton ? `ton-${ton}-texte` : null }, compteur(cle, Math.round((1000 * c.n) / c.base), (v) => dec(v / 10) + " %")),
      h("small", null, ` ${nb(c.n)}/${nb(c.base)}`), jauge(cle + ".jauge", c.n / c.base, ton)), (100 * c.n) / c.base);
  })), aide);
}

/** Les cartes dont le chiffre compte jusqu'à sa valeur : [titre, nombre, note]. */
function cartesAnimees(liste) {
  return grilleKpi(...liste.map(([titre, n, aide]) => {
    const carte = kpi({ titre, valeur: n, format: nb, note: aide });
    carte.querySelector(".valeur").replaceChildren(compteur("pw.carte." + titre, n, nb));
    return carte;
  }));
}

const ETAPES_PW = {
  page: { vus: "Voient la page", annuel: "Touchent la formule annuelle", mensuel: "Touchent la formule mensuelle", lance: "Lancent un achat", croix: "Touchent la croix", quitte: "Quittent la page sans acheter", gratuit: "Continuent en gratuit" },
  croix: { cadeau: "Cadeau affiché", offre: "Offre -50 % vue", lance: "Achat lancé", paye: "A payé" },
  app: { petit: "Petit cadeau affiché", touche: "L'ont touché", offre: "Offre -50 % vue", lance: "Achat lancé", paye: "A payé" },
  sortie: { cadeau: "Cadeau affiché", offre: "Offre -50 % vue", lance: "Achat lancé", paye: "A payé" },
};
const CHEMINS = [
  ["croix", "-50 % après la croix", "La personne touche la croix de la page des abonnements : un cadeau, puis l'offre -50 %, s'affichent."],
  ["app", "-50 % : le petit cadeau dans l'app", "Compte gratuit : après un moment dans l'app, un petit cadeau apparaît 10 minutes en bas à gauche du Scan et en haut de l'Accueil."],
  ["sortie", "-50 % : l'offre de sortie", "La personne ouvre la page « Zest Premium » (Réglages ou Mon compte) et la quitte sans acheter : un cadeau -50 % est proposé, une fois par lancement au plus."],
];
const PERTES = ["croix", "quitte", "gratuit"]; // sur la page, ces gestes éloignent de l'achat

/** Un bloc de barres animées : [{ cle, nom, n, base, ton, detail }]. */
function blocBarres(titre, aide, lignes, explication, suite) {
  const b = bloc(
    enTetePanneau(titre, h("span", { class: "accessoire-texte" }, aide)),
    explication && h("div", { class: "nd-conseil" }, explication),
    h("div", { class: "nd-graphe nd-gros" }, lignes.map((l) => [
      h("span", { class: "nd-nom", title: l.nom }, l.nom),
      jauge(l.cle + ".jauge", l.base ? l.n / l.base : 0, l.ton),
      h("span", { class: l.ton ? `nd-valeur ton-${l.ton}` : "nd-valeur" }, compteur(l.cle, l.n, nb), h("small", null, l.detail)),
    ])),
    suite && h("div", { class: "nd-conseil" }, suite),
  );
  b.classList.add("nd-bloc");
  return b;
}

/** Les gestes sur la page des abonnements, chacun en part de ceux qui la voient. */
function gestesPage(rangs) {
  const vus = rangs[0]?.n;
  if (!vus) return null;
  return blocBarres("Sur la page des abonnements", "en part de ceux qui voient la page (mesuré depuis la 2.2.10) ; vert : vers l'achat, rouge : s'en éloignent",
    rangs.map((x, i) => ({ cle: "pw.page." + x.etape, nom: ETAPES_PW.page[x.etape], n: x.n, base: vus,
      ton: !i ? null : PERTES.includes(x.etape) ? "mauvais" : "ok", detail: i ? dec((100 * x.n) / vus, 0) + " %" : "départ" })));
}

/** Ce que deviennent les achats lancés d'un chemin : payé, annulé, erreur ou sans suite. */
function suites(x) {
  if (!x) return null;
  const qui = (n, un, plusieurs) => `${nb(n)} ${n > 1 ? plusieurs : un}`;
  return "Après « Achat lancé » : " + [
    qui(x.paye, "a payé", "ont payé"),
    qui(x.annule, "a annulé (fenêtre de paiement fermée)", "ont annulé (fenêtre de paiement fermée)"),
    x.erreur ? qui(x.erreur, "a eu une erreur", "ont eu une erreur") : null,
    `${nb(x.sans_suite)} sans suite (l'app n'a plus rien envoyé)`,
  ].filter(Boolean).join(" · ");
}

/** Un chemin vers le -50 % : une barre par étape, la plus grosse perte en rouge. */
function chemin(id, titre, rangs, explication, suite) {
  const depart = rangs[0]?.n;
  if (!depart) return null;
  const passages = rangs.map((x, i) => (i && rangs[i - 1].n ? x.n / rangs[i - 1].n : null));
  const couleurs = tons(passages);
  return blocBarres(titre, "le pourcentage = ceux passés de l'étape d'avant à celle-ci ; vert le mieux, rouge la plus grosse perte",
    rangs.map((x, i) => ({ cle: `pw.${id}.${x.etape}`, nom: ETAPES_PW[id][x.etape], n: x.n, base: depart, ton: couleurs[i],
      detail: passages[i] == null ? "départ" : dec(100 * passages[i], 0) + " %" })), explication, suites(suite));
}

// Le test de la semaine : deux réglages tirés au sort par appareil (`pw_access`, `pw_price`), lus un par un sur tout le monde
const TESTS = [
  ["acces", "Accès : freemium contre hard paywall", [["freemium", "Freemium (accès gratuit)"], ["hard", "Hard paywall"]]],
  ["prix", "Prix annuel : 79,99 € contre 59,99 €", [["p7999", "79,99 € par an"], ["p5999", "59,99 € par an"]]],
];

/** Le gagnant du réglage : le revenu par install à 14 jours, sinon à 7 jours, sinon trop tôt. */
function gagnant(a, b) {
  for (const [base, rev, jours] of [["base14", "rev14", 14], ["base7", "rev7", 7]]) {
    if (a[base] >= MINIMUM && b[base] >= MINIMUM) {
      const [ra, rb] = [a[rev] / a[base], b[rev] / b[base]];
      return ra === rb ? null : { vainqueur: ra > rb ? a : b, perdant: ra > rb ? b : a, jours, ecart: Math.max(ra, rb) - Math.min(ra, rb) };
    }
  }
  return null;
}

function testSemaine(s) {
  const lignes = s.test_semaine ?? [];
  if (!lignes.length) return note("Test de la semaine : il n'a pas encore démarré, l'app n'envoie pas encore les deux réglages (accès et prix annuel).");
  const dans = (reglage, valeur) => lignes.find((x) => x.reglage === reglage && x.valeur === valeur);
  const gris = (peu) => (peu ? "pw-case nd-peu" : "pw-case");
  const taux = (n, base) => (base ? tri(h("span", { class: gris(base < MINIMUM), title: base < MINIMUM ? "Trop peu de données pour conclure" : null },
    dec((100 * n) / base) + " %", h("small", null, ` ${nb(n)}/${nb(base)}`)), (100 * n) / base) : "");
  const revenu = (euros_, base, gagne) => (base ? tri(h("span", { class: gris(base < MINIMUM), title: base < MINIMUM ? "Trop peu d'installs assez anciens pour conclure" : `${nb(base)} installs assez anciens` },
    h("span", { class: gagne ? "ton-ok-texte" : null }, dec(euros_ / base) + " €"), h("small", null, ` sur ${nb(base)}`)), euros_ / base) : h("span", { class: "pw-case nd-peu", title: "Aucun install assez ancien" }, "pas encore"));
  const phrases = [];
  const blocs = TESTS.map(([reglage, titre, valeurs]) => {
    const [a, b] = valeurs.map(([v]) => dans(reglage, v));
    const verdict = a && b ? gagnant(a, b) : null;
    if (verdict) {
      const nomDe = (x) => valeurs.find(([v]) => v === x.valeur)[1];
      phrases.push(`${titre.split(" : ")[0]} : « ${nomDe(verdict.vainqueur)} » gagne pour l'instant, ${dec(verdict.ecart)} € de plus par install à ${verdict.jours} jours.`);
    } else phrases.push(`${titre.split(" : ")[0]} : trop tôt pour dire qui gagne.`);
    return table(titre, ["Groupe", "Installs", "Paywall vu", "Essais", "Payés", "Revenu par install à 7 jours", "à 14 jours"],
      valeurs.map(([v, libelle]) => {
        const x = dans(reglage, v);
        const gagne = verdict?.vainqueur === x;
        if (!x) return [libelle, "0", "", "", "", "", ""];
        return [h("span", { class: gagne ? "ton-ok-texte" : null }, libelle), nb(x.installs), taux(x.vus, x.installs), taux(x.essais, x.installs), taux(x.payes, x.installs),
          revenu(x.rev7, x.base7, gagne && verdict.jours === 7), revenu(x.rev14, x.base14, gagne && verdict.jours === 14)];
      }),
      "essais et payés : achats des stores rattachés à l'appareil ; revenu : ce que chaque install a payé dans ses 7 puis 14 jours, seulement sur les installs assez anciens");
  });
  return [note(h("span", null, h("strong", null, "Test de la semaine. "), phrases.join(" "))), ...blocs];
}

function paywalls(s, g, relire) {
  const maj = choix.versions === "maj";
  const boutons = h("div", { class: "nd-filtres" }, segmente(VERSIONS.map(([id, libelle]) => ({ id, libelle })), choix.versions, (v) => { choix.versions = v; rendu.calme = true; relire(); }));
  // hors page (index de la palette), pas de relecture : `relire` est nul
  if (relire) {
    clearTimeout(minuteur);
    minuteur = setTimeout(() => { if (boutons.isConnected) { rendu.calme = true; relire(); } }, RELECTURE);
  }
  const total = maj ? g("maj", "") : g("tous", "");
  if (maj && !total) return [boutons, note("Pas encore de chiffres depuis la 2.2.10 : ils arrivent au prochain calcul du serveur.")];
  const variantes = ["freemium", "hard"].map((c) => g(maj ? "paywall_maj" : "paywall", c)).filter(Boolean);
  const ligne = (x, n) => [n, { nombre: x.installs }, { ...part(x.paywall, x.installs), neutre: true }, part(x.lances, x.paywall), part(x.annules, x.lances, true), part(x.essais, x.paywall), part(x.essais_resilies, x.essais, true), x.essais_finis ? part(x.essais_payes, x.essais_finis) : "essais en cours", part(x.payants, x.paywall)];
  const colonnes = ["Variante", "Installs", "Paywall vu", "Achat lancé", "Annulé", "En essai", "Essai résilié", "Essai fini puis payé", "A payé"];
  const classees = variantes.filter((x) => x.paywall >= A_CLASSER && x.essais != null).sort((a, b) => b.essais / b.paywall - a.essais / a.paywall);
  // 2.2.10 : deux tests croisés = 4 paywalls (design DA1/DA2 × accès gratuit ou non)
  const NOMS4 = { "freemium|da1": "Design 1 « Choisis ton plan », avec accès gratuit", "freemium|da2": "Design 2 « personnalisé », avec accès gratuit",
    "hard|da1": "Design 1 « Choisis ton plan », hard paywall", "hard|da2": "Design 2 « personnalisé », hard paywall" };
  const quatre = Object.keys(NOMS4).map((c) => g("paywall4", c)).filter(Boolean);
  const designs = [["da1", "Design 1 « Choisis ton plan »"], ["da2", "Design 2 « personnalisé selon les restrictions »"]].map(([c, n]) => [g("design", c), n]).filter(([x]) => x);
  const offres = (s.offres_paywall ?? []).filter((x) => x.v === choix.versions);
  const rangs = (id) => (s.parcours_paywall ?? []).filter((x) => x.v === choix.versions && x.parcours === id);
  const meilleures = classees.length > 1 ? cartes(["Met le plus en essai", nom("paywall", classees[0].cle), dec((100 * classees[0].essais) / classees[0].paywall) + " % des vus"], ["Met le moins en essai", nom("paywall", classees.at(-1).cle), dec((100 * classees.at(-1).essais) / classees.at(-1).paywall) + " % des vus"]) : null;
  meilleures?.querySelectorAll(".valeur").forEach((v, i) => v.classList.add(i ? "ton-mauvais-texte" : "ton-ok-texte"));
  return [
    boutons,
    testSemaine(s),
    maj ? note("Seulement les installs dont la première version est la 2.2.10 ou plus (arrivée le 7 déc.). Peu de recul : attendre quelques centaines de vues par paywall avant de conclure.") : null,
    total ? cartesAnimees([["Installs", total.installs], ["Paywall vu", total.paywall, `${dec((100 * total.paywall) / total.installs)} % des installs`],
      ["Achat lancé", total.lances, `${dec((100 * total.lances) / (total.paywall || 1))} % des vus`], ["Achat réussi dans l'app", total.achats, `${dec((100 * total.achats) / (total.paywall || 1))} % des vus`]]) : null,
    tableColoree("Chaque offre", ["Offre", "Achat lancé", "Annulé", "Essais (RevenueCat)", "Payés (RevenueCat)"],
      offres.map((x) => {
        const rc = (s.revenuecat_paywall ?? []).find((r) => r.v === choix.versions && r.offre === x.offre);
        return [OFFRES[x.offre] ?? x.offre, { nombre: x.lances }, part(x.annules, x.lances, true),
          x.offre === "mensuel" ? { nombre: rc?.essais ?? x.essais } : "pas d'essai", { nombre: rc?.payants ?? x.payants }];
      }),
      "lancé et annulé : vus par l'app (annulé = fenêtre de paiement Apple ou Google fermée sans payer) ; essais et payés : les chiffres de RevenueCat, tous les achats de la période même sans compte"),
    gestesPage(rangs("page")),
    CHEMINS.map(([id, titre, explication]) => chemin(id, titre, rangs(id), explication,
      (s.suites_paywall ?? []).find((x) => x.v === choix.versions && x.parcours === id))),
    quatre.length ? tableColoree("Les 4 paywalls de la 2.2.10", ["Paywall", ...colonnes.slice(1)], quatre.map((x) => ligne(x, NOMS4[x.cle])), "installs de la 2.2.10 qui ont vu un des deux designs ; accès gratuit = freemium") : null,
    designs.length ? tableColoree("Par design de paywall", ["Design", ...colonnes.slice(1)], designs.map(([x, n]) => ligne(x, n))) : null,
    tableColoree("Accès gratuit ou hard paywall", colonnes, variantes.map((x) => ligne(x, nom("paywall", x.cle))), "chaque case en part de la colonne d'avant utile : vus pour les essais et les payants"),
    meilleures,
    tableColoree("D'où le paywall s'ouvre", ["Source", "L'ont vu", "Ont réussi un achat ensuite"],
      ((maj ? s.sources_maj : s.sources) ?? []).map((x) => [SOURCES[x.source] ?? x.source, { nombre: x.vus }, part(x.achats, x.vus)]), "une personne peut compter dans plusieurs sources"),
    note("Essais et payants : abonnements vus par les stores, rattachés à l'install par le compte ou par l'heure de l'achat. Environ un abonnement sur six ne se rattache à aucune install : ces taux sont un plancher."),
  ];
}

const USAGES = [
  ["Installs", (x) => nb(x.installs)], ["Jours actifs (moyenne)", (x) => dec(+x.jours, 2)], ["Temps dans l'app (médiane)", (x) => dec(+x.minutes_med) + " min"],
  ["Scans par install (moyenne)", (x) => dec(+x.scans_moy, 2)], ["Ont scanné à la 1re visite", (x) => t(x.scan_1re, x.installs)], ["Retour J1", (x) => (x.base_j1 ? t(x.j1, x.base_j1) : "")],
  ["Retour J7", (x) => (x.base_j7 ? t(x.j7, x.base_j7) : "")], ["Ont ouvert les recettes", (x) => t(x.f_recettes, x.installs)], ["Ont ouvert les courses", (x) => t(x.f_courses, x.installs)],
  ["Ont ouvert les restaurants", (x) => t(x.f_restaurants, x.installs)], ["Ont ouvert le profil", (x) => t(x.f_profil, x.installs)], ["Ont ouvert une recette", (x) => t(x.a_recette, x.installs)],
  ["Ont enregistré un produit", (x) => t(x.a_liste, x.installs)],
];

function dansLapp(s, g) {
  const compare = (titre, paires, aide) => {
    const l = paires.map(([type, cle]) => g(type, cle)).filter(Boolean);
    return l.length < 2 ? null : table(titre, ["", ...l.map((x) => nom(x.type, x.cle))], USAGES.map(([libelle, v]) => [libelle, ...l.map(v)]), aide);
  };
  const a = g("tous", "");
  const parts = (titre, cases) => barresH(titre, cases.filter(([, n]) => n > 0).map(([libelle, n]) => [libelle, n / a.installs, dec((100 * n) / a.installs) + " %", nb(n), false]), "part des installs");
  return [
    a ? parts("Scans avant de quitter l'app la première fois", [["Aucun scan", a.s0], ["1 scan", a.s1], ["2 ou 3 scans", a.s23], ["4 scans et plus", a.s4]]) : null,
    a ? parts("Jours où ils sont revenus", [["Un seul jour", a.d1], ["2 ou 3 jours", a.d23], ["4 à 7 jours", a.d47], ["8 jours et plus", a.d8]]) : null,
    compare("Gratuits contre abonnés", [["offre", "gratuit"], ["offre", "abonne"]], "abonné : essai ou paiement vu, ou achat réussi dans l'app"),
    compare("Classement contre les autres", [["classement", "inscrit"], ["classement", "non_inscrit"]], "ceux qui s'inscrivent sont déjà plus engagés : ce n'est pas la preuve que le classement les retient"),
    compare("iPhone contre Android", [["store", "ios"], ["store", "android"]]),
  ];
}

function restrictions(s) {
  const l = s.groupes.filter((x) => x.type === "restriction");
  const classees = l.filter((x) => x.installs >= A_CLASSER && x.essais != null && x.cle !== "aucune").sort((a, b) => b.essais / b.installs - a.essais / a.installs);
  const dit = (x) => `${dec((100 * x.essais) / x.installs)} % d'essais sur ${nb(x.installs)} installs`;
  return [
    classees.length > 1 ? cartes(["Convertit le mieux", nom("restriction", classees[0].cle), dit(classees[0])], ["Convertit le moins", nom("restriction", classees.at(-1).cle), dit(classees.at(-1))]) : null,
    table("Restriction par restriction", ["Restriction", "Installs", "Onboarding fini", "Paywall vu", "En essai", "A payé", "Retour J1", "Temps médian"],
      l.filter((x) => x.installs >= MINIMUM).map((x) => [nom(x.type, x.cle), nb(x.installs), t(x.ob_fini, x.installs), t(x.paywall, x.installs), t(x.essais, x.installs), t(x.payants, x.installs), x.base_j1 ? t(x.j1, x.base_j1) : "", dec(+x.minutes_med) + " min"]),
      `groupes d'au moins ${MINIMUM} installs ; une personne compte dans chacune de ses restrictions`),
    note(`Données de santé : un groupe de moins de 5 personnes n'apparaît pas, et toute case de 1 à 4 est masquée. Le classement mieux / moins bien demande au moins ${A_CLASSER} installs.`),
  ];
}

const MANQUE = [
  ["Pays réel à l'install", "app_events.country vaut « FR » pour tout le monde : corriger la détection (pays du store ou de l'appareil)"],
  ["Achat rattaché à un des 4 paywalls", "purchase_started, purchase_cancelled, purchase_completed : ajouter paywall_variant (freemium ou hard), paywall_design (da1 ou da2) et paywall_source"],
  ["Réponses aux écrans à choix multiples « Fini les doutes »", "onboarding_answered (g_noMore, g_no_more) : envoyer le libellé choisi, pas seulement son numéro"],
  ["Choix « Autre »", "aucun écran n'envoie de valeur « autre » : l'ajouter à onboarding_answered (la valeur « autre » seulement, jamais le texte saisi)"],
  ["Écran passé ou fermé", "onboarding_tap element=skip n'existe que sur quelques écrans : l'envoyer partout où « Passer » existe"],
  ["Abonnement relié à l'install", "poser l'identifiant RevenueCat sur les événements de l'app (rc_app_user_id) pour rattacher tous les essais et paiements"],
  ["Classement consulté", "engagement_leaderboard_viewed : à vérifier dans la prochaine version, aucun envoi sur les 7 derniers jours"],
];

const RENDUS = { global: globale, pays, onboarding, paywalls, app: dansLapp, restrictions,
  manque: () => [table("Ce qui n'est pas encore mesuré", ["Question sans réponse", "Ce qu'il faut ajouter à l'app (nouvelle version)"], MANQUE)] };

/** La page Segments. `relire` la redessine après un choix. */
export async function segments(ctx, relire) {
  // ctx.section : celle d'une donnée ouverte par la palette (gardée), ou celle d'un rendu hors page pour son index (sans rien garder)
  if (ctx.section && !ctx.indexation && SECTIONS.some(([id]) => id === ctx.section)) choix.section = ctx.section;
  const section = ctx.indexation ? ctx.section : choix.section;
  if (ctx.indexation) relire = null;
  const s = await ctx.appeler("segments", { business: ctx.business });
  const sections = segmente(SECTIONS.map(([id, libelle]) => ({ id, libelle })), section, (v) => { choix.section = v; rendu.calme = true; relire(); });
  if (!s?.groupes) return [h("div", { class: "nd-filtres" }, sections), note("Les segments ne sont pas encore calculés sur le serveur.")];
  const g = (type, cle) => s.groupes.find((x) => x.type === type && x.cle === cle);
  const heure = new Date(s.calcule).toLocaleString("fr-FR", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" });
  // les montants : 30 jours comme les installs ; par pays 7 jours, les seuls dont le pays est enregistré en entier
  const net = ["global", "pays"].includes(section) ? await tableauArgent(ctx, section === "pays" ? "semaine" : "mois") : [];
  return [
    h("div", { class: "nd-filtres" }, sections),
    note(`Installs des 30 derniers jours (mesure depuis le 25 nov., jours entiers à partir du 26), appareils de l'équipe retirés. Recalculé toutes les 30 minutes sur le serveur, même ordinateur du propriétaire éteint ; dernier calcul le ${heure}.`),
    net,
    RENDUS[section](s, g, relire),
  ].flat(Infinity).filter(Boolean);
}
