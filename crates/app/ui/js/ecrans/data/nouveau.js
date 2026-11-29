// « New data » : ce que l'app mesure dans Supabase, lu dans les cumuls (commande `new_data`). Cinq sections, un
// filtre pays, période et plateforme. Jamais de bloc vide : ce qui n'a pas de chiffre n'est pas affiché.

import { h, kpi, grilleKpi, bloc, enTetePanneau, segmente, vide, rendu } from "../../composants.js";

// en dessous, un taux est grisé et marqué « peu de données »
const MINIMUM = 30;
const choix = { pays: null, plateforme: null, jours: 28, section: "onboarding" };

const PAYS = [[null, "Général"], ["FR", "France"], ["US", "États-Unis"], ["CH", "Suisse"], ["BE", "Belgique"], ["autres", "Autres"]];
const PERIODES = [[1, "Aujourd'hui"], [7, "7 j"], [28, "28 j"], [90, "90 j"]];
const PLATEFORMES = [[null, "Toutes"], ["ios", "iOS"], ["android", "Android"]];
const SECTIONS = [["onboarding", "Onboarding"], ["paywall", "Paywall"], ["app", "Dans l'app"], ["notifs", "Notifications"], ["abos", "Rétention et abonnements"]];

// ───────── formats ─────────
const nb = (v) => Math.round(v ?? 0).toLocaleString("fr-FR");
const dec = (v, d = 1) => (v ?? 0).toLocaleString("fr-FR", { maximumFractionDigits: d, minimumFractionDigits: d });
const euros = (v, d = 0) => dec(v, d) + " €";
const duree = (s) => (s == null ? "" : s < 90 ? nb(s) + " s" : s < 5400 ? dec(s / 60) + " min" : dec(s / 3600) + " h");
const lisible = (s) => {
  const t = String(s ?? "").replace(/^g_/, "").replace(/_/g, " ").replace(/([a-zé])([A-Z])/g, "$1 $2").toLowerCase();
  return t.charAt(0).toUpperCase() + t.slice(1);
};

/** « 12,3 % (45 sur 366) », grisé quand la base est trop petite ; rien sans base. */
function taux(n, base) {
  if (!base) return "";
  const peu = base < MINIMUM;
  return h("span", { class: peu ? "nd-peu" : null, title: peu ? "Trop peu de données pour conclure" : null },
    h("b", null, dec((100 * n) / base) + " %"), h("small", null, ` ${nb(n)}/${nb(base)}${peu ? " · peu de données" : ""}`));
}

/** Un tableau : titres, puis une ligne par entrée ; la première colonne est à gauche. Null sans ligne. */
function table(titre, colonnes, lignes, note) {
  if (!lignes.length) return null;
  return bloc(
    enTetePanneau(titre, note && h("span", { class: "accessoire-texte" }, note)),
    h("div", { class: "nd-table", style: { "--nd-colonnes": `minmax(0, 2fr) repeat(${colonnes.length - 1}, minmax(0, 1fr))` } },
      colonnes.map((c, i) => h("span", { class: i ? "entete-table" : "entete-table nd-g" }, c)),
      lignes.map((l) => l.map((c, i) => h("span", { class: i ? null : "nd-g", title: typeof c === "string" ? c : null }, c ?? "")))),
  );
}

/** Une barre proportionnelle derrière un nombre. */
const barre = (n, max) => h("span", { class: "nd-barre", style: { "--part": max ? n / max : 0 } }, h("i"), h("b", null, nb(n)));

function cartes(...liste) {
  const l = liste.filter(Boolean);
  return l.length ? grilleKpi(...l.map((c, i) => kpi({ titre: c[0], valeur: 1, format: () => c[1], note: c[2], cle: "nd." + c[0] + i }))) : null;
}

const note = (texte) => h("div", { class: "nd-note" }, texte);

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
const nomSegment = (k) => {
  const [g, ...r] = k.split(":");
  const v = r.join(":");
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

// ───────── les sections ─────────
const ECRANS_OB = {
  g_floHello: "Bonjour", g_floClaim: "Promesse", g_whom: "Pour qui", g_name: "Prénom", g_hello: "Salutation",
  g_source: "Comment il a connu Zest", g_restrictions: "Choix des restrictions", g_gWelcome: "Introduction",
  g_pWelcome: "Introduction grossesse", g_question: "Question", g_feel: "Ressenti", g_answer: "Réponse de Zest",
  g_gWorry: "Inquiétude", g_worry: "Inquiétude", g_noMore: "Fini les doutes", g_analyse: "Analyse", g_plan: "Plan proposé",
  g_commit: "Engagement", g_launch: "Lancement", g_weeks: "Semaines de grossesse", g_weeksConfirm: "Semaines confirmées",
  g_pIntro: "Présentation grossesse", g_toxo: "Toxoplasmose", g_doubts: "Doutes", g_cravings: "Envies", g_firstQ: "Première question",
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
        const perdus = avant == null ? "" : avant - e.n > 0 ? taux(avant - e.n, avant) : "aucun";
        return [`${+rang}. ${ECRANS_OB[id] ?? lisible(id)}`, barre(e.n, max), perdus, e.suivis ? duree(e.s / e.suivis) : ""];
      }), "écran par écran, installs de la période");
  };
  const pal = ["restriction", "variante", "chemin"].flatMap((g) => (palmares(d, g) ?? []).map(([a, b]) => [`${a} · ${g}`, b]));
  return [
    cartes(...marches.map(([titre, k], x) => i && [titre, nb(d.v("tous", k)), x ? dec((100 * d.v("tous", k)) / i) + " % des installs" : "première session vue"])),
    table("Ce qui convertit le mieux et le moins bien", ["Critère", "Résultat"], pal, `groupes d'au moins ${MINIMUM} installs`),
    entonnoir(null),
    chemins.map(entonnoir),
    tableSegments(d, "Par chemin", "chemin"),
    tableSegments(d, "Par variante de paywall", "variante"),
    tableSegments(d, "Par restriction choisie", "restriction", 40),
    d.groupe("restriction").length ? note("Restrictions : totaux seulement, toute case de moins de 5 personnes est masquée (données de santé). Une personne compte dans chacune de ses restrictions.") : null,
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
    parEntonnoir("Par variante", "variante"),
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
    table("Étapes du paywall", ["Design, entrée, étape, sortie", "Passages", "Temps moyen"],
      etapes.map((e) => [`${e.cle} · ${e.sous.replace("|", " → ")}`, nb(e.n), duree(e.somme / e.n / 1000)])),
    etapes.length ? null : note("Le détail étape par étape (design DA1 ou DA2, temps, sortie) arrivera avec la prochaine version de l'app : l'événement paywall_step n'est pas encore envoyé."),
    a.total ? cartes(["Essais démarrés", nb(a.essais), "vus par les stores"], a.essais_a_terme ? ["Essai devenu payant", dec((100 * a.essais_payants) / a.essais_a_terme) + " %", `${nb(a.essais_payants)} sur ${nb(a.essais_a_terme)} essais terminés`] : ["Essais pas encore terminés", nb(a.essais_en_cours), "aucun n'est compté comme perdu"], ["Essais résiliés", nb(a.essais_resilies), a.essais ? dec((100 * a.essais_resilies) / a.essais) + " % des essais, accès gardé jusqu'à la fin" : null]) : null,
    table("Offres de relance (winback)", ["Étape", "Fois", "Appareils (par jour)"], relances.map((r) => [lisible(r.cle.replace("winback_", "")), nb(r.n), nb(r.appareils)])),
    table("Offres de relance enregistrées sur le serveur", ["Variante", "Montrées", "Ouvertes", "Achetées", "Refusées"],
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
  const courbe = t.retour.filter((r) => r[0] === "tous" && +r[1] > 0 && r[3] > 0).sort((x, y) => x[1].localeCompare(y[1]));
  const lignesRetour = ["tous", "variante", "chemin", "restriction"].flatMap((g) => segments.filter((k) => k === g || k.startsWith(g + ":")))
    .slice(0, 40).map((k) => [k === "tous" ? "Tous" : nomSegment(k), ...[1, 2, 3, 7, 14, 30].map((j) => { const r = de(k, j); return r && r[3] ? taux(r[2], r[3]) : ""; })]);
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
      rc.mrr != null && ["MRR (RevenueCat)", euros(rc.mrr), "tous pays, en direct"],
      rc.mrr != null && rc.abonnes && ["Revenu mensuel par abonné", euros(rc.mrr / rc.abonnes, 2), nb(rc.abonnes) + " abonnés actifs"],
      rc.mrr != null && ["Objectif 1 M€ par mois", dec((100 * rc.mrr) / 1e6, 2) + " %", "du MRR visé"],
      i && ["Revenu par install", eur(revenu / i, 2), "encaissé à ce jour sur ces installs, encore partiel"],
      rc.churn != null && ["Abonnés perdus par mois (churn)", dec(rc.churn) + " %", "dernier mois complet, RevenueCat"],
      rc.ltv30 != null && ["Encaissé par client payant", euros(rc.ltv30, 2), "dans ses 30 premiers jours, RevenueCat"],
      rc.remboursements != null && ["Remboursements", dec(rc.remboursements) + " %", "des transactions des 3 derniers mois, RevenueCat"],
    ),
    table("Retour jour par jour", ["Jour après l'install", "Personnes revenues", "Temps passé par personne revenue"],
      courbe.map((r) => ["J" + +r[1], taux(r[2], r[3]), r[2] ? duree(r[4] / r[2]) : ""]), "seuls les jours entièrement passés comptent"),
    table("Retour par groupe", garde(["Groupe", "J1", "J2", "J3", "J7", "J14", "J30"]), lignesRetour.filter((l) => l.slice(1).some((x) => x !== "")).map(garde)),
    colonnes.length ? table("Cohortes d'installation", ["Jour d'install", ...colonnes.map((j) => "J" + j)],
      [...parCohorte.entries()].filter(([, v]) => colonnes.some((j) => v[j])).sort((x, y) => y[0].localeCompare(x[0])).slice(0, 31)
        .map(([c, v]) => [new Date(c + "T12:00").toLocaleDateString("fr-FR", { day: "numeric", month: "short" }), ...colonnes.map((j) => (v[j] && v[j][1] ? h("span", { class: "nd-case", style: { "--part": v[j][0] / v[j][1] }, title: `${v[j][0]} sur ${v[j][1]}` }, dec((100 * v[j][0]) / v[j][1]) + " %") : ""))])) : null,
    table("De l'install au paiement, par variante", ["Variante", "Installs", "Essai", "Essai terminé puis payé", "A payé", "Encaissé", "Par install"],
      ["tous", ...d.groupe("variante")].filter((k) => d.v(k, "installs")).map((k) => {
        const u = d.seg.get(k)?.revenu_usd?.somme ?? 0;
        return [k === "tous" ? "Tous" : nomSegment(k), nb(d.v(k, "installs")), taux(d.v(k, "essai"), d.v(k, "installs")), d.v(k, "essai_arrive_a_terme") ? taux(d.v(k, "payant_apres_essai_termine"), d.v(k, "essai_arrive_a_terme")) : "essais en cours", taux(d.v(k, "payant"), d.v(k, "installs")), eur(u), eur(u / d.v(k, "installs"), 2)];
      })),
    a.total ? table("Vie des abonnements commencés sur la période", ["Étape", "Abonnements", "Part"], [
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
    note("La performance par source d'acquisition ou par créateur n'est pas encore mesurable : trop peu d'installs portent un lien d'attribution."),
  ];
}

const RENDUS = { onboarding, paywall, app: dansLapp, notifs: notifications, abos: abonnements };

/** La page New data. `relire` la redessine après un changement de filtre. */
export async function nouveau(ctx, relire) {
  const vue = await ctx.appeler("new_data", { business: ctx.business, pays: choix.pays, plateforme: choix.plateforme, jours: choix.jours });
  const regler = (cle) => (valeur) => { choix[cle] = valeur; rendu.calme = true; relire(); };
  const filtre = (liste, cle) => segmente(liste.map(([id, libelle]) => ({ id, libelle })), choix[cle], regler(cle));
  const barreFiltres = h("div", { class: "nd-filtres" }, filtre(SECTIONS, "section"), h("div", { class: "nd-filtres-ligne" }, filtre(PAYS, "pays"), filtre(PERIODES, "jours"), filtre(PLATEFORMES, "plateforme")));
  const t = vue.tableau;
  const heure = (v) => new Date(v).toLocaleString("fr-FR", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" });
  const entete = note(`Mesures de l'app depuis le ${t.debut_mesures ? new Date(t.debut_mesures + "T12:00").toLocaleDateString("fr-FR") : "début"}, calculées le ${t.calcul ? heure(t.calcul) : "…"} (usage toutes les 20 minutes, entonnoirs et retour toutes les 3 heures). Une période plus longue ne remonte pas avant.`);
  const installs = Object.values(t.pays ?? {}).reduce((s, x) => s + x, 0);
  const contenu = (RENDUS[choix.section](t, lire(t), vue) ?? []).flat(Infinity).filter(Boolean);
  const rien = !t.jours.length && !installs;
  return [barreFiltres, entete, ...(rien ? [vide("Pas encore de données pour ce pays, cette période et cette plateforme.")] : contenu)];
}
