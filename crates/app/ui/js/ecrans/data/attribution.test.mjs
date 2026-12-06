// node --test crates/app/ui/js/ecrans/data/attribution.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { cartes_attribution } from "./attribution.js";

test("à zéro : deux cartes, valeur 0, raison lisible", () => {
  const c = cartes_attribution({ avec_lien: 0, sans_lien: 0 });
  assert.equal(c.length, 2);
  assert.deepEqual(c.map((x) => x[1]), ["0", "0"]);
  assert.match(c[0][2], /aucune ouverture attribuée/);
});

test("bloc absent (serveur sans v13) : deux cartes quand même", () => {
  for (const a of [undefined, null]) {
    const c = cartes_attribution(a);
    assert.equal(c.length, 2);
    assert.deepEqual(c.map((x) => x[1]), ["0", "0"]);
    assert.match(c[0][2], /v13/);
  }
});

test("avec des données : valeurs et part", () => {
  const c = cartes_attribution({ avec_lien: 3, sans_lien: 1 });
  assert.deepEqual(c.map((x) => x[1]), ["3", "1"]);
  assert.match(c[0][2], /75 %/);
});

test("valeurs non numériques : traitées comme zéro", () => {
  const c = cartes_attribution({ avec_lien: "x", sans_lien: null });
  assert.deepEqual(c.map((x) => x[1]), ["0", "0"]);
});
