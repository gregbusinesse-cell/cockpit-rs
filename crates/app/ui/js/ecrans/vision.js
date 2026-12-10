// Vision : le rapport quotidien écrit par un agent dans la table Supabase `cockpit_vision` (docs/VISION_FORMAT.md),
// lu par la commande `vision_rapport`. En haut les chiffres clés et leur évolution, la synthèse, puis Onboarding,
// la santé du tracking (contrôle de 00h00), Paywall, In-app, Acquisition, Rétention (ce qui marche en vert, ce qui marche moins en rouge, les actions),
// les actions classées impact × effort, les données à ajouter ou à jeter ; dessous les jours d'avant, repliés.
// Un point est une chaîne (ancien format) ou un objet {texte, chiffre, tendance, source_nom, source_url}.
// Rien n'est dessiné pour une section vide. La table est relue au plus toutes les 5 minutes.

import { h, bloc, enTetePanneau, surtitre, vide } from "../composants.js";
import { lien } from "../pont.js";

const GARDE = 5 * 60_000;
const PERIME_H = 26;
let lu = null;

const DOMAINES = [
  ["onboarding", "Onboarding"],
  ["paywall", "Paywall"],
  ["in_app", "In-app"],
  ["acquisition", "Acquisition"],
  ["retention", "Rétention"],
];

async function charger(ctx) {
  if (lu && lu.business === ctx.business && Date.now() - lu.quand < GARDE) return lu.v;
  const v = await ctx.appeler("vision_rapport", { business: ctx.business });
  lu = { business: ctx.business, quand: Date.now(), v };
  return v;
}

function jourLong(cle) {
  return new Date(cle + "T12:00").toLocaleDateString("fr-FR", { weekday: "long", day: "numeric", month: "long" });
}

const plein = (t) => typeof t === "string" ? t.trim() !== "" : t != null;

/** {sens, texte, bon} ou une chaîne (« +12 % », « −3 pts »…) : une flèche colorée. */
function badgeTendance(t) {
  if (!plein(t)) return null;
  const o = typeof t === "string" ? { texte: t } : t;
  const sens = o.sens ?? (/^\s*[+↑]/.test(o.texte ?? "") ? "hausse" : /^\s*[-−↓]/.test(o.texte ?? "") ? "baisse" : "stable");
  const fleche = sens === "hausse" ? "↑" : sens === "baisse" ? "↓" : "→";
  const ton = o.bon === true ? "bon" : o.bon === false ? "mauvais" : "neutre";
  const texte = (o.texte ?? "").replace(/^\s*[↑↓→]\s*/, "");
  return h("span", { class: `vision-tendance ${ton}`, title: o.aide ?? "" }, fleche, texte ? " " + texte : "");
}

function lienSource(nom, url) {
  if (!plein(nom) && !plein(url)) return null;
  const texte = nom || url.replace(/^https?:\/\/(www\.)?/, "").split("/")[0];
  return url
    ? h("button", { class: "vision-source", title: url, onclick: (e) => { e.stopPropagation(); lien(url); } }, texte, " ↗")
    : h("span", { class: "vision-source muet" }, texte);
}

/** Un point : chaîne simple, ou objet riche avec chiffre, tendance et source cliquable. */
function contenuPoint(p) {
  if (typeof p === "string") return [p];
  const meta = [badgeTendance(p.tendance), lienSource(p.source_nom, p.source_url)].filter(Boolean);
  return [
    p.chiffre != null && p.chiffre !== "" ? h("b", { class: "vision-chiffre" }, String(p.chiffre)) : null,
    p.texte ?? "",
    meta.length ? h("span", { class: "vision-meta" }, ...meta) : null,
  ].filter((x) => x != null && x !== "");
}

function liste(points, classe) {
  const l = (points ?? []).filter((p) => typeof p === "string" ? p.trim() : p && (p.texte || p.chiffre != null));
  return l.length ? h("ul", { class: "vision-liste" }, l.map((p) => h("li", { class: classe }, ...contenuPoint(p)))) : null;
}

function partie(titre, ton, points, classe) {
  const l = liste(points, classe);
  return l && h("div", { class: "vision-partie" }, h("span", { class: `vision-sous-titre ${ton}` }, titre), l);
}

function blocVision(titre, b) {
  if (!b) return null;
  const parties = [
    partie(b.marche?.titre || "Ça marche", "vert", b.marche?.points, "vision-point v-ok"),
    partie(b.moins?.titre || "Ça marche moins", "rouge", b.moins?.points, "vision-point v-ko"),
    partie("À faire", "action", b.actions, "vision-action"),
  ].filter(Boolean);
  return parties.length ? h("div", { class: "vision-bloc" }, h("h3", { class: "vision-titre" }, b.titre || titre), ...parties) : null;
}

/** 4 à 6 chiffres clés : valeur, évolution, comparaison au repère du playbook. */
function chiffresCles(liste) {
  const l = (liste ?? []).filter((c) => c && plein(c.libelle) && c.valeur != null && c.valeur !== "");
  if (!l.length) return null;
  return h("div", { class: "vision-chiffres" }, l.slice(0, 6).map((c) => h("div", { class: "vision-chiffre-cle" },
    surtitre(c.libelle),
    h("div", { class: "vision-valeur" }, String(c.valeur)),
    h("div", { class: "vision-bas" }, badgeTendance(c.tendance), plein(c.avant) ? h("span", { class: "vision-avant" }, "avant " + c.avant) : null),
    plein(c.repere) ? h("div", { class: "vision-repere" }, c.repere, " ", lienSource(c.source_nom, c.source_url)) : null)));
}

const NIVEAUX = { fort: 3, élevé: 3, eleve: 3, haut: 3, moyen: 2, faible: 1, bas: 1 };
function etiquette(cle, valeur) {
  const n = NIVEAUX[String(valeur ?? "").toLowerCase()] ?? 0;
  return h("span", { class: `vision-niveau ${cle} n${n}` }, `${cle} ${valeur ?? "?"}`);
}

function actionsClassees(actions) {
  const l = (actions ?? []).filter((a) => a && plein(a.action));
  if (!l.length) return null;
  return h("div", { class: "vision-bloc" },
    h("h3", { class: "vision-titre" }, "Actions classées (impact × effort)"),
    h("ol", { class: "vision-liste vision-classees" }, l.map((a) => h("li", { class: "vision-classee" },
      h("div", { class: "vision-classee-haut" }, h("b", null, a.action), h("span", { class: "vision-niveaux" }, etiquette("impact", a.impact), etiquette("effort", a.effort))),
      plein(a.chiffre) || plein(a.pourquoi) ? h("div", { class: "vision-pourquoi" }, plein(a.chiffre) ? h("b", { class: "vision-chiffre" }, a.chiffre) : null, a.pourquoi ?? "") : null,
      plein(a.source_nom) || plein(a.source_url) ? h("div", { class: "vision-meta" }, lienSource(a.source_nom, a.source_url))
        : plein(a.source) ? h("small", { class: "vision-source-texte" }, a.source) : null))));
}

function listeSimple(titre, points, classe) {
  const l = liste(points, classe);
  return l && h("div", { class: "vision-bloc" }, h("h3", { class: "vision-titre" }, titre), l);
}

/** « Santé du tracking » (contrôle de 00h00) : le verdict, et ce qui cloche ; une ligne si tout va bien. */
function santeTracking(t) {
  if (!t || !plein(t.verdict)) return null;
  const ton = { "OK": "bon", "à surveiller": "neutre", "cassé": "mauvais" }[t.verdict] ?? "neutre";
  const titre = h("h3", { class: "vision-titre" }, "Santé du tracking ", h("span", { class: `vision-tendance ${ton}` }, t.verdict));
  const points = liste(t.points, "vision-point v-doute");
  return h("div", { class: "vision-bloc" }, titre, plein(t.resume) ? h("p", { class: "vision-texte" }, t.resume) : null, points);
}

function rapport(c) {
  const blocs = DOMAINES.map(([cle, titre]) => blocVision(titre, c[cle])).filter(Boolean);
  const donnees = [
    listeSimple("Données à ajouter", c.données_a_ajouter, "vision-point v-plus"),
    listeSimple("Données inutiles ou périmées", c.données_inutiles_ou_périmées, "vision-point v-moins"),
    listeSimple("Données douteuses ce jour", c.données_douteuses, "vision-point v-doute"),
  ].filter(Boolean);
  return [
    plein(c.synopsis) ? h("p", { class: "vision-texte" }, c.synopsis) : null,
    santeTracking(c.sante_tracking),
    blocs.length ? h("div", { class: "vision-blocs" }, blocs) : null,
    actionsClassees(c.actions_classées),
    donnees.length ? h("div", { class: "vision-blocs" }, donnees) : null,
  ].filter(Boolean);
}

/** Les jours d'avant : les lignes plus anciennes de la table, sinon l'historique écrit dans le dernier rapport. */
function historique(rapports, dernier) {
  const jours = rapports.length > 1
    ? rapports.slice(1).map((r) => ({ date: r.date, contenu: r.contenu ?? {} }))
    : (dernier.historique ?? []).filter((j) => j?.date).map((j) => ({ date: j.date, contenu: { synopsis: j.synopsis } }));
  if (!jours.length) return null;
  return bloc(
    enTetePanneau("Jours d'avant"),
    h("div", { class: "vision-liste-historique" }, jours.map((j) => h("details", { class: "vision-jour-passe" },
      h("summary", { class: "vision-summary" }, h("b", null, jourLong(j.date)), plein(j.contenu.synopsis) ? h("span", null, " · " + j.contenu.synopsis) : null),
      ...rapport(j.contenu)))),
  );
}

async function rendre(racine, ctx) {
  ctx.page.sousTitre("Le rapport de la nuit : chiffres réels, ce qui marche, ce qui marche moins, quoi faire");
  const v = await charger(ctx);
  if (v.etat !== "ok") {
    const texte = v.etat === "absent"
      ? "Aucun rapport encore : la table cockpit_vision n'existe pas encore dans Supabase."
      : "Aucun rapport encore : le premier arrivera après le prochain passage de l'agent.";
    racine.replaceChildren(vide(texte));
    return;
  }
  const [premier] = v.rapports;
  const c = premier.contenu ?? {};
  const date = c.date ?? premier.date;
  // le rapport du jour J est écrit à 00h00 : il est périmé 26 h après ce minuit (ou après sa dernière écriture)
  const ecrit = premier.maj ? new Date(premier.maj) : new Date(date + "T00:00");
  const heures = (Date.now() - Math.max(ecrit, new Date(date + "T00:00"))) / 3_600_000;
  const bandeau = heures > PERIME_H ? h("div", { class: "vision-bandeau-perime" },
    `Rapport du ${jourLong(date)}, écrit il y a ${Math.floor(heures)} h : le passage de 00h00 n'a pas eu lieu. Les chiffres ne sont plus ceux du jour.`) : null;
  racine.replaceChildren(...[
    bandeau,
    chiffresCles(c.chiffres_cles),
    h("div", { class: "vision-synopsis verre" }, surtitre(jourLong(date)), ...rapport(c)),
    historique(v.rapports, c),
  ].filter(Boolean));
}

export default {
  titre: "Vision",
  sousTitre: "",
  rendre,
};
