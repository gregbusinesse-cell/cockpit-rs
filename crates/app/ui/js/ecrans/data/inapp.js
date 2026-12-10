// « In-app » : l'usage dans l'app (commande `inapp`, cockpit_stats_v19_inapp.sql, recalculé toutes les heures).
// En haut, les chiffres qui comptent, chacun comparé à la veille et à la semaine d'avant (vert si mieux, rouge si moins bien).
// Un filtre Global / pays, puis un panneau à la fois : Ils reviennent ?, Engagement, Fonctionnalités, Frustration, Temps passé.

import { h, bloc, enTetePanneau, segmente, courbe, barres, legende, pastille, couleurTon, surtitre, entree, rendu } from "../../composants.js";
import { table, tri, barresH, nb, dec, duree, lisible, note, MINIMUM } from "./nouveau.js";
import { nomPays } from "./pays.js";
import { menuChoix } from "../app/outils.js";

const choix = { pays: "global", panneau: "retention", compare: "7" };
export const PANNEAUX = [["retention", "Ils reviennent ?"], ["engagement", "Utilisation"], ["fonctions", "Fonctionnalités"], ["frustration", "Frustration"], ["temps", "Temps passé"]];
const JOURS_RET = [1, 2, 3, 4, 5, 7, 14, 30];
const C1 = "var(--texte)";
const C2 = "var(--secondaire)";
// la période de comparaison du panneau « Ils reviennent ? » : clé des KPI du serveur (jours avant hier)
// 90, 182 et 365 jours retirés : les mesures commencent le 26/11, ces comparaisons ne seraient jamais remplies
const COMPARAISONS = [["7", "7 jours avant", "vs 7 j"], ["30", "30 jours avant", "vs 30 j"]];
/** Une période se compare quand ses cohortes J1 ont assez d'installs. */
const comparable = (k, cle) => (k?.[cle]?.ret?.["1"]?.[1] ?? 0) >= MINIMUM;
const periode = (k) => { const c = comparable(k, choix.compare) ? choix.compare : "7"; return COMPARAISONS.find((x) => x[0] === c); };

const jourCourt = (j) => new Date(j + "T12:00").toLocaleDateString("fr-FR", { day: "numeric", month: "short" });
const pct = (n, base) => (base ? (100 * n) / base : null);
const ecritPct = (v) => (v == null ? "…" : dec(v) + " %");
const decale = (j, n) => { const d = new Date(j + "T12:00Z"); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };

// ───────── comparaisons ─────────

/** L'écart d'un chiffre : en % pour un nombre, en points pour un taux. Vert si mieux, rouge si moins bien. */
function ecart(actuel, avant, { taux = false, inverse = false } = {}) {
  if (actuel == null || avant == null || (!taux && !avant)) return null;
  const d = taux ? actuel - avant : (100 * (actuel - avant)) / avant;
  const seuil = taux ? 0.1 : 0.5;
  if (Math.abs(d) < seuil) return { texte: "=", ton: "neutre" };
  const ton = (d > 0) !== inverse ? "positif" : "negatif";
  return { texte: `${d > 0 ? "+" : "−"}${dec(Math.abs(d))}${taux ? " pt" : " %"}`, ton };
}

/** Une carte : le chiffre d'hier, puis « vs veille » et « vs sem. » en pastilles colorées. */
function carte({ titre, valeur, ecrit, veille, semaine, taux, inverse, aide, vsSemaine = "vs sem." }) {
  const p = (libelle, avant) => {
    const e = ecart(valeur, avant, { taux, inverse });
    return e && h("span", { class: "ia-ecart" }, h("small", null, libelle), pastille(e.texte, { couleur: couleurTon(e.ton) }));
  };
  return h("div", { class: "kpi verre ia-carte", title: aide },
    h("div", { class: "gauche" },
      surtitre(titre),
      h("div", { class: "valeur" }, valeur == null ? "…" : ecrit(valeur)),
      h("div", { class: "ia-ecarts" }, p("vs veille", veille), p(vsSemaine, semaine)),
      aide && h("div", { class: "note" }, aide)));
}

function grille(titre, cartes) {
  const l = cartes.filter(Boolean);
  l.forEach((c, i) => entree(c, i + 1));
  return l.length ? h("div", { class: "ia-groupe" }, surtitre(titre), h("div", { class: "grille-kpi ia-grille" }, l)) : null;
}

function kpis(v, rage, debut) {
  const k = v.kpis ?? {};
  // « Actifs sur 30 jours » ne couvre pas 30 jours tant que les mesures ont moins de 30 jours
  const hier = k["0"]?.jour;
  const court30 = debut && hier && (Date.parse(hier) - Date.parse(debut)) / 86_400_000 < 29;
  const titre30 = court30 ? `Actifs depuis le ${new Date(debut + "T12:00").toLocaleDateString("fr-FR", { day: "2-digit", month: "2-digit" })}` : "Actifs sur 30 jours";
  const [a, b, c] = [k["0"] ?? {}, k["1"] ?? {}, k["7"] ?? {}];
  const trio = (f) => ({ valeur: f(a), veille: f(b), semaine: f(c) });
  const [cleP, , vsP] = periode(k);
  const trioRet = (f) => ({ valeur: f(a), veille: f(b), semaine: f(k[cleP] ?? {}), vsSemaine: vsP });
  const ret = (x, n) => { const r = x.ret?.[n]; return r && r[1] >= MINIMUM ? pct(r[0], r[1]) : null; };
  const scansS = (x, n) => { const s = x.scans_session?.[n]; return s && s[1] >= MINIMUM ? Number(s[0]) : null; };
  const courtes = (x) => (x.courtes?.[1] ? pct(x.courtes[0], x.courtes[1]) : null);
  return [
    // les 6 chiffres de tête ; le détail suit
    grille("L'essentiel", [
      carte({ titre: "Actifs hier", ecrit: nb, ...trio((x) => x.actifs) }),
      carte({ titre: "Actifs sur 7 jours", ecrit: nb, ...trio((x) => x.actifs7), aide: "7 jours entiers jusqu'à hier" }),
      carte({ titre: titre30, ecrit: nb, ...trio((x) => x.actifs30), aide: court30 ? "moins de 30 jours de mesures" : null }),
      carte({ titre: "Nouveaux sur 7 jours", ecrit: nb, ...trio((x) => x.nouveaux7) }),
      carte({ titre: "Sessions par personne et par jour", ecrit: (x) => dec(x, 2), ...trio((x) => x.sessions_par_actif), aide: "session_started ÷ jours actifs, 7 j" }),
      carte({ titre: "Scans par personne et par jour", ecrit: (x) => dec(x, 2), ...trio((x) => x.scans_par_actif), aide: "scan_completed ÷ jours actifs, 7 j" }),
    ]),
    grille("Qui utilise l'app", [
      carte({ titre: "Nouveaux hier", ecrit: nb, ...trio((x) => x.nouveaux) }),
    ]),
    grille("Ils reviennent ? Part des installés revenus N jours après", JOURS_RET.map((n) => {
      const base = a.ret?.[n]?.[1] ?? 0;
      return carte({ titre: `Revenus à J${n}`, ecrit: ecritPct, taux: true, ...trioRet((x) => ret(x, n)),
        aide: base >= MINIMUM ? `sur ${nb(base)} installs` : "pas encore assez de recul" });
    })),
    grille("Sessions (moyenne des 7 derniers jours)", [
      carte({ titre: "Durée moyenne", ecrit: duree, ...trio((x) => x.duree_moy) }),
      carte({ titre: "Durée médiane", ecrit: duree, ...trio((x) => x.duree_med) }),
      ...[1, 2, 3].map((n) => carte({ titre: `Scans à la ${n === 1 ? "1re" : n + "e"} session`, ecrit: (x) => dec(x, 2), ...trio((x) => scansS(x, n)),
        aide: `${nb(a.scans_session?.[n]?.[1])} sessions` })),
      carte({ titre: "Sessions de moins de 10 s", ecrit: ecritPct, taux: true, inverse: true, ...trio(courtes) }),
      rage && carte({ titre: "Tapes de frustration hier", ecrit: nb, inverse: true, valeur: rage.n_hier, veille: rage.n_avant_hier, semaine: rage.n_sem }),
    ]),
  ];
}

// ───────── panneaux ─────────

function panneau(titre, contenu, aide) {
  const b = bloc(enTetePanneau(titre, aide && h("span", { class: "accessoire-texte" }, aide)), contenu);
  b.classList.add("nd-bloc");
  return b;
}

/** Un pourcentage coloré par rapport à une référence : vert au-dessus, rouge en dessous. */
function tonne(v, ref, { inverse = false, texte } = {}) {
  const el = h("span", null, texte ?? ecritPct(v));
  if (v != null && ref != null && Math.abs(v - ref) >= 0.5 * Math.max(1, ref * 0.1)) el.classList.add((v > ref) !== inverse ? "ton-ok-texte" : "ton-mauvais-texte");
  return tri(el, v);
}

function retention(v, relire, debut) {
  const k = v.kpis ?? {};
  const [cleP, libelleP] = periode(k);
  const moy = (x, n) => { const r = x?.ret?.[n]; return r && r[1] ? pct(r[0], r[1]) : null; };
  const courant = JOURS_RET.map((n) => moy(k["0"], n));
  const avant = JOURS_RET.map((n) => moy(k[cleP], n));
  // bulles de comparaison : grisées tant que la période n'a pas d'historique
  const bulles = segmente(COMPARAISONS.map(([id, libelle]) => ({ id, libelle: comparable(k, id) ? libelle : h("span", null, libelle, h("small", null, " · pas encore de données")) })),
    cleP, (id) => { choix.compare = id; rendu.calme = true; relire(); });
  bulles.querySelectorAll("button").forEach((b, i) => { if (!comparable(k, COMPARAISONS[i][0])) { b.disabled = true; b.classList.add("ia-indispo"); b.title = "Pas encore de données pour cette période"; } });
  const hier = k["0"]?.jour;
  const fenetre = (n) => (hier ? `installés du ${jourCourt([decale(hier, -n - 6), debut ?? ""].sort().at(-1))} au ${jourCourt(decale(hier, -n))}` : "");
  const puces = h("div", { class: "ia-ecarts" }, JOURS_RET.map((n, i) => {
    const e = ecart(courant[i], avant[i], { taux: true });
    return courant[i] != null && h("span", { class: "ia-ecart", title: fenetre(n) }, h("small", null, `J${n}`), e ? pastille(e.texte, { couleur: couleurTon(e.ton) }) : h("small", null, ecritPct(courant[i])));
  }).filter(Boolean));
  const courbeRet = courant.some((x) => x != null) && panneau("Ils reviennent ?", [
    h("div", { class: "nd-filtres" }, bulles),
    barres(courant, { fantome: avant, axe: JOURS_RET.map((n) => "J" + n),
      aide: (i) => `J${JOURS_RET[i]} : ${ecritPct(courant[i])}${avant[i] != null ? ` · avant : ${ecritPct(avant[i])}` : ""}` }),
    legende([{ nom: "Installés les 7 derniers jours", couleur: C1 }, { nom: libelleP, couleur: C2 }]),
    puces,
  ], "part des installés revenus dans l'app N jours après");
  const lignes = (v.cohortes ?? []).map(([jour, taille, ret]) => [
    tri(h("span", null, jourCourt(jour)), jour), nb(taille),
    ...JOURS_RET.map((n, i) => (ret?.[i] == null ? "" : tonne(pct(ret[i], taille), courant[i]))),
  ]);
  return [courbeRet,
    courbeRet && note(`Mis à jour chaque jour : J1 compte les ${fenetre(1)}, J7 les ${fenetre(7)}, et ainsi de suite. Écarts en points (pt) par rapport à la même mesure ${libelleP.replace(" avant", "")} plus tôt.`),
    lignes.length && table("Jour par jour, selon la date d'installation", ["Installés le", "Installs", ...JOURS_RET.map((n) => "J" + n)], lignes,
      "Part des installés du jour revenus N jours après. Vert : mieux que la moyenne des 7 derniers jours, rouge : moins bien. Case vide : pas encore assez de recul.")];
}

function engagement(v) {
  const s = v.serie ?? [];
  const etiquettes = s.map((x) => jourCourt(x[0]));
  const actifs = s.length > 1 && panneau("Actifs et nouveaux par jour", [
    courbe({ series: [{ nom: "Actifs", valeurs: s.map((x) => x[1]), couleur: C1 }, { nom: "Nouveaux", valeurs: s.map((x) => x[2]), couleur: C2 }], etiquettes, format: nb }),
    legende([{ nom: "Actifs", couleur: C1 }, { nom: "Nouveaux", couleur: C2 }]),
  ]);
  const sessions = s.length > 1 && panneau("Sessions et scans par jour", [
    courbe({ series: [{ nom: "Sessions", valeurs: s.map((x) => x[3]), couleur: C1 }, { nom: "Scans", valeurs: s.map((x) => x[5]), couleur: C2 }], etiquettes, format: nb }),
    legende([{ nom: "Sessions", couleur: C1 }, { nom: "Scans", couleur: C2 }]),
  ]);
  const dureeJour = s.length > 1 && panneau("Durée moyenne d'une session", courbe({ series: [{ nom: "Durée", valeurs: s.map((x) => x[4]), couleur: C1 }], etiquettes, format: duree }));
  const numeros = (v.numeros ?? []).length && table("Par numéro de session (28 jours)", ["Session", "Sessions", "Scans moyens", "Durée moyenne", "Avec au moins un scan"],
    v.numeros.map(([rang, n, scans, d, avec]) => [rang >= 6 ? "6e et plus" : rang === 1 ? "1re" : rang + "e", nb(n), dec(scans, 2), tri(h("span", null, duree(d)), d), tri(h("span", null, dec(avec) + " %"), avec)]),
    "La 1re session est celle de l'installation : combien scannent dès le premier passage, et comment ça monte ensuite.");
  const totalD = (v.durees ?? []).reduce((x, d) => x + d[1], 0);
  const durees = barresH("Durée des sessions (7 jours)", (v.durees ?? []).map(([t, n]) => [t, n, dec(pct(n, totalD)) + " %", `${nb(n)} sessions`, false]));
  const heures = (v.heures ?? []).some((x) => x[1]) && panneau("Sessions par heure (7 jours, heure de Paris)",
    barres(v.heures.map((x) => x[1]), { axe: ["0 h", "6 h", "12 h", "18 h", "23 h"], aide: (i) => `${i} h : ${nb(v.heures[i][1])} sessions` }));
  return [actifs, sessions, dureeJour, numeros, durees, heures];
}

function fonctions(v) {
  const wau = v.kpis?.["0"]?.actifs7 || 0;
  const l = v.fonctions ?? [];
  const evol = (u, avant) => { const e = ecart(u, avant); return e ? tri(h("span", { class: e.ton === "positif" ? "ton-ok-texte" : e.ton === "negatif" ? "ton-mauvais-texte" : null }, e.texte), (u - avant) / (avant || 1)) : ""; };
  const tableau = l.length && table("Fonctionnalités, des favorites aux moins utilisées (7 jours)", ["", "Personnes", "Part des actifs", "Utilisations", "Par personne", "vs 7 jours d'avant"],
    l.map(([nom, u, n, uAvant]) => [nom, nb(u), tri(h("span", null, ecritPct(pct(u, wau))), pct(u, wau)), nb(n), u ? dec(n / u) : "", evol(u, uAvant)]),
    "Personnes : appareils qui ont utilisé la fonction au moins une fois. La dernière colonne compare le nombre de personnes aux 7 jours d'avant.");
  const tri_ = [...l].filter((x) => x[1] > 0).sort((a, b) => b[1] - a[1]);
  const resume = tri_.length >= 4 && h("div", { class: "ia-podium" },
    panneau("Favorites", h("ol", null, tri_.slice(0, 3).map(([nom, u]) => h("li", null, h("b", null, nom), ` ${nb(u)} personnes, ${ecritPct(pct(u, wau))} des actifs`)))),
    panneau("Les moins utilisées", h("ol", null, tri_.slice(-3).reverse().map(([nom, u]) => h("li", null, h("b", null, nom), ` ${nb(u)} personnes, ${ecritPct(pct(u, wau))} des actifs`)))));
  const fo = (v.formulaires ?? []).filter((x) => x[1] || x[2] || x[4] || x[5]);
  const formulaires = fo.length && table("Formulaires et parcours remplis (7 jours)", ["", "Ont commencé", "Ont fini", "Taux de fin", "Envois", "vs 7 jours d'avant"],
    fo.map(([nom, ouv, fin, , envois, avant]) => [nom, nb(ouv), nb(fin), ouv ? tonne(pct(fin, ouv), 50) : "", nb(envois), evol(envois, avant)]),
    "Taux de fin : personnes qui finissent sur personnes qui commencent (vert au-dessus de 50 %).");
  return [resume, tableau, formulaires];
}

function frustration(v) {
  const r = v.rage ?? {};
  const jours = (r.jours ?? []);
  const rageJours = jours.some((x) => x[1]) && panneau(`Tapes de frustration par jour : ${nb(r.n7)} sur 7 jours, contre ${nb(r.n_avant)} les 7 jours d'avant`,
    barres(jours.map((x) => x[1]), { axe: [jourCourt(jours[0][0]), jourCourt(jours.at(-1)[0])], aide: (i) => `${jourCourt(jours[i][0])} : ${nb(jours[i][1])}` }),
    "3 tapes ou plus au même endroit en moins de 1,5 s");
  const ecrans = (r.ecrans ?? []).length && table("Où ils s'énervent (7 jours)", ["Écran", "Fois", "Personnes"], r.ecrans.map(([e, n, a]) => [e, nb(n), nb(a)]));
  const boutons = (r.boutons ?? []).filter((x) => x[0] !== "?").length && table("Sur quel élément (7 jours)", ["Élément touché", "Fois"], r.boutons.map(([e, n]) => [e === "?" ? "Sans nom" : e, nb(n)]));
  const abandons = (v.abandons ?? []).length && table("Parcours lâchés en route (7 jours)", ["Parcours", "Étape", "Fois", "Personnes"],
    v.abandons.map(([f, e, n, a]) => [f === "not_found" ? "Produit introuvable" : lisible(f), lisible(e), nb(n), nb(a)]));
  const fo = (v.formulaires ?? []).filter((x) => x[1] >= 5 && x[1] > x[2]).map(([nom, ouv, fin]) => [nom, nb(ouv), nb(ouv - fin), tonne(pct(ouv - fin, ouv), 50, { inverse: true })]);
  const lacheurs = fo.length && table("Abandons dans les formulaires (7 jours)", ["", "Ont commencé", "N'ont pas fini", "Taux d'abandon"], fo);
  const erreurs = (v.erreurs ?? []).length && table("Erreurs et impasses (7 jours)", ["", "Fois", "Personnes", "vs 7 jours d'avant"],
    v.erreurs.map(([e, n, a, avant]) => { const x = ecart(n, avant, { inverse: true }); return [lisible(e), nb(n), nb(a), x ? tri(h("span", { class: x.ton === "positif" ? "ton-ok-texte" : x.ton === "negatif" ? "ton-mauvais-texte" : null }, x.texte), n - avant) : ""]; }));
  const so = (v.sorties ?? []).filter((x) => x[0] !== "demarrage");
  const sorties = so.length && table("Écrans quittés tout de suite (7 jours)", ["Section", "Vues", "Quittées tout de suite", "Temps moyen"],
    so.map(([s, vues, rapides, sec]) => [lisible(s), nb(vues), tonne(pct(rapides, vues), 30, { inverse: true }), tri(h("span", null, duree(sec)), sec)]),
    "Écran fermé en quelques secondes sans aucun geste. L'écran de démarrage n'est pas compté.");
  return [rageJours, ecrans, boutons, abandons, lacheurs, erreurs, sorties];
}

function temps(v) {
  const l = v.sections ?? [];
  const total = l.reduce((x, s) => x + Number(s[1]), 0);
  return [barresH("Où passe le temps dans l'app (7 jours)", l.map(([s, sec, a]) => [lisible(s), Number(sec), dec(pct(sec, total)) + " %", `${duree(sec)} au total, ${nb(a)} personnes, ${duree(sec / (a || 1))} par personne`, a < MINIMUM])),
    l.length && note("Temps compté dans chaque section pendant les sessions, d'après le résumé de session envoyé par l'app.")];
}

const RENDUS = { retention, engagement, fonctions, frustration, temps };

export async function inapp(ctx, relire) {
  // ctx.section : le panneau d'une donnée ouverte par la palette (gardé), ou celui d'un rendu hors page pour son index (sans rien garder)
  if (ctx.section && !ctx.indexation && PANNEAUX.some(([id]) => id === ctx.section)) choix.panneau = ctx.section;
  const panneau = ctx.indexation ? ctx.section : choix.panneau;
  const t = await ctx.appeler("inapp", { business: ctx.business });
  const regler = (cle) => (valeur) => { choix[cle] = valeur; rendu.calme = true; relire(); };
  const portees = (t.portees ?? [null]).map((p) => p ?? "global");
  if (!portees.includes(choix.pays)) choix.pays = "global";
  const v = t.vues?.[choix.pays] ?? {};
  const pays = menuChoix(portees.map((p) => ({ id: p, libelle: p === "global" ? "Global" : nomPays(p) })), choix.pays, regler("pays"), "Pays réglé sur le téléphone");
  const panneaux = segmente(PANNEAUX.map(([id, libelle]) => ({ id, libelle })), panneau, regler("panneau"));
  const calc = t.calcule ? new Date(t.calcule).toLocaleString("fr-FR", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }) : "…";
  const k = v.kpis ?? {};
  const entete = note(`Hier (${k["0"]?.jour ? jourCourt(k["0"].jour) : "…"}) comparé à la veille (« vs veille ») et à 7 jours avant (« vs sem. »). Vert : mieux, rouge : moins bien. Données depuis le ${t.debut ? jourCourt(t.debut) : "…"}, mises à jour chaque heure (dernière : ${calc}). Sans les téléphones de l'équipe ni les tests ; le pays est celui réglé sur le téléphone.`);
  const peu = choix.pays !== "global" && (k["0"]?.actifs7 ?? 0) < MINIMUM
    ? note(`${nb(k["0"]?.actifs7 ?? 0)} actifs sur 7 jours dans ce pays : trop peu pour conclure.`) : null;
  const contenu = (RENDUS[panneau](v, relire, t.debut) ?? []).flat().filter(Boolean);
  return [h("div", { class: "nd-filtres" }, pays), entete, peu, ...kpis(v, v.rage, t.debut), h("div", { class: "nd-filtres ia-panneaux" }, panneaux),
    ...(contenu.length ? contenu : [note("Rien à montrer ici pour ce pays.")])].filter(Boolean);
}
