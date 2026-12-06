// node --test crates/app/ui/js/ecrans/data/parcours.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { parcoursDisponibles, ecransDuParcours, tonPassage, enBref, nomParcours } from "./parcours.js";

const groupes = [
  { type: "tous", cle: "", installs: 900 }, { type: "chemin", cle: "grossesse", installs: 120 }, { type: "chemin", cle: "general", installs: 600 },
  { type: "restriction", cle: "diabete", installs: 80 }, { type: "restriction", cle: "gluten", installs: 200 }, { type: "restriction", cle: "rare", installs: 10 },
  { type: "chemin", cle: "avant_choix", installs: 100 },
];
const e = (type, cle, etape, vus, arretes = 0) => ({ type, cle, etape, vus, arretes });
const etapes = [
  e("chemin", "general", "hello", 600), e("chemin", "general", "prenom", 540), e("chemin", "general", "promesse", 380, 5), e("chemin", "general", "rare", 10),
  e("chemin", "grossesse", "intro_grossesse", 120), e("chemin", "grossesse", "semaines", 100),
  e("restriction", "diabete", "types", 80), e("restriction", "gluten", "gluten_q", 200), e("restriction", "rare", "x", 10),
];

test("boutons : Général d'abord, Grossesse, puis restrictions du plus gros au plus petit ; pas de mélange « tous »", () => {
  const b = parcoursDisponibles(groupes, etapes);
  assert.deepEqual(b.map((x) => x.libelle), ["Général", "Grossesse", "Gluten", "Diabete"]);
  assert.ok(!b.some((x) => x.id.startsWith("tous")));
  assert.ok(!b.some((x) => x.id.includes("rare")));
});

test("aucune donnée : aucun bouton, aucune erreur", () => {
  assert.deepEqual(parcoursDisponibles([], []), []);
  assert.deepEqual(parcoursDisponibles(undefined, undefined), []);
  assert.deepEqual(ecransDuParcours(undefined, "chemin", "general"), []);
  assert.deepEqual(enBref([]), { entrent: 0, finissent: 0, pire: null });
});

test("écrans dans l'ordre du parcours, taux de passage depuis l'écran précédent", () => {
  const r = ecransDuParcours(etapes, "chemin", "general");
  assert.deepEqual(r.map((x) => x.etape), ["hello", "prenom", "promesse"]); // « rare » (10 vus) vient d'un autre chemin
  assert.equal(r[0].passage, null);
  assert.equal(r[1].passage, 540 / 600);
  assert.equal(r[2].passage, 380 / 540);
  assert.ok(Math.abs(r[2].chute - (1 - 380 / 540)) < 1e-9);
});

test("un écran plus vu que le précédent plafonne à 100 %", () => {
  const r = ecransDuParcours([e("a", "b", "x", 50), e("a", "b", "y", 80)], "a", "b");
  assert.equal(r[1].passage, 1);
});

test("couleurs : vert, orange, rouge ; neutre sans base suffisante", () => {
  assert.equal(tonPassage(0.95), "ok");
  assert.equal(tonPassage(0.8), "moyen");
  assert.equal(tonPassage(0.5), "mauvais");
  assert.equal(tonPassage(0.5, 10), "neutre");
  assert.equal(tonPassage(null), "neutre");
});

test("en bref : entrent, finissent, pire écran", () => {
  const b = enBref(ecransDuParcours(etapes, "chemin", "general"));
  assert.equal(b.entrent, 600);
  assert.equal(b.finissent, 380);
  assert.equal(b.pire.etape, "promesse");
  assert.equal(nomParcours("chemin", "grossesse"), "Grossesse");
});
