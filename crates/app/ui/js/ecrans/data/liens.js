// « Liens » : ce que ramène chaque lien (commande `liens`, cockpit_stats_v18_liens_downloads.sql). De haut en bas :
// l'équipe ou les UGC, lien par lien depuis le début, les téléchargements avec et sans lien, puis le total.

import { h, segmente, rendu, bloc, enTetePanneau } from "../../composants.js";
import { nb, dec, cartes, note } from "./nouveau.js";
import { parLien, somme, telechargements, PREFIXE_UGC } from "./comptes.js";
import { tableau, selecteurPeriode } from "./comptes_bio.js";

// chaque section a sa période
const choix = { groupe: "equipe", downloads: 0, total: 0 };
const GROUPES = [["equipe", "Équipe Zest"], ["ugc", "UGC"]];

function section(titre, periode, quandChoisi, contenu) {
  const b = bloc(enTetePanneau(titre, selecteurPeriode(periode, quandChoisi)), contenu);
  b.classList.add("nd-bloc");
  return b;
}

/** Tous les téléchargements de l'app, avec et sans lien. */
function avec_et_sans(d) {
  const t = telechargements(d, choix.downloads);
  if (!t) return note("Les téléchargements avec et sans lien arrivent au prochain calcul du serveur.");
  const part = (n) => (t.total ? `${dec((100 * n) / t.total, 1)} % des downloads` : "0 %");
  return cartes(["Tous les downloads", nb(t.total), "toute l'app"], ["Avec un lien", nb(t.avec), part(t.avec)], ["Sans lien", nb(t.sans), part(t.sans)]);
}

/** La page Liens. `relire` la redessine après un choix. */
export async function liens_page(ctx, relire) {
  const s = await ctx.appeler("liens", { business: ctx.business });
  const choisir = (cle) => (v) => { choix[cle] = v; rendu.calme = true; relire(); };
  const groupe = (periode) => {
    const r = parLien(s?.comptes, periode);
    return choix.groupe === "ugc" ? r.ugc : r.equipe;
  };
  const lignes = groupe(0);
  const total = somme(groupe(choix.total));
  const heure = s?.calcule ? new Date(s.calcule).toLocaleString("fr-FR", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }) : null;
  return [
    h("div", { class: "nd-filtres" }, segmente(GROUPES.map(([id, libelle]) => ({ id, libelle })), choix.groupe, choisir("groupe"))),
    lignes.length
      ? tableau("Lien par lien", lignes)
      : note(`Aucun UGC pour l'instant. Un lien dont la source commence par « ${PREFIXE_UGC} » apparaîtra ici.`),
    section("Downloads avec et sans lien", choix.downloads, choisir("downloads"), avec_et_sans(s?.downloads)),
    section("Total", choix.total, choisir("total"),
      cartes(["Clics", nb(total.clics)], ["Downloads", nb(total.installs)], ["Essais", nb(total.essais)], ["Convertis", nb(total.payants)])),
    note(heure ? `Mis à jour toutes les heures, dernier calcul le ${heure}.` : "Les liens ne sont pas encore calculés sur le serveur."),
  ];
}
