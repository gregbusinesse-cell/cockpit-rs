import { test } from "node:test";
import assert from "node:assert/strict";
import { trouver } from "./metriques.js";

const e = (titre, groupe = "", chemin = "Data", sorte = "carte") => ({ titre, groupe, chemin, sorte });
const titres = (l) => l.map((x) => x.titre);

const INDEX = [
  e("Installs"),
  e("Conversion essai → payé", "Paywall"),
  e("Essai → payant", "Conversion", "Data › Argent"),
  e("Conversion paywall", "Paywall", "Data › Tableau de bord"),
  e("Taux de conversion des trials", "", "Vision", "point"),
  e("Essais", "Paywalls", "Data › Segments › Paywalls", "colonne"),
  e("Désabonnements", "Abonnements"),
];

test("chaque mot tapé doit apparaître, dans n'importe quel ordre, sans accents ni casse, en français ou en anglais", () => {
  assert.deepEqual(titres(trouver(INDEX, "conversion trial")), ["Conversion essai → payé", "Essai → payant", "Taux de conversion des trials"]);
  // « conversion » trouve aussi ce qui devient payant
  assert.deepEqual(titres(trouver([e("Essai devenu payant"), e("Essais démarrés")], "conversion trial")), ["Essai devenu payant"]);
  assert.deepEqual(titres(trouver(INDEX, "TRIAL conversion")), titres(trouver(INDEX, "conversion trial")));
  assert.deepEqual(titres(trouver(INDEX, "churn")), ["Désabonnements"]);
  assert.deepEqual(titres(trouver(INDEX, "desabonnement")), ["Désabonnements"]);
});

test("une seule donnée correspond : une seule ligne ; rien tapé : rien", () => {
  assert.deepEqual(titres(trouver(INDEX, "installs")), ["Installs"]);
  assert.deepEqual(trouver(INDEX, "  "), []);
  assert.deepEqual(trouver(INDEX, "conversion zzz"), []);
});

test("un début de mot suffit et ouvre ses équivalents", () => {
  assert.ok(titres(trouver(INDEX, "conv tri")).includes("Conversion essai → payé"));
  assert.ok(titres(trouver(INDEX, "paid")).includes("Essai → payant"));
});

test("le titre qui porte tous les mots passe devant, les cartes avant les colonnes, et la limite tient", () => {
  assert.deepEqual(titres(trouver(INDEX, "paywall essai")), ["Conversion essai → payé", "Essais"]);
  assert.deepEqual(titres(trouver([...INDEX, e("Essais du paywall", "", "Data", "colonne")], "paywall essai"))[0], "Essais du paywall");
  const beaucoup = Array.from({ length: 100 }, (_, i) => e("Essais " + i));
  assert.equal(trouver(beaucoup, "essai").length, 40);
  assert.equal(trouver(beaucoup, "essai", 10).length, 10);
});
