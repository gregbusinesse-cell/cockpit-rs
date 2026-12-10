// Onboarding : l'espace d'Adam pour suivre l'onboarding de Zest (demandé le 10 déc. 2026).
// Visible par le propriétaire et par un membre « complet » (Adam). Adam dit ce qu'on y met : pour l'instant, la page est prête.

import { h, vide } from "../composants.js";

export default {
  titre: "Onboarding",
  sousTitre: "L'espace d'Adam pour suivre l'onboarding",
  rendre(racine) {
    racine.replaceChildren(vide("Espace prêt. Adam dit ce qu'on y met : écrans, étapes, chiffres à suivre."));
  },
};
