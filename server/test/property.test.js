// Seeded property tests of the market's rules (docs/community.md). The Worker runs in this process against a D1 made of
// node:sqlite with the real migrations, and an R2 made of a Map. A small scheduler releases one D1 statement at a time, the
// way D1 does, and picks which waiting request goes next from the case's seed, so requests sent "at once" interleave
// statement by statement and a failing case replays the same way.
//
// Every failure prints its seed, its case and the steps that led to it. Rerun one case with
//   PROPERTY_SEED=<seed> PROPERTY_CASE=<case> node --test --test-name-pattern="<property>" test/property.test.js
// and try new inputs with another PROPERTY_SEED (or more cases with PROPERTY_SCALE=10).
import { test } from "node:test";
import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import { AsyncLocalStorage } from "node:async_hooks";
import { DatabaseSync } from "node:sqlite";
import { createHash, createSign, generateKeyPairSync } from "node:crypto";
import { readdirSync, readFileSync } from "node:fs";
import cityFile from "../../Shared/cities.json" with { type: "json" };
import baseFile from "../../Shared/base-looks.json" with { type: "json" };
import nameRules from "../../Shared/name-rules.json" with { type: "json" };

// The Worker imports its admin page as text (a wrangler rule); here it is an empty page.
registerHooks({
  load(url, context, next) {
    if (url.endsWith(".html")) return { format: "module", source: "export default '';", shortCircuit: true };
    return next(url, context);
  },
});
const { default: worker, RULES, rescore, withPhotoBackup, syncPhotoBackup } = await import("../src/index.js");
const { nicknameProblem, registrationProblem, tidied, isClean } = await import("../src/names.js");
const { cleanRecipe, isIdentity } = await import("../src/recipe.js");
const { signedText } = await import("../src/attest.js");

const SEED = Number(process.env.PROPERTY_SEED ?? 20261130) >>> 0;
const ONLY_CASE = process.env.PROPERTY_CASE;
const SCALE = Number(process.env.PROPERTY_SCALE ?? 1);
const ADMIN = "p".repeat(40), APP_ID = "4FWG8XXYM7.com.bokki.filter";
const AVATAR_KEY = btoa(String.fromCharCode(...Array.from({ length: 32 }, (_, i) => i * 5 + 1)));

// MARK: Seeded randomness (mulberry32), also behind Math.random and crypto.getRandomValues so ids repeat on a rerun

function mulberry32(a) {
  return () => {
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
class Rng {
  constructor(seed) { this.next = mulberry32(seed); }
  int(n) { return Math.floor(this.next() * n); }
  range(lo, hi) { return lo + this.int(hi - lo + 1); }
  chance(p) { return this.next() < p; }
  pick(list) { return list[this.int(list.length)]; }
  weighted(table) {
    let total = 0;
    for (const [w] of table) total += w;
    let x = this.next() * total;
    for (const [w, v] of table) if ((x -= w) < 0) return v;
    return table[table.length - 1][1];
  }
}
let globalRand = mulberry32(1);
Math.random = () => globalRand();
globalThis.crypto.getRandomValues = (array) => {
  const bytes = new Uint8Array(array.buffer, array.byteOffset, array.byteLength);
  for (let i = 0; i < bytes.length; i++) bytes[i] = Math.floor(globalRand() * 256);
  return array;
};

function caseSeed(name, i) {
  let h = (SEED ^ 0x9e3779b9) >>> 0;
  for (const c of name) h = Math.imul(h ^ c.charCodeAt(0), 0x01000193) >>> 0;
  h = Math.imul(h ^ (i + 1), 0x85ebca6b) >>> 0;
  return (h ^ (h >>> 13)) >>> 0;
}

/** Runs `body` on `count` seeded cases; a failure names the case, its seed and its last steps. A property whose cases share
 *  one world starts it afresh where `fresh(i)` says; rerunning one case replays from there, so it fails the same way. */
async function forAll(name, count, body, { fresh = () => true } = {}) {
  const total = Math.ceil(count * SCALE);
  let cases = Array.from({ length: total }, (_, i) => i);
  if (ONLY_CASE != null) {
    let start = Number(ONLY_CASE);
    while (start > 0 && !fresh(start)) start--;
    cases = cases.slice(start, Number(ONLY_CASE) + 1);
  }
  for (const i of cases) {
    const seed = caseSeed(name, i);
    if (fresh(i)) {
      clock.t = 1764460800 + 30 * 86400 + (seed % 86400);
    }
    globalRand = mulberry32(seed ^ 0x5bd1e995);
    const steps = [];
    try {
      await body(new Rng(seed), steps, i);
    } catch (e) {
      const shown = steps.slice(-30).map((s) => `    ${s}`).join("\n");
      throw new Error(`[${name}] counterexample: PROPERTY_SEED=${SEED} PROPERTY_CASE=${i} (case seed ${seed})\n  last steps:\n${shown}\n  ${e.message}`, { cause: e });
    }
  }
}

// MARK: The clock. The Worker reads Date.now; a case moves it on.

const clock = { t: 1764460800 };
Date.now = () => clock.t * 1000 + 250;

// MARK: D1 and R2 in this process

const als = new AsyncLocalStorage();
let requests = 0;

/** One D1 statement at a time. While several requests are in flight, the next statement waits until every one of them is
 *  waiting on D1, then the case's randomness picks which goes; so the order never hangs on crypto timing. */
class Scheduler {
  live = new Set();
  pool = [];
  run(fn) {
    const tag = als.getStore();
    if (!tag || !this.live.has(tag)) {
      try { return Promise.resolve(fn()); } catch (e) { return Promise.reject(e); }
    }
    return new Promise((resolve, reject) => { this.pool.push({ tag, fn, resolve, reject }); this.tick(); });
  }
  enter(tag) { this.live.add(tag); }
  leave(tag) { this.live.delete(tag); this.tick(); }
  tick() {
    while (this.pool.length && [...this.live].every((t) => this.pool.some((p) => p.tag === t))) {
      const [p] = this.pool.splice(this.pool.length === 1 ? 0 : Math.floor(globalRand() * this.pool.length), 1);
      try { p.resolve(p.fn()); } catch (e) { p.reject(e); }
    }
  }
}

/** D1's binding rules: null, numbers, strings, booleans (as 0/1) and bytes; anything else is D1_TYPE_ERROR. */
function d1Value(v) {
  if (v === null || typeof v === "number" || typeof v === "string") return v;
  if (typeof v === "boolean") return v ? 1 : 0;
  if (v instanceof ArrayBuffer) return new Uint8Array(v);
  if (ArrayBuffer.isView(v)) return v;
  throw new Error(`D1_TYPE_ERROR: Type '${typeof v}' not supported for value '${String(v)}'`);
}

class Statement {
  constructor(db, sql, args = []) { this.db = db; this.sql = sql; this.args = args; }
  bind(...args) { return new Statement(this.db, this.sql, args); }
  execute() {
    const s = this.db.statement(this.sql);
    const args = this.args.map(d1Value);
    if (s.columns().length) {
      const results = s.all(...args).map((r) => ({ ...r }));
      return { results, success: true, meta: { changes: /^\s*(insert|update|delete)/i.test(this.sql) ? results.length : 0 } };
    }
    const info = s.run(...args);
    return { results: [], success: true, meta: { changes: Number(info.changes), last_row_id: Number(info.lastInsertRowid) } };
  }
  first(column) {
    return this.db.scheduler.run(() => {
      const row = this.execute().results[0] ?? null;
      return column ? (row?.[column] ?? null) : row;
    });
  }
  all() { return this.db.scheduler.run(() => this.execute()); }
  run() { return this.db.scheduler.run(() => this.execute()); }
}

class FakeD1 {
  constructor(sqlite, scheduler) { this.sqlite = sqlite; this.scheduler = scheduler; this.cache = new Map(); }
  statement(sql) {
    let s = this.cache.get(sql);
    if (!s) { s = this.sqlite.prepare(sql); this.cache.set(sql, s); }
    return s;
  }
  prepare(sql) { return new Statement(this, sql); }
  batch(statements) {
    return this.scheduler.run(() => {
      this.sqlite.exec("BEGIN");
      try {
        const out = statements.map((s) => s.execute());
        this.sqlite.exec("COMMIT");
        // A property may look at D1 the moment a batch is in, before any other request's statement runs.
        this.afterBatch?.();
        return out;
      } catch (e) {
        this.sqlite.exec("ROLLBACK");
        throw e;
      }
    });
  }
}

class FakeR2 {
  objects = new Map();
  async put(key, value) {
    // Like R2: a string, an ArrayBuffer or a view.
    const bytes = typeof value === "string" ? new TextEncoder().encode(value)
      : new Uint8Array(value instanceof ArrayBuffer ? value : value.buffer.slice(value.byteOffset, value.byteOffset + value.byteLength));
    this.objects.set(key, bytes);
  }
  async get(key) {
    const bytes = this.objects.get(key);
    return bytes ? { body: bytes.slice(), arrayBuffer: async () => bytes.slice().buffer } : null;
  }
  async delete(keys) { for (const k of [keys].flat()) this.objects.delete(k); }
  async list({ prefix = "", cursor, limit = 1000 } = {}) {
    const keys = [...this.objects.keys()].filter((k) => k.startsWith(prefix)).sort();
    const from = cursor ? Number(cursor) : 0;
    return { objects: keys.slice(from, from + limit).map((key) => ({ key })), truncated: from + limit < keys.length, cursor: String(from + limit) };
  }
}

/** An R2 bucket that can be made to fail, for the backup's repair. */
class FailingR2 extends FakeR2 {
  failing = false;
  async put(key, value) { if (this.failing) throw new Error("R2 down"); return super.put(key, value); }
  async delete(keys) { if (this.failing) throw new Error("R2 down"); return super.delete(keys); }
}

const MIGRATIONS = readdirSync(new URL("../migrations/", import.meta.url)).filter((f) => f.endsWith(".sql")).sort()
  .map((f) => readFileSync(new URL(`../migrations/${f}`, import.meta.url), "utf8"));
const TABLES = ["accounts", "filters", "likes", "uses", "reports", "points", "unlocks", "registrations", "blocks", "attest_keys", "avatar_reports"];
const CTX = { waitUntil() {}, passThroughOnException() {} };

class World {
  constructor({ attest = false } = {}) {
    this.sqlite = new DatabaseSync(":memory:");
    this.sqlite.exec("PRAGMA foreign_keys = ON");
    for (const m of MIGRATIONS) this.sqlite.exec(m);
    this.scheduler = new Scheduler();
    this.env = {
      DB: new FakeD1(this.sqlite, this.scheduler), PHOTOS: new FakeR2(), ADMIN_TOKEN: ADMIN, IP_SALT: "property",
      ALLOW_UNVERIFIED_UNLOCK: "1", AVATAR_KEY, BUNDLE_ID: "com.bokki.filter", UNLOCK_PRODUCT_ID: "com.bokki.filter.unlock",
      APP_ID, ATTEST_REQUIRED: attest ? "1" : "0", ATTEST_KEY: "k".repeat(40),
    };
  }
  q(sql, ...args) { return this.sqlite.prepare(sql).all(...args).map((r) => ({ ...r })); }
  one(sql, ...args) { return this.q(sql, ...args)[0] ?? null; }
  exec(sql, ...args) { return this.sqlite.prepare(sql).run(...args); }
  /** Every table but the day's counters, for "nothing changed". */
  snapshot() { return JSON.stringify(TABLES.map((t) => this.q(`SELECT * FROM ${t} ORDER BY rowid`))); }
}

async function call(world, method, path, { token, body, raw, form, headers = {}, ip } = {}) {
  const h = new Headers({ "cf-connecting-ip": ip ?? `10.${(requests >> 16) & 255}.${(requests >> 8) & 255}.${requests & 255}` });
  for (const [k, v] of Object.entries(headers)) h.set(k, v);
  if (token !== undefined) h.set("authorization", `Bearer ${token}`);
  let payload;
  if (form) {
    const encoded = new Response(form);
    h.set("content-type", encoded.headers.get("content-type"));
    payload = new Uint8Array(await encoded.arrayBuffer());
  } else if (raw !== undefined) payload = raw;
  else if (body !== undefined) { payload = JSON.stringify(body); if (!h.has("content-type")) h.set("content-type", "application/json"); }
  const request = new Request(`https://market.test${path}`, { method, headers: h, body: payload });
  const tag = { n: ++requests };
  world.scheduler.enter(tag);
  let response;
  try {
    response = await als.run(tag, () => worker.fetch(request, world.env, CTX));
  } finally {
    world.scheduler.leave(tag);
  }
  const type = response.headers.get("content-type") ?? "";
  const text = await response.text();
  return { status: response.status, type, text, data: type.includes("json") ? JSON.parse(text) : text };
}

// Quiet: the Worker logs refused attestations and assertions; a 500 is seen in its answer.
console.log = () => {};
console.error = process.env.PROPERTY_DEBUG ? (...a) => process.stderr.write(a.map(String).join(" ") + "\n") : () => {};

// MARK: Shared helpers

const sha = (...parts) => createHash("sha256").update(Buffer.concat(parts.map((p) => Buffer.from(p)))).digest();
const shaHex = (text) => sha(text).toString("hex");
const b64url = (text) => Buffer.from(text).toString("base64url");
const jws = (transactionId) => `h.${b64url(JSON.stringify({ productId: "com.bokki.filter.unlock", bundleId: "com.bokki.filter", transactionId }))}.s`;
const hexId = (rng, bytes = 12) => Array.from({ length: bytes }, () => rng.int(256).toString(16).padStart(2, "0")).join("");
const PRO_LOOKS = baseFile.looks.filter((l) => l.pro).map((l) => l.id);
const FREE_LOOKS = baseFile.looks.filter((l) => !l.pro).map((l) => l.id);
const cities = new Map(cityFile.cities.map(([id, name, country]) => [id, { id, name, country }]));
const bases = new Map(baseFile.looks.map((l) => [l.id, l]));
const bundledNames = new Set(baseFile.looks.map((l) => l.name.toLowerCase()));
const countries = [...new Set(cityFile.cities.map((c) => c[2]))];
const KR_CITIES = cityFile.cities.filter((c) => c[2] === "KR" && !bundledNames.has(c[1].toLowerCase())).map((c) => c[0]);

function jpeg(w = 1080, h = 810) {
  return new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
    0xff, 0xc0, 0x00, 0x11, 0x08, h >> 8, h & 255, w >> 8, w & 255, 0x03, 0x01, 0x22, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01,
    0xff, 0xda, 0x00, 0x08, 0x01, 0x01, 0x00, 0x00, 0x3f, 0x00, 0x12, 0x34, 0xff, 0xd9]);
}

async function newAccount(world, { terms = true, country = "KR", ageDays = 2, staff = false, paid = false, nickname, ip } = {}) {
  const made = await call(world, "POST", "/v1/accounts", { ip, body: { country, ...(terms && { acceptTerms: true }), ...(nickname && { nickname }) } });
  assert.equal(made.status, 201, made.text);
  const { id, token } = made.data;
  world.exec("UPDATE accounts SET created_at = created_at - ?, staff = ?, paid = ?, paid_transaction = ? WHERE id = ?",
    ageDays * 86400, staff ? 1 : 0, paid ? 1 : 0, paid ? `9${id.slice(0, 8).replace(/\D/g, "1")}` : null, id);
  return { id, token, terms, staff, paid, banned: false, deleted: false, created: clock.t - ageDays * 86400, country };
}

let cityCursor = 0;
/** A shared look written straight into D1 (sharing through the API is its own property below). Its city id is made up, so
 *  one person can have any number. */
function newFilter(world, owner) {
  const id = hexId({ int: (n) => Math.floor(globalRand() * n) });
  world.exec("INSERT INTO filters (id, account_id, city_id, city, country, base_id, recipe, created_at) VALUES (?, ?, ?, 'Daegu', 'KR', NULL, ?, ?)",
    id, owner.id, 5000000 + cityCursor++, JSON.stringify({ warmth: 0.03 }), clock.t);
  return { id, owner: owner.id, hidden: 0, deleted: false, created: clock.t };
}

// MARK: Rules that hold whatever happened (checked after every step and every burst)

function invariants(world) {
  const t = clock.t;
  const bad = [];
  for (const f of world.q(`SELECT id, likes, uses, reports, (SELECT COUNT(*) FROM likes WHERE filter_id = f.id) AS l,
      (SELECT COUNT(*) FROM uses WHERE filter_id = f.id) AS u, (SELECT COUNT(*) FROM reports WHERE filter_id = f.id) AS r FROM filters f`)) {
    if (f.likes !== f.l || f.uses !== f.u || f.reports !== f.r) bad.push(`filter ${f.id} counts likes/uses/reports ${f.likes}/${f.uses}/${f.reports} but has rows ${f.l}/${f.u}/${f.r}`);
  }
  for (const a of world.q("SELECT a.id, COALESCE(SUM(CASE WHEN p.available_at <= ? THEN p.delta END), 0) AS available FROM accounts a LEFT JOIN points p ON p.account_id = a.id GROUP BY a.id", t)) {
    if (a.available < 0) bad.push(`account ${a.id} has ${a.available} points available`);
  }
  for (const d of world.q("SELECT account_id, created_at / 86400 AS day, SUM(delta) AS n FROM points WHERE kind IN ('like', 'use') GROUP BY 1, 2 HAVING n > ?", RULES.dailyEarnCap)) {
    bad.push(`account ${d.account_id} earned ${d.n} on day ${d.day}`);
  }
  for (const p of world.q("SELECT * FROM points WHERE kind IN ('like', 'use')")) {
    const [maker, actor] = p.ref.split(":");
    if (p.delta !== RULES.pointsPerAction || maker !== p.account_id || actor === maker) bad.push(`odd earning ${JSON.stringify(p)}`);
  }
  const expectDelta = { purchase: -RULES.getPrice, sale: RULES.makerShare, unlock: -RULES.pointsToSpend, registration: -RULES.pointsToSpend, refund: RULES.pointsToSpend };
  for (const p of world.q("SELECT * FROM points WHERE kind IN ('purchase', 'sale', 'unlock', 'registration', 'refund')")) {
    if (p.delta !== expectDelta[p.kind]) bad.push(`odd ${p.kind} ${JSON.stringify(p)}`);
  }
  // A Get that cost points: one debit, one record of the get, one share for the maker (while the look and both people are here).
  for (const p of world.q(`SELECT p.ref, p.account_id AS buyer, f.id AS filter, f.account_id AS maker,
      (SELECT COUNT(*) FROM uses u WHERE u.filter_id = f.id AND u.account_id = p.account_id) AS used,
      (SELECT COUNT(*) FROM points s WHERE s.kind = 'sale' AND s.ref = p.ref AND s.account_id = f.account_id) AS sold
      FROM points p JOIN filters f ON f.id = substr(p.ref, 1, 24) WHERE p.kind = 'purchase'`)) {
    if (p.used !== 1 || p.sold !== 1) bad.push(`purchase ${p.ref}: ${p.used} get records, ${p.sold} maker shares`);
  }
  for (const s of world.q(`SELECT s.ref FROM points s JOIN accounts b ON b.id = substr(s.ref, 26) WHERE s.kind = 'sale'
      AND NOT EXISTS (SELECT 1 FROM points p WHERE p.kind = 'purchase' AND p.ref = s.ref)`)) bad.push(`sale ${s.ref} without its purchase`);
  // Points opened a look exactly when its debit is there.
  for (const u of world.q(`SELECT u.account_id, u.look_id FROM unlocks u WHERE NOT EXISTS
      (SELECT 1 FROM points p WHERE p.kind = 'unlock' AND p.ref = u.account_id || ':' || u.look_id)`)) bad.push(`unlock without debit ${JSON.stringify(u)}`);
  for (const p of world.q(`SELECT p.ref FROM points p WHERE p.kind = 'unlock' AND NOT EXISTS
      (SELECT 1 FROM unlocks u WHERE p.ref = u.account_id || ':' || u.look_id)`)) bad.push(`unlock debit without its look ${p.ref}`);
  // A registration's 200 points: taken once, and given back exactly when the request ended without going to the app.
  for (const r of world.q(`SELECT r.id, r.status, r.account_id,
      (SELECT COUNT(*) FROM points p WHERE p.kind = 'registration' AND p.ref = r.id) AS debits,
      (SELECT COUNT(*) FROM points p WHERE p.kind = 'refund' AND p.ref = r.id) AS refunds
      FROM registrations r JOIN accounts a ON a.id = r.account_id`)) {
    const wantRefund = r.status === "rejected" ? 1 : 0;
    if (r.debits !== 1 || r.refunds !== wantRefund) bad.push(`registration ${r.id} (${r.status}): ${r.debits} debits, ${r.refunds} refunds`);
  }
  for (const p of world.q(`SELECT p.ref, p.account_id FROM points p WHERE p.kind = 'registration'
      AND NOT EXISTS (SELECT 1 FROM registrations r WHERE r.id = p.ref)
      AND NOT EXISTS (SELECT 1 FROM points x WHERE x.kind = 'refund' AND x.ref = p.ref)`)) bad.push(`registration debit ${p.ref} with no request and no refund`);
  for (const p of world.q("SELECT ref FROM points WHERE kind = 'refund' AND NOT EXISTS (SELECT 1 FROM points d WHERE d.kind = 'registration' AND d.ref = points.ref)")) {
    bad.push(`refund ${p.ref} of nothing taken`);
  }
  // A request still waiting is for a look that is there: deleting the look takes the request along (and gives the points
  // back), and a request is never written for a look already gone. (An approved or shipped one outlives its look.)
  for (const r of world.q(`SELECT r.id, r.status, r.filter_id FROM registrations r WHERE r.status IN ('pending', 'needs_rename')
      AND NOT EXISTS (SELECT 1 FROM filters f WHERE f.id = r.filter_id)`)) bad.push(`registration ${r.id} (${r.status}) waits for look ${r.filter_id}, which is gone`);
  // Every request, whatever its state and whoever is left, was paid for once (the debit goes only with its account).
  for (const r of world.q(`SELECT r.id, r.status FROM registrations r WHERE r.account_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM points p WHERE p.kind = 'registration' AND p.ref = r.id AND p.account_id = r.account_id)`)) bad.push(`registration ${r.id} (${r.status}) without its debit`);
  for (const f of world.q("SELECT filter_id, COUNT(*) AS n FROM registrations WHERE status IN ('pending', 'needs_rename', 'approved', 'shipped') GROUP BY 1 HAVING n > 1")) {
    bad.push(`filter ${f.filter_id} has ${f.n} open requests`);
  }
  if (bad.length) assert.fail(bad.slice(0, 8).join("\n  "));
}

// MARK: A reference model of points, likes, gets, reports, requests and blocks (docs/community.md)

class Model {
  constructor() {
    this.accounts = new Map();
    this.filters = new Map();
    this.likes = new Set();
    this.uses = new Set();
    this.reports = new Map();
    this.ledger = [];
    this.unlocks = new Set();
    this.regs = new Map();
    this.blocks = new Set();
    this.reportCounts = new Map();
  }
  available(id, t = clock.t) { return this.ledger.filter((r) => r.acct === id && r.avail <= t).reduce((s, r) => s + r.delta, 0); }
  pending(id, t = clock.t) { return this.ledger.filter((r) => r.acct === id && r.avail > t).reduce((s, r) => s + r.delta, 0); }
  shown(f) { return f && !f.deleted && f.hidden === 0 && !this.accounts.get(f.owner).banned; }
  earn(f, actor, kind) {
    if (f.owner === actor.id || !actor.terms || actor.banned) return;
    const ref = `${f.owner}:${actor.id}`;
    if (this.ledger.some((r) => r.kind === kind && r.ref === ref)) return;
    const t = clock.t, dayStart = Math.floor(t / 86400) * 86400;
    const today = this.ledger.filter((r) => r.acct === f.owner && (r.kind === "like" || r.kind === "use") && r.created >= dayStart).reduce((s, r) => s + r.delta, 0);
    if (today >= RULES.dailyEarnCap) return;
    this.ledger.push({ acct: f.owner, delta: RULES.pointsPerAction, kind, ref, avail: Math.max(t, actor.created + RULES.newAccountHold), created: t });
  }
  debit(acct, kind, ref, amount) { this.ledger.push({ acct, delta: -amount, kind, ref, avail: clock.t, created: clock.t }); }
  credit(acct, kind, ref, amount) { this.ledger.push({ acct, delta: amount, kind, ref, avail: clock.t, created: clock.t }); }
  openReg(filterId) { return [...this.regs.values()].some((r) => r.filter === filterId && ["pending", "needs_rename", "approved", "shipped"].includes(r.status)); }

  /** What the server should answer to `op`, with the model moved on; `after` takes the answer (for ids the server makes). */
  expect(op) {
    const a = this.accounts.get(op.actor);
    const signedOut = !a || a.deleted;
    const f = op.filter ? this.filters.get(op.filter) : null;
    switch (op.kind) {
      case "like": {
        if (signedOut) return 401;
        if (a.banned || !a.terms) return 403;
        if (!this.shown(f)) return 404;
        const key = `${f.id}|${a.id}`;
        if (op.on) {
          if (f.owner === a.id) return 403;
          if (!this.likes.has(key)) { this.likes.add(key); this.earn(f, a, "like"); }
        } else this.likes.delete(key);
        return 200;
      }
      case "use": {
        if (signedOut) return 401;
        if (a.banned) return 403;
        if (!this.shown(f)) return 404;
        const price = this.accounts.get(f.owner).staff ? 0 : RULES.getPrice;
        const key = `${f.id}|${a.id}`, had = this.uses.has(key);
        if (price > 0 && f.owner !== a.id && !had) {
          if (this.available(a.id) < price) return 402;
          const ref = `${f.id}:${a.id}`;
          this.debit(a.id, "purchase", ref, price);
          this.uses.add(key);
          this.credit(f.owner, "sale", ref, RULES.makerShare);
        } else if (!had) { this.uses.add(key); this.earn(f, a, "use"); }
        return 200;
      }
      case "report": {
        if (signedOut) return 401;
        if (a.banned || !a.terms) return 403;
        if (!this.shown(f)) return 404;
        const dayKey = `${a.id}|${Math.floor(clock.t / 86400)}`;
        const n = (this.reportCounts.get(dayKey) ?? 0) + 1;
        this.reportCounts.set(dayKey, n);
        if (n > RULES.reportsPerDay) return 429;
        const key = `${f.id}|${a.id}`;
        if (!this.reports.has(key)) {
          this.reports.set(key, clock.t);
          const settled = [...this.reports].filter(([k, at]) => k.startsWith(`${f.id}|`) && this.accounts.get(k.split("|")[1]).created <= at - RULES.reportMinAge).length;
          if (f.hidden === 0 && settled >= RULES.hideAfterReports) f.hidden = 1;
        }
        return 200;
      }
      case "unlock": {
        if (signedOut) return 401;
        if (a.banned) return 403;
        const look = bases.get(op.look);
        if (!look || !look.pro) return 400;
        const key = `${a.id}|${look.id}`;
        if (this.unlocks.has(key)) return 200;
        if (this.available(a.id) < RULES.pointsToSpend) return 402;
        this.debit(a.id, "unlock", `${a.id}:${look.id}`, RULES.pointsToSpend);
        this.unlocks.add(key);
        return 200;
      }
      case "register": {
        if (signedOut) return 401;
        if (a.banned || !a.paid) return 403;
        if (registrationProblem(op.name)) return 400;
        if (!f || f.deleted || f.owner !== a.id) return 404;
        if (f.hidden) return 409;
        if (this.openReg(f.id)) return 409;
        if (this.available(a.id) < RULES.pointsToSpend) return 402;
        return { status: 201, after: (data) => { this.debit(a.id, "registration", data.id, RULES.pointsToSpend); this.regs.set(data.id, { id: data.id, acct: a.id, filter: f.id, status: "pending" }); } };
      }
      case "rename": {
        if (signedOut) return 401;
        if (a.banned) return 403;
        const r = this.regs.get(op.reg);
        if (!r || r.acct !== a.id) return 404;
        if (r.status !== "needs_rename") return 409;
        if (registrationProblem(op.name)) return 400;
        r.status = "pending";
        return 200;
      }
      case "admin": {
        const r = this.regs.get(op.reg);
        if (!r) return 404;
        if (op.action === "approve") {
          if (r.status !== "pending") return 409;
          const market = this.filters.get(r.filter);
          if (market && !market.deleted && market.hidden) return 409;
          r.status = "approved";
        } else if (op.action === "rename") {
          if (r.status !== "pending") return 409;
          r.status = "needs_rename";
        } else {
          if (!["pending", "needs_rename"].includes(r.status)) return 409;
          r.status = "rejected";
          this.credit(r.acct, "refund", r.id, RULES.pointsToSpend);
        }
        return 200;
      }
      case "deleteFilter": {
        if (signedOut) return 401;
        if (!f || f.deleted || f.owner !== a.id) return 404;
        this.dropFilter(f);
        return 200;
      }
      case "moderate": {
        if (f && !f.deleted) {
          if (op.action === "hide") f.hidden = 2;
          else { f.hidden = 0; for (const k of [...this.reports.keys()]) if (k.startsWith(`${f.id}|`)) this.reports.delete(k); }
        }
        return 200;
      }
      case "ban": {
        if (a) a.banned = op.on;
        return 200;
      }
      case "block": {
        if (signedOut) return 401;
        if (op.target === a.id) return 400;
        const target = this.accounts.get(op.target);
        if (op.on) {
          if (!target || target.deleted) return 404;
          this.blocks.add(`${a.id}|${op.target}`);
        } else this.blocks.delete(`${a.id}|${op.target}`);
        return 200;
      }
      case "terms": {
        if (signedOut) return 401;
        a.terms = true;
        return 200;
      }
      case "deleteMe": {
        if (signedOut) return 401;
        for (const g of this.filters.values()) if (g.owner === a.id && !g.deleted) this.dropFilter(g, { refunds: false });
        for (const set of [this.likes, this.uses]) for (const k of [...set]) if (k.endsWith(`|${a.id}`)) set.delete(k);
        for (const k of [...this.reports.keys()]) if (k.endsWith(`|${a.id}`)) this.reports.delete(k);
        this.ledger = this.ledger.filter((r) => r.acct !== a.id);
        for (const k of [...this.unlocks]) if (k.startsWith(`${a.id}|`)) this.unlocks.delete(k);
        for (const k of [...this.blocks]) if (k.startsWith(`${a.id}|`) || k.endsWith(`|${a.id}`)) this.blocks.delete(k);
        for (const [id, r] of this.regs) {
          if (r.acct !== a.id) continue;
          if (["approved", "shipped"].includes(r.status)) r.acct = null; else this.regs.delete(id);
        }
        a.deleted = true;
        return 200;
      }
      default: throw new Error(`no such op ${op.kind}`);
    }
  }
  dropFilter(f, { refunds = true } = {}) {
    for (const [id, r] of this.regs) {
      if (r.filter !== f.id) continue;
      if (refunds && ["pending", "needs_rename"].includes(r.status)) this.credit(r.acct, "refund", r.id, RULES.pointsToSpend);
      if (!["approved", "shipped"].includes(r.status)) this.regs.delete(id);
    }
    for (const set of [this.likes, this.uses]) for (const k of [...set]) if (k.startsWith(`${f.id}|`)) set.delete(k);
    for (const k of [...this.reports.keys()]) if (k.startsWith(`${f.id}|`)) this.reports.delete(k);
    f.deleted = true;
  }
}

const NAMES = ["Hwarang", "화랑이", "Blue Hour", "  Seoul   Night ", "", "f u c k", "😀Smile", "a​b", "Thirty characters is too long!!"];

/** A random step among the people, looks and requests there are. */
function randomOp(rng, model) {
  const people = [...model.accounts.values()];
  const live = people.filter((a) => !a.deleted);
  const actor = rng.chance(0.95) && live.length ? rng.pick(live).id : rng.pick(people).id;
  const filters = [...model.filters.values()];
  const filter = filters.length ? (rng.chance(0.9) ? rng.pick(filters.filter((f) => !f.deleted).length ? filters.filter((f) => !f.deleted) : filters) : rng.pick(filters)).id : undefined;
  const regs = [...model.regs.keys()];
  const own = filters.filter((f) => f.owner === actor && !f.deleted);
  return rng.weighted([
    [22, () => ({ kind: "like", actor, filter, on: rng.chance(0.75) })],
    [22, () => ({ kind: "use", actor, filter })],
    [7, () => ({ kind: "report", actor, filter, reason: rng.pick(["spam", "offensive", "nonsense", 7]) })],
    [6, () => ({ kind: "unlock", actor, look: rng.weighted([[6, rng.pick(PRO_LOOKS)], [1, rng.pick(FREE_LOOKS)], [1, "nope"]]) })],
    [8, () => ({ kind: "register", actor, filter: own.length && rng.chance(0.85) ? rng.pick(own).id : filter, name: rng.weighted([[6, "Hwarang"], [1, rng.pick(NAMES)]]) })],
    [4, () => ({ kind: "rename", actor: regs.length && rng.chance(0.8) ? (model.regs.get(rng.pick(regs)).acct ?? actor) : actor, reg: regs.length ? rng.pick(regs) : "0".repeat(24), name: rng.pick(NAMES) })],
    [9, () => ({ kind: "admin", reg: regs.length ? rng.pick(regs) : "0".repeat(24), action: rng.pick(["approve", "rename", "reject"]) })],
    [3, () => ({ kind: "deleteFilter", actor: filter && rng.chance(0.8) ? model.filters.get(filter).owner : actor, filter })],
    [4, () => ({ kind: "moderate", filter, action: rng.pick(["hide", "show"]) })],
    [3, () => ({ kind: "ban", actor, on: rng.chance(0.4) })],
    [4, () => ({ kind: "block", actor, target: rng.pick(people).id, on: rng.chance(0.7) })],
    [2, () => ({ kind: "terms", actor })],
    [7, () => ({ kind: "give", actor, points: rng.pick([10, 100, 200, 400]) })],
    [8, () => ({ kind: "time", seconds: rng.pick([60, 3600, 6 * 3600, 23 * 3600, 25 * 3600, 3 * 86400]) })],
    [4, () => ({ kind: "share", actor })],
    [1, () => ({ kind: "deleteMe", actor })],
  ])();
}

const describe = (op) => JSON.stringify(op, (k, v) => (typeof v === "string" && /^[0-9a-f]{24}$/.test(v) ? v.slice(0, 6) : v));

/** Sends `op` to the Worker. Steps that are not requests (time, points given by a test, a new look) are done here. */
async function perform(world, model, op) {
  const tok = (id) => model.accounts.get(id)?.token;
  switch (op.kind) {
    case "like": return call(world, op.on ? "PUT" : "DELETE", `/v1/filters/${op.filter}/like`, { token: tok(op.actor) });
    case "use": return call(world, "POST", `/v1/filters/${op.filter}/use`, { token: tok(op.actor) });
    case "report": return call(world, "POST", `/v1/filters/${op.filter}/report`, { token: tok(op.actor), body: { reason: op.reason } });
    case "unlock": return call(world, "POST", "/v1/unlocks", { token: tok(op.actor), body: { lookId: op.look } });
    case "register": return call(world, "POST", "/v1/registrations", { token: tok(op.actor), body: { filterId: op.filter, name: op.name, country: "KR" } });
    case "rename": return call(world, "PUT", `/v1/registrations/${op.reg}`, { token: tok(op.actor), body: { name: op.name } });
    case "admin": return call(world, "POST", `/v1/admin/registrations/${op.reg}`, { token: ADMIN, body: { action: op.action, note: "n" } });
    case "deleteFilter": return call(world, "DELETE", `/v1/filters/${op.filter}`, { token: tok(op.actor) });
    case "moderate": return call(world, "POST", `/v1/admin/filters/${op.filter}`, { token: ADMIN, body: { action: op.action } });
    case "ban": return call(world, "POST", `/v1/admin/accounts/${op.actor}`, { token: ADMIN, body: { action: op.on ? "ban" : "unban" } });
    case "block": return call(world, op.on ? "PUT" : "DELETE", `/v1/blocks/${op.target}`, { token: tok(op.actor) });
    case "terms": return call(world, "PUT", "/v1/me", { token: tok(op.actor), body: { acceptTerms: true } });
    case "deleteMe": return call(world, "DELETE", "/v1/me", { token: tok(op.actor) });
    default: return null;
  }
}

function localStep(world, model, op) {
  if (op.kind === "time") { clock.t += op.seconds; return true; }
  if (op.kind === "give") {
    if (model.accounts.get(op.actor).deleted) return true;
    world.exec("INSERT INTO points (account_id, delta, kind, ref, available_at, created_at) VALUES (?, ?, 'test', ?, 0, 0)", op.actor, op.points, `t${model.ledger.length}:${globalRand()}`);
    model.ledger.push({ acct: op.actor, delta: op.points, kind: "test", ref: "", avail: 0, created: 0 });
    return true;
  }
  if (op.kind === "share") {
    const a = model.accounts.get(op.actor);
    if (a.deleted) return true;
    const f = newFilter(world, a);
    model.filters.set(f.id, f);
    return true;
  }
  return false;
}

async function startWorld(rng, model, world) {
  const n = rng.range(3, 6);
  for (let i = 0; i < n; i++) {
    const a = await newAccount(world, {
      terms: rng.chance(0.85), ageDays: rng.pick([0, 0, 2, 2, 2, 10]), staff: rng.chance(0.25), paid: rng.chance(0.6),
    });
    model.accounts.set(a.id, a);
    for (let j = rng.int(3); j > 0; j--) { const f = newFilter(world, a); model.filters.set(f.id, f); }
    if (rng.chance(0.7)) {
      const pts = rng.pick([100, 200, 300, 600]);
      world.exec("INSERT INTO points (account_id, delta, kind, ref, available_at, created_at) VALUES (?, ?, 'test', ?, 0, 0)", a.id, pts, `seed${i}`);
      model.ledger.push({ acct: a.id, delta: pts, kind: "test", ref: "", avail: 0, created: 0 });
    }
  }
}

function compareWithModel(world, model) {
  for (const a of model.accounts.values()) {
    const row = world.one("SELECT id FROM accounts WHERE id = ?", a.id);
    assert.equal(!!row, !a.deleted, `account ${a.id} exists`);
    if (a.deleted) continue;
    const got = world.one(`SELECT COALESCE(SUM(CASE WHEN available_at <= ?1 THEN delta END), 0) AS available,
      COALESCE(SUM(CASE WHEN available_at > ?1 THEN delta END), 0) AS pending FROM points WHERE account_id = ?2`, clock.t, a.id);
    assert.deepEqual({ ...got }, { available: model.available(a.id), pending: model.pending(a.id) }, `points of ${a.id.slice(0, 6)}`);
  }
  for (const f of model.filters.values()) {
    const row = world.one("SELECT likes, uses, hidden FROM filters WHERE id = ?", f.id);
    if (f.deleted) { assert.equal(row, null, `filter ${f.id} is gone`); continue; }
    const likes = [...model.likes].filter((k) => k.startsWith(`${f.id}|`)).length;
    const uses = [...model.uses].filter((k) => k.startsWith(`${f.id}|`)).length;
    assert.deepEqual({ ...row }, { likes, uses, hidden: f.hidden }, `filter ${f.id.slice(0, 6)}`);
    // The popular score is never stale: a like, a get, their undoing or an account going sets it at once, and the cron
    // (run below whenever the clock moves) brings down the ones whose week has passed.
    const recent = world.one(`SELECT (SELECT COUNT(*) FROM likes WHERE filter_id = ?1 AND created_at >= ?2)
      + (SELECT COUNT(*) FROM uses WHERE filter_id = ?1 AND created_at >= ?2) AS n`, f.id, clock.t - RULES.recentWindow).n;
    assert.equal(world.one("SELECT score FROM filters WHERE id = ?", f.id).score, likes + uses + RULES.recentWeight * recent, `score of ${f.id.slice(0, 6)}`);
  }
  for (const r of model.regs.values()) {
    assert.equal(world.one("SELECT status FROM registrations WHERE id = ?", r.id)?.status, r.status, `request ${r.id.slice(0, 6)}`);
  }
  assert.equal(world.one("SELECT COUNT(*) AS n FROM registrations").n, model.regs.size, "number of requests");
}

// MARK: Properties

test("model: points, likes, Gets, reports, requests and blocks follow the rules on random step sequences", async () => {
  await forAll("model", 30, async (rng, steps) => {
    const world = new World(), model = new Model();
    await startWorld(rng, model, world);
    await rescore(world.env);
    for (let s = 0; s < 45; s++) {
      const op = randomOp(rng, model);
      if (op.kind !== "time" && op.kind !== "give" && op.kind !== "share" && op.filter === undefined && ["like", "use", "report", "deleteFilter", "moderate"].includes(op.kind)) continue;
      steps.push(describe(op));
      if (localStep(world, model, op)) {
        if (op.kind === "time") await rescore(world.env);   // the cron, every 15 minutes in the deployed Worker
        continue;
      }
      const want = model.expect(op);
      const got = await perform(world, model, op);
      const status = typeof want === "number" ? want : want.status;
      assert.equal(got.status, status, `${op.kind}: server ${got.status} ${got.text.slice(0, 160)}`);
      if (typeof want === "object") want.after(got.data);
      if (got.status >= 400) assert.ok(typeof got.data.error === "string" && typeof got.data.message === "string", got.text);
      compareWithModel(world, model);
      invariants(world);
    }
    // What the app reads agrees: /v1/me's points and opened looks, and the public list holds only shown looks.
    for (const a of model.accounts.values()) {
      if (a.deleted) continue;
      const me = (await call(world, "GET", "/v1/me", { token: a.token })).data;
      assert.deepEqual(me.points, { available: model.available(a.id), pending: model.pending(a.id) });
      assert.deepEqual(me.unlocks.sort(), [...model.unlocks].filter((k) => k.startsWith(`${a.id}|`)).map((k) => k.split("|")[1]).sort());
      assert.ok(me.points.available >= 0);
    }
    const listed = await walk(world, "popular");
    const shown = [...model.filters.values()].filter((f) => model.shown(f)).map((f) => f.id).sort();
    assert.deepEqual([...listed].sort(), shown, "the public list is exactly the shown looks");
  });
});

/** The ops one person could send twice at once (a double tap, a retry while the first is still in flight). */
const REPEATABLE = new Set(["like", "use", "report", "unlock", "register", "rename", "admin", "deleteFilter", "moderate", "ban", "block", "terms", "deleteMe"]);

/** What a burst may be compared on: everything but row ids, times and the day's counters. */
function summary(world) {
  return JSON.stringify({
    points: world.q("SELECT a.id, COALESCE(SUM(p.delta), 0) AS n FROM accounts a LEFT JOIN points p ON p.account_id = a.id GROUP BY a.id ORDER BY a.id"),
    filters: world.q("SELECT id, likes, uses, reports, hidden, official_name FROM filters ORDER BY id"),
    likes: world.q("SELECT filter_id, account_id FROM likes ORDER BY 1, 2"),
    uses: world.q("SELECT filter_id, account_id FROM uses ORDER BY 1, 2"),
    reports: world.q("SELECT filter_id, account_id FROM reports ORDER BY 1, 2"),
    unlocks: world.q("SELECT account_id, look_id FROM unlocks ORDER BY 1, 2"),
    regs: world.q("SELECT filter_id, status, name, COUNT(*) AS n FROM registrations GROUP BY 1, 2, 3 ORDER BY 1, 2, 3"),
    blocks: world.q("SELECT account_id, blocked_id FROM blocks ORDER BY 1, 2"),
    accounts: world.q("SELECT id, banned, terms_at IS NOT NULL AS terms FROM accounts ORDER BY id"),
  });
}

function dump(world) {
  return { tables: Object.fromEntries([...TABLES, "limits"].map((t) => [t, world.q(`SELECT * FROM ${t} ORDER BY rowid`)])) };
}
function restore(world, saved) {
  world.sqlite.exec("PRAGMA foreign_keys = OFF");
  for (const [t, rows] of Object.entries(saved.tables)) {
    world.exec(`DELETE FROM ${t}`);
    for (const r of rows) {
      const cols = Object.keys(r);
      world.exec(`INSERT INTO ${t} (${cols.join(", ")}) VALUES (${cols.map(() => "?").join(", ")})`, ...cols.map((c) => r[c]));
    }
  }
  world.sqlite.exec("PRAGMA foreign_keys = ON");
}

test("races: the same request sent several times at once does what it does once; any mix at once keeps every invariant", async () => {
  await forAll("races", 40, async (rng, steps) => {
    const world = new World(), model = new Model();
    await startWorld(rng, model, world);
    const known = () => {
      // The ids the next steps may name, read back from D1 (the model is not kept in step with concurrent bursts).
      for (const r of world.q("SELECT id, account_id, filter_id, status FROM registrations")) model.regs.set(r.id, { id: r.id, acct: r.account_id, filter: r.filter_id, status: r.status });
      for (const id of model.regs.keys()) if (!world.one("SELECT 1 FROM registrations WHERE id = ?", id)) model.regs.delete(id);
      for (const f of model.filters.values()) f.deleted = !world.one("SELECT 1 FROM filters WHERE id = ?", f.id);
      for (const a of model.accounts.values()) a.deleted = !world.one("SELECT 1 FROM accounts WHERE id = ?", a.id);
    };
    for (let s = 0; s < 14; s++) {
      known();
      const op = randomOp(rng, model);
      if (localStep(world, model, op)) { steps.push(describe(op)); continue; }
      if (op.filter === undefined && ["like", "use", "report", "deleteFilter", "moderate"].includes(op.kind)) continue;
      if (REPEATABLE.has(op.kind) && rng.chance(0.6)) {
        const k = rng.range(2, 5);
        steps.push(`${k}x at once ${describe(op)}`);
        const saved = dump(world);
        await perform(world, model, op);
        const once = summary(world);
        restore(world, saved);
        const answers = await Promise.all(Array.from({ length: k }, () => perform(world, model, op)));
        assert.ok(answers.every((r) => r.status < 500), `a server error: ${answers.map((r) => r.text).join(" | ")}`);
        assert.equal(summary(world), once, "sent at once, it did more than once");
      } else {
        const ops = [op, ...Array.from({ length: rng.range(1, 4) }, () => randomOp(rng, model))]
          .filter((o) => !["time", "give", "share"].includes(o.kind) && !(o.filter === undefined && ["like", "use", "report", "deleteFilter", "moderate"].includes(o.kind)));
        steps.push(`at once: ${ops.map(describe).join(" + ")}`);
        const answers = await Promise.all(ops.map((o) => perform(world, model, o)));
        assert.ok(answers.every((r) => r.status < 500), `a server error: ${answers.map((r) => r.text).join(" | ")}`);
      }
      invariants(world);
    }
  });
});

test("races: registering a look while it is deleted or hidden never takes points without a request, or leaves a request for a look that was gone or hidden", async () => {
  const OPEN = "('pending', 'needs_rename', 'approved', 'shipped')";
  await forAll("register-vs-delete", 25, async (rng, steps) => {
    const world = new World(), model = new Model();
    const owner = await newAccount(world, { paid: true });
    model.accounts.set(owner.id, owner);
    const reporters = [];
    for (let i = 0; i < 3; i++) { const r = await newAccount(world); model.accounts.set(r.id, r); reporters.push(r); }
    // Sometimes just enough for one request, so "not enough points" is among the answers.
    const given = RULES.pointsToSpend * rng.pick([1, 1, 2, 4, 12]);
    world.exec("INSERT INTO points (account_id, delta, kind, ref, available_at, created_at) VALUES (?, ?, 'test', 'given', 0, 0)", owner.id, given);
    // The moment each request is written, its look is there, its maker's and shown: checked right after the batch that wrote
    // it, before any other request's statement (afterwards a hidden look with a request is no mistake: hiding may come later).
    const seen = new Set(), wrong = [];
    world.env.DB.afterBatch = () => {
      for (const r of world.q("SELECT r.id, r.account_id, r.filter_id, f.account_id AS maker, f.hidden FROM registrations r LEFT JOIN filters f ON f.id = r.filter_id")) {
        if (seen.has(r.id)) continue;
        seen.add(r.id);
        if (r.maker !== r.account_id || r.hidden !== 0) wrong.push(`request ${r.id} was written for look ${r.filter_id}: ${r.maker == null ? "gone" : `hidden ${r.hidden}, maker ${r.maker}`}`);
      }
    };
    let look = null;
    for (let round = 0; round < 8; round++) {
      clock.t += 86400;   // a new day: the day's report and share counts never get in the way
      if (!look || !world.one("SELECT 1 FROM filters WHERE id = ?", look.id)) look = newFilter(world, owner);
      if (world.one("SELECT hidden FROM filters WHERE id = ?", look.id).hidden && rng.chance(0.75)) {
        await perform(world, model, { kind: "moderate", filter: look.id, action: "show" });
      }
      const open = world.one(`SELECT id, status FROM registrations WHERE filter_id = ? AND status IN ${OPEN}`, look.id);
      if (open && rng.chance(0.7)) {
        if (["pending", "needs_rename"].includes(open.status)) await perform(world, model, { kind: "admin", reg: open.id, action: "reject" });
        else look = newFilter(world, owner);
      }
      const ops = Array.from({ length: rng.range(1, 2) }, () => ({ kind: "register", actor: owner.id, filter: look.id, name: "Hwarang" }));
      const others = rng.weighted([
        [5, [{ kind: "deleteFilter", actor: owner.id, filter: look.id }]],
        [3, [{ kind: "moderate", filter: look.id, action: "hide" }]],
        [3, reporters.map((r) => ({ kind: "report", actor: r.id, filter: look.id, reason: "spam" }))],
        [2, [{ kind: "deleteFilter", actor: owner.id, filter: look.id }, { kind: "moderate", filter: look.id, action: "hide" }]],
        [1, [{ kind: "moderate", filter: look.id, action: "hide" }, { kind: "moderate", filter: look.id, action: "show" }]],
      ]);
      ops.push(...others);
      const waiting = world.one("SELECT id FROM registrations WHERE filter_id = ? AND status = 'pending'", look.id);
      if (waiting && rng.chance(0.5)) ops.push({ kind: "admin", reg: waiting.id, action: rng.pick(["approve", "reject"]) });
      steps.push(`at once: ${ops.map(describe).join(" + ")}`);
      const answers = await Promise.all(ops.map((o) => perform(world, model, o)));
      steps.push(`  answers ${answers.map((r) => r.status).join(" ")}`);
      assert.ok(answers.every((r) => r.status < 500), `a server error: ${answers.map((r) => r.text).join(" | ")}`);
      answers.forEach((r, i) => {
        if (ops[i].kind !== "register") return;
        assert.ok([201, 402, 404, 409].includes(r.status), `register answered ${r.status} ${r.text}`);
        if (r.status !== 201) assert.ok(["points", "notFound", "hidden", "alreadyRequested"].includes(r.data.error), r.text);
        // A request the answer names is there, unless its look was deleted the moment after.
        else if (!world.one("SELECT 1 FROM registrations WHERE id = ?", r.data.id)) assert.equal(world.one("SELECT 1 FROM filters WHERE id = ?", look.id), null, `request ${r.data.id} is gone but its look is not`);
      });
      assert.deepEqual(wrong, [], "a request was written for a look that was gone or hidden");
      invariants(world);
      // The balance is the sum of the rows, and the rows say exactly this: what was given, less 200 for each request that
      // still stands (waiting, approved or shipped). Nothing else took points and nothing was left taken.
      const rows = world.one("SELECT COALESCE(SUM(delta), 0) AS n FROM points WHERE account_id = ?", owner.id).n;
      const standing = world.one(`SELECT COUNT(*) AS n FROM registrations WHERE account_id = ? AND status IN ${OPEN}`, owner.id).n;
      const me = (await call(world, "GET", "/v1/me", { token: owner.token })).data;
      assert.equal(me.points.available + me.points.pending, rows, "the balance is the sum of the rows");
      assert.equal(rows, given - RULES.pointsToSpend * standing, `points ${rows} of ${given} with ${standing} requests standing`);
    }
  });
});

// MARK: Lists

/** Every look in a list, page by page, failing on a repeat or a page that is not the next. */
async function walk(world, sort, token) {
  const seen = [];
  let cursor = "0";
  for (let pages = 0; cursor != null; pages++) {
    assert.ok(pages < 200, "the list never ends");
    const page = await call(world, "GET", `/v1/filters?sort=${sort}&cursor=${cursor}`, { token });
    assert.equal(page.status, 200, page.text);
    assert.ok(page.data.filters.length <= RULES.pageSize);
    if (page.data.next != null) assert.equal(page.data.filters.length, RULES.pageSize, "a page before the last is full");
    for (const f of page.data.filters) {
      assert.ok(!seen.includes(f.id), `${f.id} twice`);
      seen.push(f.id);
    }
    cursor = page.data.next;
  }
  return seen;
}

test("lists: pages never repeat or skip, keep their order, and leave out hidden, banned, blocked and reported looks", async () => {
  await forAll("lists", 25, async (rng, steps) => {
    const world = new World();
    const t = clock.t;
    const viewer = rng.chance(0.75) ? await newAccount(world) : null;
    const makers = [];
    for (let i = 0, n = rng.range(1, 8); i < n; i++) {
      const id = hexId(rng);
      const banned = rng.chance(0.15) ? 1 : 0;
      world.exec("INSERT INTO accounts (id, token_hash, nickname, nickname_key, country, banned, created_at, terms_at) VALUES (?, ?, ?, ?, 'KR', ?, 0, 0)",
        id, hexId(rng, 32), `Maker${i}x${id.slice(0, 4)}`, `maker${i}x${id.slice(0, 4)}`, banned);
      makers.push({ id, banned });
    }
    const fans = makers.map((m) => m.id);
    const filters = [];
    const times = [t - 30 * 86400, t - 8 * 86400, t - 86400, t - 60, t];
    for (let i = 0, n = rng.pick([0, 1, 19, 20, 21, 39, 40, 41, rng.range(0, 75)]); i < n; i++) {
      const maker = rng.pick(makers);
      const id = hexId(rng);
      const created = rng.pick(times);
      world.exec("INSERT INTO filters (id, account_id, city_id, city, country, recipe, hidden, created_at) VALUES (?, ?, ?, 'X', 'KR', '{}', ?, ?)",
        id, maker.id, 100000 + i, rng.chance(0.15) ? rng.pick([1, 2]) : 0, created);
      let recent = 0, likes = 0, uses = 0;
      for (const fan of fans) {
        for (const [table, odds] of [["likes", 0.35], ["uses", 0.25]]) {
          if (!rng.chance(odds)) continue;
          const at = rng.pick(times);
          world.exec(`INSERT INTO ${table} (filter_id, account_id, created_at) VALUES (?, ?, ?)`, id, fan, at);
          if (at >= t - RULES.recentWindow) recent++;
          if (table === "likes") likes++; else uses++;
        }
      }
      world.exec("UPDATE filters SET likes = ?, uses = ? WHERE id = ?", likes, uses, id);   // the score: the cron, below
      filters.push({ id, maker, created, score: likes + uses + RULES.recentWeight * recent, hidden: world.one("SELECT hidden FROM filters WHERE id = ?", id).hidden });
    }
    const blocked = new Set(), reported = new Set();
    if (viewer) {
      for (const m of makers) if (rng.chance(0.2)) { blocked.add(m.id); world.exec("INSERT INTO blocks (account_id, blocked_id, created_at) VALUES (?, ?, 0)", viewer.id, m.id); }
      for (const f of filters) if (rng.chance(0.1)) { reported.add(f.id); world.exec("INSERT INTO reports (filter_id, account_id, reason, created_at) VALUES (?, ?, 'spam', 0)", f.id, viewer.id); world.exec("UPDATE filters SET reports = reports + 1 WHERE id = ?", f.id); }
    }
    await rescore(world.env);
    steps.push(`${filters.length} looks, ${makers.length} makers, viewer ${!!viewer}, ${blocked.size} blocked, ${reported.size} reported`);
    const visible = (view) => filters.filter((f) => f.hidden === 0 && !f.maker.banned && !(view && (blocked.has(f.maker.id) || reported.has(f.id))));
    const byId = (a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0);
    const order = {
      new: (view) => visible(view).sort((a, b) => b.created - a.created || byId(a, b)).map((f) => f.id),
      popular: (view) => visible(view).sort((a, b) => b.score - a.score || b.created - a.created || byId(a, b)).map((f) => f.id),
    };
    for (const sort of ["new", "popular"]) {
      for (const view of viewer ? [null, viewer] : [null]) {
        const want = order[sort](view);
        assert.deepEqual(await walk(world, sort, view?.token), want, `${sort} for ${view ? "the viewer" : "anyone"}`);
        // Any cursor: the same slice of the same order, and `next` exactly when more is left.
        for (const cursor of [rng.int(want.length + 25), rng.pick(["-3", "abc", "1e2", "05", " 7", "2.9", "99999", ""])]) {
          const offset = Math.min(Math.max(parseInt(String(cursor), 10) || 0, 0), 2000);
          const page = await call(world, "GET", `/v1/filters?sort=${sort}&cursor=${encodeURIComponent(cursor)}`, { token: view?.token });
          assert.equal(page.status, 200);
          assert.deepEqual(page.data.filters.map((f) => f.id), want.slice(offset, offset + RULES.pageSize), `cursor ${JSON.stringify(cursor)}`);
          assert.equal(page.data.next, want.length > offset + RULES.pageSize ? String(offset + RULES.pageSize) : null);
        }
      }
    }
    // A maker's page and a look's own page show nothing hidden, banned or (for the viewer) reported.
    for (const m of makers) {
      const page = await call(world, "GET", `/v1/creators/${m.id}`, { token: viewer?.token });
      if (m.banned) { assert.equal(page.status, 404); continue; }
      const all = filters.filter((f) => f.maker === m && f.hidden === 0).sort((a, b) => b.created - a.created);
      const got = page.data.filters.map((f) => f.id);
      assert.ok(got.every((id) => all.some((f) => f.id === id) && !(viewer && reported.has(id))), "nothing hidden or reported");
      // The newest 60 are read, then the viewer's reported ones left out (ties at the 60th are in no set order).
      if (all.length <= 60) assert.deepEqual(got.sort(), all.filter((f) => !(viewer && reported.has(f.id))).map((f) => f.id).sort());
    }
    for (const f of filters) {
      const one = await call(world, "GET", `/v1/filters/${f.id}`);
      assert.equal(one.status, f.hidden === 0 && !f.maker.banned ? 200 : 404, `look ${f.id}`);
      if (one.status === 404) assert.equal((await call(world, "GET", `/v1/filters/${f.id}/photo/after`)).status, 404);
    }
  });
});

// MARK: Signed requests (App Attest assertions)

const uint = (major, n) => n < 24 ? [major << 5 | n] : n < 256 ? [major << 5 | 24, n] : [major << 5 | 25, n >> 8, n & 255];
function encode(value) {
  if (typeof value === "string") return Buffer.concat([Buffer.from(uint(3, Buffer.byteLength(value))), Buffer.from(value)]);
  if (value instanceof Uint8Array) return Buffer.concat([Buffer.from(uint(2, value.length)), value]);
  const entries = Object.entries(value);
  return Buffer.concat([Buffer.from(uint(5, entries.length)), ...entries.flatMap(([k, v]) => [encode(k), encode(v)])]);
}
const KEYS = [generateKeyPairSync("ec", { namedCurve: "P-256" }), generateKeyPairSync("ec", { namedCurve: "P-256" })];

/** An assertion as the app makes it. `flip` turns one bit of the signed data or of the signature's numbers (not the DER
 *  tags, see the todo below). ECDSA's nonce is OpenSSL's own, so the signature's bytes differ from run to run. */
function assertion({ key, token, method, path, body = "", time, counter, app = APP_ID, flip = null }) {
  const text = signedText({ method, path, bodyHash: shaHex(body), tokenHash: shaHex(token), time });
  const authData = Buffer.concat([sha(app), Buffer.from([0x40]), Buffer.from([(counter >>> 24) & 255, (counter >>> 16) & 255, (counter >>> 8) & 255, counter & 255])]);
  const signature = createSign("SHA256").update(sha(authData, sha(text))).sign(key.privateKey);
  if (flip != null) {
    const tags = new Set([0, 2, 4 + signature[3]]);
    const places = [...Array.from({ length: authData.length }, (_, i) => ["a", i]), ...Array.from({ length: signature.length }, (_, i) => ["s", i]).filter(([, i]) => !tags.has(i))];
    const [where, at] = places[flip % places.length];
    (where === "a" ? authData : signature)[at] ^= 1 << (flip % 8);
  }
  return encode({ signature, authenticatorData: authData });
}

test("popular: a look's week of likes lifts it at once, and the cron takes the lift away once that week has passed", async () => {
  const world = new World();
  const t = clock.t;
  const maker = "c".repeat(24), fans = Array.from({ length: 6 }, (_, i) => `fan${i}`.padEnd(24, "0"));
  for (const id of [maker, ...fans]) {
    world.exec("INSERT INTO accounts (id, token_hash, nickname, nickname_key, country, created_at, terms_at) VALUES (?, ?, ?, ?, 'KR', 0, 0)",
      id, `h${id}`, `N${id}`, `n${id}`);
  }
  const old = "a".repeat(24), fresh = "b".repeat(24);
  for (const [id, city, created] of [[old, 1, t - 40 * 86400], [fresh, 2, t - 86400]]) {
    world.exec("INSERT INTO filters (id, account_id, city_id, city, country, recipe, created_at) VALUES (?, ?, ?, 'X', 'KR', '{}', ?)", id, maker, city, created);
  }
  // The old look: four likes a month ago. The fresh one: two likes today, so 2 + 3 × 2 = 8 beats 4.
  fans.slice(0, 4).forEach((fan) => world.exec("INSERT INTO likes (filter_id, account_id, created_at) VALUES (?, ?, ?)", old, fan, t - 30 * 86400));
  fans.slice(4).forEach((fan) => world.exec("INSERT INTO likes (filter_id, account_id, created_at) VALUES (?, ?, ?)", fresh, fan, t));
  world.exec("UPDATE filters SET likes = (SELECT COUNT(*) FROM likes WHERE filter_id = filters.id)");
  await rescore(world.env);
  const score = (id) => world.one("SELECT score FROM filters WHERE id = ?", id).score;
  assert.deepEqual([score(old), score(fresh)], [4, 8]);
  assert.deepEqual(await walk(world, "popular"), [fresh, old]);
  // Eight days on, the fresh look's week has passed: until the cron runs the list may lag, after it the old look leads.
  clock.t += 8 * 86400;
  try {
    await rescore(world.env);
    assert.deepEqual([score(old), score(fresh)], [4, 2]);
    assert.deepEqual(await walk(world, "popular"), [old, fresh]);
    // A score that is only its counts is left alone (the cron reads just the looks it can still bring down).
    assert.equal(world.one("SELECT COUNT(*) AS n FROM filters WHERE score != likes + uses").n, 0);
  } finally {
    clock.t = t;
  }
});

test("photo backup: a failed backup write or delete is put right by the cron, so the backup ends up matching the main bucket", async () => {
  const BACKUP_SYNC = "backup-sync/";   // the marker prefix in src/index.js
  const main = new FakeR2(), copy = new FailingR2();
  const env = { PHOTOS: main, PHOTOS_BACKUP: copy };
  const store = withPhotoBackup(env).PHOTOS;
  const bytes = (n) => new Uint8Array([0xff, 0xd8, n]);
  const has = (bucket, key) => bucket.objects.has(key);
  await store.put("photos/a/after.jpg", bytes(1));
  await store.put("photos/b/after.jpg", bytes(2));
  assert.ok(has(copy, "photos/a/after.jpg") && has(copy, "photos/b/after.jpg"));
  // The backup is down: a new photo is not copied, a removed one stays there; each leaves a marker.
  copy.failing = true;
  await store.put("photos/c/after.jpg", bytes(3));
  await store.delete(["photos/a/after.jpg"]);
  assert.ok(!has(copy, "photos/c/after.jpg") && has(copy, "photos/a/after.jpg"));
  assert.deepEqual([...main.objects.keys()].filter((k) => k.startsWith(BACKUP_SYNC)).sort(), [`${BACKUP_SYNC}photos/a/after.jpg`, `${BACKUP_SYNC}photos/c/after.jpg`]);
  // Still down at the cron: the markers stay for the next run.
  await syncPhotoBackup(env);
  assert.equal([...main.objects.keys()].filter((k) => k.startsWith(BACKUP_SYNC)).length, 2);
  // Back up: the cron copies what is missing, removes what was removed, and drops its markers.
  copy.failing = false;
  await syncPhotoBackup(env);
  assert.deepEqual([...copy.objects.keys()].sort(), ["photos/b/after.jpg", "photos/c/after.jpg"]);
  assert.deepEqual([...main.objects.keys()].sort(), ["photos/b/after.jpg", "photos/c/after.jpg"]);
  // The main bucket lost a photo: it is read from the backup.
  main.objects.delete("photos/b/after.jpg");
  assert.deepEqual(new Uint8Array(await (await store.get("photos/b/after.jpg")).arrayBuffer()), bytes(2));
  assert.equal(await store.get("photos/z/after.jpg"), null);
});

test("signatures: only an untouched assertion for this account, request and body, within five minutes, with a new counter, is proven", async () => {
  await forAll("signatures", 30, async (rng, steps) => {
    const world = new World({ attest: true });
    const maker = await newAccount(world, { staff: true });
    const person = await newAccount(world), other = await newAccount(world);
    const keyIds = KEYS.map((k, i) => `key${i}-${hexId(rng, 4)}`);
    KEYS.forEach((k, i) => world.exec("INSERT INTO attest_keys (key_id, account_id, public_key, counter, created_at) VALUES (?, ?, ?, 0, 0)",
      keyIds[i], i === 0 ? person.id : other.id, k.publicKey.export({ type: "spki", format: "der" }).toString("base64")));
    const looks = [newFilter(world, maker), newFilter(world, maker)];
    let stored = 0;
    for (let s = 0; s < 14; s++) {
      const look = rng.pick(looks);
      const method = rng.pick(["PUT", "POST"]);
      const path = `/v1/filters/${look.id}/${method === "PUT" ? "like" : "use"}`;
      const mutations = rng.weighted([[3, []], [6, [rng.pick(MUTATIONS)]], [2, [rng.pick(MUTATIONS), rng.pick(MUTATIONS)]]]);
      // What is signed, and what is sent; the mutations change one or the other.
      const c = { key: KEYS[0], keyId: keyIds[0], token: person.token, method, path, body: "", time: clock.t, counter: stored + rng.range(1, 3), app: APP_ID,
        send: { method, path, body: undefined, timeHeader: null }, flip: null };
      for (const m of mutations) m.apply(c, rng, { stored, keyIds, looks });
      const header = c.send.timeHeader ?? String(c.time);
      const numeric = Number(header);
      const inWindow = Math.abs(clock.t - numeric) <= 300;
      const keyKept = c.keyId === keyIds[0];
      const valid = inWindow && keyKept && c.key === KEYS[0] && c.flip == null && numeric === c.time && c.counter > stored && c.app === APP_ID
        && c.method === c.send.method && c.path === c.send.path.split("?")[0] && c.token === person.token && c.body === (c.send.body ?? "");
      steps.push(`${method} ${look.id.slice(0, 6)} counter ${c.counter} (kept ${stored}) time ${header} (now ${clock.t}) ${mutations.map((m) => m.name).join(", ") || "untouched"}`);
      const bytes = assertion(c);
      const headers = { "x-bokki-key": c.keyId, "x-bokki-time": header, "x-bokki-assertion": bytes.toString("base64") };
      const sent = await call(world, c.send.method, c.send.path, { token: person.token, headers, ...(c.send.body !== undefined && { raw: c.send.body }) });
      assert.equal(sent.status, 200, sent.text);
      const kept = world.one("SELECT counter FROM attest_keys WHERE key_id = ?", keyIds[0]).counter;
      assert.equal(kept, valid ? c.counter : stored, valid ? "a good assertion is proven (its counter kept)" : "a bad assertion must not be proven");
      assert.equal(!!sent.data.rekey, inWindow && !keyKept, "rekey exactly when the key is not this account's");
      stored = kept;
      if (rng.chance(0.2)) clock.t += rng.range(1, 400);
    }
  });
});

const MUTATIONS = [
  { name: "signed time within 5 min", apply: (c, rng) => { c.time += rng.range(-300, 300); } },
  { name: "signed time out of window", apply: (c, rng) => { c.time += rng.pick([-1, 1]) * rng.range(301, 4000); } },
  { name: "time header spelled differently", apply: (c, rng) => { const t = c.time; c.send.timeHeader = rng.pick([`${t}.0`, `+${t}`, `0${t}`]); } },
  { name: "time header not the signed time", apply: (c, rng) => { c.send.timeHeader = String(c.time + rng.pick([-1, 1, 60])); } },
  { name: "time header garbage", apply: (c, rng) => { c.send.timeHeader = rng.pick(["", "soon", "NaN", "1e99", "0x10"]); } },
  { name: "a bit flipped", apply: (c, rng) => { c.flip = rng.int(1 << 16); } },
  { name: "counter reused", apply: (c, rng, { stored }) => { c.counter = rng.range(Math.max(0, stored - 2), stored); } },
  { name: "another app", apply: (c) => { c.app = "4FWG8XXYM7.com.other.app"; } },
  { name: "signed for another path", apply: (c, rng, { looks }) => { c.path = `/v1/filters/${c.path.includes(looks[0].id) ? looks[1].id : looks[0].id}/like`; } },
  { name: "signed for another method", apply: (c) => { c.method = c.method === "PUT" ? "DELETE" : "GET"; } },
  { name: "signed with another token", apply: (c) => { c.token = "f".repeat(64); } },
  { name: "body sent unsigned", apply: (c) => { c.send.body = "{}"; } },
  { name: "body signed and sent", apply: (c) => { c.body = "{\"a\":1}"; c.send.body = "{\"a\":1}"; } },
  { name: "another account's key", apply: (c, rng, { keyIds }) => { c.keyId = keyIds[1]; c.key = KEYS[1]; } },
  { name: "signed by another key", apply: (c) => { c.key = KEYS[1]; } },
  { name: "unknown key", apply: (c) => { c.keyId = "nobody"; } },
  { name: "query string added", apply: (c) => { c.send.path = `${c.send.path}?x=1`; } },
];

// The signature's DER is a SEQUENCE of two INTEGERs: any other tag byte is refused (attest.js rawSignature).
test("signatures: a signature whose DER tags are changed is refused", async () => {
  const { checkAssertion } = await import("../src/attest.js");
  const key = KEYS[0];
  const spki = key.publicKey.export({ type: "spki", format: "der" }).toString("base64");
  const text = signedText({ method: "PUT", path: "/x", bodyHash: shaHex(""), tokenHash: shaHex("t"), time: 1 });
  const authData = Buffer.concat([sha(APP_ID), Buffer.from([0x40, 0, 0, 0, 1])]);
  const signature = createSign("SHA256").update(sha(authData, sha(text))).sign(key.privateKey);
  for (const at of [0, 2, 4 + signature[3]]) {
    const changed = Buffer.from(signature);
    changed[at] ^= 0x01;
    await assert.rejects(checkAssertion({ APP_ID }, spki, encode({ signature: changed, authenticatorData: authData }).toString("base64"), text));
  }
  // Bytes after the signature are not part of it either.
  await assert.rejects(checkAssertion({ APP_ID }, spki, encode({ signature: Buffer.concat([signature, Buffer.from([0])]), authenticatorData: authData }).toString("base64"), text));
});

// MARK: Garbage in

const FIELDS = ["nickname", "country", "acceptTerms", "lookId", "filterId", "name", "reason", "signedTransaction", "attest", "action", "note", "ids", "version", "keyId", "attestation", "challenge", "__proto__", "constructor"];
const STRINGS = ["", " ", "KR", "kr", "ZZ", "US", "Hwarang", "U_MO_C", "admin", "a".repeat(17), "x".repeat(5000), "한글", "😀", "\u0000", "‮", "null", "true", "0",
  "approve", "reject", "rename", "hide", "show", "ban", "remove", "spam", "h.e30.s", jws("123"), jws("1 2"), "0".repeat(24), "f".repeat(64)];

function randomJSON(rng, depth = 0, ids = []) {
  return rng.weighted([
    [2, () => null], [2, () => rng.chance(0.5)], [3, () => rng.pick([0, -1, 1.5, 1e308, -0, 2 ** 53 + 1, 1835329, 200])],
    [5, () => rng.chance(0.3) && ids.length ? rng.pick(ids) : rng.pick(STRINGS)],
    [depth < 3 ? 2 : 0, () => Array.from({ length: rng.int(4) }, () => randomJSON(rng, depth + 1, ids))],
    [depth < 3 ? 4 : 0, () => Object.fromEntries(Array.from({ length: rng.int(5) }, () => [rng.pick(FIELDS), randomJSON(rng, depth + 1, ids)]))],
  ])();
}

function randomBody(rng, ids) {
  return rng.weighted([
    [10, () => ({ body: randomJSON(rng, 0, ids) })],
    [2, () => ({ raw: rng.pick(["{", "{\"a\":", "[]", "null", "\"x\"", "1", "nan", "{}{}", "\u0000\u0001", "{\"nickname\":\"x\"}garbage"]) })],
    [1, () => ({ raw: new Uint8Array(Array.from({ length: rng.int(200) }, () => rng.int(256))) })],
    [1, () => ({ raw: "{\"note\":\"" + "y".repeat(RULES.maxJSON) + "\"}" })],
    [1, () => ({ raw: jpeg(rng.pick([0, 1, 512, 1080, 4000]), rng.pick([0, 512, 900])) })],
    [1, () => {
      const form = new FormData();
      if (rng.chance(0.8)) form.append("meta", rng.chance(0.5) ? JSON.stringify(randomJSON(rng, 1, ids)) : rng.pick(["{", "[]", "null", "{\"cityId\":1835329,\"recipe\":{\"warmth\":0.05}}"]));
      for (const which of ["after", "before"]) if (rng.chance(0.7)) form.append(which, new Blob([rng.chance(0.5) ? jpeg() : new Uint8Array([1, 2, 3])]), `${which}.jpg`);
      return { form };
    }],
    [2, () => ({})],
  ])();
}

const ROUTES = [
  ["POST", "/v1/accounts"], ["GET", "/v1/me"], ["PUT", "/v1/me"], ["DELETE", "/v1/me"], ["POST", "/v1/me/paid"], ["POST", "/v1/me/attest"],
  ["POST", "/v1/attest/challenge"], ["PUT", "/v1/me/avatar"], ["DELETE", "/v1/me/avatar"], ["GET", "/v1/creators/:a"], ["GET", "/v1/creators/:a/avatar"],
  ["POST", "/v1/creators/:a/avatar/report"], ["GET", "/v1/filters?sort=:s&cursor=:s"], ["POST", "/v1/filters"], ["GET", "/v1/filters/:f"],
  ["DELETE", "/v1/filters/:f"], ["GET", "/v1/filters/:f/photo/:s"], ["PUT", "/v1/filters/:f/like"], ["DELETE", "/v1/filters/:f/like"],
  ["POST", "/v1/filters/:f/use"], ["POST", "/v1/filters/:f/report"], ["PUT", "/v1/blocks/:a"], ["DELETE", "/v1/blocks/:a"], ["POST", "/v1/unlocks"],
  ["POST", "/v1/registrations"], ["PUT", "/v1/registrations/:r"], ["GET", "/v1/admin/registrations?status=:s"], ["POST", "/v1/admin/registrations/:r"],
  ["GET", "/v1/admin/approved"], ["POST", "/v1/admin/shipped"], ["GET", "/v1/admin/filters?recent=:s"], ["POST", "/v1/admin/filters/:f"],
  ["GET", "/v1/admin/filters/:f/photo/:s"], ["POST", "/v1/admin/accounts/:a"], ["GET", "/v1/admin/avatars"], ["POST", "/v1/admin/avatars/:a"],
  ["GET", "/v1/admin/attest"], ["GET", "/v1/admin/points"], ["GET", "/admin"], ["PATCH", "/v1/me"], ["GET", "/v1/nothing/:s"], ["GET", "/:s"],
];
const SEGMENTS = ["", "x", "..", "%00", "%2F", "after", "before", "popular", "new", "0".repeat(24), "g".repeat(24), "A".repeat(24), "-1", "1e3", "%F0%9F%98%80", "a%20b"];

test("garbage in: any route, token, header or body gets an answer, a JSON error for every refusal, never a server error, and a refusal changes nothing", async () => {
  let world, people, ids;
  const reset = async () => {
    world = new World();
    people = [];
    for (const opts of [{}, { terms: false }, { paid: true }, { ageDays: 0 }]) people.push(await newAccount(world, opts));
    const banned = await newAccount(world);
    world.exec("UPDATE accounts SET banned = 1 WHERE id = ?", banned.id);
    people.push(banned);
    const looks = people.slice(0, 3).map((p) => newFilter(world, p).id);
    world.exec("INSERT INTO points (account_id, delta, kind, ref, available_at, created_at) VALUES (?, 1000, 'test', 'g', 0, 0)", people[2].id);
    const reg = await call(world, "POST", "/v1/registrations", { token: people[2].token, body: { filterId: looks[2], name: "Hwarang", country: "KR" } });
    assert.equal(reg.status, 201, reg.text);
    ids = [...people.map((p) => p.id), ...looks, reg.data.id];
  };
  await forAll("garbage", 600, async (rng, steps, i) => {
    if (i % 100 === 0 || !world) await reset();
    const [method, template] = rng.weighted([[1, ["PUT", "/v1/me"]], [1, ["POST", "/v1/registrations"]], [12, rng.pick(ROUTES)], [1, [rng.pick(["GET", "POST", "PUT", "DELETE", "HEAD", "OPTIONS"]), rng.pick(ROUTES)[1]]]]);
    const path = template.replace(/:([afrs])/g, (_, kind) => {
      if (kind === "s" || rng.chance(0.15)) return rng.pick(SEGMENTS);
      return rng.chance(0.8) ? rng.pick(ids) : hexId(rng);
    });
    const token = rng.weighted([[6, rng.pick(people).token], [2, ADMIN], [1, undefined], [1, rng.pick(["", "x", "f".repeat(64), "Bearer", ADMIN.slice(1), people[0].token.toUpperCase()])]]);
    const headers = {};
    if (rng.chance(0.2)) Object.assign(headers, { "x-bokki-key": rng.pick(["k", "", "=="]), "x-bokki-time": rng.pick(["0", String(clock.t), "x"]), "x-bokki-assertion": rng.pick(["", "AAAA", "oA==", "%%%"]) });
    if (rng.chance(0.15)) headers["content-type"] = rng.pick(["text/plain", "multipart/form-data", "multipart/form-data; boundary=x", "application/json; charset=utf-16"]);
    let payload = method === "GET" || method === "HEAD" ? {} : randomBody(rng, ids);
    // A request with a good name and country, so its other fields are what is tried.
    if (method === "POST" && path === "/v1/registrations" && rng.chance(0.7)) {
      payload = { body: { name: "Hwarang", country: "KR", filterId: rng.chance(0.3) ? rng.pick(ids) : randomJSON(rng, 1, ids) } };
    }
    // The profile edit takes several fields at once; mix good and bad ones often.
    if (method === "PUT" && path === "/v1/me" && rng.chance(0.7)) {
      payload = { body: Object.fromEntries([["nickname", rng.pick(["Fresh_Name", "admin", "x", "U_MO_C", people[1].nickname ?? "Other_One", 5])], ["country", rng.pick(["US", "ZZ", "kr", 1])], ["acceptTerms", true]].filter(() => rng.chance(0.7))) };
    }
    steps.push(`${method} ${path} token=${token === ADMIN ? "admin" : token?.slice(0, 6)} ${JSON.stringify(payload).slice(0, 200)} ${JSON.stringify(headers)}`);
    const before = world.snapshot();
    const got = await call(world, method, path, { token, headers, ...payload });
    assert.ok(got.status < 500, `server error ${got.status}: ${got.text.slice(0, 300)}`);
    const media = /^\/v1\/(filters\/[^/]+\/photo|creators\/[^/]+\/avatar$|admin\/filters\/[^/]+\/photo|admin\/avatars\/[0-9a-f]{24}$)/.test(path.split("?")[0]) || path === "/admin";
    if (got.status >= 400 || !media) {
      if (method !== "HEAD") {
        assert.match(got.type, /application\/json/, `not JSON: ${got.status} ${got.text.slice(0, 100)}`);
        if (got.status >= 400) assert.ok(typeof got.data.error === "string" && typeof got.data.message === "string" && got.data.message.length > 0, got.text);
      }
    }
    if (got.status >= 400) assert.equal(world.snapshot(), before, `refused with ${got.status} ${got.text.slice(0, 120)} but changed D1`);
    invariants(world);
  }, { fresh: (i) => i % 100 === 0 });
});

// MARK: Day limits

test("day limits: five new accounts per address a day (wrong or taken names not counted), however many come at once", async () => {
  await forAll("limits", 25, async (rng, steps) => {
    const world = new World();
    const made = new Map(); // address|day -> accounts made
    const taken = new Set();
    for (let s = 0; s < 10; s++) {
      if (rng.chance(0.25)) { clock.t += rng.pick([3600, 86400]); steps.push("time"); continue; }
      const ip = `192.0.2.${rng.int(3)}`;
      const k = rng.weighted([[3, 1], [2, rng.range(2, 9)]]);
      const asks = Array.from({ length: k }, () => rng.weighted([[5, {}], [1, { nickname: "x" }], [1, { country: "ZZ" }], [1, { nickname: taken.size ? rng.pick([...taken]) : "Taken_One" }], [1, { nickname: `Pick${hexId(rng, 3)}` }]]));
      steps.push(`${ip}: ${k} at once ${JSON.stringify(asks)}`);
      const key = `${ip}|${Math.floor(clock.t / 86400)}`;
      const before = made.get(key) ?? 0;
      const answers = await Promise.all(asks.map((body) => call(world, "POST", "/v1/accounts", { ip, body: { country: "KR", ...body } })));
      let ok = 0;
      answers.forEach((r, j) => {
        assert.ok([201, 400, 409, 429].includes(r.status), r.text);
        if (r.status === 201) { ok++; if (asks[j].nickname) taken.add(asks[j].nickname); }
        if (asks[j].nickname === "x" || asks[j].country === "ZZ") assert.equal(r.status, 400);
      });
      made.set(key, before + ok);
      assert.ok(before + ok <= RULES.accountsPerIPPerDay, `${before + ok} accounts from one address in a day`);
      // One at a time, a good request is made exactly while there is room.
      if (k === 1 && answers[0].status !== 400 && answers[0].status !== 409) assert.equal(answers[0].status, before < RULES.accountsPerIPPerDay ? 201 : 429);
    }
    const rows = world.one("SELECT COUNT(*) AS n FROM accounts").n;
    assert.equal(rows, [...made.values()].reduce((s, n) => s + n, 0), "every 201 is an account, every refusal left none");
  });
});

test("day limits: ten shares and twenty reports a person a day, counted again the next day", async () => {
  await forAll("share-limits", 6, async (rng, steps) => {
    const world = new World();
    const a = await newAccount(world);
    const maker = await newAccount(world);
    const looks = Array.from({ length: 30 }, () => newFilter(world, maker));
    for (let day = 0; day < 2; day++) {
      const shares = [];
      for (let i = 0; i < 12; i++) {
        const form = new FormData();
        form.append("meta", JSON.stringify({ cityId: KR_CITIES[(day * 12 + i + 7) % KR_CITIES.length], recipe: { warmth: 0.04 } }));
        form.append("after", new Blob([jpeg()]), "a.jpg");
        form.append("before", new Blob([jpeg()]), "b.jpg");
        shares.push(form);
      }
      const answers = rng.chance(0.5)
        ? await Promise.all(shares.map((form) => call(world, "POST", "/v1/filters", { token: a.token, form })))
        : await shares.reduce(async (p, form) => [...(await p), await call(world, "POST", "/v1/filters", { token: a.token, form })], Promise.resolve([]));
      steps.push(`day ${day}: shares ${answers.map((r) => r.status)}`);
      assert.equal(answers.filter((r) => r.status === 201).length, RULES.uploadsPerDay);
      assert.ok(answers.every((r) => r.status === 201 || r.status === 429));
      const reports = await Promise.all(looks.slice(0, 25).map((f) => call(world, "POST", `/v1/filters/${f.id}/report`, { token: a.token, body: {} })));
      assert.equal(reports.filter((r) => r.status === 200).length, day === 0 ? RULES.reportsPerDay : Math.min(RULES.reportsPerDay, 25));
      clock.t += 86400;
      invariants(world);
    }
  });
});

// MARK: Names

const PIECES = ["a", "Z", "q", "0", "9", "_", ".", " ", "  ", "é", "é", "ø", "ß", "ı", "İ", "한", "글", "ก", "ิ", "้", "ع", "Ж", "ℱ", "ℍ", "𝐟", "Ｆ",
  "😀", "👍🏽", "​", "‍", "‮", "⁦", " ", "\u0000", "\n", "️", "́", "́́́", "-", "'", "$", "@", "!", "|", "1", "3", "4", "5", "7"];

function randomName(rng) {
  if (rng.chance(0.3)) {
    // Near the edges of the nickname rules: ASCII letters, digits and the two symbols, 1 to 18 long.
    return Array.from({ length: rng.range(1, 18) }, (_, i) => rng.pick(i === 0 && rng.chance(0.7) ? ["a", "B", "z"] : ["a", "B", "z", "Q", "0", "7", "_", "."])).join("");
  }
  return Array.from({ length: rng.range(0, 14) }, () => rng.pick(PIECES)).join("");
}

/** The nickname rules as docs/community.md words them, written apart from names.js: the shape only (words are shared). */
function nicknameShape(text) {
  if (text === "") return "empty";
  if (!/^[A-Za-z0-9_.]+$/.test(text)) return "characters";
  if (text.length < 3) return "tooShort";
  if (text.length > 16) return "tooLong";
  if (!/^[A-Za-z]/.test(text)) return "start";
  if (/[_.]$/.test(text) || /[_.][_.]/.test(text)) return "symbols";
  return null;
}

test("names: a nickname or registered name is taken exactly when the shared rules allow it, one nickname per spelling", async () => {
  const world = new World();
  const paid = await newAccount(world, { paid: true });
  world.exec("INSERT INTO points (account_id, delta, kind, ref, available_at, created_at) VALUES (?, 1000000, 'test', 'n', 0, 0)", paid.id);
  await forAll("names", 300, async (rng, steps) => {
    const name = randomName(rng);
    steps.push(JSON.stringify(name));
    const problem = nicknameProblem(name);
    const shape = nicknameShape(name);
    if (shape) assert.equal(problem, shape, "the nickname's shape");
    else assert.ok([null, "reserved", "notAllowed"].includes(problem), String(problem));
    const made = await call(world, "POST", "/v1/accounts", { body: { nickname: name, country: "KR" } });
    // No nickname at all is the default one (docs/community.md); anything else is checked.
    if (name === "") assert.equal(made.status, 201);
    else if (problem) assert.deepEqual([made.status, made.data.error], [400, problem]);
    else {
      assert.ok(made.status === 201 || made.status === 409, made.text);
      // Another spelling of the same letters is the same nickname.
      const flipped = [...name].map((c) => (rng.chance(0.5) ? c.toUpperCase() : c.toLowerCase())).join("");
      assert.equal((await call(world, "POST", "/v1/accounts", { body: { nickname: flipped, country: "KR" } })).status, 409, `${flipped} after ${name}`);
    }
    // A registered name: tidied, 1 to 20 characters, nothing that breaks a line of text, at most two marks on a letter.
    const reg = registrationProblem(name);
    assert.equal(registrationProblem(tidied(name)), reg, "tidying first changes nothing");
    assert.equal(tidied(tidied(name)), tidied(name));
    if (!reg) {
      const t = tidied(name);
      const graphemes = [...new Intl.Segmenter(undefined, { granularity: "grapheme" }).segment(t)].map((g) => g.segment);
      assert.ok(graphemes.length >= 1 && graphemes.length <= 20, "1 to 20 characters");
      assert.ok(!/[\u0000-\u001f\u007f​-‏‪-‮⁦-⁩︀-️ \n]/u.test(t), "no invisible or direction characters");
      assert.ok(!/\p{Emoji_Presentation}/u.test(t), "no emoji");
      assert.ok(graphemes.every((g) => (g.match(/\p{Mn}|\p{Me}/gu) ?? []).length <= 2), "at most two marks a letter");
      assert.ok(!t.startsWith(" ") && !t.endsWith(" ") && !t.includes("  "));
    }
    const f = newFilter(world, paid);
    const sent = await call(world, "POST", "/v1/registrations", { token: paid.token, body: { filterId: f.id, name, country: "KR" } });
    if (reg) assert.deepEqual([sent.status, sent.data.error], [400, reg]);
    else {
      assert.equal(sent.status, 201, sent.text);
      assert.equal(sent.data.name, tidied(name), "kept tidied");
    }
  });
});

const ALLOWED = nameRules.allow;
const LEET_BACK = Object.entries(nameRules.leet).reduce((m, [digit, letter]) => ({ ...m, [letter]: [...(m[letter] ?? []), digit] }), {});

/** The disguises docs/community.md says the word filter sees through: case, leet digits and signs, `_` and `.` between
 *  letters, a letter said three or more times, accents, and full-width letters. */
function disguise(rng, word, { repeats = true } = {}) {
  let out = "";
  for (const ch of word) {
    let c = rng.weighted([
      [5, ch], [2, ch.toUpperCase()], [2, LEET_BACK[ch] ? rng.pick(LEET_BACK[ch]) : ch], [1, `${ch}\u0301`],
      [1, String.fromCodePoint(0xff41 + ch.charCodeAt(0) - 97)], [repeats ? 1 : 0, ch.repeat(3)],
    ]);
    if (out && rng.chance(0.15)) c = rng.pick(["_", "."]) + c;
    out += c;
  }
  return out;
}

const DISGUISE_WORDS = nameRules.anywhere.filter((w) => /^[a-z]+$/.test(w) && w.length >= 4 && !ALLOWED.some((a) => a.includes(w) || w.includes(a)));

test("names: a listed word in any of the documented disguises is refused, inside a longer name too", async () => {
  await forAll("disguises", 1500, async (rng, steps) => {
    const word = rng.pick(DISGUISE_WORDS);
    const name = `${rng.pick(["", "my", "Zz"])}${disguise(rng, word, { repeats: false })}${rng.pick(["", "99", "Q"])}`;
    steps.push(`${word} -> ${JSON.stringify(name)}`);
    assert.equal(isClean(name), false, "the word is seen");
    assert.ok(["notAllowed", "tooLong"].includes(registrationProblem(name)), String(registrationProblem(name)));
  });
});

// docs/community.md: "같은 글자 3번 이상 반복은 2번으로". names.js squeezes every run to one letter, and only for words with
// no double letter, so a word with a double letter ("driehoogachterwonen", "asshole") said with any letter three times
// gets through. The fix is in names.js and NameRules.swift together (outside this file); until then this is a todo.
test("names: a listed word with a letter said three or more times is refused", async () => {
  await forAll("repeats", 400, async (rng, steps) => {
    const word = rng.pick(DISGUISE_WORDS);
    const at = rng.int(word.length);
    const name = word.slice(0, at) + word[at].repeat(rng.range(3, 4)) + word.slice(at + 1);
    steps.push(`${word} -> ${JSON.stringify(name)}`);
    assert.equal(isClean(name), false, "the word is seen");
  });
});

const FOLD_LETTERS = { o: ["ø", "ǿ"], l: ["ł"], d: ["đ", "ð"], i: ["ı"], ss: ["ß"] };
const MARKS = ["\u0301", "\u0300", "\u0323", "\u0308"];

test("names: the word check reads a name the same whatever its Unicode form or accents on the fold letters", async () => {
  await forAll("fold", 1200, async (rng, steps) => {
    // A listed word with some letters swapped for fold-list letters (ø for o, ł for l, ß for ss...), some with an accent.
    const word = rng.pick(DISGUISE_WORDS);
    let name = word.replace(/ss|[oldi]/g, (m) => (rng.chance(0.6) ? rng.pick(FOLD_LETTERS[m]) + (rng.chance(0.5) ? rng.pick(MARKS) : "") : m));
    if (rng.chance(0.3)) name = name.toUpperCase();
    steps.push(`${word} -> ${JSON.stringify(name)} NFC ${JSON.stringify(name.normalize("NFC"))}`);
    for (const form of [name, name.normalize("NFC"), name.normalize("NFD"), name.normalize("NFKC")]) {
      assert.equal(isClean(form), false, `${JSON.stringify(form)} (${[...form].map((c) => c.codePointAt(0).toString(16)).join(" ")}) is read as ${word}`);
    }
  });
});

// MARK: Sharing a look: what is taken

test("sharing: a look is taken exactly when its city, base look and recipe pass the rules", async () => {
  const world = new World();
  const people = { KR: await newAccount(world, { country: "KR" }), FR: await newAccount(world, { country: "FR" }) };
  const krBase = baseFile.looks.find((l) => l.country === "KR").id, frBase = baseFile.looks.find((l) => l.country === "FR").id;
  const bundledCity = cityFile.cities.find((c) => bundledNames.has(c[1].toLowerCase()) && c[2] === "KR")[0];
  await forAll("sharing", 250, async (rng, steps, i) => {
    const who = rng.pick(["KR", "FR"]);
    const a = people[who];
    if (i % 9 === 0) { world.exec("DELETE FROM limits"); world.exec("DELETE FROM filters"); }
    const cityId = rng.weighted([
      [5, rng.pick(KR_CITIES)], [2, cityFile.cities.find((c) => c[2] === "FR" && !bundledNames.has(c[1].toLowerCase()))[0]], [1, bundledCity],
      [1, rng.pick([0, -1, 1.5, "1835329", "abc", null, true, [1835329], {}])], [1, 999999999],
    ]);
    const baseId = rng.weighted([[4, null], [3, krBase], [2, frBase], [1, rng.pick(["", "nope", 3, {}, false])]]);
    const recipe = rng.weighted([
      [5, { warmth: rng.pick([0.01, 0.05, 9, -9]), contrast: rng.pick([0, 0.1]) }], [1, {}], [1, { warmth: 0 }], [1, rng.pick([null, "x", 5, [], { nonsense: 1 }])],
    ]);
    const meta = { cityId, ...(baseId !== undefined && { baseId }), recipe };
    steps.push(`${who} ${JSON.stringify(meta)}`);
    // What the rules say, worked out here from the shared files.
    let want = 201, code;
    const city = cities.get(Number(cityId));
    const base = baseId == null ? null : bases.get(baseId);
    if (!city) [want, code] = [400, "city"];
    else if (baseId != null && !base) [want, code] = [400, "base"];
    else if (city.country !== (base ? base.country : who)) [want, code] = [400, "city"];
    else if (bundledNames.has(city.name.toLowerCase())) [want, code] = [400, "city"];
    else {
      const clean = cleanRecipe(recipe);
      if (!clean || isIdentity(clean)) [want, code] = [400, "recipe"];
      else if (world.one("SELECT 1 FROM filters WHERE account_id = ? AND city_id = ?", a.id, city.id)) [want, code] = [409, "cityTaken"];
    }
    const form = new FormData();
    form.append("meta", JSON.stringify(meta));
    form.append("after", new Blob([jpeg()]), "a.jpg");
    form.append("before", new Blob([jpeg()]), "b.jpg");
    const got = await call(world, "POST", "/v1/filters", { token: a.token, form });
    assert.equal(got.status, want, got.text);
    if (code) assert.equal(got.data.error, code);
    else {
      assert.equal(got.data.cityId, city.id);
      assert.equal(got.data.cityCountry, city.country);
    }
  }, { fresh: (i) => i % 9 === 0 });
});
