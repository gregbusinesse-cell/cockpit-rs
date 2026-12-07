// node --test crates/app/ui/js/ecrans/data/comptes.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { parLien, LIENS, PERIODES } from "./comptes.js";

const ROWS = [
  ["brothers-insta", 0, 120, 60, 18, 6], ["noam-tiktok", 0, 80, 40, 12, 4],
  ["brothers-insta", 7, 50, 20, 6, 2], ["ig-zestapps", 7, 10, 5, 1, 0],
  ["ig-zestapps", 0, 702, 141, 4, 2], ["direct", 0, 0, 2, 0, 0],
];
const chiffres = (c) => [c.clics, c.installs, c.essais, c.payants];

test("périodes J1, J2, J3, J7, J30 et Tout", () => {
  assert.deepEqual(PERIODES.map((p) => p[0]), [1, 2, 3, 7, 30, 0]);
  assert.deepEqual(PERIODES.map((p) => p[1]), ["J1", "J2", "J3", "J7", "J30", "Tout"]);
});

test("24 liens, codes et sources uniques", () => {
  assert.equal(LIENS.length, 24);
  assert.equal(new Set(LIENS.map((l) => l[2])).size, 24);
  assert.equal(new Set(LIENS.map((l) => l[3])).size, 24);
});

test("données vides ou absentes : les 24 liens à zéro, total à zéro", () => {
  for (const rows of [[], null, undefined]) {
    const { lignes, anciens, total } = parLien(rows, 0);
    assert.equal(lignes.length, 24);
    assert.ok(lignes.every((c) => chiffres(c).every((n) => n === 0)));
    assert.equal(anciens.length, 0);
    assert.deepEqual(chiffres(total), [0, 0, 0, 0]);
  }
});

test("une ligne par lien, dans l'ordre, avec le lien et la période", () => {
  const { lignes } = parLien(ROWS, 0);
  assert.equal(lignes[0].nom, "Instagram · brothers.diet");
  assert.equal(lignes[0].lien, "zestzerostress.com/z26zvb");
  assert.deepEqual(chiffres(lignes[0]), [120, 60, 18, 6]);
  assert.deepEqual(chiffres(parLien(ROWS, 7).lignes[0]), [50, 20, 6, 2]);
});

test("les anciens liens sont à part et comptent dans le total", () => {
  const { anciens, totalAnciens, total } = parLien(ROWS, 0);
  assert.deepEqual(anciens.map((c) => c.nom), ["ig-zestapps", "direct"]);
  assert.deepEqual(chiffres(totalAnciens), [702, 143, 4, 2]);
  assert.deepEqual(chiffres(total), [902, 243, 34, 12]);
});
