// Les chiffres qui bougent de Segments, Paywalls : un nombre compte jusqu'à sa valeur et sa jauge se remplit.
// Page qu'on ouvre : on part de zéro. Page déjà à l'écran (autre version, relecture) : on part de la valeur affichée,
// et le chiffre s'allume en vert s'il monte, en rouge s'il baisse.

import { h, sobre } from "../../composants.js";

const DUREE = 1200; // ms
const memoire = new Map(); // cle -> { valeur, el }

/** La valeur d'où partir pour cette clé ; retient la nouvelle. */
function depart(cle, valeur, el) {
  const garde = memoire.get(cle);
  memoire.set(cle, { valeur, el });
  return garde?.el.isConnected ? { de: garde.valeur, visible: true } : { de: 0, visible: false };
}

export function compteur(cle, valeur, format) {
  const el = h("b", { class: "pw-chiffre" }, format(valeur));
  const { de, visible } = depart(cle, valeur, el);
  if (sobre() || de === valeur) return el;
  if (visible) el.classList.add(valeur > de ? "pw-monte" : "pw-baisse");
  let debut;
  const pas = (t) => {
    debut ??= t;
    const x = Math.min(1, (t - debut) / DUREE);
    el.textContent = format(x === 1 ? valeur : Math.round(de + (valeur - de) * (1 - (1 - x) ** 3)));
    if (x < 1) requestAnimationFrame(pas);
  };
  requestAnimationFrame(pas);
  return el;
}

/** Une jauge qui se remplit jusqu'à `part` (0 à 1), à la couleur de son verdict. */
export function jauge(cle, part, ton) {
  const el = h("i", { class: ton ? `pw-jauge ton-${ton}` : "pw-jauge" });
  const { de } = depart(cle, part, el);
  el.style.setProperty("--de", Math.min(1, de));
  el.style.setProperty("--part", Math.min(1, part));
  return el;
}
