// « Liens » : ce que ramène chaque lien (commande `liens`, cockpit_stats_v18_liens_downloads.sql). De haut en bas :
// l'équipe ou les UGC et la période, les quatre totaux, les téléchargements avec et sans lien, puis lien par lien.

import { h, segmente, rendu, barres, legende, bloc, enTetePanneau } from "../../composants.js";
import { nb, dec, cartes, note } from "./nouveau.js";
import { parLien, somme, telechargements, PREFIXE_UGC } from "./comptes.js";
import { tableau, selecteurPeriode, periodeChoisie } from "./comptes_bio.js";

const choix = { groupe: "equipe" };
const GROUPES = [["equipe", "Équipe Zest"], ["ugc", "UGC"]];

const jour = (iso) => new Date(iso + "T12:00:00").toLocaleDateString("fr-FR", { day: "numeric", month: "short" });

/** Tous les téléchargements de l'app : ceux venus d'un lien et les autres, en chiffres puis jour par jour. */
function avec_et_sans(d, periode, anciens) {
  const t = telechargements(d, periode);
  if (!t) return note("Les téléchargements avec et sans lien arrivent au prochain calcul du serveur.");
  const part = (n) => (t.total ? `${dec((100 * n) / t.total, 0)} % des downloads` : null);
  const jours = d.jours.slice(periode === 1 || periode === 7 ? -7 : -30);
  return bloc(
    enTetePanneau("Downloads avec et sans lien", legende([{ nom: "Avec un lien", couleur: "var(--blanc-barre)" }, { nom: "Sans lien", couleur: "var(--blanc-fantome)" }])),
    cartes(["Tous les downloads", nb(t.total)], ["Avec un lien", nb(t.avec), part(t.avec)], ["Sans lien", nb(t.sans), part(t.sans)]),
    barres(jours.map((j) => j[2]), {
      fantome: jours.map((j) => j[1]),
      axe: jours.length ? [jour(jours[0][0]), jour(jours.at(-1)[0])] : [],
      aide: (i) => `${jour(jours[i][0])} : ${nb(jours[i][1])} downloads, dont ${nb(jours[i][2])} avec un lien`,
    }),
    anciens.installs > 0 && note(`${nb(anciens.installs)} downloads « avec un lien » viennent d'anciens liens, qui ne sont plus listés plus bas.`),
  );
}

/** La page Liens. `relire` la redessine après un choix. */
export async function liens_page(ctx, relire) {
  const s = await ctx.appeler("liens", { business: ctx.business });
  const periode = periodeChoisie();
  const { equipe, ugc, anciens } = parLien(s?.comptes, periode);
  const lignes = choix.groupe === "ugc" ? ugc : equipe;
  const total = somme(lignes);
  const groupes = segmente(GROUPES.map(([id, libelle]) => ({ id, libelle })), choix.groupe, (v) => { choix.groupe = v; rendu.calme = true; relire(); });
  const heure = s?.calcule ? new Date(s.calcule).toLocaleString("fr-FR", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }) : null;
  return [
    h("div", { class: "nd-filtres" }, groupes, selecteurPeriode(relire)),
    cartes(["Clics", nb(total.clics)], ["Downloads", nb(total.installs)], ["Essais", nb(total.essais)], ["Convertis", nb(total.payants)]),
    avec_et_sans(s?.downloads, periode, anciens),
    lignes.length
      ? tableau("Lien par lien", lignes)
      : note(`Aucun UGC pour l'instant. Un lien dont la source commence par « ${PREFIXE_UGC} » apparaîtra ici.`),
    note(heure ? `Mis à jour toutes les heures, dernier calcul le ${heure}.` : "Les liens ne sont pas encore calculés sur le serveur."),
  ].filter(Boolean);
}
