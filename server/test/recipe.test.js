import { test } from "node:test";
import assert from "node:assert/strict";
import { cleanRecipe, isIdentity } from "../src/recipe.js";

test("a finish is kept inside its range, with a known style only", () => {
  const r = cleanRecipe({ finish: { vignette: 3, bloom: -1, halation: 0.4, style: "comic", extra: 1 } });
  assert.deepEqual(r.finish, { vignette: 1, bloom: 0, halation: 0.4, paper: 0, localTone: 0, faceGlow: 0, style: "comic" });
  assert.equal(cleanRecipe({ finish: { style: "<script>" } }).finish, undefined, "unknown style, nothing else: no finish");
  assert.equal(cleanRecipe({ finish: "x" }).finish, undefined);
});

test("a finish alone is a change worth sharing; nothing at all is not", () => {
  assert.equal(isIdentity(cleanRecipe({})), true);
  assert.equal(isIdentity(cleanRecipe({ finish: { vignette: 0.3 } })), false);
  assert.equal(isIdentity(cleanRecipe({ finish: { style: "sketch" } })), false);
});
