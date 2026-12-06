// node --test crates/app/ui/js/ecrans/data/graphique.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { colonnesChiffrees, barresDe } from "./graphique.js";

const lignes = [
  { nom: "France", valeurs: ["France", 10, null], textes: ["France", "10", ""] },
  { nom: "États-Unis", valeurs: ["États-Unis", 0, null], textes: ["États-Unis", "0", ""] },
  { nom: "Suisse", valeurs: ["Suisse", 40, null], textes: ["Suisse", "40", ""] },
];

test("seules les colonnes avec des nombres se dessinent", () => {
  assert.deepEqual(colonnesChiffrees(["Pays", "Ventes", "Vide"], lignes), [1]);
  assert.deepEqual(colonnesChiffrees(["Pays", "Ventes"], []), []);
});

test("barres du plus grand au plus petit, zéro gardé", () => {
  const b = barresDe(lignes, 1);
  assert.deepEqual(b.map((x) => x.nom), ["Suisse", "France", "États-Unis"]);
  assert.deepEqual(b.map((x) => x.part), [1, 0.25, 0]);
});

test("tout à zéro : pas de division par zéro ; au plus `max` barres", () => {
  const z = [{ nom: "a", valeurs: ["a", 0], textes: ["a", "0"] }];
  assert.equal(barresDe(z, 1)[0].part, 0);
  const beaucoup = Array.from({ length: 30 }, (_, i) => ({ nom: String(i), valeurs: [String(i), i], textes: ["", String(i)] }));
  assert.equal(barresDe(beaucoup, 1, 20).length, 20);
});
