// node --test crates/app/ui/js/ecrans/en_bref.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { brefSav, brefVideos, brefApps } from "./en_bref.js";

const valeurs = (b) => b.map((x) => x[1]);

test("sans données : trois chiffres à zéro partout, jamais de bloc vide", () => {
  for (const f of [brefSav, brefVideos, brefApps]) {
    const b = f(undefined);
    assert.equal(b.length, 3);
    assert.deepEqual(valeurs(b), ["0", "0", "0"]);
  }
});

test("À traiter : signalements en attente, scans pas utiles, tâches non faites", () => {
  const d = { groupes: [{ taches: [{ faite: false }, { faite: true }] }, { taches: [{ faite: false }] }] };
  assert.deepEqual(valeurs(brefSav(d, { attente: 6, avis_scan7: 3 })), ["6", "3", "2"]);
});

test("Vidéos et Apps", () => {
  assert.deepEqual(valeurs(brefVideos({ comptes: [{ actif: true }, { actif: false }], videos: [1, 2, 3] })), ["2", "1", "3"]);
  const apps = { lignes: [{ aNous: true, rangs: [{ classee: true }] }, { aNous: false, rangs: [{ classee: false }] }] };
  assert.deepEqual(valeurs(brefApps(apps)), ["2", "1", "1"]);
});

test("New data, Suivi et Santé : zéro écrit, jamais inventé", async () => {
  const { brefNouveau, brefSuivi, brefSante } = await import("./en_bref.js");
  assert.deepEqual(brefNouveau().map((x) => x[1]), ["0", "0", "0"]);
  assert.deepEqual(brefSuivi((e) => (e === "trial_started" ? { n: null } : undefined)).map((x) => x[1]), ["0", "0", "moins de 5"]);
  const s = brefSante({ sources: [{ etat: { couleur: "succes" } }, { etat: { couleur: "danger" } }], alertes: [{ grave: true }, { grave: false }] });
  assert.deepEqual(s.map((x) => x[1]), ["1 sur 2", "2", "1"]);
});
