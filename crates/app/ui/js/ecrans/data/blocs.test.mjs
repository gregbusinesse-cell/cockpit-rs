// node --test crates/app/ui/js/ecrans/data/blocs.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// blocs.js a besoin d'une page pour se charger : on relit son texte
const source = readFileSync(new URL("./blocs.js", import.meta.url), "utf8");

test("la limite de scans s'affiche sans nombre : il change selon la version de l'app", () => {
  const nom = source.match(/kase\("([^"]*)", i\.quota_gratuits/)?.[1];
  assert.ok(nom, "la case de la limite de scans existe");
  assert.doesNotMatch(nom, /\d/);
});
