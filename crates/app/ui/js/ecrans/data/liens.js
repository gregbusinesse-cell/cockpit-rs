// « Liens » : d'où viennent les gens, lien par lien et pays par pays (commande `liens`, cockpit_stats_v12_liens.sql).
// Clics sur le lien, installations, paywall vu, essais, abonnés payants, relances. Les comptes UGC sont les liens
// dont la source commence par « ugc- » : ils ont leur section, avec le taux de chaque étape et le classement.
// Jamais de bloc vide : une section sans ligne dit pourquoi et ce qu'il faut faire.

import { h, segmente, rendu } from "../../composants.js";
import { nb, dec, table, cartes, note, MINIMUM } from "./nouveau.js";

const PREFIXE_UGC = "ugc-";
const choix = { section: "liens", pays: null };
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
  if (!base) return n ? nb(n) : h("small", { class: "nd-peu" }, "0");
  const peu = base < MINIMUM;
  return h("span", { class: peu ? "nd-peu" : null, title: peu ? `Peu de données : ${nb(base)} à l'étape d'avant` : null },
    nb(n), h("small", null, ` ${dec((100 * n) / base, 0)} %`));
}

const jour = (iso) => (iso ? new Date(iso).toLocaleDateString("fr-FR", { day: "numeric", month: "short" }) : "");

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

function liens(lignes) {
  const liste = par_lien(lignes).filter((c) => CHAMPS.some((k) => c[k])).sort((a, b) => b.installs - a.installs || b.clics - a.clics);
  const filtre = choix.pays !== null;
  const colonnes = ["Lien", "Clics", "Installations", "Paywall vu", "Essais", "Payants", "Relances", "Dernier clic"];
  return [
    totaux(liste, filtre),
    filtre && note("Le pays d'un clic n'est pas encore enregistré par le lien : les clics n'apparaissent que dans « Tous ». Les installations, elles, portent le pays de la boutique ou, à défaut, celui envoyé par l'app."),
    table("Lien par lien", colonnes, liste.map((c) => [
      c.lien,
      filtre ? h("small", { class: "nd-peu" }, "n.d.") : nb(c.clics),
      filtre ? nb(c.installs) : etape(c.installs, c.clics),
      etape(c.paywall, c.installs), etape(c.essais, c.paywall), etape(c.payants, c.essais),
      etape(c.relances, c.paywall), jour(c.dernier),
    ]), "chaque pourcentage compte l'étape d'avant ; relances sur paywall vu"),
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
  const pays = [...new Map(lignes.filter((l) => l[0].startsWith(PREFIXE_UGC) && l[1] !== "??" && (l[3] || l[4] || l[5] || l[6])).map((l) => [l[0] + "|" + l[1], l])).values()]
    .sort((a, b) => a[0].localeCompare(b[0]) || b[3] - a[3]);
  return [
    totaux(liste, filtre),
    filtre && note("Le pays d'un clic n'est pas encore enregistré par le lien : sans « Tous », les clics sont masqués et les taux partent des installations."),
    table("Classement des comptes UGC", ["Compte", "Clics", "Installations", "Paywall vu", "Essais", "Payants", "Relances", "Payants / installations"],
      classe.map((c, i) => [`${i + 1}. ${nom_ugc(c.lien)}`,
        filtre ? h("small", { class: "nd-peu" }, "n.d.") : nb(c.clics),
        filtre ? nb(c.installs) : etape(c.installs, c.clics),
        etape(c.paywall, c.installs), etape(c.essais, c.paywall), etape(c.payants, c.essais), etape(c.relances, c.paywall),
        pct(taux(c.payants, c.installs)) || h("small", { class: "nd-peu" }, "pas encore")]),
      "trié sur les abonnés payants, puis les essais ; chaque pourcentage compte l'étape d'avant"),
    table("Le meilleur compte à chaque étape", ["Étape", "Compte", "Taux", "Base"], meilleurs),
    table("Comptes UGC par pays", ["Compte et pays", "Installations", "Paywall vu", "Essais", "Payants"],
      pays.map((l) => [`${nom_ugc(l[0])} · ${l[1]}`, nb(l[3]), etape(l[4], l[3]), etape(l[5], l[4]), etape(l[6], l[5])]),
      "pays de la boutique, ou celui envoyé par l'app"),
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
  return [
    h("div", { class: "nd-filtres" }, sections, pays),
    note(heure
      ? `Depuis le premier lien, appareils de l'équipe et bots retirés. Recalculé toutes les heures sur le serveur ; dernier calcul le ${heure}. Des comptes seulement : aucune adresse IP ni identifiant.`
      : "Les liens ne sont pas encore calculés sur le serveur."),
    lignes.length || choix.section === "ugc" ? RENDUS[choix.section](lignes) : note("Aucun lien n'a encore reçu de clic."),
  ].flat(Infinity).filter(Boolean);
}
