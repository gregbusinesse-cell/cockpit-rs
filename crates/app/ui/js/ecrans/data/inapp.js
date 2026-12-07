// « In-app » : l'usage dans l'app (commande `inapp`, cockpit_stats_v19_inapp.sql, recalculé toutes les heures).
// En haut, les chiffres qui comptent, chacun comparé à la veille et à la semaine d'avant (vert si mieux, rouge si moins bien).
// Un filtre Global / pays, puis un panneau à la fois : Rétention, Engagement, Fonctionnalités, Frustration, Temps passé.

import { h, bloc, enTetePanneau, segmente, courbe, barres, legende, pastille, couleurTon, surtitre, entree, rendu } from "../../composants.js";
import { table, tri, barresH, nb, dec, duree, lisible, note, MINIMUM } from "./nouveau.js";
import { nomPays } from "./pays.js";

const choix = { pays: "global", panneau: "retention" };
const PANNEAUX = [["retention", "Rétention"], ["engagement", "Engagement"], ["fonctions", "Fonctionnalités"], ["frustration", "Frustration"], ["temps", "Temps passé"]];
const JOURS_RET = [1, 2, 3, 4, 5, 7, 14, 30];
const C1 = "var(--texte)";
const C2 = "var(--secondaire)";

const jourCourt = (j) => new Date(j + "T12:00").toLocaleDateString("fr-FR", { day: "numeric", month: "short" });
const pct = (n, base) => (base ? (100 * n) / base : null);
const ecritPct = (v) => (v == null ? "…" : dec(v) + " %");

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
function carte({ titre, valeur, ecrit, veille, semaine, taux, inverse, aide }) {
  const p = (libelle, avant) => {
    const e = ecart(valeur, avant, { taux, inverse });
    return e && h("span", { class: "ia-ecart" }, h("small", null, libelle), pastille(e.texte, { couleur: couleurTon(e.ton) }));
  };
  return h("div", { class: "kpi verre ia-carte", title: aide },
    h("div", { class: "gauche" },
      surtitre(titre),
      h("div", { class: "valeur" }, valeur == null ? "…" : ecrit(valeur)),
      h("div", { class: "ia-ecarts" }, p("vs veille", veille), p("vs sem.", semaine)),
      aide && h("div", { class: "note" }, aide)));
}

function grille(titre, cartes) {
  const l = cartes.filter(Boolean);
  l.forEach((c, i) => entree(c, i + 1));
  return l.length ? h("div", { class: "ia-groupe" }, surtitre(titre), h("div", { class: "grille-kpi ia-grille" }, l)) : null;
}

function kpis(v, rage) {
  const k = v.kpis ?? {};
  const [a, b, c] = [k["0"] ?? {}, k["1"] ?? {}, k["7"] ?? {}];
  const trio = (f) => ({ valeur: f(a), veille: f(b), semaine: f(c) });
  const ret = (x, n) => { const r = x.ret?.[n]; return r && r[1] >= MINIMUM ? pct(r[0], r[1]) : null; };
  const scansS = (x, n) => { const s = x.scans_session?.[n]; return s && s[1] >= MINIMUM ? Number(s[0]) : null; };
  const courtes = (x) => (x.courtes?.[1] ? pct(x.courtes[0], x.courtes[1]) : null);
  return [
    grille("Audience", [
      carte({ titre: "Actifs hier", ecrit: nb, ...trio((x) => x.actifs) }),
      carte({ titre: "Actifs 7 jours", ecrit: nb, ...trio((x) => x.actifs7) }),
      carte({ titre: "Actifs 30 jours", ecrit: nb, ...trio((x) => x.actifs30) }),
      carte({ titre: "Nouveaux hier", ecrit: nb, ...trio((x) => x.nouveaux) }),
      carte({ titre: "Nouveaux 7 jours", ecrit: nb, ...trio((x) => x.nouveaux7) }),
    ]),
    grille("Rétention (cohortes des 7 jours)", JOURS_RET.map((n) => {
      const base = a.ret?.[n]?.[1] ?? 0;
      return carte({ titre: `J${n}`, ecrit: ecritPct, taux: true, ...trio((x) => ret(x, n)),
        aide: base >= MINIMUM ? `sur ${nb(base)} installs` : "pas encore assez de recul" });
    })),
    grille("Sessions (7 jours glissants)", [
      carte({ titre: "Durée moyenne", ecrit: duree, ...trio((x) => x.duree_moy) }),
      carte({ titre: "Durée médiane", ecrit: duree, ...trio((x) => x.duree_med) }),
      carte({ titre: "Sessions par actif et par jour", ecrit: (x) => dec(x, 2), ...trio((x) => x.sessions_par_actif) }),
      carte({ titre: "Scans par actif et par jour", ecrit: (x) => dec(x, 2), ...trio((x) => x.scans_par_actif) }),
      ...[1, 2, 3].map((n) => carte({ titre: `Scans, ${n === 1 ? "1re" : n + "e"} session`, ecrit: (x) => dec(x, 2), ...trio((x) => scansS(x, n)),
        aide: `${nb(a.scans_session?.[n]?.[1])} sessions` })),
      carte({ titre: "Sessions de moins de 10 s", ecrit: ecritPct, taux: true, inverse: true, ...trio(courtes) }),
      rage && carte({ titre: "Tapotements de rage hier", ecrit: nb, inverse: true, valeur: rage.n_hier, veille: rage.n_avant_hier, semaine: rage.n_sem }),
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

function retention(v) {
  const k = v.kpis ?? {};
  const moy = (x, n) => { const r = x?.ret?.[n]; return r && r[1] ? pct(r[0], r[1]) : null; };
  const courant = JOURS_RET.map((n) => moy(k["0"], n));
  const avant = JOURS_RET.map((n) => moy(k["7"], n));
  const courbeRet = courant.some((x) => x != null) && panneau("Courbe de rétention", [
    barres(courant, { fantome: avant, axe: JOURS_RET.map((n) => "J" + n), aide: (i) => `J${JOURS_RET[i]} : ${ecritPct(courant[i])} (semaine d'avant ${ecritPct(avant[i])})` }),
    legende([{ nom: "Cohortes des 7 derniers jours", couleur: C1 }, { nom: "Une semaine avant", couleur: C2 }]),
  ], "survol : le détail");
  const lignes = (v.cohortes ?? []).map(([jour, taille, ret]) => [
    tri(h("span", null, jourCourt(jour)), jour), nb(taille),
    ...JOURS_RET.map((n, i) => (ret?.[i] == null ? "" : tonne(pct(ret[i], taille), courant[JOURS_RET.indexOf(n)], { texte: `${ecritPct(pct(ret[i], taille))}` }))),
  ]);
  return [courbeRet, lignes.length && table("Cohortes par jour d'installation", ["Installé le", "Installs", ...JOURS_RET.map((n) => "J" + n)], lignes,
    "Part des installs du jour revenus N jours après. Vert : mieux que la moyenne des 7 derniers jours, rouge : moins bien.")];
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
    "Personnes = appareils qui ont utilisé la fonction au moins une fois. « vs 7 jours d'avant » compare les personnes.");
  const tri_ = [...l].filter((x) => x[1] > 0).sort((a, b) => b[1] - a[1]);
  const resume = tri_.length >= 4 && h("div", { class: "ia-podium" },
    panneau("Favorites", h("ol", null, tri_.slice(0, 3).map(([nom, u]) => h("li", null, h("b", null, nom), ` ${nb(u)} pers., ${ecritPct(pct(u, wau))} des actifs`)))),
    panneau("Les moins utilisées", h("ol", null, tri_.slice(-3).reverse().map(([nom, u]) => h("li", null, h("b", null, nom), ` ${nb(u)} pers., ${ecritPct(pct(u, wau))} des actifs`)))));
  const fo = (v.formulaires ?? []).filter((x) => x[1] || x[2] || x[4] || x[5]);
  const formulaires = fo.length && table("Formulaires et parcours remplis (7 jours)", ["", "Ont commencé", "Ont fini", "Taux de fin", "Envois", "vs 7 jours d'avant"],
    fo.map(([nom, ouv, fin, , envois, avant]) => [nom, nb(ouv), nb(fin), ouv ? tonne(pct(fin, ouv), 50) : "", nb(envois), evol(envois, avant)]),
    "Taux de fin : personnes qui finissent sur personnes qui commencent (vert au-dessus de 50 %).");
  return [resume, tableau, formulaires];
}

function frustration(v) {
  const r = v.rage ?? {};
  const jours = (r.jours ?? []);
  const rageJours = jours.some((x) => x[1]) && panneau(`Tapotements de rage par jour, ${nb(r.n7)} sur 7 jours (${nb(r.n_avant)} les 7 d'avant)`,
    barres(jours.map((x) => x[1]), { axe: [jourCourt(jours[0][0]), jourCourt(jours.at(-1)[0])], aide: (i) => `${jourCourt(jours[i][0])} : ${nb(jours[i][1])}` }),
    "3 tapes ou plus au même endroit en 1,5 s");
  const ecrans = (r.ecrans ?? []).length && table("Rage : où (7 jours)", ["Écran", "Fois", "Personnes"], r.ecrans.map(([e, n, a]) => [e, nb(n), nb(a)]));
  const boutons = (r.boutons ?? []).filter((x) => x[0] !== "?").length && table("Rage : sur quoi (7 jours)", ["Élément", "Fois"], r.boutons.map(([e, n]) => [e === "?" ? "Sans nom" : e, nb(n)]));
  const abandons = (v.abandons ?? []).length && table("Parcours lâchés en route (7 jours)", ["Parcours", "Étape", "Fois", "Personnes"],
    v.abandons.map(([f, e, n, a]) => [f === "not_found" ? "Produit introuvable" : lisible(f), lisible(e), nb(n), nb(a)]));
  const fo = (v.formulaires ?? []).filter((x) => x[1] >= 5 && x[1] > x[2]).map(([nom, ouv, fin]) => [nom, nb(ouv), nb(ouv - fin), tonne(pct(ouv - fin, ouv), 50, { inverse: true })]);
  const lacheurs = fo.length && table("Abandons dans les formulaires (7 jours)", ["", "Ont commencé", "N'ont pas fini", "Taux d'abandon"], fo);
  const erreurs = (v.erreurs ?? []).length && table("Erreurs et impasses (7 jours)", ["", "Fois", "Personnes", "vs 7 jours d'avant"],
    v.erreurs.map(([e, n, a, avant]) => { const x = ecart(n, avant, { inverse: true }); return [lisible(e), nb(n), nb(a), x ? tri(h("span", { class: x.ton === "positif" ? "ton-ok-texte" : x.ton === "negatif" ? "ton-mauvais-texte" : null }, x.texte), n - avant) : ""]; }));
  const so = (v.sorties ?? []).filter((x) => x[0] !== "demarrage");
  const sorties = so.length && table("Écrans quittés tout de suite (7 jours)", ["Section", "Vues", "Quittées tout de suite", "Temps moyen"],
    so.map(([s, vues, rapides, sec]) => [lisible(s), nb(vues), tonne(pct(rapides, vues), 30, { inverse: true }), tri(h("span", null, duree(sec)), sec)]),
    "Vue quittée en quelques secondes sans geste. L'écran de démarrage est retiré.");
  return [rageJours, ecrans, boutons, abandons, lacheurs, erreurs, sorties];
}

function temps(v) {
  const l = v.sections ?? [];
  const total = l.reduce((x, s) => x + Number(s[1]), 0);
  return [barresH("Où passe le temps dans l'app (7 jours)", l.map(([s, sec, a]) => [lisible(s), Number(sec), dec(pct(sec, total)) + " %", `${duree(sec)} au total, ${nb(a)} pers., ${duree(sec / (a || 1))} par pers.`, a < MINIMUM])),
    l.length && note("Temps compté dans chaque section pendant les sessions, d'après le résumé de session envoyé par l'app.")];
}

const RENDUS = { retention, engagement, fonctions, frustration, temps };

export async function inapp(ctx, relire) {
  const t = await ctx.appeler("inapp", { business: ctx.business });
  const regler = (cle) => (valeur) => { choix[cle] = valeur; rendu.calme = true; relire(); };
  const portees = (t.portees ?? [null]).map((p) => p ?? "global");
  if (!portees.includes(choix.pays)) choix.pays = "global";
  const v = t.vues?.[choix.pays] ?? {};
  const pays = segmente(portees.map((p) => ({ id: p, libelle: p === "global" ? "Global" : nomPays(p) })), choix.pays, regler("pays"));
  pays.classList.add("nd-vues");
  const panneaux = segmente(PANNEAUX.map(([id, libelle]) => ({ id, libelle })), choix.panneau, regler("panneau"));
  const calc = t.calcule ? new Date(t.calcule).toLocaleString("fr-FR", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }) : "…";
  const k = v.kpis ?? {};
  const entete = note(`Hier (${k["0"]?.jour ? jourCourt(k["0"].jour) : "…"}) comparé à la veille et au même jour la semaine d'avant. Mesuré depuis le ${t.debut ? jourCourt(t.debut) : "…"}, calculé le ${calc}, chaque heure. Appareils de l'équipe et tests retirés ; pays = pays du téléphone.`);
  const peu = choix.pays !== "global" && (k["0"]?.actifs7 ?? 0) < MINIMUM
    ? note(`${nb(k["0"]?.actifs7 ?? 0)} actifs sur 7 jours dans ce pays : trop peu pour conclure.`) : null;
  const contenu = (RENDUS[choix.panneau](v) ?? []).flat().filter(Boolean);
  return [h("div", { class: "nd-filtres" }, pays), entete, peu, ...kpis(v, v.rage), h("div", { class: "nd-filtres ia-panneaux" }, panneaux),
    ...(contenu.length ? contenu : [note("Rien à montrer ici pour ce pays.")])].filter(Boolean);
}
