import { test } from "node:test";
import assert from "node:assert/strict";
import cases from "../../Shared/tests/name-cases.json" with { type: "json" };
import { nicknameProblem, registrationProblem } from "../src/names.js";

test("nicknames: every shared case", () => {
  for (const [input, expected] of cases.nickname) {
    assert.equal(nicknameProblem(input) ?? "ok", expected, JSON.stringify(input));
  }
});

test("registered names: every shared case", () => {
  for (const [input, expected] of cases.registration) {
    assert.equal(registrationProblem(input) ?? "ok", expected, JSON.stringify(input));
  }
});

test("ordinary words pass: almost every city name is clean", async () => {
  const { default: c } = await import("../../Shared/cities.json", { with: { type: "json" } });
  const { isClean } = await import("../src/names.js");
  const flagged = c.cities.filter(([, name]) => !isClean(name));
  assert.ok(flagged.length < c.cities.length / 100, `${flagged.length} flagged: ${flagged.slice(0, 20).map((x) => x[1])}`);
});
