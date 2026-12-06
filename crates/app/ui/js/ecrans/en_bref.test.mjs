// node --test crates/app/ui/js/ecrans/en_bref.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { brefSav, brefVeille, brefVideos, brefApps, brefLiens } from "./en_bref.js";

const valeurs = (b) => b.map((x) => x[1]);

test("sans données : trois chiffres à zéro partout, jamais de bloc vide", () => {
  for (const f of [brefSav, brefVeille, brefVideos, brefApps, brefLiens]) {
    const b = f(undefined);
    assert.equal(b.length, 3);
    assert.deepEqual(valeurs(b), ["0", "0", "0"]);
  }
});

test("SAV : conversations, retours non traités, tâches non faites", () => {
  const d = { fils: [{}, {}], retours: [{ traite: false }, { traite: true }], groupes: [{ taches: [{ faite: false }, { faite: true }] }, { taches: [{ faite: false }] }] };
  assert.deepEqual(valeurs(brefSav(d)), ["2", "1", "2"]);
});

test("Veille, Vidéos et Apps", () => {
  assert.deepEqual(valeurs(brefVeille({ videos: [{ outlier: true }, { outlier: false }], mots: [{ actif: true }, { actif: false }] })), ["2", "1", "1"]);
  assert.deepEqual(valeurs(brefVideos({ comptes: [{ actif: true }, { actif: false }], videos: [1, 2, 3] })), ["2", "1", "3"]);
  const apps = { lignes: [{ aNous: true, rangs: [{ classee: true }] }, { aNous: false, rangs: [{ classee: false }] }] };
  assert.deepEqual(valeurs(brefApps(apps)), ["2", "1", "1"]);
});

test("Liens : clics, installs, payants", () => {
  assert.deepEqual(valeurs(brefLiens({ clics: 1200, installs: 30, payants: 2 })).map((x) => x.replace(/\s/g, "")), ["1200", "30", "2"]);
});

test("New data, Suivi et Santé : zéro écrit, jamais inventé", async () => {
  const { brefNouveau, brefSuivi, brefSante } = await import("./en_bref.js");
  assert.deepEqual(brefNouveau().map((x) => x[1]), ["0", "0", "0"]);
  assert.deepEqual(brefSuivi((e) => (e === "trial_started" ? { n: null } : undefined)).map((x) => x[1]), ["0", "0", "moins de 5"]);
  const s = brefSante({ sources: [{ etat: { couleur: "succes" } }, { etat: { couleur: "danger" } }], alertes: [1], cout: { jours: [] } });
  assert.deepEqual(s.map((x) => x[1]), ["1 sur 2", "1", "pas relevé"]);
});
