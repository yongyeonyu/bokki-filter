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
  const finish = cleanFinish(input.finish);
  if (finish) out.finish = finish;
  const light = cleanLight(input.light);
  if (light) out.light = light;
  return out;
}

const pointCounts = ranges.light.starPoints;

/** A custom look's light effects (trails and a star), or null when neither is on. Same bounds as the app's LightEffects. */
export function cleanLight(input) {
  if (!input || typeof input !== "object" || Array.isArray(input)) return null;
  const out = {};
  const streak = input.streak && typeof input.streak === "object" ? input.streak : null;
  if (streak) {
    const s = {};
    for (const [key, range] of Object.entries(ranges.light.streak)) s[key] = fit(streak[key], range);
    if (s.length > 0.001 && s.intensity > 0.001) out.streak = s;
  }
  const star = input.star && typeof input.star === "object" ? input.star : null;
  if (star) {
    const s = {};
    for (const [key, range] of Object.entries(ranges.light.star)) s[key] = fit(star[key], range);
    s.points = pointCounts.reduce((best, n) => (Math.abs(n - s.points) < Math.abs(best - s.points) ? n : best), pointCounts[0]);
    if (s.length > 0.001 && s.intensity > 0.001) out.star = s;
  }
  return out.streak || out.star ? out : null;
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
  return recipe.bands.length === 0 && !recipe.toneTowardMiddle && !recipe.foldOverlaps && !recipe.finish && !recipe.light;
}
