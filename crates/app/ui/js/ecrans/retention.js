// Rétention : qui revient dans l'app, combien de temps il y reste, ce qu'il y fait (demandé le 10 déc. 2026).
// Données : commande `retention` (cockpit_stats_v33_retention.sql), relue à chaque filtre et gardée cinq minutes.
// Un appareil est « actif » un jour où l'app a envoyé session_started. Les installations et leurs filtres (pays, store,
// restrictions, « comment as-tu connu Zest ») sont celles de Data (cockpit_stats.appareil), depuis le 26 novembre.
// Le churn des abonnés vient de RevenueCat, qui ne le donne que pour tous les abonnés.

import { h, vide, kpi, grilleKpi, enTetePanneau, bloc, segmente, courbe, rendu } from "../composants.js";
import { menuChoix } from "./app/outils.js";
import { nomPays } from "./data/pays.js";
import { note } from "./data/nouveau.js";

const choix = { plateforme: null, payant: null, pays: null, restriction: null, version: null, source: null };
const MINIMUM = 30;

const nb = (n) => Math.round(n ?? 0).toLocaleString("fr-FR");
const pct = (a, b) => (b ? (100 * a) / b : 0);
const pc = (x) => x.toLocaleString("fr-FR", { maximumFractionDigits: 1 }) + " %";
const duree = (s) => (s >= 60 ? `${Math.floor(s / 60)} min ${String(Math.round(s % 60)).padStart(2, "0")} s` : `${Math.round(s)} s`);
const joli = (slug) => (slug.charAt(0).toUpperCase() + slug.slice(1)).replaceAll("_", " ");
const date = (j, o = { day: "numeric", month: "short" }) => new Date(j + "T12:00:00").toLocaleDateString("fr-FR", o);

/** Une ligne de graphe horizontal : nom, barre (part de 0 à 1), valeur en gras, précision. */
function ligne(nom, part, valeur, precision, peu = false) {
  return [
    h("span", { class: "nd-nom", title: nom }, nom),
    h("span", { class: "nd-piste" + (peu ? " peu" : "") }, h("i", { style: { "--part": Math.min(1, part || 0) } })),
    h("span", { class: "nd-valeur" + (peu ? " peu" : "") }, h("b", null, valeur), precision && h("small", null, precision)),
  ];
}

function graphe(titre, accessoire, lignes) {
  const b = bloc(enTetePanneau(titre, accessoire && h("span", { class: "accessoire-texte" }, accessoire)), h("div", { class: "nd-graphe nd-gros" }, lignes));
  b.classList.add("nd-bloc");
  return b;
}

function retention(r) {
  return graphe("Reviennent le jour J après l'installation", "% des installés qui ouvrent l'app ce jour-là",
    r.retention.map((x) => x.eligibles
      ? ligne(`J${x.jour}`, x.revenus / x.eligibles, pc(pct(x.revenus, x.eligibles)), `${nb(x.revenus)} sur ${nb(x.eligibles)}`, x.eligibles < MINIMUM)
      : ligne(`J${x.jour}`, 0, "pas encore", `aucune installation n'a ${x.jour} jours de recul`, true)));
}

function cohortes(r) {
  const lignes = (r.cohortes ?? []).filter((c) => c.taille > 0);
  if (!lignes.length) return null;
  const cases = lignes.flatMap((c) => [
    h("span", { class: "nd-g" }, `Semaine du ${date(c.semaine)}`),
    h("span", null, nb(c.taille)),
    ...c.semaines.map((s) => s.eligibles
      ? h("span", { title: `${nb(s.revenus)} sur ${nb(s.eligibles)}` }, h("i", { class: "nd-case" + (s.eligibles < MINIMUM ? " nd-peu" : ""), style: { "--part": s.revenus / s.eligibles } }, pc(pct(s.revenus, s.eligibles))))
      : h("span", { class: "nd-peu" }, "…")),
  ]);
  const tete = ["Cohorte", "Installés", "Semaine 1", "Semaine 2", "Semaine 3", "Semaine 4"].map((t, i) =>
    h("span", { class: "entete-table" + (i === 0 ? " nd-g" : "") }, t));
  const b = bloc(enTetePanneau("Cohortes par semaine d'installation", h("span", { class: "accessoire-texte" }, "% actifs au moins un jour de la semaine N après l'installation")),
    h("div", { class: "nd-table", style: { "--nd-colonnes": "minmax(0, 1.6fr) repeat(5, minmax(0, 1fr))" } }, tete, cases));
  b.classList.add("nd-bloc");
  return b;
}

function activite(r) {
  const j = r.jours ?? [];
  if (!j.length) return null;
  const b = bloc(enTetePanneau("Actifs et sessions par jour", h("span", { class: "accessoire-texte" }, "jours de Paris, jusqu'à hier")),
    courbe({
      series: [
        { nom: "Actifs", valeurs: j.map((x) => x.actifs), couleur: "var(--texte)" },
        { nom: "Sessions", valeurs: j.map((x) => x.sessions), couleur: "var(--secondaire)" },
      ],
      etiquettes: j.map((x) => date(x.jour, { weekday: "short", day: "numeric", month: "short" })),
      format: nb,
    }));
  b.classList.add("nd-bloc");
  return b;
}

function fonctions(r) {
  const f = r.fonctions ?? [];
  const sur = (nom, p) => f.find((x) => x.nom === nom && x.periode === p);
  const noms = ["scans", "recherches", "listes de courses", "recettes", "notifications ouvertes"];
  return graphe("Fonctions utilisées, 7 derniers jours", "% des actifs de la semaine",
    noms.map((nom) => {
      const s = sur(nom, 7);
      const m = sur(nom, 30);
      return ligne(joli(nom), s ? s.utilisateurs / r.wau : 0, s ? pc(pct(s.utilisateurs, r.wau)) : "0 %",
        `${nb(s?.utilisateurs)} personnes, ${nb(s?.fois)} fois · 30 jours : ${nb(m?.utilisateurs)} personnes`);
    }));
}

function onglets(r) {
  const o = r.onglets ?? [];
  if (!o.length) return null;
  const max = Math.max(...o.map((x) => x.utilisateurs));
  return graphe("Onglets ouverts, 7 derniers jours", "personnes qui ont ouvert l'onglet",
    o.map((x) => ligne(joli(x.onglet), x.utilisateurs / max, nb(x.utilisateurs), `${nb(x.fois)} ouvertures`)));
}

const MANQUES = [
  ["Source d'acquisition", "le filtre lit la réponse à « Comment as-tu connu Zest ? » de l'onboarding. ctx_acq_source (le lien ou la campagne d'install) arrive maintenant sur environ une session sur deux, le filtre ne le lit pas encore."],
  ["Notifications ouvertes", "notification_opened n'arrive que rarement (moins de 100 en 30 jours) : à vérifier dans l'app, au tap sur une notif iOS et Android."],
  ["Onglets", "screen_view n'arrive en volume que depuis le 7 décembre : les chiffres sur 30 jours n'en ont que quelques jours."],
  ["Churn par filtre", "RevenueCat ne donne le churn que pour tous les abonnés. Les résiliations reçues de RevenueCat (store_events, depuis le 25 novembre) ne sont pas encore reliées à l'appareil : pas de churn par restriction, version ou source."],
];

async function rendre(racine, ctx) {
  ctx.page.sousTitre("Qui revient dans l'app, combien de temps, pour quoi faire (stores seulement)");
  const r = await ctx.appeler("retention", { business: ctx.business, ...choix });
  if (!r?.filtres) {
    racine.replaceChildren(vide("Pas encore de données de rétention."));
    return;
  }
  const f = r.filtres;
  const regler = (cle) => (v) => { choix[cle] = v; rendu.calme = true; rendre(racine, ctx); };
  const filtres = h("div", { class: "nd-filtres" },
    h("div", { class: "nd-filtres-ligne" },
      segmente([{ id: null, libelle: "Global" }, { id: "ios", libelle: "iOS" }, { id: "android", libelle: "Android" }], choix.plateforme, regler("plateforme")),
      segmente([{ id: null, libelle: "Tous" }, { id: false, libelle: "Gratuits" }, { id: true, libelle: "Abonnés" }], choix.payant, regler("payant"))),
    h("div", { class: "nd-filtres-ligne" },
      menuChoix([{ id: null, libelle: "Tous pays" }, ...(f.pays ?? []).map((p) => ({ id: p, libelle: nomPays(p) }))], choix.pays, regler("pays"), "Pays réglé sur le téléphone"),
      menuChoix([{ id: null, libelle: "Toutes les restrictions" }, ...(f.restrictions ?? []).map((x) => ({ id: x, libelle: joli(x) }))], choix.restriction, regler("restriction"), "Une restriction choisie dans l'onboarding"),
      menuChoix([{ id: null, libelle: "Toutes les versions" }, ...(f.versions ?? []).map((v) => ({ id: v, libelle: `Version ${v}` }))], choix.version, regler("version"), "La dernière version de l'app vue sur l'appareil"),
      menuChoix([{ id: null, libelle: "Toutes les sources" }, ...(f.sources ?? []).map((s) => ({ id: s, libelle: s === "inconnue" ? "Source inconnue" : s }))], choix.source, regler("source"), "Réponse à « Comment as-tu connu Zest ? »")));

  const j1 = r.retention.find((x) => x.jour === 1);
  const j7 = r.retention.find((x) => x.jour === 7);
  const hier = (r.jours ?? []).at(-1);
  const semaine = (r.jours ?? []).slice(-7);
  const somme = (cle) => semaine.reduce((t, x) => t + x[cle], 0);
  const actifsJours = somme("actifs");
  const filtre = Object.values(choix).some((v) => v != null);
  const ch = r.churn ?? {};
  const moisChurn = ch.mois ? new Date(ch.mois * 1000).toLocaleDateString("fr-FR", { month: "long", year: "numeric" }) : "";
  const cartes = grilleKpi(
    kpi({ titre: "Reviennent à J1", valeur: pct(j1?.revenus, j1?.eligibles), format: pc, grande: true, note: `${nb(j1?.revenus)} sur ${nb(j1?.eligibles)} installés`, cle: "re-j1" }),
    kpi({ titre: "Reviennent à J7", valeur: pct(j7?.revenus, j7?.eligibles), format: pc, note: `${nb(j7?.revenus)} sur ${nb(j7?.eligibles)} installés`, cle: "re-j7" }),
    kpi({ titre: "Actifs hier", valeur: hier?.actifs ?? 0, format: nb, note: hier ? date(hier.jour, { weekday: "long", day: "numeric", month: "long" }) : "", cle: "re-dau" }),
    kpi({ titre: "Actifs sur 7 jours", valeur: r.wau, format: nb, note: `${nb(r.mau)} sur 30 jours`, cle: "re-wau" }),
    kpi({ titre: "Sessions par actif et par jour", valeur: actifsJours ? somme("sessions") / actifsJours : 0,
      format: (x) => x.toLocaleString("fr-FR", { maximumFractionDigits: 1 }), note: "moyenne des 7 derniers jours", cle: "re-sess" }),
    kpi({ titre: "Durée d'une session", valeur: somme("resumes") ? somme("duree_s") / somme("resumes") : 0, format: duree,
      note: "moyenne des 7 derniers jours", cle: "re-duree" }),
    kpi({ titre: "Abonnés perdus par mois (churn)", valeur: ch.taux ?? 0, format: (x) => (ch.taux == null ? "…" : pc(x)),
      note: ch.erreur ? `RevenueCat : ${ch.erreur}` : `${moisChurn}, RevenueCat${filtre ? ", tous abonnés (sans filtre)" : ""}`, cle: "re-churn" }),
  );
  const calc = r.calcule ? new Date(r.calcule).toLocaleString("fr-FR", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }) : "…";
  const peu = r.nouveaux < MINIMUM ? note(`${nb(r.nouveaux)} installations avec ces filtres : trop peu pour conclure.`) : null;
  const manques = bloc(enTetePanneau("Ce qui manque côté app"),
    h("div", { class: "nd-graphe" }, MANQUES.map(([t, d]) => [h("span", { class: "nd-nom" }, t), h("span", { class: "nd-note", style: { "grid-column": "2 / -1" } }, d)])));

  racine.replaceChildren(...[
    filtres,
    note(`App Store et Play Store seulement (ni TestFlight, ni tests, ni l'équipe). ${nb(r.nouveaux)} installations depuis le `
      + `${date(r.debut, { day: "numeric", month: "long" })}, ${nb(r.appareils)} appareils actifs au moins une fois. Actif = a ouvert l'app (session_started). `
      + `Mis à jour chaque heure (dernière : ${calc}).`),
    cartes, peu,
    retention(r), cohortes(r), activite(r), fonctions(r), onglets(r), manques,
  ].filter(Boolean));
}

export default {
  titre: "Rétention",
  sousTitre: "Qui revient dans l'app",
  rendre,
};
