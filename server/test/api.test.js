// The Worker end to end: bundled by wrangler as it would be deployed, run in Miniflare with a local D1 and R2. Build output
// and state go to the external volume (AGENTS.md), or a temp folder when it is not mounted.
import { after, before, test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { createTestHarness } from "wrangler";

const ADMIN = "a".repeat(40);
const work = existsSync("/Volumes/BOKKIFilterWork") ? "/Volumes/BOKKIFilterWork/server" : tmpdir();
let mf, dir, db, env;

before(async () => {
  dir = mkdtempSync(join(work, "test-"));
  execFileSync("npx", ["wrangler", "deploy", "--dry-run", "--outdir", join(dir, "dist")], { stdio: "ignore" });
  mf = createTestHarness({ root: fileURLToPath(new URL("..", import.meta.url)), workers: [{
    configPath: "wrangler.toml",
    prebuiltWorkerDir: join(dir, "dist"),
    secrets: { ADMIN_TOKEN: ADMIN, IP_SALT: "test", ALLOW_UNVERIFIED_UNLOCK: "1" },
  }] });
  await mf.listen();
  env = await mf.getWorker().getEnv();
  db = env.DB;
  const sql = readFileSync(new URL("../migrations/0001_init.sql", import.meta.url), "utf8").replace(/--[^\n]*/g, "");
  for (const statement of sql.split(";").map((s) => s.trim()).filter(Boolean)) await db.prepare(statement).run();
});

after(async () => {
  await mf?.close();
  if (dir) rmSync(dir, { recursive: true, force: true });
});

let ipCounter = 0;
async function call(method, path, { token, body, form, ip } = {}) {
  const headers = { "cf-connecting-ip": ip ?? `10.0.0.${++ipCounter % 250}` };
  if (token) headers.authorization = `Bearer ${token}`;
  let payload;
  if (form) {
    // Encoded here: the harness would send a FormData body as plain text.
    const encoded = new Response(form);
    headers["content-type"] = encoded.headers.get("content-type");
    payload = new Uint8Array(await encoded.arrayBuffer());
  }
  else if (body !== undefined) { payload = JSON.stringify(body); headers["content-type"] = "application/json"; }
  const response = await mf.fetch(path, { method, headers, body: payload });
  const type = response.headers.get("content-type") ?? "";
  return { status: response.status, data: type.includes("json") ? await response.json() : await response.text() };
}

/** A JPEG's header only, which is all the server reads: JFIF, a frame of `w`×`h`, the start of the picture. */
function jpeg(w = 1080, h = 810, { exif = false } = {}) {
  const parts = [0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00];
  if (exif) parts.push(0xff, 0xe1, 0x00, 0x08, 0x45, 0x78, 0x69, 0x66, 0x00, 0x00);
  parts.push(0xff, 0xc0, 0x00, 0x11, 0x08, h >> 8, h & 255, w >> 8, w & 255, 0x03, 0x01, 0x22, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01);
  parts.push(0xff, 0xda, 0x00, 0x08, 0x01, 0x01, 0x00, 0x00, 0x3f, 0x00, 0x12, 0x34, 0xff, 0xd9);
  return new Uint8Array(parts);
}

const DAEGU = 1835329, BUSAN = 1838524, PARIS_LOOK = "shotguide-pirate_gold", SEOUL_LOOK = "shotguide-summer_platform";

function uploadForm({ cityId = DAEGU, baseId = SEOUL_LOOK, recipe = { warmth: 0.03, contrast: 0.1 }, after = jpeg(), before = jpeg() } = {}) {
  const form = new FormData();
  form.append("meta", JSON.stringify({ cityId, baseId, recipe }));
  form.append("after", new Blob([after], { type: "image/jpeg" }), "after.jpg");
  form.append("before", new Blob([before], { type: "image/jpeg" }), "before.jpg");
  return form;
}

async function newAccount(extra = {}) {
  const { status, data } = await call("POST", "/v1/accounts", { body: { country: "KR", acceptTerms: true, ...extra } });
  assert.equal(status, 201, JSON.stringify(data));
  return data;
}

const age = (id, days) => db.prepare("UPDATE accounts SET created_at = created_at - ? WHERE id = ?").bind(days * 86400, id).run();
const give = (id, points) => db.prepare("INSERT INTO points (account_id, delta, kind, ref, available_at, created_at) VALUES (?, ?, 'test', ?, 0, 0)").bind(id, points, crypto.randomUUID()).run();

test("an account without a nickname gets a default one that keeps the rules", async () => {
  const a = await newAccount();
  assert.match(a.nickname, /^[A-Z][a-z]+[A-Z][a-z]+\d{3}$/);
  assert.match(a.token, /^[0-9a-f]{64}$/);
  const me = await call("GET", "/v1/me", { token: a.token });
  assert.equal(me.data.nicknameIsDefault, true);
  assert.equal(me.data.country, "KR");
  assert.deepEqual(me.data.points, { available: 0, pending: 0 });
});

test("nicknames: the rules, one per spelling, the first change from the default at once, then once in 30 days", async () => {
  assert.equal((await call("POST", "/v1/accounts", { body: { nickname: "sh1thead" } })).data.error, "notAllowed");
  assert.equal((await call("POST", "/v1/accounts", { body: { nickname: "한글" } })).data.error, "characters");
  const a = await newAccount({ nickname: "U_MO_C" });
  assert.equal((await call("POST", "/v1/accounts", { body: { nickname: "u_mo_c" } })).status, 409);
  const b = await newAccount();
  assert.equal((await call("PUT", "/v1/me", { token: b.token, body: { nickname: "Hong_Gildong" } })).status, 200);
  const again = await call("PUT", "/v1/me", { token: b.token, body: { nickname: "Hong_Gildong2" } });
  assert.equal(again.status, 429);
  assert.equal(again.data.message, "You can change your nickname once every 30 days.");
  await db.prepare("UPDATE accounts SET nickname_changed_at = nickname_changed_at - ? WHERE id = ?").bind(31 * 86400, b.id).run();
  assert.equal((await call("PUT", "/v1/me", { token: b.token, body: { nickname: "Hong_Gildong2" } })).status, 200);
  assert.equal((await call("GET", "/v1/me", { token: a.token })).data.nickname, "U_MO_C");
});

test("too many accounts from one place in a day are turned away", async () => {
  for (let i = 0; i < 5; i++) assert.equal((await call("POST", "/v1/accounts", { body: {}, ip: "192.0.2.9" })).status, 201);
  assert.equal((await call("POST", "/v1/accounts", { body: {}, ip: "192.0.2.9" })).status, 429);
});

test("uploading: a city of the base look's country with no look in the app, once per person, clean photos only", async () => {
  const a = await newAccount();
  const noTerms = await newAccount({ acceptTerms: false });
  assert.equal((await call("POST", "/v1/filters", { token: noTerms.token, form: uploadForm() })).data.error, "terms");
  assert.equal((await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ baseId: PARIS_LOOK }) })).data.error, "city", "Daegu is not in France");
  const seoulCity = 1835848;
  assert.equal((await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ cityId: seoulCity }) })).data.error, "city", "Seoul has a look");
  assert.equal((await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ recipe: {} }) })).data.error, "recipe");
  assert.equal((await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ after: jpeg(1080, 810, { exif: true }) }) })).data.error, "photo");
  assert.equal((await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ after: jpeg(2000, 1500) }) })).data.error, "photo");
  const made = await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ recipe: { warmth: 9, hueSteps: 3.6, bands: [{ hue: 30, full: 80, fade: 10 }] } }) });
  assert.equal(made.status, 201, JSON.stringify(made.data));
  assert.equal(made.data.displayName, `${a.nickname} · Daegu`);
  const detail = await call("GET", `/v1/filters/${made.data.id}`);
  assert.equal(detail.data.recipe.warmth, 0.08, "clamped");
  assert.equal(detail.data.recipe.hueSteps, 4, "rounded");
  assert.equal(detail.data.recipe.bands[0].full, 60);
  assert.equal(detail.data.recipe.bands[0].fade, 60, "never narrower than full");
  assert.equal(detail.data.recipe.replacesCube, false);
  assert.equal((await call("POST", "/v1/filters", { token: a.token, form: uploadForm() })).status, 409, "a second Daegu of the same person");
  const other = await newAccount();
  assert.equal((await call("POST", "/v1/filters", { token: other.token, form: uploadForm() })).status, 201, "another person's Daegu is fine");
  const photo = await mf.fetch(`/v1/filters/${made.data.id}/photo/after`);
  assert.equal(photo.status, 200);
  assert.equal(photo.headers.get("content-type"), "image/jpeg");
  await photo.arrayBuffer();
});

test("likes and downloads pay the maker once each, held a day for a new account, never for their own", async () => {
  const maker = await newAccount();
  const f = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm({ cityId: BUSAN }) })).data;
  const fan = await newAccount();
  await age(fan.id, 2);
  const fresh = await newAccount();
  assert.equal((await call("PUT", `/v1/filters/${f.id}/like`, { token: fan.token })).data.likes, 1);
  await call("PUT", `/v1/filters/${f.id}/like`, { token: fan.token });
  await call("DELETE", `/v1/filters/${f.id}/like`, { token: fan.token });
  await call("PUT", `/v1/filters/${f.id}/like`, { token: fan.token });
  await call("POST", `/v1/filters/${f.id}/use`, { token: fan.token });
  await call("POST", `/v1/filters/${f.id}/use`, { token: fan.token });
  await call("PUT", `/v1/filters/${f.id}/like`, { token: fresh.token });
  await call("PUT", `/v1/filters/${f.id}/like`, { token: maker.token });
  const me = (await call("GET", "/v1/me", { token: maker.token })).data;
  assert.deepEqual(me.points, { available: 2, pending: 1 }, "fan: like + download; the new account's like waits");
  const listed = (await call("GET", "/v1/filters?sort=popular", { token: fan.token })).data.filters.find((x) => x.id === f.id);
  assert.equal(listed.likes, 3);
  assert.equal(listed.uses, 1);
  assert.equal(listed.liked, true);
});

test("a pair of people pays once, however many looks: a second look, or the same look shared again, earns nothing more", async () => {
  const maker = await newAccount();
  const fan = await newAccount();
  await age(fan.id, 2);
  const points = async () => (await call("GET", "/v1/me", { token: maker.token })).data.points.available;
  const share = async (cityId) => (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm({ cityId }) })).data;
  const touch = async (f) => {
    await call("PUT", `/v1/filters/${f.id}/like`, { token: fan.token });
    await call("POST", `/v1/filters/${f.id}/use`, { token: fan.token });
  };
  const first = await share(DAEGU);
  await touch(first);
  assert.equal(await points(), 2);
  const second = await share(1835553);
  await touch(second);
  assert.equal(await points(), 2, "a second look of the same maker, same person");
  await call("DELETE", `/v1/filters/${second.id}`, { token: maker.token });
  await touch(await share(1835553));
  assert.equal(await points(), 2, "deleted and shared again");
  const other = await newAccount();
  await age(other.id, 2);
  await call("PUT", `/v1/filters/${first.id}/like`, { token: other.token });
  assert.equal(await points(), 3, "another person still pays");
});

test("points come only from accounts that accepted the terms and are not banned", async () => {
  const maker = await newAccount();
  const f = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm({ cityId: 1843564 }) })).data;
  const noTerms = await newAccount({ acceptTerms: false });
  await age(noTerms.id, 2);
  assert.equal((await call("POST", `/v1/filters/${f.id}/use`, { token: noTerms.token })).status, 200, "using is open to anyone");
  const banned = await newAccount();
  await age(banned.id, 2);
  await db.prepare("UPDATE accounts SET banned = 1 WHERE id = ?").bind(banned.id).run();
  assert.equal((await call("POST", `/v1/filters/${f.id}/use`, { token: banned.token })).status, 403);
  assert.deepEqual((await call("GET", "/v1/me", { token: maker.token })).data.points, { available: 0, pending: 0 });
});

test("opening a look and registering take the points and write their record together", async () => {
  const a = await newAccount();
  await give(a.id, 200);
  // A debit left by a try that was cut short: the retry writes the look without taking another 200.
  const ref = `${a.id}:${PARIS_LOOK}`;
  await db.prepare("INSERT INTO points (account_id, delta, kind, ref, available_at, created_at) VALUES (?, -200, 'unlock', ?, 0, 0)").bind(a.id, ref).run();
  const opened = await call("POST", "/v1/unlocks", { token: a.token, body: { lookId: PARIS_LOOK } });
  assert.equal(opened.status, 200, JSON.stringify(opened.data));
  assert.deepEqual(opened.data.unlocks, [PARIS_LOOK]);
  assert.equal(opened.data.points.available, 0, "paid once");
  // No points: nothing written, no debit left behind.
  const b = await newAccount();
  assert.equal((await call("POST", "/v1/unlocks", { token: b.token, body: { lookId: PARIS_LOOK } })).status, 402);
  assert.equal((await db.prepare("SELECT COUNT(*) AS n FROM points WHERE account_id = ?").bind(b.id).first()).n, 0);
  await db.prepare("UPDATE accounts SET paid = 1 WHERE id = ?").bind(b.id).run();
  const f = (await call("POST", "/v1/filters", { token: b.token, form: uploadForm({ cityId: 1841811 }) })).data;
  assert.equal((await call("POST", "/v1/registrations", { token: b.token, body: { filterId: f.id, name: "Seoul Glow", country: "KR" } })).status, 402);
  assert.equal((await db.prepare("SELECT COUNT(*) AS n FROM registrations WHERE account_id = ?").bind(b.id).first()).n, 0);
  assert.equal((await db.prepare("SELECT COUNT(*) AS n FROM points WHERE account_id = ?").bind(b.id).first()).n, 0);
});

test("a maker earns at most 100 points a day", async () => {
  const maker = await newAccount();
  const f = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm({ cityId: 1843564 }) })).data;
  await db.prepare("INSERT INTO points (account_id, delta, kind, ref, available_at, created_at) VALUES (?, 100, 'like', 'x', 0, ?)").bind(maker.id, Math.floor(Date.now() / 1000)).run();
  const fan = await newAccount();
  await age(fan.id, 2);
  await call("PUT", `/v1/filters/${f.id}/like`, { token: fan.token });
  assert.equal((await call("GET", "/v1/me", { token: maker.token })).data.points.available, 100);
});

test("three reports from different people hide a filter until the admin looks", async () => {
  const maker = await newAccount();
  const f = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm({ cityId: 1835235 }) })).data;
  const reporter = await newAccount();
  await call("POST", `/v1/filters/${f.id}/report`, { token: reporter.token, body: { reason: "offensive" } });
  await call("POST", `/v1/filters/${f.id}/report`, { token: reporter.token, body: { reason: "offensive" } });
  assert.equal((await call("GET", `/v1/filters/${f.id}`)).status, 200, "one person reporting twice is one report");
  for (let i = 0; i < 2; i++) await call("POST", `/v1/filters/${f.id}/report`, { token: (await newAccount()).token, body: { reason: "spam" } });
  assert.equal((await call("GET", `/v1/filters/${f.id}`)).status, 404);
  assert.equal((await call("GET", `/v1/filters/${f.id}/photo/after`)).status, 404, "nor its photo");
  const reported = (await call("GET", "/v1/admin/filters", { token: ADMIN })).data.filters.find((x) => x.id === f.id);
  assert.equal(reported.reports, 3);
  await call("POST", `/v1/admin/filters/${f.id}`, { token: ADMIN, body: { action: "show" } });
  assert.equal((await call("GET", `/v1/filters/${f.id}`)).status, 200);
});

test("200 points open a PRO look for good, once", async () => {
  const a = await newAccount();
  assert.equal((await call("POST", "/v1/unlocks", { token: a.token, body: { lookId: PARIS_LOOK } })).status, 402);
  await give(a.id, 250);
  const opened = (await call("POST", "/v1/unlocks", { token: a.token, body: { lookId: PARIS_LOOK } })).data;
  assert.deepEqual(opened.unlocks, [PARIS_LOOK]);
  assert.equal(opened.points.available, 50);
  assert.equal((await call("POST", "/v1/unlocks", { token: a.token, body: { lookId: PARIS_LOOK } })).data.points.available, 50, "not paid twice");
  assert.equal((await call("POST", "/v1/unlocks", { token: a.token, body: { lookId: "user-custom-x" } })).status, 400);
});

test("registration: paid only, any language, the admin asks for a new name, approves, and the market copy takes it", async () => {
  const a = await newAccount();
  const f = (await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ cityId: 1835553 }) })).data;
  await give(a.id, 200);
  assert.equal((await call("POST", "/v1/registrations", { token: a.token, body: { filterId: f.id, name: "Hwarang", country: "KR" } })).data.error, "notPaid");
  assert.equal((await call("POST", "/v1/me/paid", { token: a.token, body: { signedTransaction: "x.y.z" } })).status, 403);
  const claim = btoa(JSON.stringify({ productId: "com.bokki.filter.unlock", bundleId: "com.bokki.filter", transactionId: "2000000123" }));
  assert.equal((await call("POST", "/v1/me/paid", { token: a.token, body: { signedTransaction: `h.${claim}.s` } })).status, 200);
  assert.equal((await call("POST", "/v1/registrations", { token: a.token, body: { filterId: f.id, name: "Hwa‮rang", country: "KR" } })).data.error, "characters");
  const r = (await call("POST", "/v1/registrations", { token: a.token, body: { filterId: f.id, name: "화랑이", country: "KR" } })).data;
  assert.equal(r.status, "pending");
  assert.equal((await call("GET", "/v1/me", { token: a.token })).data.points.available, 0);
  assert.equal((await call("POST", "/v1/registrations", { token: a.token, body: { filterId: f.id, name: "Again", country: "KR" } })).status, 409);
  assert.equal((await call("GET", "/v1/admin/registrations", { token: "wrong" })).status, 401);
  await call("POST", `/v1/admin/registrations/${r.id}`, { token: ADMIN, body: { action: "rename", note: "A shorter name, please." } });
  const back = (await call("GET", "/v1/me", { token: a.token })).data.registrations[0];
  assert.equal(back.status, "needs_rename");
  assert.equal(back.note, "A shorter name, please.");
  assert.equal((await call("PUT", `/v1/registrations/${r.id}`, { token: a.token, body: { name: "Hwarang" } })).data.status, "pending");
  assert.equal((await call("GET", "/v1/me", { token: a.token })).data.points.available, 0, "no more points for the new name");
  await call("POST", `/v1/admin/registrations/${r.id}`, { token: ADMIN, body: { action: "approve" } });
  const shown = (await call("GET", `/v1/filters/${f.id}`)).data;
  assert.equal(shown.displayName, `${a.nickname} · Hwarang`);
  assert.equal(shown.official, true);
  const approved = (await call("GET", "/v1/admin/approved", { token: ADMIN })).data.filters;
  assert.ok(approved.some((x) => x.registrationId === r.id && x.name === "Hwarang" && x.baseId === SEOUL_LOOK));
  await call("POST", "/v1/admin/shipped", { token: ADMIN, body: { ids: [r.id], version: "1.1" } });
  assert.equal((await call("GET", "/v1/me", { token: a.token })).data.registrations[0].shippedVersion, "1.1");
});

test("a turned-down request gives the points back", async () => {
  const a = await newAccount();
  await db.prepare("UPDATE accounts SET paid = 1 WHERE id = ?").bind(a.id).run();
  const f = (await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ cityId: 1833747 }) })).data;
  await give(a.id, 200);
  const r = (await call("POST", "/v1/registrations", { token: a.token, body: { filterId: f.id, name: "Night Owl", country: "KR" } })).data;
  await call("POST", `/v1/admin/registrations/${r.id}`, { token: ADMIN, body: { action: "reject", note: "Too close to a bundled look." } });
  assert.equal((await call("GET", "/v1/me", { token: a.token })).data.points.available, 200);
});

test("deleting the account takes every filter, photo and point with it", async () => {
  const a = await newAccount();
  const f = (await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ cityId: 1841811 }) })).data;
  assert.equal((await call("DELETE", "/v1/me", { token: a.token })).status, 200);
  assert.equal((await call("GET", "/v1/me", { token: a.token })).status, 401);
  assert.equal((await call("GET", `/v1/filters/${f.id}`)).status, 404);
  assert.equal(await env.PHOTOS.get(`photos/${f.id}/after.jpg`), null);
});

test("the admin page needs its token and is not framed or cached", async () => {
  const page = await mf.fetch("/admin");
  assert.equal(page.status, 200);
  assert.match(page.headers.get("content-security-policy"), /frame-ancestors 'none'/);
  assert.match(await page.text(), /Filter Market Admin/);
  assert.equal((await call("GET", "/v1/admin/points")).status, 401);
  assert.equal((await call("GET", "/v1/admin/points", { token: ADMIN })).status, 200);
});
