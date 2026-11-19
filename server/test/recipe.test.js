import { test } from "node:test";
import assert from "node:assert/strict";
import { cleanRecipe, isIdentity } from "../src/recipe.js";

test("a finish is kept inside its range, with a known style only", () => {
  const r = cleanRecipe({ finish: { vignette: 3, bloom: -1, halation: 0.4, style: "comic", extra: 1 } });
  assert.deepEqual(r.finish, { vignette: 1, bloom: 0, halation: 0.4, paper: 0, localTone: 0, faceGlow: 0, style: "comic" });
  assert.equal(cleanRecipe({ finish: { style: "<script>" } }).finish, undefined, "unknown style, nothing else: no finish");
  assert.equal(cleanRecipe({ finish: "x" }).finish, undefined);
});

test("a style's values are cut to the engine's ranges, whole steps rounded, inkHigh kept above inkLow", () => {
  const r = cleanRecipe({ finish: { style: { radius: 9, lightnessSteps: 3.6, huePoints: -4, inkLow: 0.4, inkHigh: 0.1, strokes: true, grain: "x" } } });
  const s = r.finish.style;
  assert.equal(s.radius, 0.02);
  assert.equal(s.lightnessSteps, 4);
  assert.equal(s.huePoints, 0);
  assert.ok(Math.abs(s.inkHigh - 0.41) < 1e-9);
  assert.equal(s.strokes, true);
  assert.equal(s.grain, 0, "not a number: the default");
  assert.equal(s.sharpness, 20, "missing: the default");
  assert.equal(cleanRecipe({ finish: { style: [] } }).finish, undefined);
});

test("a finish alone is a change worth sharing; nothing at all is not", () => {
  assert.equal(isIdentity(cleanRecipe({})), true);
  assert.equal(isIdentity(cleanRecipe({ finish: { vignette: 0.3 } })), false);
  assert.equal(isIdentity(cleanRecipe({ finish: { style: "sketch" } })), false);
});
