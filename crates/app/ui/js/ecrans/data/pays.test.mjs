// node --test crates/app/ui/js/ecrans/data/pays.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { lignesPays, nomPays, boutonsPays } from "./pays.js";

test("noms lisibles", () => {
  assert.equal(nomPays("FR"), "France");
  assert.equal(nomPays("be"), "Belgique");
  assert.equal(nomPays("autres"), "Autres pays");
  assert.equal(nomPays(null), "Pays inconnu");
});

test("aucune donnée : les États-Unis restent, à zéro", () => {
  for (const l of [[], undefined, null]) {
    const r = lignesPays(l);
    assert.equal(r.length, 1);
    assert.equal(r[0].pays, "US");
    assert.equal(r[0].nom, "États-Unis");
    assert.equal(r[0].essais + r[0].ventes, 0);
  }
});

test("un pays réel par ligne, triés par volume, sans regroupement", () => {
  const r = lignesPays([
    { pays: "FR", essais: 10, ventes: 5 }, { pays: "DE", essais: 2, ventes: 0 }, { pays: "CH", essais: 4, ventes: 1 },
    { pays: "BR", essais: 0, ventes: 0 }, { pays: "US", essais: 1, ventes: 0 },
  ]);
  assert.deepEqual(r.map((x) => x.pays), ["FR", "CH", "DE", "US"]);
  assert.ok(!r.some((x) => x.pays === "AUTRES" || x.nom === "Autres pays"));
});

test("un pays répété est additionné ; les États-Unis ne disparaissent pas à zéro", () => {
  const r = lignesPays([{ pays: "fr", essais: 1, ventes: 0 }, { pays: "FR", essais: 2, ventes: 1 }, { pays: "US", essais: 0, ventes: 0 }]);
  assert.deepEqual(r.map((x) => [x.pays, x.essais, x.ventes]), [["FR", 3, 1], ["US", 0, 0]]);
});

test("le filtre pays n'a jamais de bouton « Autres » : les pays un par un, États-Unis et France d'abord", () => {
  const l = boutonsPays(["BE", "??", "autres", "CA", "FR"], "Global");
  assert.deepEqual(l.map(([c]) => c), [null, "US", "FR", "BE", "CA"]);
  assert.equal(l[0][1], "Global");
  assert.ok(!l.some(([, nom]) => /autres/i.test(nom)));
});
