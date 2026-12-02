// App Attest end to end, with a test root in Apple's place (the Worker accepts it only with ALLOW_DEV_ATTEST). Real
// attestations come only from real devices.
import { after, before, test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createHash, createSign, generateKeyPairSync, randomBytes } from "node:crypto";
import { existsSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { createTestHarness } from "wrangler";
import { cbor, signedText } from "../src/attest.js";

const ADMIN = "a".repeat(40), APP_ID = "4FWG8XXYM7.com.bokki.filter";
const work = existsSync("/Volumes/BOKKIFilterWork") ? "/Volumes/BOKKIFilterWork/server" : tmpdir();
const sha = (...parts) => createHash("sha256").update(Buffer.concat(parts.map((p) => Buffer.from(p)))).digest();
let mf, dir, db;

const openssl = (...args) => execFileSync("openssl", args, { cwd: dir, stdio: ["ignore", "pipe", "ignore"] });
const pem = (name) => readFileSync(join(dir, name), "utf8");
const der = (name) => Buffer.from(pem(name).replace(/-----[^-]+-----|\s/g, ""), "base64");
function authority(name, curve, issuer) {
  openssl("ecparam", "-name", curve, "-genkey", "-noout", "-out", `${name}.key`);
  writeFileSync(join(dir, `${name}.ext`), "basicConstraints=critical,CA:TRUE\n");
  openssl("req", "-new", "-key", `${name}.key`, "-subj", `/CN=Test ${name}`, "-out", `${name}.csr`);
  openssl("x509", "-req", "-in", `${name}.csr`, "-sha384", "-days", "2", "-extfile", `${name}.ext`, "-out", `${name}.pem`,
    ...(issuer ? ["-CA", `${issuer}.pem`, "-CAkey", `${issuer}.key`, "-set_serial", "2"] : ["-signkey", `${name}.key`]));
}

before(async () => {
  dir = mkdtempSync(join(work, "attest-"));
  authority("root", "secp384r1");
  authority("middle", "secp384r1", "root");
  authority("stranger", "secp384r1");
  execFileSync("npx", ["wrangler", "deploy", "--dry-run", "--outdir", join(dir, "dist")], { stdio: "ignore" });
  mf = createTestHarness({ root: fileURLToPath(new URL("..", import.meta.url)), workers: [{
    configPath: "wrangler.toml",
    prebuiltWorkerDir: join(dir, "dist"),
    vars: { ATTEST_REQUIRED: "1" },
    secrets: { ADMIN_TOKEN: ADMIN, IP_SALT: "test", ATTEST_KEY: "k".repeat(40), ALLOW_DEV_ATTEST: "1", ATTEST_TEST_ROOT: pem("root.pem") },
  }] });
  await mf.listen();
  db = (await mf.getWorker().getEnv()).DB;
  for (const file of readdirSync(new URL("../migrations/", import.meta.url)).filter((f) => f.endsWith(".sql")).sort()) {
    const sql = readFileSync(new URL(`../migrations/${file}`, import.meta.url), "utf8").replace(/--[^\n]*/g, "");
    for (const statement of sql.split(";").map((x) => x.trim()).filter(Boolean)) await db.prepare(statement).run();
  }
});

after(async () => {
  await mf?.close();
  if (dir) rmSync(dir, { recursive: true, force: true });
});

let ips = 0;
async function call(method, path, { token, body, headers = {}, ip } = {}) {
  const all = { "cf-connecting-ip": ip ?? `10.1.0.${++ips % 250}`, ...headers };
  if (token) all.authorization = `Bearer ${token}`;
  if (body !== undefined) all["content-type"] = "application/json";
  const response = await mf.fetch(path, { method, headers: all, body: body === undefined ? undefined : JSON.stringify(body) });
  return { status: response.status, data: await response.json() };
}

// MARK: A pretend device

const uint = (major, n) => n < 24 ? [major << 5 | n] : n < 256 ? [major << 5 | 24, n] : [major << 5 | 25, n >> 8, n & 255];
function encode(value) {
  if (typeof value === "string") return Buffer.concat([Buffer.from(uint(3, Buffer.byteLength(value))), Buffer.from(value)]);
  if (value instanceof Uint8Array) return Buffer.concat([Buffer.from(uint(2, value.length)), value]);
  if (Array.isArray(value)) return Buffer.concat([Buffer.from(uint(4, value.length)), ...value.map(encode)]);
  const entries = Object.entries(value);
  return Buffer.concat([Buffer.from(uint(5, entries.length)), ...entries.flatMap(([k, v]) => [encode(k), encode(v)])]);
}

async function attestation({ app = APP_ID, environment = "appattest\0\0\0\0\0\0\0", issuer = "middle", nonceFor } = {}) {
  const { challenge } = (await call("POST", "/v1/attest/challenge")).data;
  const key = generateKeyPairSync("ec", { namedCurve: "P-256" });
  const spki = key.publicKey.export({ type: "spki", format: "der" });
  const keyId = sha(spki.subarray(spki.length - 65));
  const authData = Buffer.concat([sha(app), Buffer.from([0x40, 0, 0, 0, 0]), Buffer.from(environment), Buffer.from([0, 32]), keyId, Buffer.alloc(77)]);
  const nonce = sha(authData, sha(nonceFor ?? challenge));
  writeFileSync(join(dir, "leaf.key"), key.privateKey.export({ type: "pkcs8", format: "pem" }));
  writeFileSync(join(dir, "leaf.ext"), `1.2.840.113635.100.8.2=DER:30:24:A1:22:04:20:${nonce.toString("hex").match(/../g).join(":")}\n`);
  openssl("req", "-new", "-key", "leaf.key", "-subj", "/CN=Test key", "-out", "leaf.csr");
  openssl("x509", "-req", "-in", "leaf.csr", "-sha256", "-days", "1", "-extfile", "leaf.ext", "-out", "leaf.pem",
    "-CA", `${issuer}.pem`, "-CAkey", `${issuer}.key`, "-set_serial", "3");
  const object = encode({ fmt: "apple-appattest", attStmt: { x5c: [der("leaf.pem"), der(`${issuer}.pem`)], receipt: Buffer.alloc(4) }, authData });
  return { keyId: keyId.toString("base64"), attestation: object.toString("base64"), challenge, privateKey: key.privateKey, counter: 0 };
}
const wire = ({ keyId, attestation: object, challenge }) => ({ keyId, attestation: object, challenge });

function sign(device, token, method, path, { time = Math.floor(Date.now() / 1000), counter = ++device.counter, app = APP_ID, body = "" } = {}) {
  const text = signedText({ method, path, bodyHash: sha(body).toString("hex"), tokenHash: sha(token).toString("hex"), time });
  const authData = Buffer.concat([sha(app), Buffer.from([0x40]), Buffer.from([0, 0, counter >> 8, counter & 255])]);
  const signature = createSign("SHA256").update(sha(authData, sha(text))).sign(device.privateKey);
  return {
    "x-bokki-key": device.keyId, "x-bokki-time": String(time),
    "x-bokki-assertion": encode({ signature, authenticatorData: authData }).toString("base64"),
  };
}

async function newAccount(attest, ip) {
  return call("POST", "/v1/accounts", { ip, body: { country: "KR", acceptTerms: true, ...(attest && { attest: wire(attest) }) } });
}

async function look(owner) {
  const id = randomBytes(12).toString("hex");
  await db.prepare("INSERT INTO filters (id, account_id, city_id, city, country, base_id, recipe, created_at) VALUES (?, ?, ?, 'Daegu', 'KR', NULL, '{}', 0)")
    .bind(id, owner.id, 1835329).run();
  await db.prepare("UPDATE accounts SET staff = 1 WHERE id = ?").bind(owner.id).run();
  return id;
}
const earned = async (id) => (await db.prepare("SELECT COUNT(*) AS n FROM points WHERE account_id = ?").bind(id).first()).n;

test("a genuine attestation proves a new account; a forged one still makes an unproven account", async () => {
  const device = await attestation();
  assert.equal((await newAccount(device)).data.attested, true);
  assert.equal((await newAccount(device)).data.attested, false, "a key is taken once");
  for (const wrong of [{ app: "4FWG8XXYM7.other" }, { issuer: "stranger" }, { nonceFor: "another challenge" }, { environment: "something else!!" }]) {
    const made = await newAccount(await attestation(wrong));
    assert.equal(made.status, 201);
    assert.equal(made.data.attested, false, JSON.stringify(wrong));
  }
  const tampered = await attestation();
  tampered.challenge = tampered.challenge.replace(/\.(\d+)\./, (_, t) => `.${Number(t) + 600}.`);
  assert.equal((await newAccount(tampered)).data.attested, false);
});

test("only a signed like or get earns: no proof, a stale time, a reused counter and another app do not", async () => {
  const maker = (await newAccount()).data;
  const filter = await look(maker);
  const path = `/v1/filters/${filter}/like`;

  const plain = (await newAccount()).data;
  assert.equal((await call("PUT", path, { token: plain.token })).status, 200, "the like itself goes through");
  assert.equal(await earned(maker.id), 0);

  const device = await attestation();
  const person = (await newAccount(device)).data;
  for (const wrong of [{ time: Math.floor(Date.now() / 1000) - 3600 }, { counter: 0 }, { app: "x" }]) {
    assert.equal((await call("PUT", path, { token: person.token, headers: sign(device, person.token, "PUT", path, wrong) })).status, 200);
    await call("DELETE", path, { token: person.token });
    assert.equal(await earned(maker.id), 0, JSON.stringify(wrong));
  }
  const headers = sign(device, person.token, "PUT", path);
  await call("PUT", path, { token: person.token, headers });
  assert.equal(await earned(maker.id), 1);

  // The same signature again, on another maker's look, is a replay.
  const second = (await newAccount()).data;
  const other = `/v1/filters/${await look(second)}/like`;
  const once = sign(device, person.token, "PUT", other);
  await db.prepare("UPDATE attest_keys SET counter = ? WHERE key_id = ?").bind(device.counter, device.keyId).run();
  await call("PUT", other, { token: person.token, headers: once });
  assert.equal(await earned(second.id), 0);

  const stranger = await attestation();
  const unknown = await call("PUT", other, { token: person.token, headers: sign(stranger, person.token, "PUT", other) });
  assert.equal(unknown.data.rekey, true, "a key the server does not keep is asked to be replaced");

  const use = `/v1/filters/${filter}/use`;
  assert.equal((await call("POST", use, { token: person.token, headers: sign(device, person.token, "POST", use) })).status, 200);
  assert.equal(await earned(maker.id), 2);
});

test("a signed request with a body is proven by that body, read from a copy", async () => {
  const maker = (await newAccount()).data;
  const filter = await look(maker);
  const use = `/v1/filters/${filter}/use`;
  const device = await attestation();
  const person = (await newAccount(device)).data;
  const body = { note: "a body the route does not need" };
  // Signed over another body: the hash is of what came, so it is not proven (the get itself still goes through).
  const wrong = await call("POST", use, { token: person.token, body, headers: sign(device, person.token, "POST", use, { body: "{}" }) });
  assert.equal(wrong.status, 200);
  assert.equal(await earned(maker.id), 0);
  await db.prepare("DELETE FROM uses WHERE filter_id = ?").bind(filter).run();
  const right = await call("POST", use, { token: person.token, body, headers: sign(device, person.token, "POST", use, { body: JSON.stringify(body) }) });
  assert.equal(right.status, 200);
  assert.equal(await earned(maker.id), 1, "the body was hashed as sent");
});

test("an existing account can prove itself later; its keys go with it", async () => {
  const person = (await newAccount()).data;
  const device = await attestation();
  assert.equal((await call("POST", "/v1/me/attest", { token: person.token, body: wire(device) })).data.attested, true);
  const rows = () => db.prepare("SELECT COUNT(*) AS n FROM attest_keys WHERE account_id = ?").bind(person.id).first();
  assert.equal((await rows()).n, 1);
  await call("DELETE", "/v1/me", { token: person.token });
  assert.equal((await rows()).n, 0);
});

test("proven accounts have more room on one address", async () => {
  const ip = "10.9.9.9";
  for (let i = 0; i < 5; i++) assert.equal((await newAccount(null, ip)).status, 201);
  assert.equal((await newAccount(null, ip)).status, 429);
  assert.equal((await newAccount(await attestation(), ip)).status, 201);
});

test("the admin sees how many actions came proven", async () => {
  const { data } = await call("GET", "/v1/admin/attest", { token: ADMIN });
  assert.equal(data.required, true);
  assert.ok(data.days.some((d) => d.action === "account" && d.proven === 1));
});

const stats = async (action) => {
  const rows = (await db.prepare("SELECT proven, SUM(count) AS n FROM attest_stats WHERE action = ? GROUP BY proven").bind(action).all()).results;
  return [0, 1].map((p) => rows.find((r) => r.proven === p)?.n ?? 0);
};

/** Runs `work` while every insert into `table` fails. */
async function failingInserts(table, work) {
  await db.prepare(`CREATE TRIGGER broken BEFORE INSERT ON ${table} BEGIN SELECT RAISE(ABORT, 'broken'); END`).run();
  try {
    await work();
  } finally {
    await db.prepare("DROP TRIGGER broken").run();
  }
}

test("bookkeeping that fails never fails the request", async () => {
  const maker = (await newAccount()).data;
  const filter = await look(maker);
  await failingInserts("attest_stats", async () => {
    const device = await attestation();
    const made = await newAccount(device);
    assert.equal(made.status, 201);
    assert.equal(made.data.attested, true, "the key is kept though the count is not");
    const path = `/v1/filters/${filter}/like`;
    assert.equal((await call("PUT", path, { token: made.data.token, headers: sign(device, made.data.token, "PUT", path) })).status, 200);
    assert.equal(await earned(maker.id), 1, "and the like earns");
    const use = `/v1/filters/${filter}/use`;
    assert.equal((await call("POST", use, { token: made.data.token })).status, 200);
  });
  await failingInserts("attest_keys", async () => {
    const made = await newAccount(await attestation());
    assert.equal(made.status, 201);
    assert.equal(made.data.attested, false);
    assert.equal((await call("GET", "/v1/me", { token: made.data.token })).status, 200, "the account is there");
    const later = await call("POST", "/v1/me/attest", { token: made.data.token, body: wire(await attestation()) });
    assert.deepEqual([later.status, later.data.attested], [200, false]);
  });
});

test("only a new like or get that could earn is counted", async () => {
  const maker = (await newAccount()).data;
  const filter = await look(maker);
  const like = `/v1/filters/${filter}/like`, use = `/v1/filters/${filter}/use`;
  const person = (await newAccount()).data;
  const before = { like: await stats("like"), use: await stats("use") };
  for (let i = 0; i < 3; i++) {
    assert.equal((await call("PUT", like, { token: person.token })).status, 200);
    assert.equal((await call("POST", use, { token: person.token })).status, 200);
  }
  // The maker's own get, and a get by someone who has not accepted the terms, earn nothing.
  assert.equal((await call("POST", use, { token: maker.token })).status, 200);
  const silent = (await call("POST", "/v1/accounts", { body: { country: "KR" } })).data;
  assert.equal((await call("POST", use, { token: silent.token })).status, 200);
  assert.deepEqual(await stats("like"), [before.like[0] + 1, before.like[1]]);
  assert.deepEqual(await stats("use"), [before.use[0] + 1, before.use[1]]);
});

test("one attestation sent many times at once gives the higher limit to one account", async () => {
  const ip = "10.9.9.10";
  for (let i = 0; i < 5; i++) assert.equal((await newAccount(null, ip)).status, 201);
  const device = await attestation();
  // The same key id without its padding is the same key.
  const respelled = { ...device, keyId: device.keyId.replace(/=+$/, "") };
  const made = await Promise.all([device, device, device, respelled, respelled, device].map((d) => newAccount(d, ip)));
  assert.deepEqual(made.map((m) => m.status).sort(), [201, 429, 429, 429, 429, 429]);
  assert.equal(made.find((m) => m.status === 201).data.attested, true);
});

test("CBOR that is cut short, too deep or has bytes left over is refused", () => {
  for (const bad of [[0x58, 10, 1], [0x81, 0x81, 0x81, 0x81, 0x81, 0x81, 0x81, 0x81, 0], [0x00, 0x00], [0x9f]]) {
    assert.throws(() => cbor(Uint8Array.from(bad)));
  }
});

test("the signed text is the app's (BOKKIFilterTests/MarketAttestTests.swift has the same line)", () => {
  const text = signedText({ method: "PUT", path: "/v1/filters/ab/like", bodyHash: sha("").toString("hex"), tokenHash: sha("t").toString("hex"), time: 5 });
  assert.equal(text, "PUT\n/v1/filters/ab/like\ne3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855\ne3b98a4da31a127d4bde6e43033f66ba274cab0eb7eb1c70ec41402bf6273dd8\n5");
});
