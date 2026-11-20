// A recipe from the app is not trusted: each known field is clamped to Shared/recipe-ranges.json, unknown fields are
// dropped, and it never replaces the base look's cube. The app's CustomRecipe.sanitized keeps the same bounds.
import ranges from "../../Shared/recipe-ranges.json" with { type: "json" };

const integers = new Set(ranges.integers);

function fit(value, [low, high, neutral]) {
  return typeof value === "number" && Number.isFinite(value) ? Math.min(Math.max(value, low), high) : neutral;
}

/** The recipe as it will be kept, or null when it is not a recipe at all. */
export function cleanRecipe(input) {
  if (!input || typeof input !== "object" || Array.isArray(input)) return null;
  const out = {};
  for (const [key, range] of Object.entries(ranges.fields)) {
    const value = fit(input[key], range);
    out[key] = integers.has(key) ? Math.round(value) : value;
  }
  for (const key of ranges.flags) out[key] = input[key] === true;
  const bands = Array.isArray(input.bands) ? input.bands.slice(0, ranges.maxBands) : [];
  out.bands = bands.filter((b) => b && typeof b === "object").map((band) => {
    const b = {};
    for (const [key, range] of Object.entries(ranges.band)) b[key] = fit(band[key], range);
    for (const [key, floor] of Object.entries(ranges.bandAtLeast)) b[key] = Math.max(b[key], b[floor]);
    return b;
  });
  out.replacesCube = false;
  // The hand-drawn curve: up to toneCurve.points values, each clamped; all zero is left out.
  if (Array.isArray(input.toneCurve)) {
    const { points, range } = ranges.toneCurve;
    const curve = Array.from({ length: points }, (_, i) => fit(input.toneCurve[i], range));
    if (curve.some((v) => v !== 0)) out.toneCurve = curve;
  }
  const finish = cleanFinish(input.finish);
  if (finish) out.finish = finish;
  const light = cleanLight(input.light);
  if (light) out.light = light;
  return out;
}

const pointCounts = ranges.light.starPoints;

/** A custom look's light effects, or null when none is on. Same bounds and "is it nothing" rules as the app's LightEffects
 * (the engine's `isEmpty`). Positions are [x, y] in 0…1 or left out (the brightest place). */
export function cleanLight(input) {
  if (!input || typeof input !== "object" || Array.isArray(input)) return null;
  const L = ranges.light;
  const part = (key) => (input[key] && typeof input[key] === "object" && !Array.isArray(input[key]) ? input[key] : null);
  const fields = (from, table) => Object.fromEntries(Object.entries(table).map(([key, range]) => [key, fit(from[key], range)]));
  const out = {};
  const streak = part("streak");
  if (streak) {
    const s = fields(streak, L.streak);
    if (s.length > 0.001 && s.intensity > 0.001) out.streak = s;
  }
  const star = part("star");
  if (star) {
    const s = fields(star, L.star);
    s.points = pointCounts.reduce((best, n) => (Math.abs(n - s.points) < Math.abs(best - s.points) ? n : best), pointCounts[0]);
    if (s.length > 0.001 && s.intensity > 0.001) out.star = s;
  }
  const sunRays = part("sunRays");
  if (sunRays) {
    const s = { ...fields(sunRays, L.sunRays), ...centerOf(sunRays) };
    if (s.length > 0.001 && s.intensity > 0.001) out.sunRays = s;
  }
  const flare = part("flare");
  if (flare) {
    const s = { ...fields(flare, L.flare), ...centerOf(flare) };
    s.ghosts = Math.round(s.ghosts);
    if (s.intensity > 0.001 && !(s.ghosts === 0 && s.halo <= 0.001)) out.flare = s;
  }
  const bokeh = part("bokeh");
  if (bokeh) {
    const s = fields(bokeh, L.bokeh);
    s.shape = L.bokehShapes.includes(bokeh.shape) ? bokeh.shape : L.bokehShapes[0];
    if (!((s.size <= 0.0005 || s.intensity <= 0.001) && s.backgroundBlur <= 0.001)) out.bokeh = s;
  }
  const leak = part("leak");
  if (leak) {
    const s = fields(leak, L.leak);
    s.seed = seedOf(leak);
    if (s.intensity > 0.001) out.leak = s;
  }
  const prism = part("prism");
  if (prism) {
    const s = fields(prism, L.prism);
    if (s.intensity > 0.001 && (s.split > 0.00005 || s.fringe > 0.001)) out.prism = s;
  }
  const damage = part("damage");
  if (damage) {
    const s = { ...fields(damage, L.damage), seed: seedOf(damage) };
    if (s.dust > 0.001 || s.scratches > 0.001 || s.hairs > 0.001) out.damage = s;
  }
  const stamp = part("dateStamp");
  if (stamp) {
    out.dateStamp = {
      ...fields(stamp, L.dateStamp),
      format: oneOf(stamp.format, L.dateFormats, "apostropheYearFirst"),
      corner: oneOf(stamp.corner, L.dateCorners, "bottomRight"),
      colour: oneOf(stamp.colour, L.dateColours, "orange"),
    };
  }
  const glow = part("glow");
  if (glow) {
    const s = { ...fields(glow, L.glow), mode: oneOf(glow.mode, L.glowModes, "diffusion") };
    if (s.intensity > 0.001) out.glow = s;
  }
  const haze = part("haze");
  if (haze) {
    const s = fields(haze, L.haze);
    if (s.amount > 0.001) out.haze = s;
  }
  const glitter = part("glitter");
  if (glitter) {
    const s = fields(glitter, L.glitter);
    const points = typeof glitter.points === "number" ? glitter.points : L.glitterPoints[0];
    s.points = L.glitterPoints.reduce((best, n) => (Math.abs(n - points) < Math.abs(best - points) ? n : best), L.glitterPoints[0]);
    s.seed = seedOf(glitter);
    if (s.density > 0.001 && s.intensity > 0.001) out.glitter = s;
  }
  return Object.keys(out).length ? out : null;
}

/** A whole-number pattern seed inside the shared range; missing reads as the engine's 1. */
function seedOf(effect) {
  return Math.round(fit(effect.seed, ranges.light.seed));
}

/** A name from a fixed list, else the engine's default (an unknown value reads as the default in the app too). */
function oneOf(value, allowed, fallback) {
  return allowed.includes(value) ? value : fallback;
}

/** A position kept only when it is two numbers; each is held to 0…1. */
function centerOf(effect) {
  const c = effect.center;
  if (!Array.isArray(c) || c.length !== 2 || !c.every((v) => typeof v === "number" && Number.isFinite(v))) return {};
  return { center: c.map((v) => fit(v, ranges.light.center)) };
}

/** Colour steps, folds and local tone are drawn only by phones with high performance on (the app says so on the card). */
export function needsHighPerformance(recipe) {
  return recipe.hueSteps >= 1 || (recipe.toneSteps >= 2 && recipe.toneStepStrength > 0) || recipe.foldWidth > 0 || (recipe.finish?.localTone ?? 0) > 0;
}

const styles = new Set(ranges.styles);

/** A drawing style's values, each cut to the engine's range (the app's UserFinish.clean); strokes is a switch. */
export function cleanStyle(input) {
  const out = {};
  const wholes = new Set(ranges.stylize.wholeNumbers);
  for (const [key, range] of Object.entries(ranges.stylize.fields)) {
    const value = fit(input[key], range);
    out[key] = wholes.has(key) ? Math.round(value) : value;
  }
  for (const key of ranges.stylize.switches) out[key] = input[key] === true;
  const { above, by } = ranges.stylize.inkHighAtLeast;
  if (out.inkHigh < out[above] + by) out.inkHigh = Math.min(out[above] + by, 1);
  return out;
}

/** A custom look's finish (vignette, glows, paper, local tone, a named style), or null when it holds nothing. */
export function cleanFinish(input) {
  if (!input || typeof input !== "object" || Array.isArray(input)) return null;
  const out = {};
  let any = false;
  for (const [key, range] of Object.entries(ranges.finish)) {
    out[key] = fit(input[key], range);
    if (out[key] !== range[2]) any = true;
  }
  if (typeof input.style === "string" && styles.has(input.style)) {
    out.style = input.style;
    any = true;
  } else if (input.style && typeof input.style === "object" && !Array.isArray(input.style)) {
    out.style = cleanStyle(input.style);
    any = true;
  }
  return any ? out : null;
}

/** True when the recipe changes nothing (an upload of it would be the base look itself). */
export function isIdentity(recipe) {
  for (const [key, [, , neutral]] of Object.entries(ranges.fields)) if (recipe[key] !== neutral) return false;
  return recipe.bands.length === 0 && !recipe.toneTowardMiddle && !recipe.foldOverlaps && !recipe.finish && !recipe.light && !recipe.toneCurve;
}
