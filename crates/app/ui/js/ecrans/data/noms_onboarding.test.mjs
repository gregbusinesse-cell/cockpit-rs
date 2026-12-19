// node --test crates/app/ui/js/ecrans/data/noms_onboarding.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { nomNouveauZest } from "./noms_onboarding.js";

test("les pages de création d'un autre Zest ont un nom et ne sont pas prises pour l'onboarding", () => {
  // 2.2.11 : les écrans de l'onboarding, préfixés
  assert.equal(nomNouveauZest("nz_z_restrictions"), "Choix des restrictions");
  assert.equal(nomNouveauZest("nz_z_since"), "Depuis quand");
  // 2.2.10
  assert.equal(nomNouveauZest("nz_answer"), "Réponse de Zest");
  assert.equal(nomNouveauZest("nz_nzIntro"), "Introduction");
  // l'onboarding
  assert.equal(nomNouveauZest("z_restrictions"), null);
  assert.equal(nomNouveauZest("g_answer"), null);
  assert.equal(nomNouveauZest("7_restrictions"), null);
});
