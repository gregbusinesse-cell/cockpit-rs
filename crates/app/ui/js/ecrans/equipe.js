// Équipe : un invité voit les chiffres du propriétaire en lecture seule, par l'accès intégré de son installeur ou en
// entrant son e-mail puis un code à usage unique. Le même formulaire sert au premier lancement et dans Réglages, onglet Équipe.

import { h, surtitre } from "../composants.js";
import { toast } from "../pont.js";

const saisie = { email: "", code: "", envoye: false };

function champ(cle, attrs) {
  return h("input", { class: "champ", value: saisie[cle], oninput: (e) => (saisie[cle] = e.currentTarget.value), ...attrs });
}

function carte(titre, ...enfants) {
  return h("section", { class: "panneau verre" }, surtitre(titre), ...enfants);
}

/** Les blocs du formulaire ; `redessiner` les reconstruit après une étape. */
export async function blocsEquipe(ctx, redessiner) {
  const etat = await ctx.appeler("equipe_etat");
  if (etat.integre) {
    return [carte("Équipe", h("p", null, "Accès invité intégré à ce Cockpit. Lecture seule, les chiffres sont ceux du propriétaire."))];
  }
  if (etat.invite) {
    return [
      carte("Équipe",
        h("p", null, `Connecté en invité : ${etat.email}. Lecture seule, les chiffres sont ceux du propriétaire.`),
        h("button", { class: "bouton-reglage", onclick: () => ctx.appeler("equipe_quitter") }, "Se déconnecter")),
    ];
  }
  if (etat.proprietaire) {
    return [
      carte("Équipe",
        h("p", null, "Ce Cockpit est celui du propriétaire : après ses collectes, il publie les chiffres de l'Accueil, de Data et de Santé pour les membres de l'équipe. La liste des membres se gère côté serveur.")),
    ];
  }
  const faire = async (action) => {
    try {
      await action();
    } catch (e) {
      if (!e?.affichee) toast(e.message);
    }
  };
  const envoyer = () => faire(async () => {
    await ctx.appeler("equipe_demander_code", { email: saisie.email });
    saisie.envoye = true;
    await redessiner();
  });
  const valider = () => faire(() => ctx.appeler("equipe_verifier_code", { email: saisie.email, code: saisie.code }));
  const surEntree = (action) => (e) => e.key === "Enter" && action();
  return [
    carte("Rejoindre une équipe",
      h("p", null, "Entre l'adresse e-mail que le propriétaire a ajoutée à l'équipe. Tu reçois un code à usage unique : aucun mot de passe, aucune clé."),
      champ("email", { type: "email", placeholder: "adresse e-mail", onkeydown: surEntree(envoyer) }),
      h("button", { class: saisie.envoye ? "bouton-reglage" : "bouton-reglage principal", onclick: envoyer }, saisie.envoye ? "Renvoyer un code" : "Recevoir un code"),
      saisie.envoye && champ("code", { inputmode: "numeric", autocomplete: "one-time-code", placeholder: "code reçu par e-mail", onkeydown: surEntree(valider) }),
      saisie.envoye && h("button", { class: "bouton-reglage principal", onclick: valider }, "Se connecter")),
  ];
}

async function dessiner(racine, ctx) {
  const blocs = await blocsEquipe(ctx, () => dessiner(racine, ctx));
  racine.replaceChildren(h("div", { class: "reglages" }, blocs,
    h("button", { class: "bouton-reglage", onclick: () => ctx.aller("app") }, ctx.invite ? "Voir les chiffres" : "Continuer sans équipe")));
}

export default {
  titre: "Équipe",
  sousTitre: "Voir les chiffres d'une équipe, en lecture seule",
  business: false,
  async rendre(racine, ctx) {
    await dessiner(racine, ctx);
    // la saisie en cours survit aux rafraîchissements
    ctx.abonner(() => {});
  },
};
