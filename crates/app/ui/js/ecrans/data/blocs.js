// « Tableau de bord » : trois blocs, Onboarding, Paywall, In-app (commande `blocs`, source `blocs`, recalculé toutes les
// 30 minutes). Chaque chiffre porte les 7 derniers jours et sa variation contre les 7 jours d'avant : vert si mieux,
// rouge si moins bien, gris sous 30 personnes. Un filtre Global / pays (celui du téléphone) agit sur tout.

import { h, bloc, enTetePanneau, courbe, barres, legende, pastille, couleurTon, surtitre, entree, rendu } from "../../composants.js";
import { nb, dec, duree, note, barresH, MINIMUM } from "./nouveau.js";
import { nomPays } from "./pays.js";
import { menuChoix } from "../app/outils.js";

const choix = { pays: "*" };
const C1 = "var(--texte)";
const C2 = "var(--secondaire)";

// ───────── un chiffre ─────────

/** La valeur écrite selon son unité. */
function ecrit(v, u) {
  if (v == null) return "…";
  if (u === "%") return dec(v) + " %";
  if (u === "dec") return dec(v);
  if (u === "s") return v < 10 ? dec(v) + " s" : duree(v);
  if (u === "h") return v < 48 ? dec(v) + " h" : dec(v / 24) + " j";
  return nb(v);
}

/** La variation contre la semaine d'avant : en points pour un taux, en % sinon. */
export function variation(k) {
  if (!k || k.v == null || k.a == null || (k.u !== "%" && !k.a)) return null;
  const d = k.u === "%" ? k.v - k.a : (100 * (k.v - k.a)) / k.a;
  const unite = k.u === "%" ? " pt" : " %";
  if (Math.abs(d) < (k.u === "%" ? 0.1 : 0.5)) return { texte: "=", ton: "neutre" };
  const peu = (k.n ?? 0) < MINIMUM || (k.na ?? 0) < MINIMUM;
  const ton = peu || !k.s ? "neutre" : (d > 0) === (k.s > 0) ? "positif" : "negatif";
  return { texte: `${d > 0 ? "+" : "−"}${dec(Math.abs(d))}${unite}`, ton, peu };
}

function ecartPastille(k) {
  const e = variation(k);
  if (!e) return null;
  return h("span", { class: "ia-ecart", title: `Semaine d'avant : ${ecrit(k.a, k.u)}${e.peu ? " · moins de 30 personnes, à lire avec prudence" : ""}` },
    pastille(e.texte, { couleur: couleurTon(e.ton) }));
}

/** Une case : titre, chiffre, variation. `absent` : un chiffre que l'app ne mesure pas encore. */
function kase(titre, k, { detail, absent } = {}) {
  if (absent) {
    return h("div", { class: "kpi verre ia-carte bl-absent" }, h("div", { class: "gauche" }, surtitre(titre), h("div", { class: "valeur" }, "pas encore suivi")));
  }
  return h("div", { class: "kpi verre ia-carte", title: detail },
    h("div", { class: "gauche" },
      surtitre(titre),
      h("div", { class: "valeur" }, ecrit(k?.v, k?.u)),
      h("div", { class: "ia-ecarts" }, ecartPastille(k), detail && h("small", { class: "bl-detail" }, detail))));
}

function grille(titre, cases) {
  const l = cases.filter(Boolean);
  l.forEach((c, i) => entree(c, i + 1));
  return l.length ? h("div", { class: "ia-groupe" }, titre && surtitre(titre), h("div", { class: "grille-kpi ia-grille" }, l)) : null;
}

function titreBloc(texte) { return h("h2", { class: "bl-titre" }, texte); }

// ───────── onboarding ─────────

function onboarding(o) {
  const etapes = o.etapes ?? [];
  const lignes = etapes.map((e) => {
    const ab = e.abandon ?? {};
    const v = variation(ab);
    return [e.nom, e.part?.v ?? 0, `${dec(e.part?.v ?? 0)} %`,
      `${nb(e.vus)} vus · abandon ${ecrit(ab.v, "%")}${v ? ` (${v.texte} vs sem. d'avant)` : ""}`, e.vus < MINIMUM];
  });
  // l'abandon écran par écran, en barres : cette semaine (pleine) et la semaine d'avant (fantôme)
  const abandon = etapes.length ? bloc(
    enTetePanneau("Abandon par écran", legende([{ nom: "7 derniers jours", couleur: C1 }, { nom: "7 jours d'avant", couleur: C2 }])),
    barres(etapes.map((e) => e.abandon?.v ?? 0), {
      fantome: etapes.map((e) => e.abandon?.a),
      axe: etapes.map((e, i) => (i % 2 === 0 ? e.nom : "")),
      aide: (i) => `${etapes[i].nom} : ${ecrit(etapes[i].abandon?.v, "%")} s'arrêtent ici (avant : ${ecrit(etapes[i].abandon?.a, "%")})`,
      textes: etapes.map((e) => (e.abandon?.v ? dec(e.abandon.v, 0) + " %" : "")),
      hauteur: "var(--t-graphique)",
    })) : null;
  return [
    titreBloc("Onboarding"),
    grille(null, [
      kase("Commencent", o.debuts),
      kase("Arrivent au paywall", o.paywall),
      kase("Finissent", o.fini),
    ]),
    barresH("Entonnoir écran par écran", lignes, "part de ceux qui commencent"),
    abandon,
  ];
}

// ───────── paywall ─────────

function marches(c) {
  const max = Math.max(1, ...c.marches.map((m) => m.v));
  return h("div", { class: "bl-chemin verre" },
    surtitre(c.nom),
    h("div", { class: "nd-graphe" }, c.marches.map((m) => [
      h("span", { class: "nd-nom" }, m.nom),
      h("span", { class: "nd-piste" }, h("i", { style: { "--part": m.v / max } })),
      h("span", { class: "nd-valeur" }, h("b", null, nb(m.v)), h("small", null, `avant ${nb(m.a)}`)),
    ])),
    h("div", { class: "bl-conversion" }, h("span", null, "Conversion"), h("b", null, ecrit(c.conversion?.v, "%")), ecartPastille(c.conversion)));
}

function winback(etiquettes) {
  const lines = etiquettes.map((e) => [
    e.etiquette,
    e.vus.v ?? 0,
    `${nb(e.vus.v)} appareils · ${nb(e.lance.v)} ont lancé · ${nb(e.paye.v)} ont payé`,
    e.conversion?.v != null ? dec(e.conversion.v) + " %" : "—",
    e.conversion?.a != null ? dec(e.conversion.a) + " %" : "—",
  ]);
  return lines.length ? barresH("Suivi de relance par étiquette", lines, "appareils ayant vu l'offre") : null;
}

function paywall(p) {
  const types = p.types ?? [];
  const conv = types.length ? bloc(
    enTetePanneau("Conversion par paywall", legende([{ nom: "7 derniers jours", couleur: C1 }, { nom: "7 jours d'avant", couleur: C2 }])),
    barres(types.map((t) => t.conversion?.v ?? 0), {
      fantome: types.map((t) => t.conversion?.a),
      axe: types.map((t) => t.nom),
      textes: types.map((t) => (t.conversion?.v != null ? dec(t.conversion.v) + " %" : "")),
      aide: (i) => `${types[i].nom} : ${nb(types[i].convertis?.v)} sur ${nb(types[i].vus?.v)} (avant ${nb(types[i].convertis?.a)} sur ${nb(types[i].vus?.a)})`,
      hauteur: "var(--t-graphique)",
    })) : null;
  const etiquettes = p.winback_etiquettes ?? [];
  return [
    titreBloc("Paywall"),
    grille(null, [
      kase("Voient un paywall", p.vus),
      kase("Achètent ou essaient", p.achats),
      kase("Conversion", p.conversion),
      kase("Essais démarrés", p.essais, { detail: "démarrés il y a 3 à 10 jours" }),
      kase("Essais annulés", p.essais_annules, { detail: "résiliés par l'utilisateur" }),
    ]),
    grille("Les 4 paywalls", types.map((t) => kase(t.nom, t.conversion, { detail: `${nb(t.convertis?.v)} / ${nb(t.vus?.v)}` }))),
    conv,
    h("div", { class: "ia-groupe" }, surtitre("Relance -50 %, par chemin"), h("div", { class: "bl-chemins" }, (p.chemins ?? []).map(marches))),
    winback(etiquettes),
  ];
}

// ───────── in-app ─────────

function inapp(i) {
  const ret = i.retention ?? [];
  const retCourbe = ret.length ? bloc(
    enTetePanneau("Rétention J1 à J7", legende([{ nom: "7 derniers jours", couleur: C1 }, { nom: "7 jours d'avant", couleur: C2 }])),
    courbe({
      series: [
        { nom: "7 derniers jours", couleur: C1, valeurs: ret.map((r) => r.k?.v ?? null) },
        { nom: "7 jours d'avant", couleur: C2, valeurs: ret.map((r) => r.k?.a ?? null) },
      ],
      etiquettes: ret.map((r) => "J" + r.j),
      format: (v) => dec(v) + " %",
      hauteur: "var(--t-graphique)",
    })) : null;
  const jours = i.jours ?? [];
  const jc = (j) => new Date(j + "T12:00").toLocaleDateString("fr-FR", { day: "numeric", month: "short" });
  const actifs = jours.length ? bloc(
    enTetePanneau("Actifs et scans par jour", legende([{ nom: "Actifs", couleur: C1 }, { nom: "Scans", couleur: C2 }])),
    courbe({
      series: [{ nom: "Actifs", couleur: C1, valeurs: jours.map((j) => j.actifs) }, { nom: "Scans", couleur: C2, valeurs: jours.map((j) => j.scans) }],
      etiquettes: jours.map((j) => jc(j.jour)),
      format: nb,
      hauteur: "var(--t-graphique)",
    }),
    h("div", { class: "nd-axe" }, h("span", null, jc(jours[0].jour)), h("span", null, "le dernier jour est en cours"), h("span", null, jc(jours.at(-1).jour)))) : null;
  const r = (n) => ret.find((x) => x.j === n)?.k;
  const c = i.courses ?? {};
  const rc = i.recettes ?? {};
  const ia = i.ia ?? {};
  const cr = i.crowd ?? {};
  return [
    titreBloc("In-app"),
    grille("Ils reviennent", [kase("Actifs", i.actifs), kase("Rétention J1", r(1)), kase("Rétention J3", r(3)), kase("Rétention J7", r(7)), kase("Temps moyen par session", i.temps_moyen)]),
    retCourbe,
    grille("Scans", [
      kase("Scans par actif", i.scans_par_actif, { detail: `${nb(i.scans?.v)} scans` }),
      kase("Verdict « bon »", i.verdict_bon, { detail: "produits trouvés" }),
      kase("Gratuits au bout des 5 scans", i.quota_gratuits, { detail: "jours où un gratuit scanne" }),
      kase("Scans par jour des payants", i.scans_jour_payants),
    ]),
    actifs,
    grille("Courses et recettes", [
      kase("Utilisent les courses", c.personnes),
      kase("Listes créées", c.listes),
      kase("Produits ajoutés ou cochés", c.produits),
      kase("Ouvrent une recette", rc.ouvrent),
      kase("Lancent une recette", rc.cuisinent, { detail: "mode cuisine" }),
    ]),
    grille("Accueil", [...(i.accueil ?? []).map((a) => kase(a.nom, a.k, { detail: "part des actifs" })), kase("Recherches qui trouvent", i.recherches_trouvees)]),
    grille("Recherche IA et crowdsourcing", [
      kase("Recherche IA, trouvé", ia.trouve, { detail: `${nb(ia.recherches?.v)} recherches` }),
      kase("Délai de la recherche IA", ia.delai, { detail: "médiane" }),
      kase("Photos envoyées", cr.photos, { detail: `${nb(cr.photographes?.v)} personnes` }),
      kase("Fiches produit envoyées", cr.fiches),
      kase("Délai de réponse", cr.delai, { detail: "médiane, fiches revues" }),
      kase("Fiches en attente", cr.en_attente),
    ]),
  ];
}

// ───────── la page ─────────

export async function blocs(ctx, relire) {
  const t = await ctx.appeler("blocs", { business: ctx.business });
  const pays = t.pays ?? [];
  if (choix.pays !== "*" && !pays.some((p) => p.code === choix.pays)) choix.pays = "*";
  const v = t.vues?.[choix.pays] ?? t.vues?.["*"] ?? {};
  const options = [{ id: "*", libelle: "Global" }, ...pays.map((p) => ({ id: p.code, libelle: `${nomPays(p.code)} (${nb(p.actifs)})` }))];
  const filtre = menuChoix(options, choix.pays, (id) => { choix.pays = id; rendu.calme = true; relire(); }, "Pays réglé sur le téléphone");
  const calc = t.calcule ? new Date(t.calcule).toLocaleString("fr-FR", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }) : "…";
  return [
    h("div", { class: "nd-filtres" }, filtre),
    note(`7 derniers jours contre les 7 d'avant · calculé le ${calc}, toutes les 30 min`),
    ...onboarding(v.onboarding ?? {}),
    ...paywall(v.paywall ?? {}),
    ...inapp(v.inapp ?? {}),
  ].filter(Boolean);
}
