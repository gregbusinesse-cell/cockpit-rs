// « Liens » : d'où viennent les gens, lien par lien et pays par pays (commande `liens`, cockpit_stats_v12_liens.sql).
// Clics sur le lien, installations, paywall vu, essais, abonnés payants, relances. Les comptes UGC sont les liens
// dont la source commence par « ugc- » : ils ont leur section, avec le taux de chaque étape et le classement.
// Jamais de bloc vide : une section sans ligne dit pourquoi et ce qu'il faut faire.

import { h, segmente, rendu } from "../../composants.js";
import { nb, dec, tableArbre, table, tri, cartes, note, MINIMUM } from "./nouveau.js";
import { cartes_attribution } from "./attribution.js";
import { agreger, PERIODES } from "./comptes.js";

const PREFIXE_UGC = "ugc-";
const choix = { section: "liens", pays: null, periode: 0 };
const SECTIONS = [["liens", "Tous les liens"], ["ugc", "Comptes UGC"]];
const PAYS = [[null, "Tous"], ["FR", "France"], ["US", "États-Unis"], ["autres", "Autres"]];
const CONNUS = ["FR", "US"];

/** Une ligne du serveur : [lien, pays, clics, installs, paywall, essais, payants, convertis, relances, gratuit, dernier clic]. */
const CHAMPS = ["clics", "installs", "paywall", "essais", "payants", "convertis", "relances", "gratuit"];

const dansLePays = (pays) => (choix.pays === null ? true : choix.pays === "autres" ? !CONNUS.includes(pays) && pays !== "??" : pays === choix.pays);

/** Les lignes du filtre pays, sommées par lien. Les clics n'ont pas de pays : ils ne comptent que dans « Tous ». */
function par_lien(lignes, pays = dansLePays) {
  const m = new Map();
  for (const l of lignes) {
    if (!pays(l[1])) continue;
    const c = m.get(l[0]) ?? Object.fromEntries([["lien", l[0]], ["dernier", null], ...CHAMPS.map((k) => [k, 0])]);
    CHAMPS.forEach((k, i) => { c[k] += l[2 + i] ?? 0; });
    if (l[10] && (!c.dernier || l[10] > c.dernier)) c.dernier = l[10];
    m.set(l[0], c);
  }
  return [...m.values()];
}

const somme = (liste, k) => liste.reduce((t, c) => t + c[k], 0);

/** « 12 (34 %) » : le nombre, puis sa part de l'étape d'avant ; grisé sous MINIMUM d'étape d'avant. */
function etape(n, base) {
  if (!base) return tri(n ? h("span", null, nb(n)) : h("small", { class: "nd-peu" }, "0"), n);
  const peu = base < MINIMUM;
  return tri(h("span", { class: peu ? "nd-peu" : null, title: peu ? `Peu de données : ${nb(base)} à l'étape d'avant` : null },
    nb(n), h("small", null, ` ${dec((100 * n) / base, 0)} %`)), n);
}

const jour = (iso) => (iso ? tri(h("span", null, new Date(iso).toLocaleDateString("fr-FR", { day: "numeric", month: "short" })), Date.parse(iso)) : "");
const nd = () => tri(h("small", { class: "nd-peu" }, "n.d."), null);

const NOMS_PAYS = { FR: "France", US: "États-Unis", BE: "Belgique", CH: "Suisse", "??": "Pays non enregistré (clics)" };

/** Les lignes d'un lien, une par pays du filtre : les sous-lignes du lien. */
function sous_lignes(lignes, lien, cases) {
  return lignes.filter((l) => l[0] === lien && dansLePays(l[1])).map((l) => {
    const c = Object.fromEntries(CHAMPS.map((k, i) => [k, l[2 + i] ?? 0]));
    c.dernier = l[10];
    return { cases: cases({ ...c, lien }, NOMS_PAYS[l[1]] ?? l[1]) };
  });
}

const nom_ugc = (lien) => lien.slice(PREFIXE_UGC.length);
const est_ugc = (c) => c.lien.startsWith(PREFIXE_UGC) && c.lien.length > PREFIXE_UGC.length;

/** Les taux de l'entonnoir d'un lien : clics, installs, paywall vu, essais, payants. */
const taux = (a, b) => (b ? a / b : null);
const pct = (v) => (v === null ? "" : dec(100 * v, 1) + " %");

function totaux(liste, sans_clics) {
  return cartes(
    !sans_clics && ["Clics", nb(somme(liste, "clics")), "humains, bots écartés"],
    ["Installations", nb(somme(liste, "installs")), "ouvertures de l'app venues d'un lien"],
    ["Paywall vu", nb(somme(liste, "paywall"))],
    ["Essais", nb(somme(liste, "essais"))],
    ["Abonnés payants", nb(somme(liste, "payants"))],
    ["Relances prises", nb(somme(liste, "relances"))],
  );
}

/** Les cases d'une ligne de lien ou de compte : clics, installations, paywall vu, essais, payants, relances, dernier clic. */
const ligne_lien = (c, filtre, nom) => [
  nom,
  filtre ? nd() : tri(h("span", null, nb(c.clics)), c.clics),
  filtre ? tri(h("span", null, nb(c.installs)), c.installs) : etape(c.installs, c.clics),
  etape(c.paywall, c.installs), etape(c.essais, c.paywall), etape(c.payants, c.essais),
  etape(c.relances, c.paywall), jour(c.dernier),
];

/** Une ligne de compte UGC : celles d'un lien, sans dernier clic, avec les payants rapportés aux installations. */
const ligne_ugc = (c, filtre, nom) => [...ligne_lien(c, filtre, nom).slice(0, 7),
  c.installs ? tri(h("b", null, pct(taux(c.payants, c.installs))), 100 * c.payants / c.installs) : tri(h("small", { class: "nd-peu" }, "pas encore"), null)];

function liens(lignes) {
  const liste = par_lien(lignes).filter((c) => CHAMPS.some((k) => c[k])).sort((a, b) => b.installs - a.installs || b.clics - a.clics);
  const filtre = choix.pays !== null;
  const colonnes = ["Lien", "Clics", "Installations", "Paywall vu", "Essais", "Payants", "Relances", "Dernier clic"];
  return [
    totaux(liste, filtre),
    filtre && note("Le pays d'un clic n'est pas encore enregistré par le lien : les clics n'apparaissent que dans « Tous ». Les installations, elles, portent le pays de la boutique ou, à défaut, celui envoyé par l'app."),
    tableArbre("Lien par lien", colonnes, liste.map((c) => ({
      cases: ligne_lien(c, filtre, c.lien),
      enfants: sous_lignes(lignes, c.lien, (x, pays) => ligne_lien(x, filtre, pays)),
    })), "un lien se déplie par pays ; chaque pourcentage compte l'étape d'avant"),
  ];
}

function ugc(lignes) {
  const tous = par_lien(lignes, () => true).filter(est_ugc);
  if (!tous.length) {
    return [note(`Aucun compte UGC pour l'instant. Pour chaque compte UGC, créez un lien dont la source commence par « ${PREFIXE_UGC} » suivi du nom du compte, en minuscules, sans espace ni accent (lettres, chiffres, tirets et tirets bas, 40 caractères au plus) : par exemple https://pay.zestzerostress.com/go/${PREFIXE_UGC}lea pour le compte « lea ». Le compte apparaît ici tout seul, au plus tard à l'heure suivante, dès qu'un clic ou une installation arrive.`)];
  }
  const liste = par_lien(lignes).filter(est_ugc).filter((c) => CHAMPS.some((k) => c[k]));
  const filtre = choix.pays !== null;
  // le meilleur d'abord : abonnés payants sur installations, puis essais, puis installations
  const classe = [...liste].sort((a, b) => (taux(b.payants, b.installs) ?? -1) - (taux(a.payants, a.installs) ?? -1)
    || (taux(b.essais, b.installs) ?? -1) - (taux(a.essais, a.installs) ?? -1) || b.installs - a.installs);
  const etapes = [
    ["Clic vers installation", (c) => taux(c.installs, c.clics), (c) => c.clics],
    ["Installation vers paywall vu", (c) => taux(c.paywall, c.installs), (c) => c.installs],
    ["Paywall vu vers essai", (c) => taux(c.essais, c.paywall), (c) => c.paywall],
    ["Essai vers abonné payant", (c) => taux(c.payants, c.essais), (c) => c.essais],
    ["Installation vers abonné payant", (c) => taux(c.payants, c.installs), (c) => c.installs],
    ["Paywall vu vers relance prise", (c) => taux(c.relances, c.paywall), (c) => c.paywall],
  ].slice(filtre ? 1 : 0); // sans « Tous », les clics n'ont pas de pays : la première étape n'existe pas
  const meilleurs = etapes.map(([titre, f, base]) => {
    const ok = classe.filter((c) => base(c) > 0 && f(c) !== null);
    ok.sort((a, b) => f(b) - f(a) || base(b) - base(a));
    const m = ok[0];
    return m && [titre, nom_ugc(m.lien), pct(f(m)), h("small", { class: base(m) < MINIMUM ? "nd-peu" : null }, `${nb(base(m))} à l'étape d'avant${base(m) < MINIMUM ? " · peu de données" : ""}`)];
  }).filter(Boolean);
  return [
    totaux(liste, filtre),
    filtre && note("Le pays d'un clic n'est pas encore enregistré par le lien : sans « Tous », les clics sont masqués et les taux partent des installations."),
    tableArbre("Classement des comptes UGC", ["Compte", "Clics", "Installations", "Paywall vu", "Essais", "Payants", "Relances", "Payants / installations"],
      classe.map((c) => ({
        cases: ligne_ugc(c, filtre, nom_ugc(c.lien)),
        enfants: sous_lignes(lignes, c.lien, (x, pays) => ligne_ugc(x, filtre, pays)),
      })),
      "classés sur les payants puis les essais ; un compte se déplie par pays"),
    table("Le meilleur compte à chaque étape", ["Étape", "Compte", "Taux", "Base"], meilleurs),
  ];
}

/** Le tableau « Comptes de bio » : une ligne par compte, plateformes dépliables, ligne Total ; toujours affiché, même à zéro. */
function comptes(rows) {
  const { lignes, total } = agreger(rows, choix.periode);
  const cases = (c, nom) => [nom, tri(h("span", null, nb(c.clics)), c.clics), etape(c.installs, c.clics), etape(c.essais, c.installs), etape(c.payants, c.essais)];
  const liste = [...lignes.map((c) => ({ cases: cases(c, c.libelle), enfants: c.plateformes.map((p) => ({ cases: cases(p, p.nom) })) })),
    { cases: cases(total, h("b", null, "Total")) }];
  return [
    tableArbre("Comptes de bio", ["Compte", "Clics", "Installs", "Essais", "Convertis"], liste,
      "chaque pourcentage compte l'étape d'avant (installs sur clics, essais sur installs, convertis sur essais) ; un compte se déplie par plateforme ; la période filtre tout le tableau"),
    !rows?.length && note("Pas encore de chiffres par compte : ils arrivent après la mise à jour v14 du serveur et le prochain calcul (toutes les heures)."),
  ];
}

const RENDUS = { liens, ugc };

/** La page Liens. `relire` la redessine après un choix. */
export async function liens_page(ctx, relire) {
  const s = await ctx.appeler("liens", { business: ctx.business });
  const choisir = (cle) => (v) => { choix[cle] = v === "tous" ? null : v; rendu.calme = true; relire(); };
  const sections = segmente(SECTIONS.map(([id, libelle]) => ({ id, libelle })), choix.section, (v) => { choix.section = v; rendu.calme = true; relire(); });
  const pays = segmente(PAYS.map(([id, libelle]) => ({ id: id ?? "tous", libelle })), choix.pays ?? "tous", choisir("pays"));
  const heure = s?.calcule ? new Date(s.calcule).toLocaleString("fr-FR", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }) : null;
  const lignes = s?.lignes ?? [];
  const periodes = segmente(PERIODES.map(([id, libelle]) => ({ id: String(id), libelle })), String(choix.periode), (v) => { choix.periode = Number(v); rendu.calme = true; relire(); });
  return [
    h("div", { class: "nd-filtres" }, periodes),
    comptes(s?.comptes),
    h("div", { class: "nd-filtres" }, sections, pays),
    note(heure
      ? `Depuis le premier lien, appareils de l'équipe et bots retirés. Recalculé toutes les heures sur le serveur ; dernier calcul le ${heure}. Des comptes seulement : aucune adresse IP ni identifiant.`
      : "Les liens ne sont pas encore calculés sur le serveur."),
    cartes(...cartes_attribution(s?.attribution)),
    lignes.length || choix.section === "ugc" ? RENDUS[choix.section](lignes) : note("Aucun lien n'a encore reçu de clic."),
  ].flat(Infinity).filter(Boolean);
}
