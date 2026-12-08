import { test } from "node:test";
import assert from "node:assert/strict";
import { tons } from "./tons.js";

test("meilleur en vert, pire en rouge, entre les deux en ambre, sans données en gris", () => {
  assert.deepEqual(tons([0.1, 0.3, null, 0.2]), ["mauvais", "ok", null, "moyen"]);
});

test("une annulation basse est bonne ; rien à comparer, pas de couleur", () => {
  assert.deepEqual(tons([0.1, 0.3], true), ["ok", "mauvais"]);
  assert.deepEqual(tons([0.2, null]), [null, null]);
  assert.deepEqual(tons([0.2, 0.2]), [null, null]);
});
