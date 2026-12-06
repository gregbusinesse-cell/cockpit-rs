// node --test crates/app/ui/js/ecrans/courbe_rang.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { trace, plusProche, texteBulle, rangActuel } from "./courbe_rang.js";

const pts = [
  { x: 0, y: 0.4, rang: "12e", jour: "1 nov.", horsTop: false },
  { x: 0.5, y: 1, rang: "hors top 200", jour: "2 nov.", horsTop: true },
  { x: 1, y: 0.2, rang: "9e", jour: "3 nov.", horsTop: false },
];

test("une seule ligne relie tous les jours, hors top compris", () => {
  assert.equal(trace(pts), "0,40 50,100 100,20");
  assert.equal(trace([]), "");
  assert.equal(trace(undefined), "");
});

test("le curseur s'accroche au point le plus proche", () => {
  assert.equal(plusProche(pts, 0.1), 0);
  assert.equal(plusProche(pts, 0.4), 1);
  assert.equal(plusProche(pts, 0.9), 2);
  assert.equal(plusProche([], 0.5), -1);
});

test("la bulle donne la date et le rang", () => {
  assert.equal(texteBulle(pts[0]), "1 nov. : 12e");
  assert.equal(texteBulle(pts[1]), "2 nov. : hors top 200");
  assert.equal(texteBulle(undefined), "");
});

test("rang actuel : celui du serveur, sinon le dernier point, sinon vide", () => {
  assert.equal(rangActuel({ actuel: "Hors top 200", points: pts }), "Hors top 200");
  assert.equal(rangActuel({ points: pts }), "9e");
  assert.equal(rangActuel({ points: [] }), "");
  assert.equal(rangActuel(null), "");
});
