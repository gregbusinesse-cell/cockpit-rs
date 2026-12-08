// « Paywall » : ce qui marche et ce qui coince, en direct (morceau `paywall` de la commande `direct`,
// cockpit_stats_v24_paywall_direct.sql). Relu toutes les 15 s tant que la page est à l'écran ; les chiffres roulent quand
// ils bougent. Vert : le paywall qui convertit le mieux ; rouge : le pire, et la marche où l'on perd le plus de monde.

import { h, bloc, enTetePanneau, grilleKpi, kpi, barres, segmente, rendu } from "../../composants.js";
import { nb, dec, euros, table, note } from "./nouveau.js";
import { ASSEZ, evolution, classer, pireMarche } from "./paywall_calcul.js";

const RYTHME = 15000;
const choix = { periode: "jour" };
const PERIODES = [["jour", "Aujourd'hui"], ["sept", "7 jours"]];
const PAYWALLS = { da1: "Entrée, design 1", da2: "Entrée, design 2", ancien: "Entrée, ancienne app",
  app: "Ouvert depuis l'app", famille: "Famille", moins50: "Offre -50 %", inconnu: "Origine inconnue" };
const OFFRES = { mensuel: "Mensuel", annuel: "Annuel", famille: "Famille", moins50: "Annuel -50 %" };
const GESTES = { lance: "Paiement lancé", paye: "Abonné", annule: "Paiement annulé" };
let dernier = null;
let vus = null; // les mouvements déjà montrés, pour faire clignoter les nouveaux

const part = (n, base) => (base ? n / base : 0);
const pct = (n, base) => (base ? dec(100 * part(n, base)) + " %" : "0 %");

function entonnoir(p) {
  const t = p.total ?? { vus: 0, lances: 0, payes: 0 };
  const a = p.avant ?? { vus: 0, lances: 0, payes: 0 };
  const pire = pireMarche(t);
  const carte = (cle, titre, sous) => {
    const e = evolution(t[cle], a[cle]);
    const el = kpi({ titre, valeur: t[cle], format: nb, delta: e?.texte, ton: e?.ton, note: sous, grande: true, cle: `pw.${choix.periode}.${cle}` });
    if (pire === cle) el.classList.add("pw-fuite");
    return el;
  };
  return grilleKpi(
    carte("vus", "Paywall vu", "personnes"),
    carte("lances", "Paiement lancé", `${pct(t.lances, t.vus)} des vus`),
    carte("payes", "Abonnés", `${pct(t.payes, t.lances)} des paiements lancés`),
  );
}

function barresTon(titre, aide, lignes) {
  if (!lignes.length) return null;
  const max = Math.max(...lignes.map((l) => l.part), 1e-9);
  const b = bloc(enTetePanneau(titre, h("span", { class: "accessoire-texte" }, aide)),
    h("div", { class: "nd-graphe nd-gros" }, lignes.map((l) => [
      h("span", { class: "nd-nom", title: l.nom }, l.nom),
      h("span", { class: `nd-piste ${l.ton}` }, h("i", { style: { "--part": l.part / max } })),
      h("span", { class: `nd-valeur ${l.ton}` }, h("b", null, l.valeur), h("small", null, l.detail)),
    ])));
  b.classList.add("nd-bloc");
  return b;
}

function paywalls(p) {
  const lignes = classer((p.paywalls ?? []).filter((x) => x.cle !== "moins50" && x.vus > 0));
  return barresTon("Chaque paywall", "qui s'abonne après l'avoir vu ; design 1 « Choisis ton plan », design 2 « personnalisé »", lignes.map((x) => ({
    nom: PAYWALLS[x.cle] ?? x.cle, part: part(x.payes, x.vus), valeur: pct(x.payes, x.vus), ton: x.ton,
    detail: `${nb(x.payes)} sur ${nb(x.vus)}` + (x.vus < ASSEZ ? " · trop peu pour juger" : ""),
  })));
}

function offres(p) {
  return table("Chaque offre", ["Offre", "Paiements lancés", "Annulés", "Abonnés (essai compris)", "Encaissé (stores)"],
    (p.offres ?? []).map((x) => [OFFRES[x.cle] ?? x.cle, nb(x.lances), x.lances ? pct(x.annules, x.lances) : "",
      x.cle === "moins50" ? "non envoyé par l'app" : nb(x.payes), x.ventes ? `${euros(x.euros)} · ${nb(x.ventes)} vente${x.ventes > 1 ? "s" : ""}` : "0 €"]));
}

function cadeau(p) {
  const c = p.cadeau ?? { ouvert: 0, vu: 0, lance: 0 };
  const ventes = (p.offres ?? []).find((x) => x.cle === "moins50")?.ventes ?? 0;
  const base = Math.max(c.ouvert, c.vu);
  const marches = [["Cadeau ouvert", c.ouvert], ["Offre -50 % vue", c.vu], ["Paiement lancé", c.lance], ["Ventes (stores)", ventes]];
  return barresTon("Cadeau puis -50 %", "après la croix ou un paiement abandonné",
    marches.map(([nom, n]) => ({ nom, part: part(n, base), valeur: nb(n), detail: pct(n, base), ton: "" })));
}

function jours(l) {
  if (!l?.length) return null;
  const date = (j) => new Date(j + "T12:00:00").toLocaleDateString("fr-FR", { day: "numeric", month: "numeric" });
  const b = bloc(enTetePanneau("Jour par jour", h("span", { class: "accessoire-texte" }, "part des vus qui s'abonnent, le dernier jour n'est pas fini")),
    barres(l.map(([, v, p]) => part(p, v)), { axe: l.map(([j]) => date(j)), textes: l.map(([, v, p]) => pct(p, v)), courante: l.length - 1 }));
  b.classList.add("nd-bloc");
  return b;
}

function mouvements(flux) {
  const cle = (f) => f.join("|");
  const neufs = vus ? flux.filter((f) => !vus.has(cle(f))).length : 0;
  vus = new Set(flux.map(cle));
  const t = table("Derniers mouvements", ["Geste", "Offre", "Paywall", "Heure"], flux.map(([quand, geste, offre, paywall, pf]) => [
    h("b", { class: geste === "paye" ? "ton-ok-texte" : geste === "annule" ? "ton-mauvais-texte" : null }, GESTES[geste] ?? geste),
    OFFRES[offre] ?? "", PAYWALLS[paywall] ?? paywall,
    `${new Date(quand).toLocaleTimeString("fr-FR", { hour: "2-digit", minute: "2-digit" })} · ${pf === "ios" ? "iPhone" : "Android"}`,
  ]));
  if (t && neufs) t.classList.add("pw-neuf");
  return t;
}

function dessiner(el, v, erreur) {
  const d = v?.paywall;
  if (!d?.periodes) {
    el.replaceChildren(note(erreur ? "En direct indisponible : " + erreur : v ? "Pas encore de chiffres sur le serveur." : "Lecture en cours…"));
    return;
  }
  const p = d.periodes[choix.periode];
  const lu = new Date(d.calcule).toLocaleTimeString("fr-FR");
  const contre = choix.periode === "jour" ? "hier à la même heure" : "les 7 jours d'avant";
  el.replaceChildren(...[
    h("div", { class: "nd-note" }, h("b", null, erreur ? "Connexion perdue. " : "● En direct. "), `Lu à ${lu}, comparé à ${contre}. En rouge, là où l'on perd le plus.`),
    entonnoir(p), paywalls(p), offres(p), cadeau(p), jours(d.jours), mouvements(d.flux ?? []),
  ].filter(Boolean));
}

/** La page Paywall. `relire` la redessine après un choix. */
export async function paywall_page(ctx, relire) {
  const el = h("div", { class: "nd-direct" });
  let monte = false;
  let enCours = false;
  const redessiner = (erreur) => {
    const avant = rendu.calme;
    rendu.calme = true;
    dessiner(el, dernier, erreur);
    rendu.calme = avant;
  };
  const lire = async () => {
    if (enCours || document.hidden) return;
    enCours = true;
    try {
      // sans passer par `appeler` : une coupure ne doit pas empiler un message à chaque relecture
      dernier = await window.__TAURI__.core.invoke("direct", { business: ctx.business });
      redessiner(null);
    } catch (e) {
      redessiner(String(e));
    } finally {
      enCours = false;
    }
  };
  dessiner(el, dernier, null);
  lire();
  const minuterie = setInterval(() => {
    if (el.isConnected) monte = true;
    else if (monte) return clearInterval(minuterie);
    lire();
  }, RYTHME);
  const periodes = segmente(PERIODES.map(([id, libelle]) => ({ id, libelle })), choix.periode, (v) => { choix.periode = v; rendu.calme = true; relire(); });
  return [h("div", { class: "nd-filtres" }, periodes), el];
}
