// Accueil : le revenu de la période en héros, six chiffres, la semaine, le score, les actifs, le fil et les vidéos ;
// les réseaux à gauche et le plan de Notes à droite, repliables. Tout arrive écrit par la commande `accueil`.

import { categories, h, grilleKpi, rangee, bloc, enTetePanneau, legende, barres, surtitre, point, ligneFil, vide, pastille, chiffre, rendu } from "../composants.js";
import { etat } from "./app/etat.js";
import { choixBoutique, choixPays, carteKpi } from "./app/outils.js";
import { heros } from "./app/heros.js";
import { radar } from "./app/radar.js";
import { avecGraphes } from "./data/tableau.js";
import { panneauReseau, panneauPlan } from "./app/lateraux.js";

const LEGENDE = ["var(--blanc-barre)", "var(--blanc-repere)"];

// le dernier rendu : la période et les panneaux latéraux se redessinent sans attendre la base
let dernier = null;

async function rendre(racine, ctx) {
  const vue = await ctx.appeler("accueil", { business: ctx.business, periode: etat.periode });
  // un rendu hors page pour l'index de la palette ne garde rien et n'a pas de panneaux latéraux
  if (!ctx.indexation) {
    dernier = { racine, ctx, vue };
    ctx.page.sousTitre(vue.sousTitre);
    ctx.page.outils(choixPays(ctx, vue.pays, vue.paysVus), choixBoutique(ctx, vue.boutique));
    lateraux(racine, ctx, vue);
  }
  // un bloc sans chiffre calculable ne s'affiche pas
  const paire = (poids, blocs, options) => {
    const l = blocs.filter(Boolean);
    return l.length === 2 ? rangee(poids, l, options) : l;
  };
  const argent = [heros(ctx, vue.heros, choisirPeriode), vue.kpis.length ? kpis(vue.kpis) : null];
  const semaineEtScore = paire([1, 1], [vue.semaine.chiffres.length ? semaine(vue.semaine) : null, vue.score.global != null && vue.score.axes.length >= 3 ? score(vue.score) : null]);
  const activite = paire([3, 2], [vue.actifs.valeurs.some((v) => v != null) ? actifs(vue.actifs) : null, vue.fil.length ? fil(ctx, vue.fil) : null], { meneur: 0 });
  const lesVideos = vue.videos.lignes.length ? videos(ctx, vue.videos) : null;
  const choix = categories("accueil", [["Argent", argent], ["Semaine", [semaineEtScore]], ["Activité", [activite]], ["Vidéos", [lesVideos]]]);
  racine.replaceChildren(...[choix, argent, semaineEtScore, activite, lesVideos].flat(Infinity).filter(Boolean));
}

function choisirPeriode(p) {
  if (p === etat.periode || !dernier) return;
  etat.periode = p;
  rendu.calme = true;
  rendre(dernier.racine, dernier.ctx);
}

function kpis(cartes) {
  const grille = grilleKpi(...cartes.map((c, i) => carteKpi(c, "accueil.kpi." + i, { grande: true })));
  grille.classList.add("trois");
  return grille;
}

// les panneaux vivent dans la section de l'écran, de part et d'autre de la page ; un changement de business la reconstruit
function lateraux(racine, ctx, vue) {
  const page = racine.parentElement;
  const ecran = page.parentElement;
  ecran.classList.add("accueil");
  for (const el of ecran.querySelectorAll(":scope > .lateral")) el.remove();
  const reseau = () => panneauReseau(ctx, vue.reseau, vue.reseauOuvert, () => basculer("reseauOuvert", "accueil.reseau", gauche, reseau));
  const plan = () => panneauPlan(ctx, vue.plan, vue.taches, vue.planOuvert, () => basculer("planOuvert", "accueil.plan", droite, plan));
  let gauche = reseau();
  let droite = plan();
  page.before(gauche);
  // le plan et « À traiter » sont les notes du propriétaire : pas de panneau pour un invité
  if ((!ctx.invite || ctx.complet) && (vue.plan.sections.length || vue.taches.length)) page.after(droite);

  function basculer(champ, cle, el, construire) {
    vue[champ] = !vue[champ];
    ctx.appeler("regler", { cle, valeur: vue[champ] ? null : "0" });
    const neuf = construire();
    el.replaceWith(neuf);
    if (champ === "reseauOuvert") gauche = neuf;
    else droite = neuf;
  }
}

function semaine(s) {
  const b = s.barres;
  return bloc(
    enTetePanneau("Cette semaine, du lundi au dimanche", legende(b.legende.map((nom, i) => ({ nom, couleur: LEGENDE[i] })))),
    h(
      "div",
      { class: "mini-chiffres semaine-chiffres" },
      s.chiffres.map((c) => h("div", { class: "mini-chiffre" }, surtitre(c.libelle), h("span", { class: "valeur" }, chiffre(c.valeur, { format: () => c.texte, cle: "accueil.semaine." + c.libelle })), h("span", { class: "mini-aide" }, c.aide))),
    ),
    h("div", { class: "pousse" }, barres(b.valeurs, { fantome: b.avant, courante: b.courante, axe: b.axe, textes: s.textes, textesFantome: s.textesAvant, hauteur: "var(--t-barres-semaine)" })),
    tableJours(s.jours, s.chiffres.length > 1),
  );
}

// le détail jour par jour, écrit en entier : rien à survoler
function tableJours(jours, details) {
  const tete = ["Jour", "Revenu brut", "Semaine d'avant", ...(details ? ["Essais gratuits", "Nouveaux payants"] : [])];
  return h(
    "div",
    { class: "table-semaine" + (details ? "" : " courte") },
    h("div", { class: "rang tete" }, tete.map((t) => h("span", null, t))),
    jours.map((j) =>
      h("div", { class: ["rang", j.courant && "courant", j.aVenir && "a-venir"].filter(Boolean).join(" ") },
        h("span", null, j.nom + (j.courant ? " (aujourd'hui)" : "")),
        h("span", null, j.revenu),
        h("span", null, j.avant),
        details && h("span", null, j.essais),
        details && h("span", null, j.payants)),
    ),
  );
}

function serie(b) {
  return barres(b.valeurs, { fantome: b.avant, courante: b.courante, axe: b.axe, aide: (i) => b.aides[i] });
}

function score(sc) {
  return bloc(
    enTetePanneau("Score", h("span", { class: "accessoire-tag" }, "7 j contre 7 j")),
    radar(sc.axes, sc.aide),
    h(
      "div",
      { class: "score-pied" },
      h("span", { class: "score-global" }, chiffre(sc.global, { cle: "accueil.score" })),
      h("span", { class: "score-sur" }, "/ 100"),
      h("div", { class: "espace" }),
      h("span", { class: "score-faible" }, sc.faible),
    ),
  );
}

function actifs(b) {
  return bloc(enTetePanneau(b.titre, legende(b.legende.map((nom, i) => ({ nom, couleur: LEGENDE[i] })))), serie(b));
}

// le nom de chaque type en clair, et la vidéo d'un événement « VIDEO » (id `tiktok:pub:<vidéo>` ou `tiktok:palier:<vidéo>:<palier>`)
const TYPES_FIL = { ESSAI: "Essai gratuit", ACHAT: "Paiement", VIDEO: "Vidéo", AVIS: "Avis", MSG: "Message", RETOUR: "Retour", RANG: "Classement", VERSION: "Version" };
function videoDe(e) {
  if (e.type !== "VIDEO") return null;
  return (e.id.match(/^[a-z]+:pub:(.+)$/) ?? e.id.match(/^[a-z]+:palier:(.+):\d+$/))?.[1] ?? null;
}

function fil(ctx, evenements) {
  const types = new Set(evenements.map((e) => e.type));
  const aide = [
    types.has("ESSAI") && "Essai gratuit : quelqu'un a lancé l'essai, il ne paie pas encore",
    types.has("ACHAT") && "Paiement : un abonnement payé, nouveau ou renouvelé, avec l'offre, le prix et le pays",
    types.has("VIDEO") && "Vidéo : une vidéo publiée ou un palier de vues franchi ; un clic ouvre la vidéo dans Cockpit, ↗ l'ouvre sur TikTok",
  ].filter(Boolean);
  return h(
    "div",
    { class: "panneau-fil verre" },
    h("div", { class: "fil-tete" }, point("var(--succes)"), h("span", { class: "h2" }, "En direct : ce qui vient de se passer"), h("div", { class: "espace" }), h("span", { class: "fil-compte" }, `${evenements.length} événements`)),
    aide.length > 0 && h("div", { class: "fil-aide" }, aide.join(". ") + "."),
    evenements.length
      ? h("div", { class: "fil" }, evenements.map((e) => {
          const video = videoDe(e);
          return ligneFil(e, { etiquette: TYPES_FIL[e.type], entier: true, quandClic: video ? () => ctx.montrer("video", video) : undefined });
        }))
      : vide("Rien sur la période : le fil se remplit à chaque collecte."),
  );
}

const COLONNES = ["#", "Titre", "Âge", "Vues", "24 h", "Part.", "Enreg.", "Seuil"];

function videos(ctx, v) {
  return h(
    "section",
    { class: "panneau-top verre" },
    h("div", { class: "videos-tete" }, enTetePanneau(v.titre, pastille(v.seuil, { couleur: "var(--secondaire)" }))),
    v.lignes.length
      ? avecGraphes("accueil.videos", ["Titre", "Vues", "Gagnées en 24 h", "Partages", "Enregistrements"], v.lignes.map((l, i) => [`${i + 1}. ${l.titre}`, l.vues, l.gain, l.partages, l.enreg]), h(
          "div",
          { class: "table-videos" },
          h("div", { class: "rang tete" }, COLONNES.map((c) => h("span", { class: c === "Vues" ? "vues" : null }, c))),
          v.lignes.map((l, i) =>
            h(
              "button",
              { class: "rang", title: l.aide, onclick: () => ctx.montrer("video", l.id) },
              h("span", null, i + 1),
              h("span", { class: "titre" }, l.titre),
              h("span", null, l.age),
              h("span", { class: "vues" }, l.vues),
              h("span", { class: l.gagne ? "gagne" : null }, l.gain),
              h("span", null, l.partages),
              h("span", null, l.enreg),
              h("span", null, l.seuil == null ? "…" : l.seuil ? pastille("oui", { couleur: "var(--accent)" }) : pastille("non", { couleur: "var(--secondaire)" })),
            ),
          ),
        ))
      : vide(v.vide),
  );
}

export default {
  titre: "Accueil",
  sousTitre: "",
  rendre,
};
