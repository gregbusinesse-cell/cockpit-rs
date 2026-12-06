// node --test crates/app/ui/js/ecrans/data/comptes.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { agreger, decouper, COMPTES, PERIODES } from "./comptes.js";

const ROWS = [
  ["brothers-insta", 0, 120, 60, 18, 6], ["brothers-tiktok", 0, 80, 40, 12, 4],
  ["brothers-insta", 7, 50, 20, 6, 2], ["brothers-tiktok", 7, 10, 5, 1, 0],
  ["ines-insta", 0, 5, 1, 0, 0], ["direct", 0, 7, 0, 0, 0], ["ugc-lea", 0, 3, 2, 1, 0],
];

test("périodes J1, J2, J3, J7, J30 et Tout", () => {
  assert.deepEqual(PERIODES.map((p) => p[0]), [1, 2, 3, 7, 30, 0]);
  assert.deepEqual(PERIODES.map((p) => p[1]), ["J1", "J2", "J3", "J7", "J30", "Tout"]);
  const rows = [["noam-tiktok", 2, 9, 4, 1, 1], ["noam-tiktok", 3, 12, 6, 2, 1]];
  assert.equal(agreger(rows, 2).lignes.find((c) => c.id === "noam").clics, 9);
  assert.equal(agreger(rows, 3).total.installs, 6);
});

test("decouper : compte et plateforme au dernier tiret", () => {
  assert.deepEqual(decouper("brothers-tiktok"), { compte: "brothers", plateforme: "tiktok" });
  assert.deepEqual(decouper("direct"), { compte: "direct", plateforme: "" });
});

test("données vides ou absentes : les 11 comptes à zéro, total à zéro", () => {
  for (const rows of [[], null, undefined]) {
    for (const [p] of PERIODES) {
      const { lignes, total } = agreger(rows, p);
      assert.equal(lignes.length, COMPTES.length);
      assert.ok(lignes.every((c) => c.clics === 0 && c.installs === 0 && c.essais === 0 && c.payants === 0));
      assert.deepEqual(total, { clics: 0, installs: 0, essais: 0, payants: 0 });
    }
  }
});

test("une ligne par compte, plateformes cumulées, libellés lisibles", () => {
  const { lignes } = agreger(ROWS, 0);
  const b = lignes.find((c) => c.id === "brothers");
  assert.equal(b.libelle, "Brothers Diet");
  assert.deepEqual([b.clics, b.installs, b.essais, b.payants], [200, 100, 30, 10]);
  assert.deepEqual(b.plateformes.map((p) => p.nom), ["Instagram", "TikTok"]);
  assert.equal(lignes.find((c) => c.id === "ines").libelle, "Inès Wellness");
});

test("la période filtre tout le tableau", () => {
  const { lignes, total } = agreger(ROWS, 7);
  const b = lignes.find((c) => c.id === "brothers");
  assert.deepEqual([b.clics, b.installs, b.essais, b.payants], [60, 25, 7, 2]);
  assert.equal(lignes.find((c) => c.id === "ines").clics, 0);
  assert.deepEqual(total, { clics: 60, installs: 25, essais: 7, payants: 2 });
  assert.equal(agreger(ROWS, 1).total.clics, 0);
});

test("total = tous les liens, y compris direct et comptes inconnus", () => {
  const { lignes, total } = agreger(ROWS, 0);
  assert.deepEqual(total, { clics: 215, installs: 103, essais: 31, payants: 10 });
  assert.ok(lignes.some((c) => c.id === "ugc" && c.inconnu));
  assert.ok(lignes.some((c) => c.id === "direct"));
});
