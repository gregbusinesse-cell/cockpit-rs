// node --test crates/app/ui/js/ecrans/data/noms_onboarding.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { nomNouveauZest, ETAPES_PAYWALL, GESTES, CARTES_PIEGE, ENDROITS_ACHAT } from "./noms_onboarding.js";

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

test("chaque geste de l'onboarding, chaque carte et chaque endroit d'achat de l'app a un nom", () => {
  const cles = (l) => l.map(([cle]) => cle);
  const contient = (liste, app) => {
    for (const cle of app) assert.ok(cles(liste).includes(cle), cle);
    assert.equal(new Set(cles(liste)).size, liste.length);
  };
  // `x.tap(...)`, lib/features/onboarding/zest, 1er janv. 2027 (2.2.15)
  contient(GESTES, ["commit", "cooking", "country_not_listed", "days", "feel", "hours", "no_more", "no_more_other", "option", "people", "shelf", "since",
    "skip", "store", "trap", "weeks", "why"]);
  contient(CARTES_PIEGE, ["gauche", "droite"]);
  // `placement` de pw_purchase.dart et des écrans qui vendent
  contient(ENDROITS_ACHAT, ["paywall_flow", "paywall_flow_offer50", "premium_exit_offer", "winback", "scan_limit", "paywall_family", "in_app_settings", "paywall_screen"]);
});
