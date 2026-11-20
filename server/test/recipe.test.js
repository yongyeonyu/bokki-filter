import { test } from "node:test";
import assert from "node:assert/strict";
import { cleanLight, cleanRecipe, isIdentity } from "../src/recipe.js";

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

test("sun rays, flare, bokeh and leak are held to the engine's bounds, and an empty one is dropped", () => {
  const l = cleanLight({
    sunRays: { center: [1.4, -0.2], length: 9, rays: 0.5, warmth: "x", intensity: 0.6 },
    flare: { center: [0.5], ghosts: 5.6, spread: 1, shape: 0.5, halo: 0.4, tint: -3, intensity: 0.5 },
    bokeh: { size: 0.03, shape: "<svg>", threshold: 0.1, intensity: 0.6, backgroundBlur: 0.5 },
    leak: { edge: 0.85, size: 0.6, hue: 0, intensity: 0, seed: 7 },
  });
  assert.deepEqual(l.sunRays, { center: [1, 0], length: 1.5, rays: 0.5, warmth: 0.3, intensity: 0.6 });
  assert.equal(l.flare.center, undefined, "not two numbers: the brightest place");
  assert.equal(l.flare.ghosts, 6);
  assert.equal(l.flare.tint, -1);
  assert.equal(l.bokeh.shape, "circle");
  assert.equal(l.bokeh.threshold, 0.5);
  assert.equal(l.leak, undefined, "no intensity, no leak");
  assert.equal(cleanLight({ leak: { intensity: 0.5, seed: 1e12 } }).leak.seed, 2147483647);
  assert.equal(cleanLight({ bokeh: { intensity: 0, backgroundBlur: 0 } }), null);
  assert.equal(cleanLight({ bokeh: { intensity: 0, backgroundBlur: 0.4 } }).bokeh.backgroundBlur, 0.4, "blur alone is something");
});

test("prism, dust, date stamp, glow, haze, glitter and the trails' colour are held to the engine's bounds", () => {
  const l = cleanLight({
    streak: { angleDegrees: 10, length: 0.3, intensity: 0.5, tint: 3, hue: -1 },
    prism: { split: 1, angle: 400, fringe: 0.3, intensity: 1 },
    damage: { dust: 0.4, scratches: 0, hairs: 0, dark: 2, seed: 2.6 },
    dateStamp: { format: "dd.MM", corner: "topLeft", size: 1, colour: "red", glow: 0.5 },
    glow: { mode: "orton", radius: 0, threshold: 0.6, warmth: 0.2, intensity: 0.5 },
    haze: { amount: 0, colour: 0, gradient: 0.5, softness: 0.3 },
    glitter: { density: 0.4, size: 0.01, threshold: 0.8, points: 5.9, intensity: 0.6 },
  });
  assert.equal(l.streak.tint, 1);
  assert.equal(l.streak.hue, 0);
  assert.equal(l.prism.split, 0.02);
  assert.equal(l.prism.angle, 360);
  assert.equal(l.damage.dark, 1);
  assert.equal(l.damage.seed, 3);
  assert.deepEqual(l.dateStamp, { size: 0.06, glow: 0.5, format: "apostropheYearFirst", corner: "topLeft", colour: "red" });
  assert.equal(l.glow.mode, "orton");
  assert.equal(l.glow.radius, 0.005);
  assert.equal(l.haze, undefined, "no fog, no haze");
  assert.equal(l.glitter.points, 6);
  assert.equal(l.glitter.seed, 1, "missing seed reads as the engine's");
  const old = cleanLight({ streak: { angleDegrees: 10, length: 0.3, intensity: 0.5 } });
  assert.equal(old.streak.tint, 0, "a trail shared before colours keeps its own colour");
});

test("the hand-drawn curve is cut to its points and range, and all zero is left out", () => {
  const r = cleanRecipe({ toneCurve: [0.1, 9, -9, "x", 0, 0, 0, 0.2, 0.2] });
  assert.deepEqual(r.toneCurve, [0.1, 0.3, -0.3, 0, 0, 0, 0]);
  assert.equal(isIdentity(r), false, "a curve alone is a change worth sharing");
  assert.equal(cleanRecipe({ toneCurve: [0, 0] }).toneCurve, undefined);
  assert.equal(cleanRecipe({ toneCurve: "x" }).toneCurve, undefined);
});
