// node --test crates/app/ui/js/ecrans/data/noms_onboarding.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { nomNouveauZest, ETAPES_PAYWALL } from "./noms_onboarding.js";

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

test("chaque page du paywall de l'app a un nom en français, une seule fois", () => {
  // `PwStep`, pw_flow.dart, 29 déc. 2026 (2.2.14)
  const app = ["engage", "mascotArrive", "mascotMessage1", "mascotFlight", "mascotCharge", "mascotJump", "paywall", "payment", "congrats", "trialReminder",
    "ready", "benefit1", "benefit2", "benefit3", "accountKnow", "accountLaurel", "signup", "gift", "offer50", "payment50", "exitQuestion"];
  assert.deepEqual(ETAPES_PAYWALL.map(([cle]) => cle).sort(), app.sort());
  for (const [cle, nom] of ETAPES_PAYWALL) assert.notEqual(nom, cle);
});
