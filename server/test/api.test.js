// The Worker end to end: bundled by wrangler as it would be deployed, run in Miniflare with a local D1 and R2. Build output
// and state go to the external volume (AGENTS.md), or a temp folder when it is not mounted.
import { after, before, test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, mkdtempSync, readdirSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { drainMediaDeletes } from "../src/photo.js";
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
    secrets: { ADMIN_TOKEN: ADMIN, IP_SALT: "test", ALLOW_UNVERIFIED_UNLOCK: "1", AVATAR_KEY: btoa(String.fromCharCode(...Array.from({ length: 32 }, (_, i) => i * 7 + 3))) },
  }] });
  await mf.listen();
  env = await mf.getWorker().getEnv();
  db = env.DB;
  for (const file of readdirSync(new URL("../migrations/", import.meta.url)).filter((f) => f.endsWith(".sql")).sort()) {
    const sql = readFileSync(new URL(`../migrations/${file}`, import.meta.url), "utf8").replace(/--[^\n]*/g, "");
    for (const statement of sql.split(";").map((x) => x.trim()).filter(Boolean)) await db.prepare(statement).run();
  }
});

after(async () => {
  await mf?.close();
  if (dir) rmSync(dir, { recursive: true, force: true });
});

let ipCounter = 0;
async function call(method, path, { token, body, form, raw, ip } = {}) {
  const headers = { "cf-connecting-ip": ip ?? `10.0.0.${++ipCounter % 250}` };
  if (token) headers.authorization = `Bearer ${token}`;
  let payload;
  if (form) {
    // Encoded here: the harness would send a FormData body as plain text.
    const encoded = new Response(form);
    headers["content-type"] = encoded.headers.get("content-type");
    payload = new Uint8Array(await encoded.arrayBuffer());
  }
  else if (raw) { payload = raw; headers["content-type"] = "image/jpeg"; }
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

const DAEGU = 1835329, INCHEON = 1843564, PARIS_LOOK = "shotguide-pirate_gold", SEOUL_LOOK = "shotguide-summer_platform";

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
// A BOKKI team account: its looks are free to get, so a test about likes, gets or a recipe's contents reads them without points.
const staff = (id) => db.prepare("UPDATE accounts SET staff = 1 WHERE id = ?").bind(id).run();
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
  await staff(a.id);
  const noTerms = await newAccount({ acceptTerms: false });
  assert.equal((await call("POST", "/v1/filters", { token: noTerms.token, form: uploadForm() })).data.error, "terms");
  assert.equal((await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ baseId: PARIS_LOOK }) })).data.error, "city", "Daegu is not in France");
  const seoulCity = 1835848;
  assert.equal((await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ cityId: 1838524 }) })).data.error, "city", "Busan has a look");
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

test("a market photo is kept in the edge cache, and a hidden filter's photo is refused even when cached", async () => {
  const maker = await newAccount();
  const f = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm() })).data;
  const first = await mf.fetch(`/v1/filters/${f.id}/photo/before`);
  assert.equal(first.status, 200);
  const firstBytes = new Uint8Array(await first.arrayBuffer());
  const second = await mf.fetch(`/v1/filters/${f.id}/photo/before`);
  assert.equal(second.status, 200);
  assert.equal(second.headers.get("x-photo-cache"), "hit", "the second read comes from the cache");
  assert.equal(second.headers.get("content-type"), "image/jpeg");
  assert.deepEqual(new Uint8Array(await second.arrayBuffer()), firstBytes, "the same bytes");
  await env.DB.prepare("UPDATE filters SET hidden = 1 WHERE id = ?").bind(f.id).run();
  assert.equal((await call("GET", `/v1/filters/${f.id}/photo/before`)).status, 404, "hidden: refused before the cache is read");
});

test("the website's link card may read one shown filter from the browser, and nothing else", async () => {
  const maker = await newAccount();
  const f = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm() })).data;
  const read = (path, origin, method = "GET") => mf.fetch(path, { method, headers: { origin, "cf-connecting-ip": "10.9.9.9" } });
  for (const origin of ["https://bokkiyaw.com", "https://www.bokkiyaw.com", "https://preview.bokkiyaw.pages.dev"]) {
    const r = await read(`/v1/filters/${f.id}`, origin);
    assert.equal(r.status, 200);
    assert.equal(r.headers.get("access-control-allow-origin"), origin);
    assert.match(r.headers.get("vary") ?? "", /origin/i);
    assert.equal((await r.json()).id, f.id);
  }
  for (const origin of ["https://evil.example", "https://bokkiyaw.com.evil.example", "http://bokkiyaw.com"]) {
    assert.equal((await read(`/v1/filters/${f.id}`, origin)).headers.get("access-control-allow-origin"), null, origin);
  }
  for (const path of ["/v1/filters?sort=new", `/v1/filters/${f.id}/photo/after`, "/v1/me"]) {
    assert.equal((await read(path, "https://bokkiyaw.com")).headers.get("access-control-allow-origin"), null, path);
  }
  assert.equal((await read(`/v1/filters/${f.id}`, "https://bokkiyaw.com", "DELETE")).headers.get("access-control-allow-origin"), null);
  // A gone filter says so to the card too, so it can show "no longer on the market".
  await env.DB.prepare("UPDATE filters SET hidden = 1 WHERE id = ?").bind(f.id).run();
  const gone = await read(`/v1/filters/${f.id}`, "https://bokkiyaw.com");
  assert.equal(gone.status, 404);
  assert.equal(gone.headers.get("access-control-allow-origin"), "https://bokkiyaw.com");
});

test("likes and downloads pay the maker once each, held a day for a new account, never for their own", async () => {
  const maker = await newAccount();
  await staff(maker.id);
  const f = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm({ cityId: INCHEON }) })).data;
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
  assert.equal((await call("PUT", `/v1/filters/${f.id}/like`, { token: maker.token })).status, 403, "not their own");
  const me = (await call("GET", "/v1/me", { token: maker.token })).data;
  assert.deepEqual(me.points, { available: 20, pending: 10 }, "fan: like + download; the new account's like waits");
  assert.deepEqual(me.history.map((h) => [h.kind, h.points]).sort(), [["like", 10], ["like", 10], ["use", 10]]);
  assert.ok(me.history.every((h) => !("ref" in h)), "the history never says who liked or got the look");
  const listed = (await call("GET", "/v1/filters?sort=popular", { token: fan.token })).data.filters.find((x) => x.id === f.id);
  assert.equal(listed.likes, 2);
  assert.equal(listed.uses, 1);
  assert.equal(listed.liked, true);
});

test("a pair of people pays once, however many looks: a second look, or the same look shared again, earns nothing more", async () => {
  const maker = await newAccount();
  await staff(maker.id);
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
  assert.equal(await points(), 20);
  const second = await share(1835553);
  await touch(second);
  assert.equal(await points(), 20, "a second look of the same maker, same person");
  await call("DELETE", `/v1/filters/${second.id}`, { token: maker.token });
  await touch(await share(1835553));
  assert.equal(await points(), 20, "deleted and shared again");
  const other = await newAccount();
  await age(other.id, 2);
  await call("PUT", `/v1/filters/${first.id}/like`, { token: other.token });
  assert.equal(await points(), 30, "another person still pays");
});

test("points come only from accounts that accepted the terms and are not banned", async () => {
  const maker = await newAccount();
  await staff(maker.id);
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
  assert.deepEqual(opened.data.history.map((h) => [h.kind, h.points, h.look]), [["unlock", -200, PARIS_LOOK], ["test", 200, undefined]],
    "newest first; an opened look names the look");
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

test("a maker earns at most 1000 points (a hundred likes and gets) a day", async () => {
  const maker = await newAccount();
  const f = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm({ cityId: 1843564 }) })).data;
  await db.prepare("INSERT INTO points (account_id, delta, kind, ref, available_at, created_at) VALUES (?, 1000, 'like', 'x', 0, ?)").bind(maker.id, Math.floor(Date.now() / 1000)).run();
  const fan = await newAccount();
  await age(fan.id, 2);
  await call("PUT", `/v1/filters/${f.id}/like`, { token: fan.token });
  assert.equal((await call("GET", "/v1/me", { token: maker.token })).data.points.available, 1000);
});

test("three reports from different people hide a filter until the admin looks", async () => {
  const maker = await newAccount();
  const f = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm({ cityId: 1835235 }) })).data;
  const grown = async () => { const a = await newAccount(); await age(a.id, 2); return a; };
  const reporter = await grown();
  await call("POST", `/v1/filters/${f.id}/report`, { token: reporter.token, body: { reason: "offensive" } });
  await call("POST", `/v1/filters/${f.id}/report`, { token: reporter.token, body: { reason: "offensive" } });
  assert.equal((await call("GET", `/v1/filters/${f.id}`)).status, 200, "one person reporting twice is one report");
  for (let i = 0; i < 2; i++) await call("POST", `/v1/filters/${f.id}/report`, { token: (await grown()).token, body: { reason: "spam" } });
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
  const html = await page.text();
  assert.match(html, /Filter Market Admin/);
  assert.match(html, /Hidden on the market/, "a request's card says when its look is hidden, and how many reports it has");
  assert.equal((await call("GET", "/v1/admin/points")).status, 401);
  assert.equal((await call("GET", "/v1/admin/points", { token: ADMIN })).status, 200);
});

test("reports from brand-new accounts are kept but do not hide a filter", async () => {
  const maker = await newAccount();
  const f = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm({ cityId: 1835329 + 0, baseId: SEOUL_LOOK, recipe: { warmth: 0.05 } }) })).data;
  for (let i = 0; i < 4; i++) await call("POST", `/v1/filters/${f.id}/report`, { token: (await newAccount()).token, body: { reason: "spam" } });
  assert.equal((await call("GET", `/v1/filters/${f.id}`)).status, 200, "four reports from new accounts");
  const row = await db.prepare("SELECT reports FROM filters WHERE id = ?").bind(f.id).first();
  assert.equal(row.reports, 4, "all of them are on record for the admin");
});

test("only a PRO look can be opened with points", async () => {
  const a = await newAccount();
  await give(a.id, 200);
  const free = JSON.parse(readFileSync(new URL("../../Shared/base-looks.json", import.meta.url), "utf8")).looks.find((l) => !l.pro);
  assert.ok(free, "the file knows which looks are free");
  const refused = await call("POST", "/v1/unlocks", { token: a.token, body: { lookId: free.id } });
  assert.equal(refused.status, 400);
  assert.equal(refused.data.error, "free");
  assert.equal((await call("GET", "/v1/me", { token: a.token })).data.points.available, 200, "nothing was taken");
});

test("one purchase opens a few accounts, and a registration checks it still stands", async () => {
  const claim = (id) => `h.${btoa(JSON.stringify({ productId: "com.bokki.filter.unlock", bundleId: "com.bokki.filter", transactionId: id }))}.s`;
  const owners = [];
  for (let i = 0; i < 4; i++) {
    const a = await newAccount();
    owners.push(a);
    const r = await call("POST", "/v1/me/paid", { token: a.token, body: { signedTransaction: claim("2000000777") } });
    assert.equal(r.status, i < 4 - 1 ? 200 : 409, `account ${i + 1}: ${JSON.stringify(r.data)}`);
  }
  assert.equal((await call("GET", "/v1/me", { token: owners[0].token })).data.paid, true);
  assert.equal((await call("GET", "/v1/me", { token: owners[3].token })).data.paid, false, "the fourth was turned away");
});

test("a refunded purchase is found when Apple is asked again", async () => {
  const { checkTransaction } = await import("../src/apple.js");
  const key = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign"]);
  const pem = `-----BEGIN PRIVATE KEY-----\n${btoa(String.fromCharCode(...new Uint8Array(await crypto.subtle.exportKey("pkcs8", key.privateKey))))}\n-----END PRIVATE KEY-----`;
  const config = { ASC_PRIVATE_KEY: pem, ASC_KEY_ID: "K", ASC_ISSUER_ID: "I", BUNDLE_ID: "com.bokki.filter", UNLOCK_PRODUCT_ID: "com.bokki.filter.unlock" };
  const info = (extra) => `h.${btoa(JSON.stringify({ productId: "com.bokki.filter.unlock", bundleId: "com.bokki.filter", ...extra }))}.s`;
  const apple = (extra) => async () => new Response(JSON.stringify({ signedTransactionInfo: info(extra) }), { status: 200 });
  assert.deepEqual(await checkTransaction(config, "42", apple({})), { ok: true, transactionId: "42" });
  assert.deepEqual(await checkTransaction(config, "42", apple({ revocationDate: 1 })), { ok: false, reason: "refunded" });
  assert.equal((await checkTransaction(config, "42", async () => new Response("", { status: 404 }))).reason, "unknown transaction");
  assert.equal((await checkTransaction(config, "42", async () => new Response("", { status: 500 }))).reason, "apple 500");
});

test("the likes, uses and reports of a deleted account leave the counts of other filters", async () => {
  const maker = await newAccount();
  await staff(maker.id);
  const f = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm({ cityId: 1835329, recipe: { warmth: 0.04 } }) })).data;
  const fan = await newAccount();
  await age(fan.id, 2);
  await call("PUT", `/v1/filters/${f.id}/like`, { token: fan.token });
  await call("POST", `/v1/filters/${f.id}/use`, { token: fan.token });
  await call("POST", `/v1/filters/${f.id}/report`, { token: fan.token, body: { reason: "spam" } });
  assert.deepEqual(await db.prepare("SELECT likes, uses, reports FROM filters WHERE id = ?").bind(f.id).first(), { likes: 1, uses: 1, reports: 1 });
  await call("DELETE", "/v1/me", { token: fan.token });
  assert.deepEqual(await db.prepare("SELECT likes, uses, reports FROM filters WHERE id = ?").bind(f.id).first(), { likes: 0, uses: 0, reports: 0 });
});

test("a block holds by account, not by nickname, and hides the maker from the lists", async () => {
  const maker = await newAccount({ nickname: "Maker_One" });
  const f = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm({ cityId: 1835329, recipe: { warmth: 0.06 } }) })).data;
  const viewer = await newAccount();
  assert.equal(f.creator.id, maker.id);
  const ids = async (sort) => (await call("GET", `/v1/filters?sort=${sort}`, { token: viewer.token })).data.filters.map((x) => x.id);
  assert.ok((await ids("new")).includes(f.id));
  assert.equal((await call("PUT", `/v1/blocks/${maker.id}`, { token: viewer.token })).status, 200);
  assert.ok(!(await ids("new")).includes(f.id) && !(await ids("popular")).includes(f.id));
  assert.deepEqual((await call("GET", "/v1/me", { token: viewer.token })).data.blocked, [maker.id]);
  await db.prepare("UPDATE accounts SET nickname_is_default = 1, nickname_changed_at = NULL WHERE id = ?").bind(maker.id).run();
  await call("PUT", "/v1/me", { token: maker.token, body: { nickname: "Maker_Two" } });
  assert.ok(!(await ids("new")).includes(f.id), "still blocked after a new nickname");
  const listed = (await call("GET", "/v1/me", { token: viewer.token })).data.blockedCreators;
  assert.deepEqual(listed, [{ id: maker.id, nickname: "Maker_Two", country: "KR" }], "the list of blocked creators shows the name they have now");
  assert.ok((await call("GET", "/v1/filters?sort=new")).data.filters.some((x) => x.id === f.id), "everyone else still sees it");
  assert.equal((await call("PUT", `/v1/blocks/${viewer.id}`, { token: viewer.token })).status, 400, "not yourself");
  assert.equal((await call("DELETE", `/v1/blocks/${maker.id}`, { token: viewer.token })).status, 200);
  assert.ok((await ids("new")).includes(f.id));
  const after = (await call("GET", "/v1/me", { token: viewer.token })).data;
  assert.deepEqual([after.blocked, after.blockedCreators], [[], []], "unblocked: gone from the list");
  assert.equal((await call("DELETE", `/v1/blocks/${maker.id}`, { token: viewer.token })).status, 200, "unblocking twice is fine");
  const page = (await call("GET", `/v1/creators/${maker.id}`)).data;
  assert.equal(page.creator.nickname, "Maker_Two");
  assert.ok(page.filters.some((x) => x.id === f.id));
});

test("you cannot like your own look, and a new look can climb past an old one", async () => {
  const maker = await newAccount();
  const old = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm({ cityId: 1835329, recipe: { warmth: 0.07 } }) })).data;
  const fresh = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm({ cityId: 1835553, recipe: { warmth: 0.07 } }) })).data;
  assert.equal((await call("PUT", `/v1/filters/${old.id}/like`, { token: maker.token })).status, 403);
  // The old one has more in all, but long ago; the fresh one has fewer, all this week.
  await db.prepare("UPDATE filters SET likes = 6, score = 6 WHERE id = ?").bind(old.id).run();
  const longAgo = Math.floor(Date.now() / 1000) - 30 * 86400;
  for (let i = 0; i < 6; i++) await db.prepare("INSERT INTO likes (filter_id, account_id, created_at) VALUES (?, ?, ?)").bind(old.id, `old${i}`, longAgo).run().catch(() => {});
  const fans = [];
  for (let i = 0; i < 3; i++) { const a = await newAccount(); fans.push(a); await call("PUT", `/v1/filters/${fresh.id}/like`, { token: a.token }); }
  const order = (await call("GET", "/v1/filters?sort=popular")).data.filters.map((x) => x.id);
  assert.ok(order.indexOf(fresh.id) < order.indexOf(old.id), "3 this week beat 6 long ago");
  // The like set the fresh look's kept score at once: 3 so far and the same 3 this week, three times over.
  assert.equal((await db.prepare("SELECT score FROM filters WHERE id = ?").bind(fresh.id).first()).score, 3 + 3 * 3);
});

test("an approved request outlives the filter and the account; a filter's detail says what needs a fast phone", async () => {
  const a = await newAccount({ nickname: "Gone_Soon" });
  await db.prepare("UPDATE accounts SET paid = 1, paid_transaction = '2000000999' WHERE id = ?").bind(a.id).run();
  const f = (await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ cityId: 1835553, recipe: { warmth: 0.03, hueSteps: 4, hueStepMask: 5 } }) })).data;
  assert.equal(f.advanced, true, "colour steps");
  assert.equal((await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ cityId: 1833747, recipe: { warmth: 0.03 } }) })).data.advanced, false);
  await give(a.id, 200);
  const r = (await call("POST", "/v1/registrations", { token: a.token, body: { filterId: f.id, name: "Seoul", country: "KR" } })).data;
  const listed = (await call("GET", "/v1/admin/registrations", { token: ADMIN })).data.registrations.find((x) => x.id === r.id);
  assert.match(listed.duplicate, /already has a look/, "a name the app has");
  assert.equal(listed.recipe.hueSteps, 4);
  await call("POST", `/v1/admin/registrations/${r.id}`, { token: ADMIN, body: { action: "approve" } });
  await call("DELETE", `/v1/filters/${f.id}`, { token: a.token });
  let approved = (await call("GET", "/v1/admin/approved", { token: ADMIN })).data.filters.find((x) => x.registrationId === r.id);
  assert.ok(approved, "the filter is gone, the approved request is not");
  assert.equal(approved.recipe.hueSteps, 4);
  assert.equal(approved.creator, "Gone_Soon");
  await call("DELETE", "/v1/me", { token: a.token });
  approved = (await call("GET", "/v1/admin/approved", { token: ADMIN })).data.filters.find((x) => x.registrationId === r.id);
  assert.ok(approved && approved.creator === null, "kept after the account is deleted, without the nickname");
});

test("light effects travel with a look, inside their bounds", async () => {
  const a = await newAccount();
  await staff(a.id);
  const made = await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ cityId: 1835329, recipe: { light: { streak: { angleDegrees: 400, length: 9, intensity: 0.5 }, star: { points: 7, angleDegrees: 10, length: 0.3, intensity: 0 } } } }) });
  assert.equal(made.status, 201, JSON.stringify(made.data));
  const detail = (await call("GET", `/v1/filters/${made.data.id}`)).data;
  assert.deepEqual(detail.recipe.light, { streak: { angleDegrees: 360, length: 1.5, intensity: 0.5, tint: 0, hue: 0 } }, "clamped; a star with no brightness is not kept");
});

test("a look by the BOKKI team is free to get; anyone else's costs 200 points once, and its maker gets 100", async () => {
  const staff = await newAccount();
  await db.prepare("UPDATE accounts SET staff = 1 WHERE id = ?").bind(staff.id).run();
  const maker = await newAccount();
  const buyer = await newAccount();
  const ours = (await call("POST", "/v1/filters", { token: staff.token, form: uploadForm({ cityId: DAEGU }) })).data;
  const theirs = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm({ cityId: INCHEON }) })).data;
  assert.equal(ours.price, 0);
  assert.equal(theirs.price, 200);
  const listed = (await call("GET", "/v1/filters?sort=new", { token: buyer.token })).data.filters;
  assert.equal(listed.find((f) => f.id === theirs.id).owned, false);
  assert.equal((await call("GET", `/v1/filters/${theirs.id}`)).data.owned, false);
  assert.equal((await call("GET", `/v1/filters/${theirs.id}`)).data.recipe, undefined, "a priced recipe only comes through Get");
  assert.ok((await call("GET", `/v1/filters/${ours.id}`)).data.recipe);

  assert.equal((await call("POST", `/v1/filters/${ours.id}/use`, { token: buyer.token })).status, 200, "free with no points");
  const poor = await call("POST", `/v1/filters/${theirs.id}/use`, { token: buyer.token });
  assert.equal(poor.status, 402);
  assert.equal((await db.prepare("SELECT COUNT(*) AS n FROM uses WHERE filter_id = ? AND account_id = ?").bind(theirs.id, buyer.id).first()).n, 0);

  await give(buyer.id, 250);
  const got = await call("POST", `/v1/filters/${theirs.id}/use`, { token: buyer.token });
  assert.equal(got.status, 200, JSON.stringify(got.data));
  assert.ok(got.data.recipe);
  assert.equal((await call("POST", `/v1/filters/${theirs.id}/use`, { token: buyer.token })).status, 200, "a second Get is free");
  const buyerMe = (await call("GET", "/v1/me", { token: buyer.token })).data;
  assert.equal(buyerMe.points.available, 50, "paid once");
  assert.deepEqual(buyerMe.history.filter((h) => h.kind === "purchase").map((h) => [h.points, h.name]), [[-200, "Incheon"]]);
  const makerMe = (await call("GET", "/v1/me", { token: maker.token })).data;
  assert.equal(makerMe.points.available, 100);
  assert.equal(makerMe.history[0].kind, "sale");
  const detail = await call("GET", "/v1/filters/" + theirs.id, { token: buyer.token });
  assert.equal(detail.data.owned, true);
  assert.equal(detail.data.recipe, undefined);
  assert.equal((await call("GET", "/v1/filters?sort=new", { token: buyer.token })).data.filters.find((f) => f.id === theirs.id).owned, true);
  assert.equal((await call("POST", `/v1/filters/${theirs.id}/use`, { token: maker.token })).status, 200, "the maker's own look is free");
});

test("two registrations of one filter at once: one request, 200 points taken once", async () => {
  const a = await newAccount();
  await db.prepare("UPDATE accounts SET paid = 1 WHERE id = ?").bind(a.id).run();
  const f = (await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ cityId: INCHEON, recipe: { warmth: 0.02 } }) })).data;
  await give(a.id, 1000);
  const sent = await Promise.all([0, 1, 2].map((i) => call("POST", "/v1/registrations", { token: a.token, body: { filterId: f.id, name: `Twin Name ${"abc"[i]}`, country: "KR" } })));
  assert.equal(sent.filter((r) => r.status === 201).length, 1, JSON.stringify(sent.map((r) => r.data)));
  assert.ok(sent.filter((r) => r.status !== 201).every((r) => r.status === 409 && r.data.error === "alreadyRequested"));
  assert.equal((await db.prepare("SELECT COUNT(*) AS n FROM registrations WHERE filter_id = ?").bind(f.id).first()).n, 1);
  assert.equal((await call("GET", "/v1/me", { token: a.token })).data.points.available, 800, "only one debit stays");
  // The index itself: a second open request cannot be written however it gets there.
  await assert.rejects(db.prepare(
    "INSERT INTO registrations (id, account_id, filter_id, name, country, status, created_at, updated_at) VALUES ('x1', ?, ?, 'X', 'KR', 'needs_rename', 0, 0)",
  ).bind(a.id, f.id).run());
  // Turned down, the filter can be sent again.
  const r = sent.find((x) => x.status === 201).data;
  await call("POST", `/v1/admin/registrations/${r.id}`, { token: ADMIN, body: { action: "reject" } });
  assert.equal((await call("POST", "/v1/registrations", { token: a.token, body: { filterId: f.id, name: "Second Try", country: "KR" } })).status, 201);
});

test("an upload whose meta is not an object, or that is too large, is refused before anything is written", async () => {
  const a = await newAccount();
  for (const meta of ["null", "[]", "3", "\"text\""]) {
    const form = uploadForm();
    form.set("meta", meta);
    const r = await call("POST", "/v1/filters", { token: a.token, form });
    assert.equal(r.status, 400, `${meta}: ${JSON.stringify(r.data)}`);
    assert.equal(r.data.error, "badRequest");
  }
  const big = uploadForm({ after: new Uint8Array(1_400_000) });
  const r = await call("POST", "/v1/filters", { token: a.token, form: big });
  assert.equal(r.status, 413, JSON.stringify(r.data));
  assert.equal((await db.prepare("SELECT COUNT(*) AS n FROM filters WHERE account_id = ?").bind(a.id).first()).n, 0);
  const json = await call("PUT", "/v1/me", { token: a.token, body: { nickname: "x".repeat(20_000) } });
  assert.equal(json.status, 413);
});

test("one purchase confirmed on four accounts at once opens three at most", async () => {
  const claim = `h.${btoa(JSON.stringify({ productId: "com.bokki.filter.unlock", bundleId: "com.bokki.filter", transactionId: "2000000888" }))}.s`;
  const owners = [];
  for (let i = 0; i < 4; i++) owners.push(await newAccount());
  const results = await Promise.all(owners.map((a) => call("POST", "/v1/me/paid", { token: a.token, body: { signedTransaction: claim } })));
  assert.ok(results.filter((r) => r.status === 200).length <= 3, JSON.stringify(results.map((r) => r.status)));
  assert.ok(results.every((r) => r.status === 200 || (r.status === 409 && r.data.error === "purchaseUsed")));
  assert.equal((await db.prepare("SELECT COUNT(*) AS n FROM accounts WHERE paid_transaction = ?").bind("2000000888").first()).n,
    results.filter((r) => r.status === 200).length);
  assert.ok((await db.prepare("SELECT COUNT(*) AS n FROM accounts WHERE paid_transaction = ?").bind("2000000888").first()).n <= 3);
  // The same account confirming again still works.
  const first = owners[results.findIndex((r) => r.status === 200)];
  assert.equal((await call("POST", "/v1/me/paid", { token: first.token, body: { signedTransaction: claim } })).status, 200);
});

// MARK: Profile photos

const bytesOf = async (response) => new Uint8Array(await response.arrayBuffer());

test("a profile photo is stored encrypted, served back as the same JPEG, and shown next to the maker", async () => {
  const a = await newAccount();
  await staff(a.id);
  const photo = jpeg(512, 512);
  const set = await call("PUT", "/v1/me/avatar", { token: a.token, raw: photo });
  assert.equal(set.status, 200, JSON.stringify(set.data));
  assert.match(set.data.avatar, new RegExp(`^/v1/creators/${a.id}/avatar\\?v=\\d+$`));
  assert.equal(set.data.avatarHidden, false);
  // What R2 holds is not the photo: no JPEG start, and longer by the IV and the tag.
  const stored = await bytesOf(await env.PHOTOS.get(`avatars/${a.id}.bin`));
  assert.notDeepEqual(stored.slice(0, 2), new Uint8Array([0xff, 0xd8]));
  assert.equal(stored.length, photo.length + 12 + 16);
  const served = await mf.fetch(set.data.avatar);
  assert.equal(served.status, 200);
  assert.equal(served.headers.get("content-type"), "image/jpeg");
  assert.match(served.headers.get("cache-control"), /^private/);
  assert.deepEqual(await bytesOf(served), photo);
  // On the market: lists, one look, the maker's page.
  const made = await call("POST", "/v1/filters", { token: a.token, form: uploadForm() });
  assert.equal(made.data.creator.avatar, set.data.avatar);
  const list = await call("GET", "/v1/filters?sort=new");
  assert.equal(list.data.filters.find((f) => f.id === made.data.id).creator.avatar, set.data.avatar);
  assert.equal((await call("GET", `/v1/filters/${made.data.id}`)).data.creator.avatar, set.data.avatar);
  assert.equal((await call("GET", `/v1/creators/${a.id}`)).data.creator.avatar, set.data.avatar);
  // A new photo is a new address.
  const again = await call("PUT", "/v1/me/avatar", { token: a.token, raw: jpeg(400, 400) });
  assert.notEqual(again.data.avatar, set.data.avatar);
  assert.deepEqual(await bytesOf(await mf.fetch(again.data.avatar)), jpeg(400, 400));
});

test("profile photos: clean, small JPEGs only, from someone who accepted the terms", async () => {
  const noTerms = await newAccount({ acceptTerms: false });
  assert.equal((await call("PUT", "/v1/me/avatar", { token: noTerms.token, raw: jpeg(512, 512) })).data.error, "terms");
  const a = await newAccount();
  assert.equal((await call("PUT", "/v1/me/avatar", { token: a.token, raw: jpeg(512, 512, { exif: true }) })).data.error, "photo");
  assert.equal((await call("PUT", "/v1/me/avatar", { token: a.token, raw: jpeg(1080, 1080) })).data.error, "photo");
  assert.equal((await call("PUT", "/v1/me/avatar", { token: a.token, raw: new Uint8Array([1, 2, 3, 4, 5]) })).data.error, "photo");
  assert.equal((await call("PUT", "/v1/me/avatar", { token: a.token, raw: new Uint8Array(400 * 1024) })).status, 413);
  assert.equal((await call("PUT", "/v1/me/avatar", { raw: jpeg(512, 512) })).status, 401);
  await db.prepare("UPDATE accounts SET banned = 1 WHERE id = ?").bind(a.id).run();
  assert.equal((await call("PUT", "/v1/me/avatar", { token: a.token, raw: jpeg(512, 512) })).data.error, "banned");
  assert.equal((await call("GET", "/v1/me", { token: a.token })).data.avatar, null);
});

test("one person's sealed photo can't be passed off as another's", async () => {
  const a = await newAccount();
  const b = await newAccount();
  await call("PUT", "/v1/me/avatar", { token: a.token, raw: jpeg(300, 300) });
  const bSet = await call("PUT", "/v1/me/avatar", { token: b.token, raw: jpeg(200, 200) });
  await env.PHOTOS.put(`avatars/${b.id}.bin`, await bytesOf(await env.PHOTOS.get(`avatars/${a.id}.bin`)));
  assert.equal((await mf.fetch(bSet.data.avatar)).status, 404);
});

test("three reports from settled accounts hide a profile photo from everyone but its owner; a new photo starts shown", async () => {
  const owner = await newAccount();
  const set = await call("PUT", "/v1/me/avatar", { token: owner.token, raw: jpeg(512, 512) });
  assert.equal((await call("POST", `/v1/creators/${owner.id}/avatar/report`, { token: owner.token, body: { reason: "spam" } })).data.error, "self");
  const fresh = await newAccount();
  await call("POST", `/v1/creators/${owner.id}/avatar/report`, { token: fresh.token, body: { reason: "sexual" } });
  for (let i = 0; i < 3; i++) {
    const r = await newAccount();
    await age(r.id, 2);
    assert.equal((await call("POST", `/v1/creators/${owner.id}/avatar/report`, { token: r.token, body: { reason: "offensive" } })).status, 200);
  }
  assert.equal((await mf.fetch(set.data.avatar)).status, 404);
  const ownView = await mf.fetch(set.data.avatar, { headers: { authorization: `Bearer ${owner.token}` } });
  assert.equal(ownView.status, 200);
  assert.equal(ownView.headers.get("cache-control"), "no-store");
  const me = await call("GET", "/v1/me", { token: owner.token });
  assert.equal(me.data.avatar, set.data.avatar);
  assert.equal(me.data.avatarHidden, true);
  assert.equal((await call("GET", `/v1/creators/${owner.id}`)).data.creator.avatar, null);
  // The admin sees it with its reports, and decides.
  const listed = await call("GET", "/v1/admin/avatars", { token: ADMIN });
  const row = listed.data.avatars.find((x) => x.id === owner.id);
  assert.equal(row.reports, 4);
  assert.equal(row.hidden, true);
  assert.equal((await mf.fetch(`/v1/admin/avatars/${owner.id}`, { headers: { authorization: `Bearer ${ADMIN}` } })).status, 200);
  assert.equal((await call("POST", `/v1/admin/avatars/${owner.id}`, { token: ADMIN, body: { action: "show" } })).status, 200);
  assert.equal((await mf.fetch(set.data.avatar)).status, 200);
  assert.equal((await call("POST", `/v1/admin/avatars/${owner.id}`, { token: ADMIN, body: { action: "hide" } })).status, 200);
  assert.equal((await mf.fetch(set.data.avatar)).status, 404);
  const replaced = await call("PUT", "/v1/me/avatar", { token: owner.token, raw: jpeg(256, 256) });
  assert.equal(replaced.data.avatarHidden, false);
  assert.equal((await mf.fetch(replaced.data.avatar)).status, 200);
  assert.equal((await call("POST", `/v1/admin/avatars/${owner.id}`, { token: ADMIN, body: { action: "remove" } })).status, 200);
  assert.equal((await call("GET", "/v1/me", { token: owner.token })).data.avatar, null);
  assert.equal(await env.PHOTOS.get(`avatars/${owner.id}.bin`), null);
  assert.equal((await call("GET", "/v1/admin/avatars", { token: "b".repeat(40) })).status, 401);
});

test("removing the photo, or the whole account, takes the stored photo away", async () => {
  const a = await newAccount();
  const set = await call("PUT", "/v1/me/avatar", { token: a.token, raw: jpeg(512, 512) });
  const removed = await call("DELETE", "/v1/me/avatar", { token: a.token });
  assert.equal(removed.data.avatar, null);
  assert.equal((await mf.fetch(set.data.avatar)).status, 404);
  assert.equal(await env.PHOTOS.get(`avatars/${a.id}.bin`), null);
  const b = await newAccount();
  await call("PUT", "/v1/me/avatar", { token: b.token, raw: jpeg(512, 512) });
  assert.notEqual(await env.PHOTOS.get(`avatars/${b.id}.bin`), null);
  assert.equal((await call("DELETE", "/v1/me", { token: b.token })).status, 200);
  assert.equal(await env.PHOTOS.get(`avatars/${b.id}.bin`), null);
});

// MARK: Review fixes (2026-11-28)

const grownAccount = async () => { const a = await newAccount(); await age(a.id, 2); return a; };

test("after the admin shows a reported look or photo again, one more report does not hide it", async () => {
  const maker = await newAccount();
  const f = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm({ cityId: 1835235, recipe: { warmth: 0.011 } }) })).data;
  for (let i = 0; i < 3; i++) await call("POST", `/v1/filters/${f.id}/report`, { token: (await grownAccount()).token, body: { reason: "spam" } });
  assert.equal((await call("GET", `/v1/filters/${f.id}`)).status, 404, "hidden by three reports");
  await call("POST", `/v1/admin/filters/${f.id}`, { token: ADMIN, body: { action: "show" } });
  assert.equal((await db.prepare("SELECT reports FROM filters WHERE id = ?").bind(f.id).first()).reports, 0, "the reviewed reports are done with");
  await call("POST", `/v1/filters/${f.id}/report`, { token: (await grownAccount()).token, body: { reason: "spam" } });
  assert.equal((await call("GET", `/v1/filters/${f.id}`)).status, 200, "one new report is not three");

  const owner = await newAccount();
  const set = await call("PUT", "/v1/me/avatar", { token: owner.token, raw: jpeg(512, 512) });
  for (let i = 0; i < 3; i++) await call("POST", `/v1/creators/${owner.id}/avatar/report`, { token: (await grownAccount()).token, body: { reason: "offensive" } });
  assert.equal((await mf.fetch(set.data.avatar)).status, 404);
  await call("POST", `/v1/admin/avatars/${owner.id}`, { token: ADMIN, body: { action: "show" } });
  await call("POST", `/v1/creators/${owner.id}/avatar/report`, { token: (await grownAccount()).token, body: { reason: "offensive" } });
  assert.equal((await mf.fetch(set.data.avatar)).status, 200, "the photo stays shown");
});

test("a hidden look can't be registered or approved, and the admin's list says it is hidden", async () => {
  const a = await newAccount();
  await db.prepare("UPDATE accounts SET paid = 1, paid_transaction = '2000000555' WHERE id = ?").bind(a.id).run();
  await give(a.id, 400);
  const hiddenLook = (await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ cityId: 1835553, recipe: { warmth: 0.012 } }) })).data;
  await db.prepare("UPDATE filters SET hidden = 1 WHERE id = ?").bind(hiddenLook.id).run();
  const refused = await call("POST", "/v1/registrations", { token: a.token, body: { filterId: hiddenLook.id, name: "Quiet Hill", country: "KR" } });
  assert.equal(refused.status, 409);
  assert.equal(refused.data.error, "hidden");
  assert.equal((await call("GET", "/v1/me", { token: a.token })).data.points.available, 400, "nothing taken");

  const later = (await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ cityId: 1833747, recipe: { warmth: 0.012 } }) })).data;
  const r = (await call("POST", "/v1/registrations", { token: a.token, body: { filterId: later.id, name: "Soft Harbor", country: "KR" } })).data;
  // Reported into hiding while the request waits.
  for (let i = 0; i < 3; i++) await call("POST", `/v1/filters/${later.id}/report`, { token: (await grownAccount()).token, body: { reason: "spam" } });
  const listed = (await call("GET", "/v1/admin/registrations", { token: ADMIN })).data.registrations.find((x) => x.id === r.id);
  assert.equal(listed.hidden, true);
  assert.equal(listed.reports, 3);
  const approve = await call("POST", `/v1/admin/registrations/${r.id}`, { token: ADMIN, body: { action: "approve" } });
  assert.equal(approve.status, 409);
  assert.equal(approve.data.error, "hidden");
  assert.equal((await db.prepare("SELECT status FROM registrations WHERE id = ?").bind(r.id).first()).status, "pending");
  await call("POST", `/v1/admin/filters/${later.id}`, { token: ADMIN, body: { action: "show" } });
  assert.equal((await call("POST", `/v1/admin/registrations/${r.id}`, { token: ADMIN, body: { action: "approve" } })).status, 200, "shown again, it can be approved");
});

test("registering a look as it is deleted takes no points without a request, and a waiting request whose look is gone can't be approved", async () => {
  const a = await newAccount();
  await db.prepare("UPDATE accounts SET paid = 1, paid_transaction = '2000000777' WHERE id = ?").bind(a.id).run();
  await give(a.id, 400);
  // Whichever gets there first (the property tests walk every order): the points are taken only with a request that is there.
  for (const cityId of [INCHEON, 1835553, 1833747]) {
    const f = (await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ cityId, recipe: { warmth: 0.017 } }) })).data;
    const [asked, gone] = await Promise.all([
      call("POST", "/v1/registrations", { token: a.token, body: { filterId: f.id, name: "Passing By", country: "KR" } }),
      call("DELETE", `/v1/filters/${f.id}`, { token: a.token }),
    ]);
    assert.equal(gone.status, 200);
    assert.ok(asked.status === 201 || (asked.status === 404 && asked.data.error === "notFound"), JSON.stringify(asked));
    assert.equal((await db.prepare("SELECT COUNT(*) AS n FROM registrations WHERE filter_id = ?").bind(f.id).first()).n, 0, "no request for a look that is gone");
    assert.equal((await db.prepare("SELECT COALESCE(SUM(delta), 0) AS n FROM points WHERE account_id = ?").bind(a.id).first()).n, 400, "nothing stays taken");
  }
  // A request left waiting by the old race (its look gone, its points taken): not approved, and turning it down pays back.
  await db.batch([
    db.prepare("INSERT INTO points (account_id, delta, kind, ref, available_at, created_at) VALUES (?, -200, 'registration', 'orphan0000000000000000aa', 0, 0)").bind(a.id),
    db.prepare("INSERT INTO registrations (id, account_id, filter_id, name, country, status, created_at, updated_at) VALUES ('orphan0000000000000000aa', ?, 'ffffffffffffffffffffffff', 'Left Behind', 'KR', 'pending', 0, 0)").bind(a.id),
  ]);
  const approve = await call("POST", "/v1/admin/registrations/orphan0000000000000000aa", { token: ADMIN, body: { action: "approve" } });
  assert.equal(approve.status, 409);
  assert.equal(approve.data.error, "lookGone");
  assert.equal((await db.prepare("SELECT status FROM registrations WHERE id = 'orphan0000000000000000aa'").first()).status, "pending");
  assert.equal((await call("POST", "/v1/admin/registrations/orphan0000000000000000aa", { token: ADMIN, body: { action: "reject" } })).status, 200);
  assert.equal((await call("GET", "/v1/me", { token: a.token })).data.points.available, 400, "the points came back");
});

test("wrong or taken sign-ups from one place don't use up its accounts for the day", async () => {
  const ip = "192.0.2.77";
  await newAccount({ nickname: "Taken_Name" });
  for (let i = 0; i < 6; i++) {
    assert.equal((await call("POST", "/v1/accounts", { body: { country: "ZZ" }, ip })).status, 400);
    assert.equal((await call("POST", "/v1/accounts", { body: { nickname: "sh1thead" }, ip })).status, 400);
    assert.equal((await call("POST", "/v1/accounts", { body: { nickname: "taken_name" }, ip })).status, 409);
  }
  const made = await call("POST", "/v1/accounts", { body: { country: "KR" }, ip });
  assert.equal(made.status, 201, JSON.stringify(made.data));
  for (let i = 0; i < 4; i++) assert.equal((await call("POST", "/v1/accounts", { body: {}, ip })).status, 201);
  assert.equal((await call("POST", "/v1/accounts", { body: {}, ip })).status, 429, "five made: the sixth is still turned away");
});

test("a look or photo someone reported stays gone for them after a reload, and only for them", async () => {
  const maker = await newAccount();
  await call("PUT", "/v1/me/avatar", { token: maker.token, raw: jpeg(512, 512) });
  const f = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm({ cityId: 1835329, recipe: { warmth: 0.013 } }) })).data;
  const g = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm({ cityId: 1835553, recipe: { warmth: 0.013 } }) })).data;
  const reporter = await newAccount();
  await call("POST", `/v1/filters/${f.id}/report`, { token: reporter.token, body: { reason: "spam" } });
  await call("POST", `/v1/creators/${maker.id}/avatar/report`, { token: reporter.token, body: { reason: "offensive" } });
  for (const sort of ["new", "popular"]) {
    const mine = (await call("GET", `/v1/filters?sort=${sort}`, { token: reporter.token })).data.filters;
    assert.ok(!mine.some((x) => x.id === f.id), `${sort}: the reported look is left out`);
    const other = mine.find((x) => x.id === g.id);
    assert.ok(other, `${sort}: the maker's other look is still there`);
    assert.equal(other.creator.avatar, null, "without the reported photo");
  }
  const page = (await call("GET", `/v1/creators/${maker.id}`, { token: reporter.token })).data;
  assert.ok(!page.filters.some((x) => x.id === f.id) && page.filters.some((x) => x.id === g.id));
  assert.equal(page.creator.avatar, null);
  const everyone = (await call("GET", "/v1/filters?sort=new")).data.filters.find((x) => x.id === f.id);
  assert.ok(everyone && everyone.creator.avatar, "everyone else still sees the look and the photo");
});

test("a deleted account's id is gone from other people's points, which stay once each", async () => {
  const maker = await newAccount();
  const look = (await call("POST", "/v1/filters", { token: maker.token, form: uploadForm({ cityId: INCHEON, recipe: { warmth: 0.014 } }) })).data;
  const fan = await grownAccount();
  await give(fan.id, 200);
  await call("PUT", `/v1/filters/${look.id}/like`, { token: fan.token });
  assert.equal((await call("POST", `/v1/filters/${look.id}/use`, { token: fan.token })).status, 200);
  // The fan's own look, got by a buyer: the buyer's purchase names the fan's filter.
  const fanLook = (await call("POST", "/v1/filters", { token: fan.token, form: uploadForm({ cityId: DAEGU, recipe: { warmth: 0.014 } }) })).data;
  const buyer = await newAccount();
  await give(buyer.id, 200);
  assert.equal((await call("POST", `/v1/filters/${fanLook.id}/use`, { token: buyer.token })).status, 200);
  const before = await db.prepare("SELECT COUNT(*) AS n FROM points WHERE ref LIKE ?").bind(`%${fan.id}%`).first();
  assert.ok(before.n >= 3, "like, sale and purchase all name the fan");
  assert.equal((await call("DELETE", "/v1/me", { token: fan.token })).status, 200);
  assert.equal((await db.prepare("SELECT COUNT(*) AS n FROM points WHERE ref LIKE ?").bind(`%${fan.id}%`).first()).n, 0);
  assert.equal((await db.prepare("SELECT COUNT(*) AS n FROM points WHERE ref LIKE ?").bind(`%${fanLook.id}%`).first()).n, 0, "nor the fan's filter");
  const makerMe = (await call("GET", "/v1/me", { token: maker.token })).data;
  assert.equal(makerMe.points.available + makerMe.points.pending, 110, "the maker keeps the like and the sale");
  assert.equal(makerMe.history.find((h) => h.kind === "sale").name, "Incheon", "a sale still names the look");
  const refs = (await db.prepare("SELECT ref FROM points WHERE account_id IN (?, ?)").bind(maker.id, buyer.id).all()).results.map((r) => r.ref);
  assert.equal(new Set(refs).size, refs.length);
  assert.ok(refs.filter((x) => x.includes("deleted-")).length >= 3);
  assert.equal((await call("GET", "/v1/me", { token: buyer.token })).data.points.available, 0, "the buyer's spend stays");
});

test("an App Store that can't be reached is a busy answer, not a server error", async () => {
  const { checkTransaction } = await import("../src/apple.js");
  const key = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign"]);
  const pem = `-----BEGIN PRIVATE KEY-----\n${btoa(String.fromCharCode(...new Uint8Array(await crypto.subtle.exportKey("pkcs8", key.privateKey))))}\n-----END PRIVATE KEY-----`;
  const config = { ASC_PRIVATE_KEY: pem, ASC_KEY_ID: "K", ASC_ISSUER_ID: "I", BUNDLE_ID: "com.bokki.filter", UNLOCK_PRODUCT_ID: "com.bokki.filter.unlock" };
  assert.deepEqual(await checkTransaction(config, "42", async () => { throw new TypeError("fetch failed"); }), { ok: false, reason: "network" });
  assert.deepEqual(await checkTransaction(config, "42", async () => new Response("not json", { status: 200 })), { ok: false, reason: "network" });
});

test("every photo has a copy in the backup bucket, deleted with it, and served from it when the main bucket lost it", async () => {
  const a = await newAccount();
  await staff(a.id);
  const shared = await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ cityId: DAEGU }) });
  assert.equal(shared.status, 201, JSON.stringify(shared.data));
  const f = shared.data;
  for (const which of ["after", "before"]) {
    assert.deepEqual(await bytesOf(await env.PHOTOS_BACKUP.get(`photos/${f.id}/${which}.jpg`)), await bytesOf(await env.PHOTOS.get(`photos/${f.id}/${which}.jpg`)));
  }
  // The main bucket lost the photo: the backup's copy is served.
  await env.PHOTOS.delete(`photos/${f.id}/after.jpg`);
  const served = await mf.fetch(`/v1/filters/${f.id}/photo/after`);
  assert.equal(served.status, 200);
  assert.deepEqual(new Uint8Array(await served.arrayBuffer()), jpeg());
  // A profile photo too; and removing it removes the copy.
  assert.equal((await call("PUT", "/v1/me/avatar", { token: a.token, raw: jpeg(512, 512) })).status, 200);
  assert.notEqual(await env.PHOTOS_BACKUP.get(`avatars/${a.id}.bin`), null);
  assert.equal((await call("DELETE", "/v1/me/avatar", { token: a.token })).status, 200);
  assert.equal(await env.PHOTOS_BACKUP.get(`avatars/${a.id}.bin`), null);
  // Deleting the look deletes both copies: the backup never keeps what a person removed.
  assert.equal((await call("DELETE", `/v1/filters/${f.id}`, { token: a.token })).status, 200);
  for (const which of ["after", "before"]) assert.equal(await env.PHOTOS_BACKUP.get(`photos/${f.id}/${which}.jpg`), null);
});

test("deleting the account deletes the backup's copies too", async () => {
  const a = await newAccount();
  await staff(a.id);
  const shared = await call("POST", "/v1/filters", { token: a.token, form: uploadForm({ cityId: DAEGU }) });
  assert.equal(shared.status, 201, JSON.stringify(shared.data));
  const f = shared.data;
  assert.equal((await call("PUT", "/v1/me/avatar", { token: a.token, raw: jpeg(512, 512) })).status, 200);
  assert.equal((await call("DELETE", "/v1/me", { token: a.token })).status, 200);
  assert.equal(await env.PHOTOS_BACKUP.get(`photos/${f.id}/after.jpg`), null);
  assert.equal(await env.PHOTOS_BACKUP.get(`avatars/${a.id}.bin`), null);
});

test("out-of-range cursors end instead of repeating the final page", async () => {
  assert.deepEqual((await call("GET", "/v1/filters?cursor=2020")).data, { filters: [], next: null });
});

test("failed media deletes do not block other objects and only failures retry", async () => {
  const keys = ["photos/test/after.jpg", "photos/test/before.jpg", "avatars/test.bin"];
  for (const key of keys) await db.prepare("INSERT INTO pending_media_deletes (object_key,batch_id) VALUES (?, 'retry')").bind(key).run();
  const seen = [];
  const store = { DB: db, PHOTOS: { async delete(key) {
    seen.push(key);
    if (seen.length === 1) throw new Error("temporary");
  } } };
  await drainMediaDeletes(store, "retry");
  assert.deepEqual(new Set(seen), new Set(keys));
  await drainMediaDeletes(store);
  assert.equal(seen.length, 4);
  assert.equal(seen[3], seen[0]);
  assert.equal((await db.prepare("SELECT count(*) AS n FROM pending_media_deletes").first()).n, 0);
});
