// L'IA dans l'onglet Outils : ce que l'app dépense en IA (table Supabase `ai_spend`, relue toutes les 15 min),
// jour par jour sur 7 jours et mois par mois, le plafond, et les crédits prépayés des comptes (Gemini, Anthropic).
// Les soldes prépayés n'ont pas d'API : ils sont relevés à la main (réglage `ia.soldes`), datés, modifiables ici.

import { h, panneau, vide, enBref, point } from "../composants.js";
import * as F from "../format.js";

const v = (nom) => `var(--${nom})`;
const usd = (x) => (x == null ? "—" : F.dollars(x));

// les soldes relevés le 12/12/2026 sur les pages de facturation, tant qu'aucun relevé plus récent n'est saisi
export const SOLDES_DEPART = [
  { nom: "Gemini, compte App (l'app)", solde: 48.84, releve: "2026-12-12", recharge: true, page: "https://aistudio.google.com/u/4/billing", app: true },
  { nom: "Gemini, compte Outils (scripts)", solde: 29.46, releve: "2026-12-12", recharge: false, page: "https://aistudio.google.com/u/4/billing" },
  { nom: "Anthropic (Claude API)", solde: 20.0, releve: "2026-12-12", recharge: false, page: "https://platform.claude.com/settings/billing" },
];

const MOIS = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"];
const nomMois = (cle) => {
  const m = /^(\d{4})-(\d{2})$/.exec(cle ?? "");
  return m ? `${MOIS[+m[2] - 1]} ${m[1]}` : cle;
};

/** Les 7 derniers jours, du plus ancien à aujourd'hui, à partir des paires [jour, usd]. Fonction pure. */
export function septJours(jours) {
  return (jours ?? []).slice(-7).map(([jour, u]) => ({ jour, usd: Number(u) || 0 }));
}

/** Ce qui reste d'un solde prépayé : le relevé, moins ce que l'app a dépensé depuis (compte App seulement). Fonction pure. */
export function resteEstime(s, jours) {
  if (!s.app) return null;
  const depuis = (jours ?? []).filter(([j]) => j > s.releve).reduce((t, [, u]) => t + (Number(u) || 0), 0);
  return Math.max(0, s.solde - depuis);
}

function ligne(couleur, nom, chiffre, detail, quand, lien, ctx) {
  return h(
    "div",
    { class: "outil-ligne" },
    point(v(couleur)),
    h("div", { class: "outil-nom" }, h("b", null, nom), chiffre && h("span", { class: "outil-chiffre" }, chiffre), detail && h("span", { class: "outil-detail" }, detail)),
    h("span", { class: "outil-quand" }, quand ?? ""),
    lien ? h("button", { class: "outil-lien", title: lien, onclick: () => ctx.lien(lien) }, "Ouvrir") : h("span"),
  );
}

function panneauDepenses(ia, ctx) {
  const jours = septJours(ia.jours);
  const mois = [...(ia.mois_liste ?? [])].reverse();
  const plafondMois = Number(ia.mois_max_usd) || null;
  const reste = plafondMois != null && ia.mois_usd != null ? Math.max(0, plafondMois - ia.mois_usd) : null;
  const echecs = ia.recherches_7j?.error ?? 0;
  const total7 = Object.values(ia.recherches_7j ?? {}).reduce((t, n) => t + (Number(n) || 0), 0);
  const releve = ia.releve ? "relevé " + F.jourHeure(new Date(ia.releve)) : null;
  return [
    enBref([
      ["Aujourd'hui", usd(ia.jour_usd), ia.jour_max_usd ? `plafond ${usd(ia.jour_max_usd)} par jour` : "dépense IA de l'app"],
      ["Ce mois", usd(ia.mois_usd), plafondMois ? `plafond ${usd(plafondMois)}` : "depuis le 1er"],
      ["Reste sur le plafond du mois", usd(reste), ia.actif === false ? "IA coupée dans l'app" : "avant que l'app coupe l'IA"],
    ]),
    panneau(
      { titre: "IA de l'app, 7 derniers jours", accessoire: releve && h("span", { class: "accessoire-texte" }, "Supabase ai_spend, " + releve) },
      jours.length
        ? h("div", { class: "outils-liste" }, jours.map((j, i) => ligne(i === jours.length - 1 ? "accent" : "secondaire", `Jour ${i + 1} · ${F.jourCourtCle(j.jour)}`, usd(j.usd), null, i === jours.length - 1 ? "aujourd'hui" : null, null, ctx)))
        : vide("Aucune dépense IA relevée sur 7 jours."),
      total7 > 0 && h("div", { class: "nd-conseil" }, `Recherches de produit par IA sur 7 jours : ${F.entier(total7)}, dont ${F.entier(echecs)} en échec.`),
    ),
    panneau(
      { titre: "IA de l'app, par mois" },
      mois.length ? h("div", { class: "outils-liste" }, mois.map(([m, u], i) => ligne(i === 0 ? "accent" : "secondaire", nomMois(m), usd(u), null, i === 0 ? "en cours" : null, null, ctx))) : vide("Aucune dépense IA relevée."),
    ),
  ];
}

function panneauSoldes(soldes, ia, ctx, redessiner) {
  const enregistrer = (liste) => ctx.appeler("ecrire_reglage", { cle: "ia.soldes", valeur: JSON.stringify(liste) }).then(redessiner);
  const lignes = soldes.map((s) => {
    const reste = resteEstime(s, ia.jours);
    const couleur = (reste ?? s.solde) < 5 ? "danger" : (reste ?? s.solde) < 15 ? "ambre" : "succes";
    const detail = [s.recharge ? "recharge automatique activée" : "pas de recharge automatique : tout s'arrête à 0", reste != null ? `environ ${usd(reste)} aujourd'hui, une fois retirée la dépense de l'app depuis le relevé` : null].filter(Boolean).join(" · ");
    return ligne(couleur, s.nom, `${usd(s.solde)} au relevé`, detail, "relevé le " + F.jourCourtCle(s.releve), s.page, ctx);
  });
  const champs = soldes.map((s) => h("input", { class: "champ", type: "number", step: "0.01", value: String(s.solde), title: s.nom }));
  return panneau(
    { titre: "Crédits prépayés" },
    h("div", { class: "outils-liste" }, lignes),
    !ctx.invite && h("details", { class: "nd-seuils" }, h("summary", null, "Mettre à jour les soldes (lus sur les pages de facturation, aucune API ne les donne)"),
      h("div", null, soldes.map((s, i) => h("label", null, s.nom, champs[i])),
        h("button", { class: "outil-lien", onclick: () => {
          const aujourdhui = new Date().toISOString().slice(0, 10);
          enregistrer(soldes.map((s, i) => {
            const n = parseFloat(champs[i].value);
            return Number.isFinite(n) && n !== s.solde ? { ...s, solde: n, releve: aujourdhui } : s;
          }));
        } }, "Enregistrer"))),
  );
}

/** Les panneaux IA de l'onglet Outils. `d` : la réponse de la commande `sante`. */
export async function panneauxIA(ctx, d, redessiner) {
  const ia = d.iaSupabase ?? {};
  const lus = (await ctx.appeler("etat")).reglages?.["ia.soldes"];
  let soldes = SOLDES_DEPART;
  try { if (lus) soldes = JSON.parse(lus); } catch { /* réglage abîmé : les soldes de départ */ }
  return [...panneauDepenses(ia, ctx), panneauSoldes(soldes, ia, ctx, redessiner)];
}
