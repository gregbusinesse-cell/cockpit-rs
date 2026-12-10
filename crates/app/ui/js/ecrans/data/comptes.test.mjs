// node --test crates/app/ui/js/ecrans/data/comptes.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { parLien, somme, telechargements, LIENS, PERIODES } from "./comptes.js";

const ROWS = [
  ["brothers-insta", 0, 120, 60, 18, 6], ["noam-tiktok", 0, 80, 70, 12, 4],
  ["brothers-insta", 7, 50, 20, 6, 2], ["ig-zestapps", 7, 10, 5, 1, 0],
  ["ig-zestapps", 0, 702, 141, 4, 2], ["direct", 0, 0, 2, 0, 0], ["ugc-marie", 0, 9, 3, 1, 0],
];
const chiffres = (c) => [c.clics, c.installs, c.essais, c.payants];

test("périodes J1, J7, J30 et Tout", () => {
  assert.deepEqual(PERIODES.map((p) => p[0]), [1, 7, 30, 0]);
  assert.deepEqual(PERIODES.map((p) => p[1]), ["J1", "J7", "J30", "Tout"]);
});

test("24 liens, codes et sources uniques", () => {
  assert.equal(LIENS.length, 24);
  assert.equal(new Set(LIENS.map((l) => l[2])).size, 24);
  assert.equal(new Set(LIENS.map((l) => l[3])).size, 24);
});

test("données vides ou absentes : les 24 liens à zéro, aucun UGC", () => {
  for (const rows of [[], null, undefined]) {
    const { equipe, ugc, anciens } = parLien(rows, 0);
    assert.equal(equipe.length, 24);
    assert.equal(ugc.length, 0);
    assert.deepEqual(chiffres(somme(equipe)), [0, 0, 0, 0]);
    assert.deepEqual(chiffres(anciens), [0, 0, 0, 0]);
  }
});

test("le meilleur lien d'abord, avec le lien et la période", () => {
  const { equipe } = parLien(ROWS, 0);
  assert.equal(equipe[0].nom, "Instagram · zest.apps");
  assert.equal(equipe[1].lien, "zestzerostress.com/noam-tiktok");
  assert.deepEqual(chiffres(parLien(ROWS, 7).equipe[0]), [50, 20, 6, 2]);
});

test("ig-zestapps va à zestapps-insta, les UGC sont à part, les anciens liens à part, le total compte tout", () => {
  const { equipe, ugc, anciens, total } = parLien(ROWS, 0);
  assert.deepEqual(ugc.map((c) => c.nom), ["marie"]);
  assert.deepEqual(chiffres(equipe.find((c) => c.source === "zestapps-insta")), [702, 141, 4, 2]);
  assert.deepEqual(chiffres(somme(equipe)), [902, 271, 34, 12]);
  assert.deepEqual(chiffres(anciens), [0, 2, 0, 0]);
  assert.deepEqual(chiffres(total), [911, 276, 35, 12]);
});

test("téléchargements avec et sans lien", () => {
  const d = { periodes: [[1, 624, 1], [0, 8131, 138]] };
  assert.deepEqual(telechargements(d, 1), { total: 624, avec: 1, sans: 623 });
  assert.deepEqual(telechargements(d, 7), { total: 0, avec: 0, sans: 0 });
  assert.equal(telechargements(undefined, 0), null);
});
