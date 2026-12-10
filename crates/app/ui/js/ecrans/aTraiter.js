// À traiter : les signalements de l'app (Supabase, en lecture), puis les tâches ouvertes par genre, l'ajout à la main
// et les faites. Les tâches arrivent formatées de la commande `sav`, les signalements de `signalements` ; les couleurs
// sont des noms de variables de theme.css. La page est construite une fois : un rafraîchissement remplace les listes,
// jamais le champ d'ajout.

import { brefSav } from "./en_bref.js";
import { enBref } from "../composants.js";
import { h, panneau, pastille, point, vide, caseRonde } from "../composants.js";

const v = (nom) => `var(--${nom})`;
const LIMITE_GROUPE = 8;

// l'état local, gardé d'un rendu à l'autre
const local = { toutGroupes: new Set(), faitesOuvert: false };

function etiquette(e) {
  return e && pastille(e.texte, { couleur: v(e.couleur) });
}

function boutonPrincipal(texte, quandClic) {
  return h("button", { class: "bouton-principal", onclick: quandClic }, texte);
}

/** « Voir les N », « Réduire ». */
function boutonVoir(n, tout, basculer) {
  return h("button", { class: "voir-tout", onclick: basculer }, tout ? "Réduire" : `Voir les ${n}`);
}

// signalements

/** Les signalements de produit en attente et les avis « pas utile » commentés d'un scan ; rien s'il n'y en a pas. */
function panneauxSignalements(s) {
  if (!s) return [];
  const carte = (titre, texte, pied) => h("div", { class: "signalement-sav" }, h("b", null, titre), texte && h("span", null, texte), h("small", null, pied));
  const liste = (s.liste ?? []).map((r) =>
    carte(r.produit || r.code || "Produit", [r.raison, r.commentaire].filter(Boolean).join(" : "), [r.code, r.quand].filter(Boolean).join(" · ")));
  const avis = (s.avis_scan ?? []).map((a) =>
    carte(`Scan ${a.code ?? ""}, verdict ${a.verdict ?? "?"}`, [a.raison, a.commentaire].filter(Boolean).join(" : "), a.quand ?? ""));
  return [
    liste.length && panneau({ titre: `Signalements de produit en attente (${s.attente})`, accessoire: h("span", { class: "accessoire-texte" }, s.lu) }, h("div", { class: "taches" }, liste)),
    avis.length && panneau({ titre: `Scans jugés pas utiles, 7 jours (${s.avis_scan7})`, accessoire: h("span", { class: "accessoire-texte" }, s.lu) }, h("div", { class: "taches" }, avis)),
  ].filter(Boolean);
}

// tâches

function ligneTache(t, vue) {
  return h(
    "div",
    { class: t.faite ? "tache faite" : "tache" },
    caseRonde({ faite: t.faite, alerte: t.alerte, quandClic: () => vue.ctx.appeler("sav_cocher", { id: t.id, fait: !t.faite }) }),
    h("div", { class: "corps" }, h("span", { class: "texte" }, t.texte), t.detail && h("span", { class: "detail" }, t.detail)),
    etiquette(t.pastille),
    t.lien && h("button", { class: "fleche", title: t.lien, onclick: () => vue.ctx.lien(t.lien) }, "↗"),
    t.supprimable && h("button", { class: "supprimer", title: "Supprimer", onclick: () => vue.ctx.appeler("sav_supprimer", { id: t.id }) }, "×"),
  );
}

function panneauGroupe(g, vue) {
  const tout = local.toutGroupes.has(g.titre);
  return panneau(
    { titre: g.titre, accessoire: etiquette(g.compte) },
    h(
      "div",
      { class: "taches" },
      (tout ? g.taches : g.taches.slice(0, LIMITE_GROUPE)).map((t) => ligneTache(t, vue)),
      g.taches.length > LIMITE_GROUPE &&
        boutonVoir(g.taches.length, tout, () => {
          if (tout) local.toutGroupes.delete(g.titre);
          else local.toutGroupes.add(g.titre);
          vue.maj();
        }),
    ),
  );
}

/** Aucune autre tâche : quand les sources qui en posent ont lu pour la dernière fois. */
function panneauRien(d) {
  return panneau(
    { titre: "Rien d'autre à traiter." },
    h(
      "div",
      { class: "rien-sav" },
      h("div", { class: "note-sav" }, "Les avis App Store et les verdicts de vidéos arrivent ici à chaque passage de leur source."),
      d.rien.map((s) => h("div", { class: "source-lue" }, point(v(s.couleur)), h("span", { class: "nom" }, s.nom), h("span", { class: "espace" }), h("span", { class: "lu" }, s.lu))),
    ),
  );
}

/** Ajoute une tâche à la main ; gardé d'un rafraîchissement à l'autre. */
function panneauAjout(vue) {
  const champ = h("input", {
    class: "champ",
    placeholder: "Une chose à faire",
    oninput: () => maj(),
    onkeydown: (e) => e.key === "Enter" && ajouter(),
  });
  const date = h("input", { type: "date", class: "date-sav", hidden: true });
  const avec = h("input", {
    type: "checkbox",
    onchange: () => {
      date.hidden = !avec.checked;
      if (avec.checked && !date.value) date.value = vue.d.ajout.jour;
    },
  });
  const pour = h("span", { class: "pour-sav" });
  const bouton = boutonPrincipal("Ajouter", ajouter);

  function maj() {
    bouton.disabled = !champ.value.trim();
    pour.textContent = vue.d.ajout.texte;
  }

  async function ajouter() {
    const texte = champ.value.trim();
    if (!texte) return;
    await vue.ctx.appeler("sav_ajouter", {
      texteTache: texte,
      business: vue.d.ajout.business,
      echeance: avec.checked && date.value ? date.value : null,
    });
    champ.value = "";
    avec.checked = false;
    date.hidden = true;
    maj();
  }

  return {
    el: panneau(
      { titre: "Ajouter" },
      champ,
      h("div", { class: "echeance-sav" }, h("label", null, avec, "Échéance"), date),
      h("div", { class: "pied-ajout" }, pour, h("span", { class: "espace" }), bouton),
    ),
    maj,
  };
}

/** Les tâches cochées ces 7 jours, repliées par défaut. */
function panneauFaites(d, vue) {
  const bouton = h(
    "button",
    {
      class: local.faitesOuvert ? "deplier ouvert" : "deplier",
      title: local.faitesOuvert ? "Replier" : "Déplier",
      onclick: () => {
        local.faitesOuvert = !local.faitesOuvert;
        vue.maj();
      },
    },
    pastille(String(d.faites.length), { couleur: v("secondaire") }),
    h("span", { class: "chevron" }, "⌄"),
  );
  const contenu = local.faitesOuvert && (d.faites.length ? h("div", { class: "taches" }, d.faites.map((t) => ligneTache(t, vue))) : vide("Rien de fait ces 7 jours."));
  return panneau({ titre: "Faites, 7 jours", accessoire: bouton }, contenu);
}

// la page

async function rendre(racine, ctx) {
  const vue = { ctx, d: null, s: null };
  const signalements = h("div", { class: "colonne-sav" });
  const groupes = h("div", { class: "colonne-sav" });
  const ajout = panneauAjout(vue);
  const bref = h("div", { class: "bref-sav" });

  vue.maj = () => {
    const d = vue.d;
    signalements.replaceChildren(...panneauxSignalements(vue.s));
    groupes.replaceChildren(...(d.groupes.length ? d.groupes.map((g) => panneauGroupe(g, vue)) : [panneauRien(d)]), ajout.el, panneauFaites(d, vue));
    ajout.maj();
  };

  async function charger() {
    const [d, s] = await Promise.all([
      vue.ctx.appeler("sav", { business: vue.ctx.business }),
      vue.ctx.appeler("signalements", { business: vue.ctx.business }),
    ]);
    vue.d = d;
    vue.s = s;
    bref.replaceChildren(enBref(brefSav(d, s)));
    vue.ctx.page.sousTitre(d.sousTitre);
    vue.maj();
  }

  racine.replaceChildren(bref);
  await charger();
  racine.replaceChildren(bref, signalements, groupes);
  ctx.abonner((c) => {
    vue.ctx = c;
    return charger();
  });
}

export default {
  titre: "À traiter",
  sousTitre: "Rien à traiter",
  rendre,
};
