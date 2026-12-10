// Onboarding : l'espace d'Adam pour suivre l'onboarding de Zest (demandé le 10 déc. 2026). Propriétaire et membre « complet ».
// Données : commande `onboarding` (cockpit_stats_v32_onboarding.sql), précalculée toutes les heures. Seulement les
// installations venues des stores (App Store, Play Store) : ni TestFlight, ni local, ni tests, ni téléphones de l'équipe.
// Les écrans sont ceux que l'app envoie (enum ZP du code) : un écran ajouté, retiré ou déplacé apparaît tout seul.
// Filtres en haut : store, pays, restriction choisie dans l'onboarding (une seule possible), version de l'app. Le cube reçu
// est additif : l'écran fait les sommes. L'œil d'un écran ouvre sa capture, refaite par GitHub dès que le code de
// l'onboarding change (workflow captures-onboarding du dépôt de l'app, bucket public `cockpit-onboarding`).
// Un clic sur un écran à question ouvre ses réponses : le % de ceux qui ont vu l'écran qui a choisi chaque réponse
// (cockpit_stats_v33_onboarding_reponses.sql), avec les mêmes filtres.

import { h, vide, icone, kpi, grilleKpi, enTetePanneau, bloc, segmente, rendu } from "../composants.js";
import { menuChoix } from "./app/outils.js";
import { nomPays } from "./data/pays.js";
import { note } from "./data/nouveau.js";

const CAPTURES = "https://riudbtyyqehibxomwhnn.supabase.co/storage/v1/object/public/cockpit-onboarding/";
// les parcours que le test de captures sait dessiner ; une autre restriction montre celui de halal
const PARCOURS = ["halal", "grossesse", "vegan", "regime_sans_gluten", "lactose", "sopk"];
const MINIMUM = 30;

const choix = { boutique: null, pays: null, restriction: null, version: null };
// les écrans dont les réponses sont ouvertes (gardés d'un rafraîchissement à l'autre)
const ouverts = new Set();

const nb = (n) => Math.round(n).toLocaleString("fr-FR");
const pct = (a, b) => (b ? (100 * a) / b : 0);
const pc = (x) => x.toLocaleString("fr-FR", { maximumFractionDigits: 1 }) + " %";
const joli = (slug) => (slug === "-" ? "Partis avant de choisir" : (slug.charAt(0).toUpperCase() + slug.slice(1)).replaceAll("_", " "));
const BOUTIQUES = { app_store: "App Store", play_store: "Play Store" };

/** Sommes du cube selon les filtres : départs, vus et partis par écran. */
function sommes(t) {
  const garde = (ib, ip, ir, iv) =>
    (choix.boutique == null || t.boutiques[ib] === choix.boutique) &&
    (choix.pays == null || t.pays[ip] === choix.pays) &&
    (choix.restriction == null || t.restrictions[ir] === choix.restriction) &&
    (choix.version == null || t.versions[iv] === choix.version);
  const n = t.etapes.length;
  const vus = new Array(n).fill(0);
  const fins = new Array(n).fill(0);
  const reponses = Array.from({ length: n }, () => new Map());
  let departs = 0;
  for (const [ib, ip, ir, iv, x] of t.departs) if (garde(ib, ip, ir, iv)) departs += x;
  for (const [ib, ip, ir, iv, ie, x] of t.vus) if (garde(ib, ip, ir, iv)) vus[ie] += x;
  for (const [ib, ip, ir, iv, ie, x] of t.fins ?? []) if (garde(ib, ip, ir, iv)) fins[ie] += x;
  for (const [ib, ip, ir, iv, ie, il, x] of t.reponses ?? []) {
    if (garde(ib, ip, ir, iv)) reponses[ie].set(il, (reponses[ie].get(il) ?? 0) + x);
  }
  return { departs, vus, fins, reponses };
}

/** Le nombre d'appareils par valeur d'une dimension (pour classer et chiffrer les menus). */
function compte(t, rang) {
  const c = new Map();
  for (const l of t.departs) c.set(l[rang], (c.get(l[rang]) ?? 0) + l[4]);
  return c;
}

function ouvrirCapture(etape) {
  const slug = PARCOURS.includes(choix.restriction) ? choix.restriction : "halal";
  // une heure de cache au plus : une capture refaite par GitHub se voit à l'heure suivante
  const heure = Math.floor(Date.now() / 3_600_000);
  const img = h("img", { class: "ob-image", alt: etape, src: `${CAPTURES}${slug}/${etape}.png?h=${heure}` });
  const legende = h("div", { class: "ob-legende" }, `${etape} · parcours ${joli(slug)}`);
  img.onerror = () => {
    if (slug !== "halal" && !img.dataset.repli) {
      img.dataset.repli = "1";
      img.src = `${CAPTURES}halal/${etape}.png?h=${heure}`;
      legende.textContent = `${etape} · parcours Halal (pas de capture pour ${joli(slug)})`;
      return;
    }
    img.replaceWith(vide("Pas encore de capture pour cet écran : elle arrive au prochain passage de GitHub (toutes les heures, dès que le code de l'onboarding change)."));
  };
  const fermer = () => { voile.remove(); document.removeEventListener("keydown", touche); };
  const touche = (e) => { if (e.key === "Escape") fermer(); };
  const voile = h("div", { class: "voile ob-voile", onclick: (e) => { if (e.target === voile) fermer(); } },
    h("div", { class: "ob-capture verre" },
      h("div", { class: "ob-haut" }, legende, h("button", { class: "bouton-capsule verre capsule rond", title: "Fermer (Échap)", onclick: fermer }, icone("fermer"))),
      img));
  document.addEventListener("keydown", touche);
  document.body.append(voile);
}

/** Les réponses d'un écran, de la plus choisie à la moins choisie, en % de ceux qui ont vu l'écran. */
function reponsesEcran(t, s, i) {
  const vus = s.vus[i];
  const lignes = [...s.reponses[i]].sort((a, b) => b[1] - a[1]);
  const total = lignes.reduce((x, [, n]) => x + n, 0);
  const repondants = Math.max(...lignes.map(([, n]) => n), 0);
  return h("div", { class: "ob-reponses" },
    lignes.map(([il, n]) => h("div", { class: "ob-reponse" },
      h("span", { class: "ob-libelle", title: t.libelles[il] }, t.libelles[il]),
      h("span", { class: "nd-piste" }, h("i", { style: { "--part": vus ? n / vus : 0 } })),
      h("span", { class: "nd-valeur" }, h("b", null, pc(pct(n, vus))), h("small", null, `${nb(n)} personnes`)))),
    total > repondants * 1.05 && h("div", { class: "ob-precision" }, "Plusieurs réponses possibles sur cet écran : le total dépasse 100 %."));
}

function entonnoir(t, s, rafraichir) {
  const n = t.etapes.length;
  const pw = t.etapes.indexOf("paywall");
  const pire = s.fins.reduce((m, x, i) => (i !== pw && x > (s.fins[m] ?? -1) ? i : m), 0);
  const lignes = t.etapes.map((etape, i) => {
    const vus = s.vus[i];
    const partis = i === pw ? 0 : s.fins[i];
    const peu = vus < MINIMUM;
    const sortie = pct(partis, vus);
    const ton = i === pw ? "ton-ok" : partis && i === pire ? "ton-mauvais" : "";
    const aReponses = s.reponses[i].size > 0;
    const ouvert = aReponses && ouverts.has(etape);
    const basculer = () => { ouverts.has(etape) ? ouverts.delete(etape) : ouverts.add(etape); rafraichir(); };
    return [
      h("span", { class: "nd-nom ob-nom" },
        h("span", { class: "ob-rang" }, i === pw ? "→" : String(i + 1)),
        aReponses
          ? h("button", { class: "ob-etape ob-ouvrir" + (ouvert ? " ouvert" : ""), title: `Voir les réponses de « ${etape} »`, onclick: basculer },
            etape, icone("chevron"))
          : h("span", { class: "ob-etape", title: etape }, etape),
        i !== pw && h("button", { class: "ob-oeil", title: `Voir l'écran « ${etape} »`, onclick: () => ouvrirCapture(etape) }, icone("vision"))),
      h("span", { class: "nd-piste" + (peu ? " peu" : "") + (ton ? " " + ton : "") }, h("i", { style: { "--part": s.departs ? vus / s.departs : 0 } })),
      h("span", { class: "nd-valeur" + (peu ? " peu" : "") },
        h("b", null, pc(pct(vus, s.departs))),
        h("small", null, `${nb(vus)} personnes` + (i === pw ? " arrivées au paywall" : partis ? ` · ${nb(partis)} parties ici (${pc(sortie)})` : "")),
      ),
      ouvert && reponsesEcran(t, s, i),
    ];
  });
  const b = bloc(
    enTetePanneau("Écran par écran, jusqu'au paywall", h("span", { class: "accessoire-texte" }, "% de ceux qui ont commencé")),
    h("div", { class: "nd-graphe nd-gros ob-graphe" }, lignes),
  );
  b.classList.add("nd-bloc");
  return [b, n && note("« Parties ici » : le dernier écran vu par ces personnes avant de quitter. Un écran sauté selon les réponses "
    + "(noMoreReply, specialty, hours, since) n'est pas une perte : il a juste moins de vues. En rouge : l'écran qui perd le plus. "
    + "Clique sur le nom d'un écran à question pour voir ce que les gens ont répondu (choisis une restriction en haut pour avoir ses réponses à elle).")];
}

async function rendre(racine, ctx) {
  ctx.page.sousTitre("Jusqu'où les gens vont dans l'onboarding, écran par écran, jusqu'au paywall (stores seulement)");
  const t = await ctx.appeler("onboarding", { business: ctx.business });
  if (!t?.etapes?.length) {
    racine.replaceChildren(vide("Pas encore de données d'onboarding venues des stores."));
    return;
  }
  // un filtre qui n'existe plus dans les données revient à « tous »
  if (choix.boutique && !t.boutiques.includes(choix.boutique)) choix.boutique = null;
  if (choix.pays && !t.pays.includes(choix.pays)) choix.pays = null;
  if (choix.restriction && !t.restrictions.includes(choix.restriction)) choix.restriction = null;
  if (choix.version && !t.versions.includes(choix.version)) choix.version = null;
  const regler = (cle) => (v) => { choix[cle] = v; rendu.calme = true; rendre(racine, ctx); };

  const cp = compte(t, 1);
  const cr = compte(t, 2);
  const cv = compte(t, 3);
  const boutique = segmente([{ id: null, libelle: "Les deux stores" }, ...t.boutiques.map((b) => ({ id: b, libelle: BOUTIQUES[b] ?? b }))],
    choix.boutique, regler("boutique"));
  const pays = menuChoix([{ id: null, libelle: "International" },
    ...t.pays.map((p, i) => ({ id: p, libelle: `${p === "?" ? "Pays inconnu" : nomPays(p)} (${nb(cp.get(i) ?? 0)})` }))],
    choix.pays, regler("pays"), "Pays réglé sur le téléphone");
  const restriction = menuChoix([{ id: null, libelle: "Toutes les restrictions" },
    ...t.restrictions.map((r, i) => ({ id: r, libelle: `${joli(r)} (${nb(cr.get(i) ?? 0)})` }))],
    choix.restriction, regler("restriction"), "La restriction choisie dans l'onboarding (une seule possible)");
  const version = menuChoix([{ id: null, libelle: "Toutes les versions" },
    ...t.versions.map((v, i) => ({ id: v, libelle: `Version ${v} (${nb(cv.get(i) ?? 0)})` }))],
    choix.version, regler("version"), "La version de l'app au début de l'onboarding");

  const s = sommes(t);
  const pw = t.etapes.indexOf("paywall");
  const auPaywall = pw >= 0 ? s.vus[pw] : 0;
  const pire = s.fins.reduce((m, x, i) => (i !== pw && x > (s.fins[m] ?? -1) ? i : m), 0);
  const calc = t.calcule ? new Date(t.calcule).toLocaleString("fr-FR", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }) : "…";
  const depuis = t.depuis ? new Date(t.depuis).toLocaleDateString("fr-FR", { day: "numeric", month: "long" }) : "…";

  const cartes = grilleKpi(
    kpi({ titre: "Vont jusqu'au paywall", valeur: pct(auPaywall, s.departs), format: pc, grande: true,
      ton: "positif", note: `${nb(auPaywall)} sur ${nb(s.departs)} qui ont commencé`, cle: "ob-paywall" }),
    kpi({ titre: "Ont commencé l'onboarding", valeur: s.departs, format: nb, note: `depuis le ${depuis}`, cle: "ob-departs" }),
    kpi({ titre: "Écran qui perd le plus", valeur: s.fins[pire] ?? 0, format: nb,
      note: s.fins[pire] ? `${t.etapes[pire]} · ${pc(pct(s.fins[pire], s.vus[pire]))} de ceux qui l'ont vu` : "aucune perte", cle: "ob-pire" }),
  );
  const restreint = choix.restriction && choix.restriction !== "-"
    ? note("Avec une restriction choisie, les écrans d'avant le choix (hello, restrictions) ne comptent que ceux qui ont ensuite choisi celle-ci.") : null;
  const peu = s.departs < MINIMUM ? note(`${nb(s.departs)} personnes avec ces filtres : trop peu pour conclure.`) : null;

  racine.replaceChildren(...[
    h("div", { class: "nd-filtres ob-filtres" }, boutique, pays, restriction, version),
    note(`Installations App Store et Play Store seulement (ni TestFlight, ni local, ni tests, ni l'équipe), depuis le ${depuis}. `
      + `Mis à jour chaque heure (dernière : ${calc}).`),
    cartes, peu, restreint,
    ...entonnoir(t, s, () => { rendu.calme = true; rendre(racine, ctx); }),
  ].filter(Boolean));
}

export default {
  titre: "Onboarding",
  sousTitre: "L'espace d'Adam pour suivre l'onboarding",
  rendre,
};
