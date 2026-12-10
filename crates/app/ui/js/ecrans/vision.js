// Vision : le rapport quotidien écrit par un agent dans la table Supabase `cockpit_vision` (docs/VISION_FORMAT.md),
// lu par la commande `vision_rapport`. En haut le dernier rapport : la synthèse, puis Onboarding, Paywall, In-app
// (ce qui marche en vert, ce qui marche moins en rouge, les actions) ; dessous les jours d'avant, repliés.
// La table est relue au plus toutes les 5 minutes (l'écran se redessine toutes les 30 s).

import { h, bloc, enTetePanneau, surtitre, vide } from "../composants.js";

const GARDE = 5 * 60_000;
let lu = null;

async function charger(ctx) {
  if (lu && lu.business === ctx.business && Date.now() - lu.quand < GARDE) return lu.v;
  const v = await ctx.appeler("vision_rapport", { business: ctx.business });
  lu = { business: ctx.business, quand: Date.now(), v };
  return v;
}

function jourLong(cle) {
  return new Date(cle + "T12:00").toLocaleDateString("fr-FR", { weekday: "long", day: "numeric", month: "long" });
}

function liste(points, classe) {
  const l = (points ?? []).filter(Boolean);
  return l.length ? h("ul", { class: "vision-liste" }, l.map((p) => h("li", { class: classe }, p))) : null;
}

function partie(titre, ton, points, classe) {
  const l = liste(points, classe);
  return l && h("div", { class: "vision-partie" }, h("span", { class: `vision-sous-titre ${ton}` }, titre), l);
}

function blocVision(titre, b) {
  if (!b) return null;
  const parties = [
    partie(b.marche?.titre || "Ça marche", "vert", b.marche?.points, "vision-point vert"),
    partie(b.moins?.titre || "Ça marche moins", "rouge", b.moins?.points, "vision-point rouge"),
    partie("À faire", "action", b.actions, "vision-action"),
  ].filter(Boolean);
  return parties.length ? h("div", { class: "vision-bloc verre" }, h("h3", { class: "vision-titre" }, b.titre || titre), ...parties) : null;
}

function rapport(c) {
  const blocs = [blocVision("Onboarding", c.onboarding), blocVision("Paywall", c.paywall), blocVision("In-app", c.in_app)].filter(Boolean);
  const actionsClassees = (c.actions_classées ?? []).length ? h("div", { class: "vision-bloc verre" },
    h("h3", { class: "vision-titre" }, "Actions classées"),
    h("ul", { class: "vision-liste" }, (c.actions_classées ?? []).map((a) =>
      h("li", { class: "vision-action" },
        h("b", null, a.action),
        h("span", null, ` (impact: ${a.impact}, effort: ${a.effort})`),
        h("br"),
        h("small", null, a.source))))) : null;
  const donneesAjouter = (c.données_a_ajouter ?? []).length ? h("div", { class: "vision-bloc verre" },
    h("h3", { class: "vision-titre" }, "Données à ajouter"),
    h("ul", { class: "vision-liste" }, (c.données_a_ajouter ?? []).map((d) => h("li", null, d)))) : null;
  const donneesPeperimees = (c.données_inutiles_ou_périmées ?? []).length ? h("div", { class: "vision-bloc verre" },
    h("h3", { class: "vision-titre" }, "Données inutiles/périmées"),
    h("ul", { class: "vision-liste" }, (c.données_inutiles_ou_périmées ?? []).map((d) => h("li", null, d)))) : null;
  return [
    c.synopsis && h("p", { class: "vision-texte" }, c.synopsis),
    blocs.length ? h("div", { class: "vision-blocs" }, blocs) : null,
    actionsClassees,
    donneesAjouter,
    donneesPeperimees,
  ].filter(Boolean);
}

/** Les jours d'avant : les lignes plus anciennes de la table, sinon l'historique écrit dans le dernier rapport. */
function historique(rapports, dernier) {
  const jours = rapports.length > 1
    ? rapports.slice(1).map((r) => ({ date: r.date, contenu: r.contenu ?? {} }))
    : (dernier.historique ?? []).map((j) => ({ date: j.date, contenu: { synopsis: j.synopsis } }));
  if (!jours.length) return null;
  return bloc(
    enTetePanneau("Jours d'avant"),
    h("div", { class: "vision-liste-historique" }, jours.map((j) => h("details", { class: "vision-jour-passe" },
      h("summary", { class: "vision-summary" }, h("b", null, jourLong(j.date)), j.contenu.synopsis ? h("span", null, " · " + j.contenu.synopsis) : null),
      ...rapport(j.contenu)))),
  );
}

async function rendre(racine, ctx) {
  ctx.page.sousTitre("Le rapport du jour : ce qui marche, ce qui marche moins, quoi faire");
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
  const dateRapport = new Date((c.date ?? premier.date) + "T00:00");
  const heuresEcoulees = (Date.now() - dateRapport) / (1000 * 60 * 60);
  const bandeauPeriode = heuresEcoulees > 26 ? h("div", { class: "vision-bandeau-perime" },
    `⚠ Rapport de ${jourLong(c.date ?? premier.date)} (${Math.floor(heuresEcoulees)}h). À jour après prochain passage 00h00.`) : null;
  racine.replaceChildren(...[
    bandeauPeriode,
    h("div", { class: "vision-synopsis verre" }, surtitre(jourLong(c.date ?? premier.date)), ...rapport(c)),
    historique(v.rapports, c),
  ].filter(Boolean));
}

export default {
  titre: "Vision",
  sousTitre: "",
  rendre,
};
