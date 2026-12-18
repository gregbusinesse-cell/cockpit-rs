// « New data » : ce que l'app mesure dans Supabase, lu dans les cumuls (commande `new_data`). Une vue par pays
// (Global, France, États-Unis...), huit sections, des croisements, un filtre période et plateforme. Jamais de bloc vide : ce qui n'a pas de chiffre n'est pas affiché.

import { h, kpi, grilleKpi, bloc, enTetePanneau, segmente, courbe, legende, rendu } from "../../composants.js";
import { table, tableArbre, tri } from "./tableau.js";
import { tonPassage } from "./parcours.js";
import { nomPays, boutonsPays } from "./pays.js";
import { brefNouveau } from "../en_bref.js";
import { menuChoix } from "../app/outils.js";
import { enBref } from "../../composants.js";

// les tableaux (colonnes triables, lignes dépliables) vivent dans tableau.js ; les écrans de Data les prennent ici
export { table, tableArbre, tri };

// en dessous, un taux est grisé et marqué « peu de données »
export const MINIMUM = 30;
const choix = { pays: null, plateforme: null, jours: 28, section: "onboarding", croisement: "source" };

// les pays déjà vus dans les chiffres : le filtre garde tous ses boutons même quand un seul pays est choisi
const paysVus = new Set();
const PERIODES = [[1, "Aujourd'hui"], [7, "7 j"], [28, "28 j"], [90, "90 j"]];
const PLATEFORMES = [[null, "Toutes"], ["ios", "iOS"], ["android", "Android"]];
export const SECTIONS = [["direct", "En direct"], ["onboarding", "Onboarding"], ["paywall", "Paywall"], ["app", "App"], ["bugs", "Bugs et frictions"], ["notifs", "Notifications"], ["abos", "Rétention et abonnements"], ["remboursements", "Remboursements"], ["courrier", "Mails à l'équipe"]];

// ───────── formats ─────────
export const nb = (v) => Math.round(v ?? 0).toLocaleString("fr-FR");
export const dec = (v, d = 1) => (v ?? 0).toLocaleString("fr-FR", { maximumFractionDigits: d, minimumFractionDigits: d });
export const euros = (v, d = 0) => dec(v, d) + " €";
export const duree = (s) => (s == null ? "" : s < 90 ? nb(s) + " s" : s < 5400 ? dec(s / 60) + " min" : dec(s / 3600) + " h");
export const lisible = (s) => {
  const t = String(s ?? "").replace(/^[gz]_/, "").replace(/_/g, " ").replace(/([a-zé])([A-Z])/g, "$1 $2").toLowerCase();
  return t.charAt(0).toUpperCase() + t.slice(1);
};

/** « 12,3 % (45 sur 366) », grisé quand la base est trop petite ; rien sans base. */
function taux(n, base) {
  if (!base) return "";
  const peu = base < MINIMUM;
  return tri(h("span", { class: peu ? "nd-peu" : null, title: peu ? "Trop peu de données pour conclure" : null },
    h("b", null, dec((100 * n) / base) + " %"), h("small", null, ` ${nb(n)}/${nb(base)}${peu ? " · peu de données" : ""}`)), (100 * n) / base);
}

/** Colore une case (vert, orange, rouge) ; « neutre » la laisse telle quelle. */
function teinter(el, ton) {
  if (el && ton !== "neutre") el.classList.add(`ton-${ton}-texte`);
  return el;
}

/** Une barre proportionnelle derrière un nombre. */
export const barre = (n, max) => h("span", { class: "nd-barre", style: { "--part": max ? n / max : 0 } }, h("i"), h("b", null, nb(n)));

export function cartes(...liste) {
  const l = liste.filter(Boolean);
  return l.length ? grilleKpi(...l.map((c, i) => kpi({ titre: c[0], valeur: 1, format: () => c[1], note: c[2], cle: "nd." + c[0] + i }))) : null;
}

export const note = (texte) => h("div", { class: "nd-note" }, texte);

// ───────── lecture du tableau ─────────
function lire(t) {
  const jours = (mesure) => t.jours.filter((j) => j[0] === mesure).map(([, cle, sous, n, appareils, somme]) => ({ cle, sous, n, appareils, somme }));
  const seg = new Map();
  for (const [cle, sous, n, somme] of t.segments) {
    if (!seg.has(cle)) seg.set(cle, {});
    seg.get(cle)[sous] = { n, somme };
  }
  const v = (cle, sous) => seg.get(cle)?.[sous]?.n ?? 0;
  const groupe = (prefixe) => [...seg.keys()].filter((k) => k.startsWith(prefixe + ":")).sort((a, b) => v(b, "installs") - v(a, "installs"));
  return { jours, seg, v, groupe };
}

/** Regroupe des lignes { cle } en sommant n, appareils et somme, les plus gros d'abord. */
function grouper(lignes, par = (l) => l.cle) {
  const m = new Map();
  for (const l of lignes) {
    const k = par(l);
    const c = m.get(k) ?? { cle: k, n: 0, appareils: 0, somme: 0 };
    c.n += l.n; c.appareils += l.appareils; c.somme += +l.somme || 0;
    m.set(k, c);
  }
  return [...m.values()].sort((a, b) => b.n - a.n);
}

const VARIANTES = { freemium: "Freemium", hard: "Paywall bloquant", inconnue: "Variante inconnue" };
const CHEMINS = { general: "Chemin général", grossesse: "Chemin grossesse", avant_choix: "Arrêté avant le choix du chemin" };
const lisibleLibre = (v) => v.charAt(0).toUpperCase() + v.slice(1);
const nomSegment = (k) => {
  const [g, ...r] = k.split(":");
  const v = r.join(":");
  if (g === "source") return v === "skipped" ? "Question passée" : lisibleLibre(v);
  if (g === "lien") return v;
  if (g === "plateforme") return v === "ios" ? "iOS" : v === "android" ? "Android" : v;
  if (g === "pourqui") return { me: "Pour soi", family: "Pour la famille", child: "Pour un enfant", relative: "Pour un proche" }[v] ?? v;
  if (g === "croise") { const [a, b] = v.split("|"); return `${VARIANTES[a] ?? a} · ${b === "ios" ? "iOS" : "Android"}`; }
  return g === "variante" ? VARIANTES[v] ?? v : g === "chemin" ? CHEMINS[v] ?? v : g === "version" ? "Version " + v : lisible(v);
};

function tableSegments(d, titre, groupe, limite = 25) {
  const lignes = d.groupe(groupe).slice(0, limite).map((k) => {
    const i = d.v(k, "installs");
    return [nomSegment(k), nb(i), taux(d.v(k, "onboarding_fini"), i), taux(d.v(k, "paywall_vu"), i), taux(d.v(k, "essai"), i), taux(d.v(k, "payant"), i)];
  });
  return table(titre, ["", "Installs", "Onboarding fini", "Paywall vu", "Essai", "A payé"], lignes);
}

/** Le meilleur et le moins bon groupe pour l'essai, parmi ceux qui ont assez d'installs. */
function palmares(d, groupe) {
  const l = d.groupe(groupe).filter((k) => d.v(k, "installs") >= MINIMUM)
    .map((k) => ({ k, t: d.v(k, "essai") / d.v(k, "installs") })).sort((a, b) => b.t - a.t);
  if (l.length < 2) return null;
  const dit = (x) => `${nomSegment(x.k)} (${dec(100 * x.t)} % d'essais sur ${nb(d.v(x.k, "installs"))} installs)`;
  return [["Convertit le mieux", dit(l[0])], ["Convertit le moins", dit(l[l.length - 1])]];
}

// ───────── graphiques ─────────
const part = (n, base) => (base ? dec((100 * n) / base) + " %" : "");

/** Des barres horizontales : [nom, part de 0 à 1, valeur écrite, détail, trop peu]. Null sans barre. */
export function barresH(titre, lignes, note_) {
  if (!lignes.length) return null;
  const max = Math.max(...lignes.map((l) => l[1]), 1e-9);
  const b = bloc(
    enTetePanneau(titre, note_ && h("span", { class: "accessoire-texte" }, note_)),
    h("div", { class: "nd-graphe nd-gros" }, lignes.map(([nom, v, valeur, detail, peu]) => [
      h("span", { class: "nd-nom", title: nom }, nom),
      h("span", { class: peu ? "nd-piste peu" : "nd-piste" }, h("i", { style: { "--part": v / max } })),
      h("span", { class: peu ? "nd-valeur peu" : "nd-valeur" }, h("b", null, valeur), h("small", null, detail + (peu ? " · trop peu de données" : ""))),
    ])),
  );
  b.classList.add("nd-bloc");
  return b;
}

/** Des courbes jour par jour tirées des cumuls ; series : [[clé, nom, couleur]]. */
function courbes(titre, t, series) {
  const jours = [...new Set(t.courbes.map((c) => c[0]))].sort();
  const lues = series.map(([cle, nom, couleur]) => ({ nom, couleur, valeurs: jours.map((j) => t.courbes.find((c) => c[0] === j && c[1] === cle)?.[2] ?? 0) }))
    .filter((x) => x.valeurs.some((v) => v > 0));
  if (jours.length < 2 || !lues.length) return null;
  const etiquettes = jours.map((j) => new Date(j + "T12:00").toLocaleDateString("fr-FR", { day: "numeric", month: "short" }));
  return bloc(
    enTetePanneau(titre, legende(lues.map((x) => ({ nom: x.nom, couleur: x.couleur })))),
    courbe({ series: lues, etiquettes, format: nb, hauteur: "var(--t-graphique-haut)" }),
    h("div", { class: "nd-axe" }, h("span", null, etiquettes[0]), h("span", null, "le dernier jour est en cours"), h("span", null, etiquettes[etiquettes.length - 1])),
  );
}

const CROISEMENTS = [["source", "Source"], ["restriction", "Restriction"], ["chemin", "Chemin"], ["plateforme", "Plateforme"], ["version", "Version"], ["pourqui", "Pour qui"], ["lien", "Lien suivi"]];
const MESURES = { onboarding: ["onboarding_fini", "Onboarding fini"], paywall: ["achat_lance", "Achat lancé"] };

/** Un même croisement en graphique et en tableau : qui convertit le mieux, en pourcentages et en nombres. */
function croisement(d, relire) {
  const choisir = segmente(CROISEMENTS.map(([id, libelle]) => ({ id, libelle })), choix.croisement, (v) => { choix.croisement = v; rendu.calme = true; relire(); });
  const cles = d.groupe(choix.croisement).slice(0, 30);
  const nom = CROISEMENTS.find((c) => c[0] === choix.croisement)[1].toLowerCase();
  const graphe = (indicateur, titre) => barresH(`${titre} par ${nom}`, cles
    .map((k) => ({ k, i: d.v(k, "installs"), n: d.v(k, indicateur) })).filter((x) => x.i)
    .sort((a, b) => (b.i >= MINIMUM) - (a.i >= MINIMUM) || b.n / b.i - a.n / a.i).slice(0, 14)
    .map((x) => [nomSegment(x.k), x.n / x.i, part(x.n, x.i), `${nb(x.n)} sur ${nb(x.i)}`, x.i < MINIMUM]), "en % des installs du groupe");
  const tout = table(`Tout le détail par ${nom}`, ["", "Installs", "Onboarding fini", "Paywall vu", "Achat lancé", "Achat annulé", "Essai", "A payé"],
    cles.map((k) => {
      const i = d.v(k, "installs");
      return [nomSegment(k), nb(i), ...["onboarding_fini", "paywall_vu", "achat_lance", "achat_annule", "essai", "payant"].map((m) => taux(d.v(k, m), i))];
    }));
  return [
    h("div", { class: "nd-titre" }, h("b", null, "Croiser par"), choisir),
    cles.length ? [graphe("essai", "Essais"), graphe(MESURES[choix.section]?.[0] ?? "achat_lance", MESURES[choix.section]?.[1] ?? "Achat lancé"), tout]
      : tropPeu(`Aucune install avec ce critère sur la période (${nom}).`),
    choix.croisement === "restriction" && cles.length ? note("Restrictions : totaux seulement, toute case de moins de 5 personnes est masquée (données de santé). Une personne compte dans chacune de ses restrictions.") : null,
  ];
}

const tropPeu = (texte) => h("div", { class: "nd-peu-bloc" }, h("b", null, "Trop peu de données"), h("span", null, texte));

// ───────── pays réel des stores ─────────
const nomDuPays = (code) => (code === "??" ? "Pays non transmis" : nomPays(code));

/** Ce que les stores savent, pays par pays : le seul pays sûr aujourd'hui. */
function parPaysStores(t, vue) {
  const lignes = t.stores ?? [];
  const tout = lignes.reduce((a, x) => a + (+x.usd || 0), 0);
  const eur = (u) => (vue.tauxEur ? euros(u * vue.tauxEur) : nb(u) + " $");
  const ordre = (x) => { const i = ["FR", "US", "BE", "CH"].indexOf(x.pays); return i < 0 ? 9 : i; };
  return table("Par pays du store", ["Pays", "Essais", "Essais résiliés", "Paiements", "Encaissé brut", "Part du brut", "Remboursés"],
    lignes.slice().sort((a, b) => ordre(a) - ordre(b)).map((x) => [nomDuPays(x.pays), nb(x.essais), x.essais ? taux(x.essais_resilies, x.essais) : "", nb(x.paiements), eur(+x.usd), tout ? part(+x.usd, tout) : "", nb(x.remboursements)]),
    "comptes des stores, brut ; pays enregistré depuis le 27 nov. à midi (jours entiers à partir du 28) ; le net est dans Data, Argent");
}

// ───────── remboursements et courrier ─────────
const DELAIS_R = ["Moins d'1 h", "1 h à 24 h", "2e jour", "3e jour", "4e au 7e jour", "Après 7 jours"];
const RAISONS_R = { UNSUBSCRIBE: "Désabonnement volontaire", BILLING_ERROR: "Paiement refusé", CUSTOMER_SUPPORT: "Remboursé par le support", NON_PRECISEE: "Raison non précisée", PRICE_INCREASE: "Hausse de prix", DEVELOPER_INITIATED: "À notre initiative" };
const CATS = [["remboursement", "Remboursements"], ["resiliation", "Résiliations"], ["expiration", "Expirations"], ["paiement_refuse", "Paiements refusés"]];
const NOM_DIM = { store: (v) => (v === "APP_STORE" ? "App Store" : v === "PLAY_STORE" ? "Play Store" : v), pays: nomDuPays, offre: (v) => v, raison: (v) => RAISONS_R[v] ?? v, periode: (v) => (v === "essai" ? "Pendant l'essai" : "Abonnement payant"), delai: (v) => DELAIS_R[+v] };

function remboursements(t, d, vue) {
  const r = t.remboursements;
  if (!r) return [tropPeu("Les remboursements ne sont pas encore calculés.")];
  const eur = (u) => (vue.tauxEur ? euros(u * vue.tauxEur, 2) : dec(u, 2) + " $");
  const de = (cat, dim, cle) => r.lignes.find((l) => l[0] === cat && l[1] === dim && l[2] === cle);
  const n = (cat) => de(cat, "tous", "tous")?.[3] ?? 0;
  const montant = de("remboursement", "tous", "tous")?.[4] ?? 0;
  const parDim = (titre, dim) => {
    const cles = [...new Set(r.lignes.filter((l) => l[1] === dim).map((l) => l[2]))];
    cles.sort((a, b) => (dim === "delai" ? +a - +b : CATS.reduce((s2, c) => s2 + (de(c[0], dim, b)?.[3] ?? 0) - (de(c[0], dim, a)?.[3] ?? 0), 0)));
    return table(titre, ["", ...CATS.map((c) => c[1]), "Montant remboursé"], cles.map((k) => [NOM_DIM[dim](k),
      ...CATS.map(([c]) => { const x = de(c, dim, k)?.[3] ?? 0; return x ? taux(x, n(c)) : "0"; }),
      de("remboursement", dim, k) ? eur(+de("remboursement", dim, k)[4]) : ""]), "% de chaque colonne, puis nombres");
  };
  return [
    cartes(
      ["Remboursements", nb(n("remboursement")), r.paiements ? `${part(n("remboursement"), r.paiements)} des ${nb(r.paiements)} paiements` : "aucun paiement sur la période"],
      ["Montant remboursé", eur(+montant), +r.encaisse_usd ? `${part(+montant, +r.encaisse_usd)} de l'encaissé de la période` : null],
      vue.revenuecat?.remboursements != null && ["Taux RevenueCat", dec(vue.revenuecat.remboursements) + " %", "3 derniers mois, tous pays"],
      ["Résiliations", nb(n("resiliation")), r.abonnements ? `${nb(r.abonnements)} abonnements commencés sur la période` : null],
      ["Expirations", nb(n("expiration")), "accès terminés"],
      ["Paiements refusés", nb(n("paiement_refuse")), "problème de carte ou de store"],
    ),
    CATS.map(([c, nom]) => barresH(`${nom} : délai après ${c === "remboursement" ? "l'achat" : "le début de l'abonnement"}`,
      DELAIS_R.map((libelle, i) => ({ libelle, x: de(c, "delai", String(i))?.[3] ?? 0 })).filter((x) => x.x)
        .map((x) => [x.libelle, x.x / n(c), part(x.x, n(c)), nb(x.x), n(c) < MINIMUM]))),
    parDim("Par raison", "raison"), parDim("Par store", "store"), parDim("Par pays réel", "pays"), parDim("Par offre", "offre"), parDim("Essai ou payant", "periode"),
    note(`Source : événements des stores reçus par RevenueCat, gardés depuis le ${new Date(r.depuis).toLocaleDateString("fr-FR")} ; les remboursements d'avant n'y sont pas. ` +
      (r.demandes_apple ? `${nb(r.demandes_apple)} demandes de remboursement Apple reçues.` : "Les demandes de remboursement en cours chez Apple (CONSUMPTION_REQUEST) ne sont lisibles nulle part aujourd'hui : aucune n'est enregistrée. Il faudrait recevoir les notifications serveur d'Apple (App Store Server Notifications V2).")),
  ];
}

const SOURCES_MAIL = { reports: "Signalements", product_submissions: "Produits soumis", recipe_reports: "Signalements de recettes", health_pro_requests: "Demandes de pros de santé", engagement_prize_claims: "Réclamations de gains", restaurant_photo_submissions: "Photos de restaurants", recipe_share_submissions: "Recettes proposées" };

function courrier(t) {
  const c = t.courrier;
  if (!c?.jours?.length) return [tropPeu("Aucune demande de l'app envoyée à l'équipe sur la période.")];
  const jours = [];
  for (let x = new Date(c.jours[0][0] + "T12:00"); x <= new Date(); x.setDate(x.getDate() + 1)) jours.push(x.toISOString().slice(0, 10));
  const duJour = (j, source) => c.jours.filter((l) => l[0] === j && (!source || l[1] === source)).reduce((a, l) => a + l[2], 0);
  const total = c.jours.reduce((a, l) => a + l[2], 0);
  const etiquettes = jours.map((j) => new Date(j + "T12:00").toLocaleDateString("fr-FR", { day: "numeric", month: "short" }));
  const sources = [...new Set(c.jours.map((l) => l[1]))].map((k) => ({ k, n: c.jours.filter((l) => l[1] === k).reduce((a, l) => a + l[2], 0) })).sort((a, b) => b.n - a.n);
  const dernier = jours.slice(-7).reduce((a, j) => a + duJour(j), 0);
  return [
    cartes(["Aujourd'hui", nb(duJour(jours[jours.length - 1])), "journée en cours"], ["7 derniers jours", nb(dernier), dec(dernier / Math.min(7, jours.length)) + " par jour"], ["Sur la période", nb(total), dec(total / jours.length) + " par jour"]),
    bloc(enTetePanneau("Mails envoyés à l'équipe par jour", legende([{ nom: "Tous", couleur: "var(--accent)" }, { nom: "Signalements", couleur: "var(--ambre)" }])),
      courbe({ series: [{ nom: "Tous", couleur: "var(--accent)", valeurs: jours.map((j) => duJour(j)) }, { nom: "Signalements", couleur: "var(--ambre)", valeurs: jours.map((j) => duJour(j, "reports")) }], etiquettes, format: nb, hauteur: "var(--t-graphique-haut)" }),
      h("div", { class: "nd-axe" }, h("span", null, etiquettes[0]), h("span", null, etiquettes[etiquettes.length - 1]))),
    table("Par type", ["Type", "Mails", "Part"], sources.map((x) => [SOURCES_MAIL[x.k] ?? x.k, nb(x.n), taux(x.n, total)])),
    note("Ce qui est compté : un mail part à l'équipe pour chaque demande faite dans l'app (le filtre pays et plateforme ne s'applique pas ici ; aucun contenu ni adresse n'est lu). Les mails que des personnes écrivent directement à la boîte d'assistance ne sont enregistrés nulle part côté serveur : les compter demanderait de brancher la boîte elle-même."),
  ];
}

// ───────── bugs et frictions ─────────
const PANNES = { "$exception": "Plantages et erreurs de l'app", network_error: "Erreurs réseau", scan_failed: "Scans ratés", scan_camera_start_failed: "Caméra qui ne démarre pas", purchase_failed: "Achats échoués", ingredients_read_failed: "Photo d'ingrédients non lue", menu_analysis_failed: "Analyse de menu échouée", recipe_analysis_failed: "Analyse de recette échouée", recipe_open_failed: "Recette impossible à ouvrir", meal_plan_recipe_swap_failed: "Échange de recette échoué", restaurant_ask_failed: "Question au restaurant échouée", engagement_join_failed: "Inscription au classement échouée", winback_db_error: "Offre de relance : erreur serveur", auth_zest_creation_failed: "Profil non créé après connexion", paywall_shown_to_subscriber: "Paywall montré à un abonné" };
const FREINS = { paywall_continued_free: "Refusent de payer, restent gratuits", purchase_cancelled: "Annulent l'achat", coach_tour_skipped: "Passent la visite guidée", lookup_not_found: "Produit introuvable", scan_quota_exhausted: "Bloqués par la limite de scans", scan_camera_permission_blocked: "Refusent la caméra", menu_scan_blocked: "Bloqués au scan de menu", menu_photo_rejected: "Photo de menu refusée", flow_abandoned: "Abandonnent un parcours", winback_blocked: "Offre de relance bloquée", winback_dismissed: "Ferment l'offre de relance", plus_gate_later_tapped: "« Plus tard » devant Zest+", profile_creation_blocked: "Bloqués à la création d'un profil", scan_quota_banner_dismissed: "Ferment le bandeau de limite", restaurant_no_results_shown: "Aucun restaurant trouvé", delete_account_confirmed: "Suppriment leur compte", logout_tapped: "Se déconnectent", list_item_removed: "Retirent un produit d'une liste", product_submission_abandoned: "Abandonnent une fiche produit", restaurant_review_abandoned: "Abandonnent un avis restaurant", recipe_review_abandoned: "Abandonnent un avis recette", travel_card_create_abandoned: "Abandonnent une carte de voyage", meal_plan_wizard_exited: "Quittent l'assistant de plan repas", post_purchase_auth_abandoned: "Abandonnent le compte après achat", scan_report_submitted: "Signalent un résultat de scan" };
const AVIS = { scan_feedback_answered: "Résultat de scan utile", meal_plan_feedback: "Plan repas utile", menu_analysis_feedback: "Analyse de menu utile", feedback_pop_answered: "Question rapide" };

function bugs(t) {
  const f = t.frictions;
  if (!f) return [tropPeu("Les bugs et frictions ne sont pas encore calculés.")];
  const total = f.pannes.reduce((a, x) => a + x[1], 0);
  const max = Math.max(0, ...f.jours.map((x) => x[1]));
  return [
    f.jours.length ? barresH("Pannes par jour", f.jours.slice(-14).map(([j, n, a]) => [new Date(j + "T12:00").toLocaleDateString("fr-FR", { day: "numeric", month: "short" }), n / (max || 1), nb(n), `${nb(a)} appareils`, false]), "14 derniers jours de la période") : null,
    table("Ce qui casse", ["Panne", "Fois", "Appareils", "Part"], f.pannes.map(([e, n, a]) => [PANNES[e] ?? lisible(e), nb(n), nb(a), taux(n, total)]), "regarder les appareils : quelques téléphones en boucle font de gros nombres"),
    table("Pourquoi", ["Panne et cause", "Fois", "Appareils"], f.causes.map(([e, c, n, a]) => [`${PANNES[e] ?? lisible(e)} · ${c}`, nb(n), nb(a)])),
    table("Sur quelle version", ["Version", "Système", "Pannes", "Appareils"], f.versions.map(([v, p, n, a]) => [v, p === "ios" ? "iOS" : p === "android" ? "Android" : p, nb(n), nb(a)])),
    table("Là où ils s'énervent (3 appuis rapides au même endroit)", ["Écran et zone", "Fois", "Appareils"], f.rage.map(([e, l, n, a]) => [l ? `${e} · ${l}` : e, nb(n), nb(a)]), "14 jours au plus"),
    table("Ce qui freine ou ne plaît pas", ["Geste", "Fois", "Appareils"], f.freins.map(([e, s, n, a]) => [s ? `${FREINS[e] ?? lisible(e)} · ${lisible(s)}` : FREINS[e] ?? lisible(e), nb(n), nb(a)])),
    table("Ce qu'ils répondent", ["Question", "Oui", "Non"], f.avis.map(([e, q, oui, non]) => [q ? `${AVIS[e] ?? lisible(e)} · ${lisible(q)}` : AVIS[e] ?? lisible(e), taux(oui, oui + non), nb(non)])),
    note("Les plantages natifs du téléphone et le détail des piles d'appels restent dans PostHog. Aucun texte saisi ni restriction n'est lu ici."),
  ];
}

// ───────── les sections ─────────
export const ECRANS_OB = {
  g_floHello: "Bonjour", g_floClaim: "Promesse", g_whom: "Pour qui", g_name: "Prénom", g_hello: "Salutation",
  g_source: "Comment il a connu Zest", g_restrictions: "Choix des restrictions", g_gWelcome: "Introduction",
  g_pWelcome: "Introduction grossesse", g_question: "Question", g_feel: "Ressenti", g_answer: "Réponse de Zest",
  g_gWorry: "Inquiétude", g_worry: "Inquiétude", g_noMore: "Fini les doutes", g_analyse: "Analyse", g_plan: "Plan proposé",
  g_commit: "Engagement", g_launch: "Lancement", g_weeks: "Semaines de grossesse", g_weeksConfirm: "Semaines confirmées",
  g_pIntro: "Présentation grossesse", g_toxo: "Toxoplasmose", g_doubts: "Doutes", g_cravings: "Envies", g_firstQ: "Première question",
  // 2.2.10 (z_…)
  z_splash: "Ouverture", z_hello: "Bonjour", z_restrictions: "Choix des restrictions", z_restriction: "Restriction choisie",
  z_name: "Prénom", z_nice: "Enchanté", z_country: "Pays", z_forWho: "Pour qui", z_since: "Depuis quand", z_feel: "Ressenti", z_noMore: "Fini les doutes",
  z_noMoreReply: "Réponse fini les doutes", z_dietitians: "Diététiciennes", z_expert: "L'experte", z_ready: "Prêt", z_why: "Pourquoi", z_looks: "Aperçu",
  z_specialty: "Spécialité", z_reviews: "Avis", z_aisle: "Rayon", z_product: "Produit", z_days: "Jours", z_hours: "Heures",
  z_shelf: "Étagère", z_analysis: "Analyse", z_trap: "Piège", z_store: "Magasin", z_people: "Personnes", z_recipes: "Recettes",
  z_cooking: "Cuisine", z_everywhere: "Partout", z_plan: "Plan proposé", z_withZest: "Avec Zest", z_commit: "Engagement",
};

function onboarding(t, d) {
  const i = d.v("tous", "installs");
  const marches = [["Installs", "installs"], ["Onboarding fini", "onboarding_fini"], ["Paywall vu", "paywall_vu"], ["Achat lancé", "achat_lance"], ["Essai ou achat réussi", "achat_reussi"], ["A payé", "payant"]];
  const chemins = [...new Set(t.etapes.map((e) => e[0]))].filter((c) => c !== "avant_choix");
  // jusqu'au choix des restrictions, tout le monde passe par les mêmes écrans ; ensuite, un tableau par chemin
  const COMMUNES = 7;
  const entonnoir = (chemin) => {
    const m = new Map();
    for (const [c, sous, mesure, n, s] of t.etapes) {
      const rang = +sous.slice(0, 3);
      if (chemin ? c !== chemin || rang <= COMMUNES : rang > COMMUNES) continue;
      const e = m.get(sous) ?? { n: 0, suivis: 0, s: 0 };
      if (mesure === "etape") e.n += n;
      else { e.suivis += n; e.s += +s || 0; }
      m.set(sous, e);
    }
    // les écrans vus par presque personne (retours en arrière d'un chemin à l'autre) fausseraient les pertes
    const plafond = Math.max(0, ...[...m.values()].map((e) => e.n));
    const l = [...m.entries()].filter(([, e]) => e.n >= plafond * 0.03).sort((a, b) => a[0].localeCompare(b[0]));
    const max = Math.max(0, ...l.map((x) => x[1].n));
    return table(chemin ? `Ensuite : ${(CHEMINS[chemin] ?? chemin).toLowerCase()}` : "Les premiers écrans, communs à tous", ["Étape", "Appareils", "Perdus depuis l'étape d'avant", "Temps moyen"],
      l.map(([sous, e], k) => {
        const [rang, id] = sous.split("|");
        const avant = k ? l[k - 1][1].n : null;
        const perdus = avant == null ? "" : avant - e.n > 0 ? teinter(taux(avant - e.n, avant), tonPassage(e.n / avant, avant)) : "aucun";
        return [`${+rang}. ${ECRANS_OB[id] ?? lisible(id)}`, barre(e.n, max), perdus, e.suivis ? duree(e.s / e.suivis) : ""];
      }), "écran par écran, installs de la période");
  };
  const pal = ["restriction", "chemin"].flatMap((g) => (palmares(d, g) ?? []).map(([a, b]) => [`${a} · ${g}`, b]));
  return [
    cartes(...marches.map(([titre, k], x) => i && [titre, nb(d.v("tous", k)), x ? dec((100 * d.v("tous", k)) / i) + " % des installs" : "première session vue"])),
    i ? barresH("De l'install au paiement", marches.map(([titre, k], x) => {
      const n = d.v("tous", k), avant = x ? d.v("tous", marches[x - 1][1]) : 0;
      // le paywall se voit aussi sans finir l'onboarding : une marche plus haute que la précédente n'en est pas une part
      return [titre, n / i, part(n, i), nb(n) + (x && avant && n <= avant ? ` · ${part(n, avant)} de la marche d'avant` : ""), i < MINIMUM];
    })) : null,
    courbes("Installs et actifs par jour", t, [["installs", "Installs", "var(--accent)"], ["actifs", "Actifs", "var(--bleu)"]]),
    table("Ce qui convertit le mieux et le moins bien", ["Critère", "Résultat"], pal, `groupes d'au moins ${MINIMUM} installs`),
    entonnoir(null),
    chemins.map(entonnoir),
    i ? croisement(d, relireCourant) : null,
  ];
}

const SOURCES_PAYWALL = { auto: "Fin d'onboarding", daily: "Rappel du jour", user: "Ouvert par la personne", manage: "Gestion de l'abonnement", "gate:scans_illimites": "Limite de scans atteinte" };
const RAISONS = { PurchaseCancelledError: "Annulé par la personne", STORE_PROBLEM: "Problème du store", monthly: "Mensuel", annual: "Annuel", yearly: "Annuel", family: "Famille" };

function paywall(t, d) {
  const parEntonnoir = (titre, groupe) => table(titre, ["", "Paywall vu", "Achat lancé", "Annulé", "Échoué", "Réussi", "Resté gratuit"],
    (groupe === "tous" ? ["tous"] : d.groupe(groupe).slice(0, 12)).filter((k) => d.v(k, "paywall_vu")).map((k) => {
      const vu = d.v(k, "paywall_vu");
      return [k === "tous" ? "Tous" : nomSegment(k), nb(vu), taux(d.v(k, "achat_lance"), vu), taux(d.v(k, "achat_annule"), vu), taux(d.v(k, "achat_echoue"), vu), taux(d.v(k, "achat_reussi"), vu), taux(d.v(k, "continue_gratuit"), vu)];
    }), "installs de la période, une personne compte une fois");
  const sorties = d.jours("paywall_sortie");
  const vues = grouper(d.jours("paywall_source"));
  const achats = d.jours("achat");
  const formules = grouper(achats.filter((a) => a.cle === "purchase_started" || a.cle === "purchase_completed"), (a) => a.sous + "|" + a.cle);
  const noms = [...new Set(formules.map((f) => f.cle.split("|")[0]))];
  const de = (f, e) => formules.find((x) => x.cle === f + "|" + e)?.n ?? 0;
  const etapes = d.jours("paywall_etape");
  const relances = grouper(d.jours("relance"));
  const a = t.abonnements;
  return [
    parEntonnoir("Entonnoir du paywall", "tous"),
    courbes("Paywall et achats par jour (appareils)", t, [["paywall_shown", "Paywall vu", "var(--accent)"], ["purchase_started", "Achat lancé", "var(--ambre)"], ["purchase_completed", "Achat réussi", "var(--succes)"]]),
    d.v("tous", "installs") ? croisement(d, relireCourant) : null,
    parEntonnoir("Par version de l'app", "version"),
    table("Par source d'ouverture", ["Source", "Ouvertures", "Appareils (par jour)"], vues.map((v) => [SOURCES_PAYWALL[v.cle] ?? v.cle, nb(v.n), nb(v.appareils)])),
    table("Combien de temps avant de sortir", ["Formule sélectionnée en sortant", "Sorties", "Temps moyen"],
      grouper(sorties).map((s) => [RAISONS[s.cle] ?? s.cle, nb(s.n), duree(s.somme / s.n)])),
    table("Formules", ["Formule", "Achats lancés", "Réussis"], noms.map((f) => [RAISONS[f] ?? f, nb(de(f, "purchase_started")), taux(de(f, "purchase_completed"), de(f, "purchase_started"))]), "tentatives"),
    table("Pourquoi un achat s'arrête", ["Raison", "Nombre", "Part"], (() => {
      const l = grouper(achats.filter((x) => x.cle === "purchase_cancelled" || x.cle === "purchase_failed"), (x) => (x.cle === "purchase_failed" ? "Échec · " : "Annulation · ") + (RAISONS[x.sous] ?? x.sous));
      const total = l.reduce((s, x) => s + x.n, 0);
      return l.map((x) => [x.cle, nb(x.n), taux(x.n, total)]);
    })()),
    tableArbre("Étapes du paywall", ["Design, entrée, étape, sortie", "Passages", "Temps moyen"],
      [...new Set(etapes.map((e) => e.cle))].map((design) => {
        const mes = etapes.filter((e) => e.cle === design);
        const n = mes.reduce((s, e) => s + e.n, 0), somme = mes.reduce((s, e) => s + e.somme, 0);
        return { cases: [design, tri(h("span", null, nb(n)), n), n ? tri(h("span", null, duree(somme / n / 1000)), somme / n) : ""],
          enfants: mes.map((e) => ({ cases: [e.sous.replace("|", " → "), tri(h("span", null, nb(e.n)), e.n), tri(h("span", null, duree(e.somme / e.n / 1000)), e.somme / e.n)] })) };
      }), "un design se déplie par entrée et étape"),
    etapes.length ? null : note("Le détail étape par étape (design DA1 ou DA2, temps, sortie) arrivera avec la prochaine version de l'app : l'événement paywall_step n'est pas encore envoyé."),
    a?.total ? cartes(["Essais démarrés", nb(a.essais), "vus par les stores"], a.essais_a_terme ? ["Essai devenu payant", dec((100 * a.essais_payants) / a.essais_a_terme) + " %", `${nb(a.essais_payants)} sur ${nb(a.essais_a_terme)} essais terminés`] : ["Essais pas encore terminés", nb(a.essais_en_cours), "aucun n'est compté comme perdu"], ["Essais résiliés par l'utilisateur", nb(a.essais_resilies), a.essais ? dec((100 * a.essais_resilies) / a.essais) + " % des essais, accès gardé jusqu'à la fin" : null]) : null,
    table("Offres de relance (winback)", ["Étape", "Fois", "Appareils (par jour)"], relances.map((r) => [lisible(r.cle.replace("winback_", "")), nb(r.n), nb(r.appareils)])),
    t.ventes_relance != null ? cartes(["Ventes −50 % (stores)", nb(t.ventes_relance), "achats de l'offre de relance vus par App Store et Google Play sur la période"]) : null,
    table("Offres de relance enregistrées sur le serveur", ["Variante", "Montrées", "Ouvertes", "Achetées (stores)", "Refusées"],
      t.offres.map((o) => [o.variante, nb(o.montrees), nb(o.ouvertes), taux(o.achetees, o.montrees), nb(o.refusees)])),
  ];
}

const SECTIONS_APP = { accueil: "Accueil", scan: "Scan", courses: "Courses", recettes: "Recettes", restaurants: "Restaurants", offre: "Offre et paywall", onboarding: "Onboarding", demarrage: "Démarrage", profil: "Profil", listes: "Listes", scan_menu: "Scan de menu", voyage: "Voyage", analyse_recette: "Analyse de recette", autre: "Autre" };
const TUILES = { engagement_quiz: "Quiz et classement", leaderboard: "Classement", courses: "Courses de la semaine", recipes: "Recettes", lists: "Listes", rate: "Noter Zest", scan: "Scanner" };
const ACTIONS = [["scan_completed", "Scans réussis"], ["scan_failed", "Scans ratés"], ["recipe_opened", "Recettes ouvertes"], ["recipe_favorited", "Recettes enregistrées"], ["list_item_added", "Produits enregistrés dans une liste"], ["catalog_product_opened", "Fiches produit ouvertes"], ["catalog_search_submitted", "Recherches de produits"], ["shopping_list_opened", "Courses de la semaine ouvertes"], ["shopping_item_checked", "Courses cochées"], ["meal_plan_created", "Plans repas créés"], ["restaurant_opened", "Restaurants ouverts"], ["alternative_selected", "Alternatives choisies"], ["engagement_leaderboard_viewed", "Classement vu"], ["engagement_rating_tapped", "Noter Zest touché"], ["store_review_requested", "Avis store demandés"], ["premium_lock_tapped", "Fonctions payantes touchées"], ["scan_quota_exhausted", "Limite de scans atteinte"], ["lookup_not_found", "Produits introuvables"]];

function dansLapp(t, d) {
  const actifs = d.jours("actifs")[0];
  const ecrans = d.jours("ecran");
  const sorties = new Map(d.jours("sortie_rapide").map((s) => [s.cle, s.n]));
  const sections = grouper(ecrans);
  const total = sections.reduce((s, x) => s + x.somme, 0);
  const max = Math.max(0, ...sections.map((s) => s.n));
  const evs = new Map(d.jours("evenement").map((e) => [e.cle, e]));
  const sessions = d.jours("session")[0];
  const scans = grouper(d.jours("scan"));
  const nScans = scans.reduce((s, x) => s + x.n, 0);
  const boutons = grouper([...d.jours("bouton"), ...d.jours("zone_nommee")], (b) => b.cle + " · " + b.sous);
  const aCote = d.jours("a_cote");
  return [
    cartes(
      actifs && ["Actifs par jour", nb(actifs.appareils / Math.min(choix.jours, joursMesures(t))), "moyenne sur les jours mesurés"],
      sessions && ["Durée d'une session", duree(sessions.somme / sessions.n), nb(sessions.n) + " sessions terminées"],
      actifs && total && ["Temps par actif et par jour", duree(total / actifs.appareils), "temps d'écran"],
      nScans && ["Scans", nb(nScans), actifs ? dec(nScans / actifs.appareils) + " par actif et par jour" : null],
    ),
    courbes("Usage par jour (appareils)", t, [["actifs", "Actifs", "var(--accent)"], ["scan_completed", "Ont scanné", "var(--bleu)"], ["recipe_opened", "Ont ouvert une recette", "var(--violet)"]]),
    barresH("Où ils passent leur temps", sections.slice().sort((a, b) => b.somme - a.somme).slice(0, 10).map((x) => [SECTIONS_APP[x.cle] ?? x.cle, x.somme / (total || 1), part(x.somme, total), duree(x.somme), false]), "part du temps d'écran"),
    table("Qui va où", ["Section", "Écrans vus", "Temps total", "Temps par écran", "Sorties rapides"],
      sections.map((s) => [SECTIONS_APP[s.cle] ?? s.cle, barre(s.n, max), duree(s.somme), duree(s.somme / s.n), taux(sorties.get(s.cle) ?? 0, s.n)]), "sortie rapide : écran quitté presque aussitôt, un signe qu'il ne plaît pas"),
    table("Écran par écran", ["Écran", "Vues", "Temps moyen", "Appareils (par jour)"],
      grouper(ecrans, (e) => e.sous).slice(0, 30).map((e) => [e.cle, nb(e.n), duree(e.somme / e.n), nb(e.appareils)])),
    table("Tuiles et onglets de l'accueil", ["Tuile", "Appuis", "Appareils (par jour)"],
      grouper(d.jours("accueil")).slice(0, 20).map((x) => [TUILES[x.cle] ?? lisible(x.cle), nb(x.n), nb(x.appareils)])),
    table("Ce qu'ils font", ["Action", "Fois", "Appareils (par jour)", "Par appareil"],
      ACTIONS.filter(([e]) => evs.has(e)).map(([e, nom]) => [nom, nb(evs.get(e).n), nb(evs.get(e).appareils), dec(evs.get(e).n / evs.get(e).appareils)])),
    table("Résultat des scans", ["Verdict", "Scans", "Part"], scans.map((s) => [lisible(s.cle), nb(s.n), taux(s.n, nScans)])),
    table("Boutons les plus touchés", ["Bouton et écran", "Appuis", "Appareils (par jour)"],
      boutons.slice(0, 30).map((b) => [b.cle, nb(b.n), nb(b.appareils)])),
    table("Écrans les plus touchés", ["Écran", "Appuis", "Appareils (par jour)"],
      grouper(d.jours("taps")).slice(0, 15).map((x) => [x.cle, nb(x.n), nb(x.appareils)]), "le brut des appuis est gardé 14 jours, ces totaux restent"),
    table("Appuis à côté (hésitations)", ["Écran", "Zone", "Appuis"], aCote.sort((a, b) => b.n - a.n).slice(0, 20).map((x) => [x.cle, x.sous, nb(x.n)])),
    aCote.length ? null : note("Les appuis à côté et le nom de chaque zone touchée arriveront avec la prochaine version de l'app (tap_zone : label, tappable). Aujourd'hui, seuls les boutons de l'onboarding et de l'accueil ont un nom."),
  ];
}

const joursMesures = (t) => (t.debut_mesures ? Math.max(1, Math.round((Date.now() - new Date(t.debut_mesures)) / 86400000) + 1) : 1);

const MODELES = { zestplus_j1: "Offre Zest+, J+1", zestplus_j3: "Offre Zest+, J+3", first_scan_nudge: "Relance premier scan", custom: "Envois manuels", winback_expiring: "Offre de relance qui expire", recipe_published: "Recette publiée", engagement_winner: "Gagnant du classement", contribution_validated: "Contribution validée", product_change_a: "Produit modifié", product_change_many: "Produits modifiés", trial_reminder_d1: "Rappel d'essai J1", trial_reminder_d2: "Rappel d'essai J2", trial_reminder_d3: "Rappel d'essai J3" };

function notifications(t, d) {
  const c = t.notif_chemin;
  const n = (k) => c[k]?.[0] ?? 0;
  const marches = [
    ["1_demandee", "Autorisation demandée", "0_installs", "Ceux sans demande ont quitté avant l'écran qui la pose."],
    ["2_acceptee", "Acceptée", "1_demandee", "Le reste a refusé dans la fenêtre d'Apple ou de Google, ou n'a pas répondu."],
    ["4_compte_connu", "Compte relié à l'appareil", "2_acceptee", "Sans compte relié, Cockpit ne peut pas suivre la suite : ces personnes ont pu recevoir un envoi sans compte (liste séparée) sans que ce soit mesurable ici."],
    ["5_jeton_enregistre", "Jeton d'envoi enregistré", "4_compte_connu", "Le téléphone n'a pas transmis d'adresse d'envoi au serveur."],
    ["6_jeton_valide", "Jeton encore valide", "5_jeton_enregistre", "Jeton désactivé ou refusé depuis (app désinstallée, notifications coupées)."],
    ["8_acceptee_par_apple_google", "Au moins un envoi accepté par Apple ou Google", "5_jeton_enregistre", "Aucun message ne les a encore ciblés (les relances partent à J+1 ou J+3), ou l'envoi a échoué."],
    ["9_ouverte", "A ouvert une notification", "8_acceptee_par_apple_google", ""],
  ];
  const ouvertes = d.jours("notif_ouverte");
  const achats = new Map(grouper(d.jours("notif_achat")).map((a) => [a.cle, a.n]));
  const permission = grouper(d.jours("permission"), (p) => (p.cle || "autre") + "|" + p.sous);
  const endroits = [...new Set(permission.map((p) => p.cle.split("|")[0]))].filter((e) => e !== "autre");
  const de = (e, s) => permission.find((p) => p.cle === e + "|" + s)?.n ?? 0;
  const locales = d.jours("locale_affichee")[0];
  return [
    cartes(
      n("1_demandee") && ["Acceptent", dec((100 * n("2_acceptee")) / n("1_demandee")) + " %", `${nb(n("2_acceptee"))} sur ${nb(n("1_demandee"))} demandes`],
      n("1_demandee") && ["Refusent", dec((100 * n("3_refusee")) / n("1_demandee")) + " %", nb(n("3_refusee")) + " personnes"],
      n("2_acceptee") && ["Délai avant d'accepter", duree(c["2_acceptee"][1] / n("2_acceptee")), "moyenne depuis l'installation"],
    ),
    n("1_demandee") ? table("De « a accepté » à « envoyée »", ["Marche", "Personnes", "Part de la marche d'avant", "Où part le reste"],
      marches.map(([k, nom, base, pourquoi]) => [nom, barre(n(k), n("0_installs")), taux(n(k), n(base)), pourquoi]), "installs de la période") : null,
    table("Où la permission est demandée", ["Endroit", "Demandes"], endroits.map((e) => [lisible(e), nb(de(e, "demandee"))]), "la réponse n'indique pas encore l'endroit"),
    table("Par notification", ["Notification", "Destinataires", "Acceptées par Apple ou Google", "Échecs", "dont app désinstallée", "Sans appareil", "Ouvertes", "Achats sous 24 h après ouverture"],
      t.push.map((p) => [MODELES[p.template_key] ?? p.template_key, nb(p.destinataires), nb(p.envoyees), nb(p.echecs), nb(p.desinstalles), nb(p.sans_appareil), taux(p.ouvertes, p.envoyees), nb(p.achats_24h)])),
    table("Après l'ouverture", ["Type ouvert", "Ouvertures", "Temps passé ensuite (moyenne)", "Achat dans la foulée"],
      grouper(ouvertes).map((o) => [lisible(o.cle), nb(o.n), duree(o.somme / o.n), nb(achats.get(o.cle) ?? 0)])),
    locales ? cartes(["Notifications locales vues affichées", nb(locales.appareils), "appareils (par jour) qui l'ont signalé"]) : null,
    note("« Reçue » n'est pas mesurable pour les envois serveur : Apple et Google disent seulement qu'ils ont accepté le message, jamais qu'il s'est affiché. Les seules preuves de réception sont une ouverture, ou une notification locale que l'app voit encore affichée. Les ouvertures sont sans doute sous-estimées."),
  ];
}

const DELAIS = ["Moins d'1 h après le début", "Entre 1 h et 24 h", "Le 2e jour", "Le 3e jour", "Du 4e au 7e jour", "Après 7 jours"];

function abonnements(t, d, vue) {
  const a = t.abonnements;
  const taux_eur = vue.tauxEur ?? 0;
  const eur = (usd, d = 0) => (taux_eur ? euros(usd * taux_eur, d) : dec(usd, d) + " $");
  const segments = [...new Set(t.retour.map((r) => r[0]))];
  const de = (k, j) => t.retour.find((r) => r[0] === k && +r[1] === j);
  const courbe = t.retour.filter((r) => r[0] === "tous" && +r[1] > 0 && r[3] > 0).sort((x, y) => x[1] - y[1]);
  const lignesRetour = ["tous", "plateforme", "source", "chemin", "pourqui", "lien", "restriction"].flatMap((g) => segments.filter((k) => k === g || k.startsWith(g + ":")))
    .slice(0, 60).map((k) => [k === "tous" ? "Tous" : nomSegment(k), ...[1, 2, 3, 7, 14, 30].map((j) => { const r = de(k, j); return r && r[3] ? taux(r[2], r[3]) : ""; })]);
  const colonnesVides = [1, 2, 3, 7, 14, 30].map((_, i) => lignesRetour.every((l) => l[i + 1] === ""));
  const garde = (l) => l.filter((_, i) => i === 0 || !colonnesVides[i - 1]);
  const parCohorte = new Map();
  for (const [c, sous, n, base] of t.cohortes) {
    if (!parCohorte.has(c)) parCohorte.set(c, {});
    parCohorte.get(c)[+sous] = [n, base];
  }
  const jmax = Math.min(30, Math.max(0, ...t.cohortes.map((c) => +c[1])));
  const colonnes = [1, 2, 3, 4, 5, 6, 7, 10, 14, 21, 30].filter((j) => j <= jmax);
  const i = d.v("tous", "installs");
  const revenu = d.seg.get("tous")?.revenu_usd?.somme ?? 0;
  const rc = vue.revenuecat ?? {};
  return [
    cartes(
      i && ["Revenu par install", eur(revenu / i, 2), "encaissé à ce jour sur ces installs, encore partiel"],
      rc.churn != null && ["Abonnés perdus par mois (churn)", dec(rc.churn) + " %", "dernier mois complet, RevenueCat"],
      rc.ltv30 != null && ["Encaissé brut par client payant", euros(rc.ltv30, 2), "dans ses 30 premiers jours, RevenueCat"],
      rc.remboursements != null && ["Remboursements", dec(rc.remboursements) + " %", "des transactions des 3 derniers mois, RevenueCat"],
    ),
    table("Retour jour par jour", ["Jour après l'install", "Personnes revenues", "Temps passé par personne revenue"],
      courbe.map((r) => ["J" + +r[1], taux(r[2], r[3]), r[2] ? duree(r[4] / r[2]) : ""]), "seuls les jours entièrement passés comptent"),
    table("Retour par groupe", garde(["Groupe", "J1", "J2", "J3", "J7", "J14", "J30"]), lignesRetour.filter((l) => l.slice(1).some((x) => x !== "")).map(garde)),
    colonnes.length ? table("Cohortes d'installation", ["Jour d'install", ...colonnes.map((j) => "J" + j)],
      [...parCohorte.entries()].filter(([, v]) => colonnes.some((j) => v[j])).sort((x, y) => y[0].localeCompare(x[0])).slice(0, 31)
        .map(([c, v]) => [new Date(c + "T12:00").toLocaleDateString("fr-FR", { day: "numeric", month: "short" }), ...colonnes.map((j) => (v[j] && v[j][1] ? h("span", { class: "nd-case", style: { "--part": v[j][0] / v[j][1] }, title: `${v[j][0]} sur ${v[j][1]}` }, dec((100 * v[j][0]) / v[j][1]) + " %") : ""))])) : null,
    table("De l'install au paiement, par source", ["Groupe", "Installs", "Essai", "Essai terminé puis payé", "A payé", "Encaissé", "Par install"],
      ["tous", ...d.groupe("source")].filter((k) => d.v(k, "installs")).map((k) => {
        const u = d.seg.get(k)?.revenu_usd?.somme ?? 0;
        return [k === "tous" ? "Tous" : nomSegment(k), nb(d.v(k, "installs")), taux(d.v(k, "essai"), d.v(k, "installs")), d.v(k, "essai_arrive_a_terme") ? taux(d.v(k, "payant_apres_essai_termine"), d.v(k, "essai_arrive_a_terme")) : "essais en cours", taux(d.v(k, "payant"), d.v(k, "installs")), eur(u), eur(u / d.v(k, "installs"), 2)];
      })),
    a?.total ? table("Vie des abonnements commencés sur la période", ["Étape", "Abonnements", "Part"], [
      ["Essais démarrés", nb(a.essais), ""],
      ["Essais pas encore terminés (ni gagnés ni perdus)", nb(a.essais_en_cours), taux(a.essais_en_cours, a.essais)],
      a.essais_a_terme ? ["Essais terminés puis payés", nb(a.essais_payants), taux(a.essais_payants, a.essais_a_terme)] : null,
      ["Achats directs sans essai", nb(a.directs), ""],
      ["1er paiement", nb(a.paiements_1), ""],
      a.paiements_2 ? ["2e paiement", nb(a.paiements_2), taux(a.paiements_2, a.paiements_1)] : null,
      a.paiements_3 ? ["3e paiement", nb(a.paiements_3), taux(a.paiements_3, a.paiements_2)] : null,
      a.paiements_4 ? ["4e paiement et plus", nb(a.paiements_4), taux(a.paiements_4, a.paiements_3)] : null,
      ["Payants qui ont résilié", nb(a.payants_resilies), taux(a.payants_resilies, a.paiements_1)],
      ["Abonnements expirés", nb(a.expires), taux(a.expires, a.total)],
      ["Remboursés", nb(a.rembourses), taux(a.rembourses, a.paiements_1)],
      ["Encaissé", eur(+a.usd), ""],
    ].filter(Boolean), t.debut_stores ? "événements des stores gardés depuis le " + new Date(t.debut_stores).toLocaleDateString("fr-FR") : null) : null,
    table("Quand ils résilient", ["Moment", "Résiliations", "Part"], (() => {
      const total = Object.values(a.resiliation_heures ?? {}).reduce((s, x) => s + x, 0);
      return Object.entries(a.resiliation_heures ?? {}).sort().map(([k, n]) => [DELAIS[+k], nb(n), taux(n, total)]);
    })(), "compté depuis le début de l'abonnement"),
    note("La source est la réponse à « comment tu as connu Zest ». Les liens suivis par créateur apparaissent sous « Lien suivi » quand une install en porte un."),
  ];
}

let relireCourant = () => {};

// ───────── en direct ─────────
// Relu toutes les 5 s tant que le bandeau est à l'écran et la fenêtre visible ; le serveur partage le calcul entre les postes.
const RYTHME_DIRECT = 5000;
// La page entière (cumuls recalculés toutes les 5 minutes côté serveur) se redessine seule.
const RYTHME_PAGE = 3 * 60 * 1000;
let dernierDirect = null;
let minuteriePage = null;

const EVENEMENTS = { onboarding_completed: "Onboarding terminé", purchase_started: "Achat lancé", purchase_completed: "Achat réussi", purchase_failed: "Achat raté",
  scan_completed: "Scan", scan_failed: "Scan raté", $exception: "Plantage" };
const STORES = { INITIAL_PURCHASE: "Premier achat", RENEWAL: "Renouvellement", NON_RENEWING_PURCHASE: "Achat à vie", CANCELLATION: "Annulation",
  UNCANCELLATION: "Annulation retirée", EXPIRATION: "Expiration", BILLING_ISSUE: "Paiement refusé", PRODUCT_CHANGE: "Changement d'offre", TRANSFER: "Transfert" };
const secondes = (v) => new Date(v).toLocaleTimeString("fr-FR");

function dessinerDirect(el, v, erreur) {
  if (!v?.maintenant || !v?.jour) {
    el.replaceChildren(...(erreur ? [note("En direct indisponible : " + erreur)] : []));
    return;
  }
  const m = v.maintenant;
  const j = v.jour;
  const titre = h("div", { class: "nd-note" }, h("b", null, "En direct. "),
    erreur ? `Connexion perdue, dernière lecture à ${secondes(m.calcule)} (${erreur}).`
      : `Lu à ${secondes(m.calcule)}, relu toutes les 5 secondes. L'app envoie ses mesures par paquets, au plus 30 secondes après le geste.`);
  const tuiles = [
    ["Actifs sur 5 min", nb(m.actifs5), `${nb(m.actifs30)} sur 30 min`],
    ["Actifs aujourd'hui", nb(j.actifs), null],
    ["Onboarding aujourd'hui", nb(j.onboarding_fini), `terminé, ${nb(j.onboarding_debut)} commencé`],
    ["Paywall aujourd'hui", nb(j.paywall), `${nb(j.achats_lances)} achats lancés, ${nb(j.achats_reussis)} réussis`],
    ["Essais aujourd'hui", nb(j.essais), "d'après les stores"],
    ["Ventes aujourd'hui", nb(v.ventes_euros?.nombre ?? j.ventes), v.ventes_euros?.detail ?? "montant en euros pas encore relevé"],
    ["Scans aujourd'hui", nb(j.scans), `${nb(j.scans_rates)} ratés`],
    ["Plantages aujourd'hui", nb(j.plantages), `${nb(j.achats_rates)} achats ratés`],
  ];
  const grille = grilleKpi(...tuiles.map(([t, valeur, n]) => kpi({ titre: t, valeur: 1, format: () => valeur, note: n, cle: "direct." + t })));
  const flux = table("Derniers gestes", ["Geste", "Heure", "Appareil"],
    (m.flux ?? []).map(([quand, ev, pf, version]) => [EVENEMENTS[ev] ?? lisible(ev), secondes(quand), `${pf ?? ""} ${version ?? ""}`]));
  const ventes = table("Stores aujourd'hui", ["Fait", "Heure", "Pays"],
    (j.stores ?? []).map(([quand, type, periode, , pays]) => [(STORES[type] ?? lisible(type)) + (periode === "TRIAL" ? " (essai)" : ""), secondes(quand), pays ?? ""]));
  const ecrans = table("Écrans ouverts depuis 5 min", ["Écran", "Appareils"], (m.ecrans ?? []).map(([e, n]) => [e, nb(n)]));
  el.replaceChildren(...[titre, grille, flux, ventes, ecrans].filter(Boolean));
}

function enDirect(ctx) {
  const el = h("div", { class: "nd-direct" });
  let vu = false;
  let enCours = false;
  // sans animation à chaque relecture, et sans changer le réglage du reste de la page
  const redessiner = (erreur) => {
    const avant = rendu.calme;
    rendu.calme = true;
    dessinerDirect(el, dernierDirect, erreur);
    rendu.calme = avant;
  };
  const lireDirect = async () => {
    if (enCours || document.hidden) return;
    enCours = true;
    try {
      // sans passer par `appeler` : une coupure ne doit pas empiler un message toutes les 5 secondes
      dernierDirect = await window.__TAURI__.core.invoke("direct", { business: ctx.business });
      redessiner(null);
    } catch (e) {
      redessiner(String(e));
    } finally {
      enCours = false;
    }
  };
  dessinerDirect(el, dernierDirect, null);
  lireDirect();
  const minuterie = setInterval(() => {
    if (el.isConnected) vu = true;
    else if (vu) return clearInterval(minuterie);
    lireDirect();
  }, RYTHME_DIRECT);
  return el;
}

function rafraichirLaPage(ancre, relire) {
  clearTimeout(minuteriePage);
  minuteriePage = setTimeout(function tour() {
    if (!ancre.isConnected) return;
    if (document.hidden) minuteriePage = setTimeout(tour, 10000);
    else {
      rendu.calme = true;
      relire();
    }
  }, RYTHME_PAGE);
}
const RENDUS = { remboursements, courrier, onboarding, paywall, app: dansLapp, bugs, notifs: notifications, abos: abonnements };

/** La page New data. `relire` la redessine après un changement de filtre. */
export async function nouveau(ctx, relire) {
  // ctx.section : celle d'une donnée ouverte par la palette (gardée), ou celle d'un rendu hors page pour son index (sans rien
  // garder, sans minuterie ni « En direct »)
  const indexe = !!ctx.indexation;
  if (ctx.section && !indexe && SECTIONS.some(([id]) => id === ctx.section)) choix.section = ctx.section;
  const section = indexe ? ctx.section : choix.section;
  if (indexe && section === "direct") return [];
  // le pays envoyé par l'app est faux (toujours « FR ») : seul le pays des stores filtre, sur les remboursements
  const pays = section === "remboursements" ? choix.pays : null;
  const vue = await ctx.appeler("new_data", { business: ctx.business, pays, plateforme: choix.plateforme, jours: choix.jours });
  if (!indexe) relireCourant = relire;
  const regler = (cle) => (valeur) => { choix[cle] = valeur; rendu.calme = true; relire(); };
  const filtre = (liste, cle) => segmente(liste.map(([id, libelle]) => ({ id, libelle })), choix[cle], regler(cle));
  for (const x of vue.tableau.stores ?? []) paysVus.add(x.pays);
  for (const l of vue.tableau.remboursements?.lignes ?? []) if (l[1] === "pays") paysVus.add(l[2]);
  const menuDe = (liste, cle, aide) => menuChoix(liste.map(([id, libelle]) => ({ id, libelle })), choix[cle], regler(cle), aide);
  const vuePays = menuDe(boutonsPays([...paysVus], "Global"), "pays", "Pays du store");
  const barreFiltres = h("div", { class: "nd-filtres" }, filtre(SECTIONS, "section"), section === "remboursements" ? vuePays : null, menuDe(PERIODES, "jours", "Période"), menuDe(PLATEFORMES, "plateforme", "Plateforme"));
  const t = vue.tableau;
  const heure = (v) => new Date(v).toLocaleString("fr-FR", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" });
  const entete = note(`Mesures de l'app depuis le ${t.debut_mesures ? new Date(t.debut_mesures + "T12:00").toLocaleDateString("fr-FR") : "début"}${t.debut_mesures === "2026-11-25" ? " (jours entiers à partir du 26)" : ""}, calculées le ${t.calcul ? heure(t.calcul) : "…"} (usage toutes les 20 minutes, entonnoirs et retour toutes les 3 heures). Une période plus longue ne remonte pas avant.`);
  const installs = Object.values(t.pays ?? {}).reduce((x, y) => x + y, 0);
  const stores = ["paywall", "abos"].includes(section) ? parPaysStores(t, vue) : null;
  if (section === "direct") {
    if (!indexe) rafraichirLaPage(barreFiltres, relire);
    return [h("div", { class: "nd-filtres" }, filtre(SECTIONS, "section")), enDirect(ctx)];
  }
  const sansApp = !["courrier", "remboursements"].includes(section) && !t.jours.length && !installs;
  const contenu = sansApp ? [tropPeu("L'app n'a envoyé aucune mesure sur cette période et cette plateforme.")]
    : RENDUS[section](t, lire(t), vue) ?? [];
  const tete = installs > 0 && installs < MINIMUM ? tropPeu(`${nb(installs)} installs seulement dans cette vue : les taux ci-dessous ne permettent pas de conclure.`) : null;
  const v = lire(t).v;
  const bref = sansApp ? null : enBref(brefNouveau({ installs: v("tous", "installs"), essais: v("tous", "essai"), payants: v("tous", "payant") }));
  if (!indexe) rafraichirLaPage(barreFiltres, relire);
  return [barreFiltres, bref, entete, stores, tete, contenu].flat(Infinity).filter(Boolean);
}
