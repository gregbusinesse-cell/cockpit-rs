import { test } from "node:test";
import assert from "node:assert/strict";
import { evolution, classer, pireMarche } from "./paywall_calcul.js";

test("évolution contre la période d'avant", () => {
  assert.deepEqual(evolution(110, 100), { texte: "+10 %", ton: "positif" });
  assert.deepEqual(evolution(5, 8), { texte: "-37 %", ton: "negatif" });
  assert.equal(evolution(5, 0), null);
});

test("vert et rouge seulement entre paywalls assez vus", () => {
  const l = classer([{ cle: "famille", vus: 6, payes: 3 }, { cle: "da1", vus: 100, payes: 1 }, { cle: "da2", vus: 100, payes: 6 }]);
  assert.deepEqual(l.map((x) => [x.cle, x.ton]), [["da2", "ton-ok"], ["da1", "ton-mauvais"], ["famille", ""]]);
});

test("la marche qui perd le plus", () => {
  assert.equal(pireMarche({ vus: 220, lances: 34, payes: 5 }), "payes");
  assert.equal(pireMarche({ vus: 1000, lances: 50, payes: 20 }), "lances");
  assert.equal(pireMarche({ vus: 10, lances: 2, payes: 1 }), null);
});
