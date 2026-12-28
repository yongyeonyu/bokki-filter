// Filter Market Worker (docs/community.md): the app's API under /v1, the admin page at /admin. D1 holds the records, R2 the
// preview photos. Every input is checked here again, whatever the app did.
import cityFile from "../../Shared/cities.json" with { type: "json" };
import baseFile from "../../Shared/base-looks.json" with { type: "json" };
import adminPage from "./admin.html";
import { MESSAGES, nicknameKey, nicknameProblem, registrationProblem, tidied } from "./names.js";
import { cleanRecipe, isIdentity, needsHighPerformance } from "./recipe.js";
import { MAX_BYTES as MAX_PHOTO_BYTES, drainMediaDeletes, photoProblem } from "./photo.js";
import { checkTransaction, confirmUnlock } from "./apple.js";
import { CHALLENGE_LIFE, TIME_SLACK, checkAssertion, checkAttestation, newChallenge, signedText } from "./attest.js";
import { AVATAR_MAX_BYTES, avatarKey, avatarObject, avatarPath, avatarProblem, openAvatar, sealAvatar } from "./avatar.js";

export const RULES = {
  pointsToSpend: 200,
  // 2026-11-20 (대표): ten points for a like and ten for a get; the day's cap stays at a hundred of them.
  pointsPerAction: 10,
  // 2026-11-21 (대표): getting a look someone shared costs this many points (a look by the BOKKI team is free), once per
  // person and look; the maker gets makerShare of them.
  getPrice: 200,
  makerShare: 100,
  // The newest lines of the points history that /v1/me gives.
  historyLength: 100,
  dailyEarnCap: 1000,
  newAccountHold: 24 * 60 * 60,
  hideAfterReports: 3,
  nicknameEvery: 30 * 24 * 60 * 60,
  accountsPerIPPerDay: 5,
  // With ATTEST_REQUIRED on, an account that proves it comes from the app has more room (phone carriers share addresses).
  provenAccountsPerIPPerDay: 30,
  attestKeysPerAccount: 10,
  attestsPerDay: 10,
  accountsPerPurchase: 3,
  reportMinAge: 24 * 60 * 60,
  recentWindow: 7 * 24 * 60 * 60,
  recentWeight: 3,
  uploadsPerDay: 10,
  reportsPerDay: 20,
  avatarChangesPerDay: 10,
  pageSize: 20,
  maxJSON: 16 * 1024,
  // A share: the meta JSON and two preview photos at most, with room for the multipart headers. Anything bigger is refused
  // before it is read.
  maxUpload: 2 * MAX_PHOTO_BYTES + 16 * 1024 + 32 * 1024,
};

const REPORT_REASONS = new Set(["offensive", "sexual", "personal", "spam", "other"]);
// What Apple's answer (src/apple.js) says for good: asking again with the same purchase won't change it.
const DEFINITE_REFUSALS = new Set(["refunded", "unknown transaction", "not the unlock"]);
const cities = new Map(cityFile.cities.map(([id, name, country]) => [id, { id, name, country }]));
const bases = new Map(baseFile.looks.map((l) => [l.id, l]));
const bundledNames = new Set(baseFile.looks.map((l) => l.name.toLowerCase()));
const countries = new Set(cityFile.cities.map((c) => c[2]));

// MARK: Small helpers

class Failure extends Error {
  constructor(status, code, message) {
    super(message);
    this.status = status;
    this.code = code;
  }
}
const fail = (status, code, message) => { throw new Failure(status, code, message); };
const json = (body, status = 200) => new Response(JSON.stringify(body), {
  status, headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
});
const now = () => Math.floor(Date.now() / 1000);
const hex = (bytes) => [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, "0")).join("");
const sha256 = async (text) => hex(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)));
const randomHex = (n) => hex(crypto.getRandomValues(new Uint8Array(n)));

async function body(request) {
  if (Number(request.headers.get("content-length")) > RULES.maxJSON) fail(413, "tooLarge", "That request is too large.");
  const text = await request.text();
  if (text.length > RULES.maxJSON) fail(413, "tooLarge", "That request is too large.");
  if (!text) return {};
  try {
    const value = JSON.parse(text);
    if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error();
    return value;
  } catch {
    fail(400, "badRequest", "That request could not be read.");
  }
}

/** The request's bytes, never more than `limit` kept. A body a little too large is read to its end and dropped, so the app
 *  gets the answer rather than a cut connection; one that says it is far too large, or keeps going, is refused at once. */
async function cappedBytes(request, limit) {
  const tooLarge = () => fail(413, "tooLarge", "That upload is too large.");
  if (Number(request.headers.get("content-length")) > 4 * limit) tooLarge();
  if (!request.body) return new Uint8Array();
  const reader = request.body.getReader();
  const chunks = [];
  let size = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.byteLength;
    if (size > 4 * limit) {
      reader.cancel().catch(() => {});
      tooLarge();
    }
    if (size <= limit) chunks.push(value);
  }
  if (size > limit) tooLarge();
  const bytes = new Uint8Array(size);
  let at = 0;
  for (const chunk of chunks) { bytes.set(chunk, at); at += chunk.byteLength; }
  return bytes;
}

function constantTimeEqual(a, b) {
  if (typeof a !== "string" || typeof b !== "string" || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

const bearer = (request) => (request.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "");

/** How many of `key` were counted today, counting nothing. */
async function countToday(env, key) {
  const row = await env.DB.prepare("SELECT count FROM limits WHERE key = ?").bind(`${key}:${Math.floor(now() / 86400)}`).first();
  return row?.count ?? 0;
}

/** Counts one more of `key` today; false when that is over `limit`. */
async function underLimit(env, key, limit) {
  const t = now();
  const day = Math.floor(t / 86400);
  const full = `${key}:${day}`;
  const row = await env.DB.prepare(
    "INSERT INTO limits (key, count, expires_at) VALUES (?, 1, ?) ON CONFLICT(key) DO UPDATE SET count = count + 1 RETURNING count",
  ).bind(full, (day + 1) * 86400).first();
  return row.count <= limit;
}

// MARK: App Attest (docs/community.md). A request without proof still goes through; with ATTEST_REQUIRED on it earns nothing.

const attestRequired = (env) => env.ATTEST_REQUIRED === "1";

/** One more of `action` in today's numbers. Only a record: a failure is logged and the request goes on. */
async function count(env, action, proven) {
  try {
    await env.DB.prepare(
      `INSERT INTO attest_stats (day, action, proven, count) VALUES (?, ?, ?, 1)
       ON CONFLICT(day, action, proven) DO UPDATE SET count = count + 1`,
    ).bind(Math.floor(now() / 86400), action, proven ? 1 : 0).run();
  } catch (e) {
    console.log("attest count failed:", e.message);
  }
}

/** The key an attestation proves, or null: not given, not genuine, a key already kept, or one another request has claimed.
 *  The claim is one statement, so of several requests carrying one attestation at once only one is proven. It goes by the
 *  public key (a key id can be spelled in more than one way) and outlasts the challenge, after which the attestation is no
 *  good anyway. */
async function attestedKey(env, input) {
  if (!input || typeof input !== "object") return null;
  try {
    const t = now();
    const key = await checkAttestation(env, input, t);
    const kept = await env.DB.prepare("SELECT 1 FROM attest_keys WHERE key_id = ?").bind(key.keyId).first();
    if (kept) return null;
    const claim = await env.DB.prepare("INSERT OR IGNORE INTO limits (key, count, expires_at) VALUES (?, 1, ?)")
      .bind(`attestClaim:${await sha256(key.publicKey)}`, t + 2 * CHALLENGE_LIFE).run();
    return claim.meta.changes ? key : null;
  } catch (e) {
    console.log("attest refused:", e.message);
    return null;
  }
}

/** Keeps `key` for the account, dropping its oldest keys past the limit. False when it could not be kept (another request
 *  kept it first, or the write failed): never an error for the request that carried it. */
async function keepKey(env, accountId, key) {
  try {
    const added = await env.DB.prepare("INSERT OR IGNORE INTO attest_keys (key_id, account_id, public_key, created_at) VALUES (?, ?, ?, ?)")
      .bind(key.keyId, accountId, key.publicKey, now()).run();
    if (!added.meta.changes) return false;
  } catch (e) {
    console.log("attest key not kept:", e.message);
    return false;
  }
  try {
    await env.DB.prepare(
      `DELETE FROM attest_keys WHERE account_id = ?1 AND key_id NOT IN
         (SELECT key_id FROM attest_keys WHERE account_id = ?1 ORDER BY created_at DESC, rowid DESC LIMIT ?2)`,
    ).bind(accountId, RULES.attestKeysPerAccount).run();
  } catch (e) {
    console.log("old attest keys not dropped:", e.message);
  }
  return true;
}

async function challenge(env) {
  if (!env.ATTEST_KEY) fail(503, "attestOff", "Device checks are not set up.");
  return json({ challenge: await newChallenge(env, now()) });
}

async function attest(request, env) {
  const a = await account(request, env, { write: true });
  const input = await body(request);
  if (!(await underLimit(env, `attest:${a.id}`, RULES.attestsPerDay))) fail(429, "tooMany", "Too many device checks today.");
  const key = await attestedKey(env, input);
  return json({ attested: !!key && (await keepKey(env, a.id, key)) });
}

/** Whether this signed request is proven: a key of this account, a fresh time, this method, path and body, and a counter
 *  never used before. `rekey` asks the app for a new key: the one it signed with is not kept here (any more).
 *  The body is hashed from a copy (`clone`), so a route may read its own body before or after this. One whose body was
 *  read already is a mistake in this file, not a refused proof: it throws rather than hash nothing. */
async function proven(request, env, a) {
  if (request.bodyUsed) throw new Error("proven() needs the request body unread");
  let ok = false, rekey = false;
  try {
    const keyId = request.headers.get("x-bokki-key"), assertion = request.headers.get("x-bokki-assertion");
    const time = Number(request.headers.get("x-bokki-time"));
    if (keyId && assertion && Math.abs(now() - time) <= TIME_SLACK) {
      const key = await env.DB.prepare("SELECT public_key FROM attest_keys WHERE key_id = ? AND account_id = ?").bind(keyId, a.id).first();
      rekey = !key;
      if (key) {
        const bytes = await cappedBytes(request.clone(), RULES.maxJSON);
        const text = signedText({
          method: request.method, path: new URL(request.url).pathname, time,
          bodyHash: hex(await crypto.subtle.digest("SHA-256", bytes)), tokenHash: a.token_hash,
        });
        const counter = await checkAssertion(env, key.public_key, assertion, text);
        // One statement, so the same assertion sent twice at once counts once.
        const used = await env.DB.prepare("UPDATE attest_keys SET counter = ?1 WHERE key_id = ?2 AND counter < ?1").bind(counter, keyId).run();
        ok = used.meta.changes === 1;
      }
    }
  } catch (e) {
    console.log("assertion refused:", e.message);
  }
  return { ok, ...(rekey && { rekey }) };
}

// MARK: Accounts

async function account(request, env, { write = false } = {}) {
  const token = bearer(request);
  if (!/^[0-9a-f]{64}$/.test(token)) fail(401, "signedOut", "Sign in again.");
  const row = await env.DB.prepare("SELECT * FROM accounts WHERE token_hash = ?").bind(await sha256(token)).first();
  if (!row) fail(401, "signedOut", "Sign in again.");
  if (write && row.banned) fail(403, "banned", "This account can't post or vote.");
  return row;
}

const ADJECTIVES = ["Calm", "Bright", "Quiet", "Brave", "Gentle", "Sunny", "Misty", "Lucky", "Swift", "Golden", "Silver", "Rosy",
  "Mellow", "Breezy", "Cozy", "Jolly", "Clever", "Witty", "Happy", "Kind", "Noble", "Merry", "Velvet", "Amber"];
const ANIMALS = ["Otter", "Fox", "Panda", "Koala", "Robin", "Heron", "Lynx", "Seal", "Finch", "Owl", "Hare", "Deer", "Crane",
  "Swan", "Wren", "Puffin", "Badger", "Gecko", "Tiger", "Whale", "Lark", "Bunny", "Kitten", "Corgi"];

/** A default nickname no one has: an adjective, an animal and three digits ("CalmOtter482"). */
async function defaultNickname(env) {
  for (let attempt = 0; attempt < 12; attempt++) {
    const r = crypto.getRandomValues(new Uint16Array(3));
    const name = `${ADJECTIVES[r[0] % ADJECTIVES.length]}${ANIMALS[r[1] % ANIMALS.length]}${100 + (r[2] % 900)}`;
    if (nicknameProblem(name)) continue;
    const taken = await env.DB.prepare("SELECT 1 FROM accounts WHERE nickname_key = ?").bind(nicknameKey(name)).first();
    if (!taken) return name;
  }
  return `Lens${randomHex(4)}`;
}

function checkCountry(code) {
  if (typeof code !== "string" || !countries.has(code.toUpperCase())) fail(400, "country", "Choose a country.");
  return code.toUpperCase();
}

function checkNickname(text) {
  const problem = nicknameProblem(text);
  if (problem) fail(400, problem, MESSAGES[problem]);
  return text;
}

async function createAccount(request, env) {
  const input = await body(request);
  // What the person typed is checked first: a wrong country, a nickname against the rules or one already taken is
  // answered without counting toward the day's accounts or using up the device check.
  const country = checkCountry(input.country ?? "US");
  let nickname, isDefault = 1;
  if (input.nickname) {
    nickname = checkNickname(input.nickname);
    isDefault = 0;
    if (await env.DB.prepare("SELECT 1 FROM accounts WHERE nickname_key = ?").bind(nicknameKey(nickname)).first()) fail(409, "taken", MESSAGES.taken);
  }
  const ip = request.headers.get("cf-connecting-ip") ?? "local";
  const day = Math.floor(now() / 86400);
  // The IP is kept only as a hash salted by the day, to count accounts; it can't be read back. Only accounts made count.
  const ipKey = `account:${await sha256(`${env.IP_SALT ?? ""}:${day}:${ip}`)}`;
  const made = await countToday(env, ipKey);
  const tooMany = () => fail(429, "tooMany", "Too many new accounts today. Try again tomorrow.");
  // Past even the proven room, the attestation is not looked at, so its claim is not spent on a refusal.
  if (made >= (attestRequired(env) ? RULES.provenAccountsPerIPPerDay : RULES.accountsPerIPPerDay)) tooMany();
  const key = await attestedKey(env, input.attest);
  const limit = key && attestRequired(env) ? RULES.provenAccountsPerIPPerDay : RULES.accountsPerIPPerDay;
  if (made >= limit) tooMany();
  if (!nickname) nickname = await defaultNickname(env);
  const token = randomHex(32);
  const id = randomHex(12);
  const t = now();
  try {
    await env.DB.prepare(
      `INSERT INTO accounts (id, token_hash, nickname, nickname_key, nickname_is_default, nickname_changed_at, country, terms_at, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    ).bind(id, await sha256(token), nickname, nicknameKey(nickname), isDefault, isDefault ? null : t, country,
      input.acceptTerms === true ? t : null, t).run();
  } catch (e) {
    if (String(e).includes("UNIQUE")) fail(409, "taken", MESSAGES.taken);
    throw e;
  }
  // Counted now that it is made. Several at once can all pass the look above: the count is one statement, and an account
  // past the day's room is taken back out.
  if (!(await underLimit(env, ipKey, limit))) {
    await env.DB.prepare("DELETE FROM accounts WHERE id = ?").bind(id).run();
    tooMany();
  }
  const attested = !!key && (await keepKey(env, id, key));
  await count(env, "account", attested);
  return json({ id, token, nickname, country, attested }, 201);
}

async function balance(env, accountId) {
  const row = await env.DB.prepare(
    `SELECT COALESCE(SUM(CASE WHEN available_at <= ?1 THEN delta END), 0) AS available,
            COALESCE(SUM(CASE WHEN available_at > ?1 THEN delta END), 0) AS pending
     FROM points WHERE account_id = ?2`,
  ).bind(now(), accountId).first();
  return { available: row.available, pending: row.pending };
}

async function me(request, env) {
  const a = await account(request, env);
  const [points, unlocks, filters, registrations, blocks, history] = await Promise.all([
    balance(env, a.id),
    env.DB.prepare("SELECT look_id FROM unlocks WHERE account_id = ?").bind(a.id).all(),
    env.DB.prepare("SELECT * FROM filters WHERE account_id = ? ORDER BY created_at DESC").bind(a.id).all(),
    env.DB.prepare("SELECT * FROM registrations WHERE account_id = ? ORDER BY created_at DESC").bind(a.id).all(),
    env.DB.prepare(
      `SELECT b.blocked_id, x.nickname, x.country FROM blocks b JOIN accounts x ON x.id = b.blocked_id
       WHERE b.account_id = ? ORDER BY b.created_at DESC`,
    ).bind(a.id).all(),
    env.DB.prepare(
      `SELECT p.delta, p.kind, p.ref, p.available_at, p.created_at, r.name AS registration_name,
              COALESCE(fl.official_name, fl.city) AS filter_name
       FROM points p LEFT JOIN registrations r ON r.id = p.ref AND p.kind IN ('registration', 'refund')
       LEFT JOIN filters fl ON fl.id = substr(p.ref, 1, 24) AND p.kind IN ('purchase', 'sale')
       WHERE p.account_id = ? ORDER BY p.created_at DESC, p.id DESC LIMIT ?`,
    ).bind(a.id, RULES.historyLength).all(),
  ]);
  return json({
    id: a.id,
    nickname: a.nickname,
    nicknameIsDefault: !!a.nickname_is_default,
    nicknameChangeableAt: a.nickname_is_default || !a.nickname_changed_at ? 0 : a.nickname_changed_at + RULES.nicknameEvery,
    country: a.country,
    // The owner sees their own photo even while moderation has it hidden from everyone else.
    avatar: avatarPath(a.id, a.avatar_version, false),
    avatarHidden: a.avatar_version != null && a.avatar_hidden !== 0,
    acceptedTerms: !!a.terms_at,
    paid: !!a.paid,
    banned: !!a.banned,
    points,
    unlocks: unlocks.results.map((r) => r.look_id),
    filters: filters.results.map((f) => summary(f, a)),
    registrations: registrations.results.map(registrationOut),
    blocked: blocks.results.map((b) => b.blocked_id),
    // Who they are, for the app's list of blocked creators (Unblock): the account's name now, newest block first.
    blockedCreators: blocks.results.map((b) => ({ id: b.blocked_id, nickname: b.nickname, country: b.country })),
    history: history.results.map(historyOut),
  });
}

/** One line of the points history: what earned or spent the points. Never who liked or got the look. */
function historyOut(row) {
  const out = { kind: row.kind, points: row.delta, at: row.created_at, availableAt: row.available_at };
  if (row.kind === "unlock") out.look = row.ref.split(":").slice(1).join(":");
  if (row.registration_name) out.name = row.registration_name;
  if (row.filter_name) out.name = row.filter_name;
  return out;
}

async function updateMe(request, env) {
  const a = await account(request, env);
  const input = await body(request);
  const t = now();
  // Everything is checked before anything is written, and the nickname (whose "taken" is known only when written) goes
  // first: a refused edit leaves the account as it was.
  const country = input.country === undefined ? undefined : checkCountry(input.country);
  const changesNickname = input.nickname !== undefined && input.nickname !== a.nickname;
  if (changesNickname) {
    checkNickname(input.nickname);
    // From the default name the first change is free; after that, once every 30 days. A change of case alone is a change.
    if (!a.nickname_is_default && a.nickname_changed_at && t < a.nickname_changed_at + RULES.nicknameEvery) {
      fail(429, "nicknameSoon", "You can change your nickname once every 30 days.");
    }
    try {
      await env.DB.prepare("UPDATE accounts SET nickname = ?, nickname_key = ?, nickname_is_default = 0, nickname_changed_at = ? WHERE id = ?")
        .bind(input.nickname, nicknameKey(input.nickname), t, a.id).run();
    } catch (e) {
      if (String(e).includes("UNIQUE")) fail(409, "taken", MESSAGES.taken);
      throw e;
    }
  }
  if (input.acceptTerms === true && !a.terms_at) {
    await env.DB.prepare("UPDATE accounts SET terms_at = ? WHERE id = ?").bind(t, a.id).run();
  }
  if (country !== undefined) {
    await env.DB.prepare("UPDATE accounts SET country = ? WHERE id = ?").bind(country, a.id).run();
  }
  return me(request, env);
}

async function deleteMe(request, env) {
  const a = await account(request, env);
  const batch = crypto.randomUUID();
  await env.DB.batch([
    env.DB.prepare("INSERT OR IGNORE INTO pending_media_deletes (object_key, batch_id) VALUES (?, ?)").bind(avatarObject(a.id), batch),
    ...["before", "after"].map((kind) => env.DB.prepare(
      "INSERT OR IGNORE INTO pending_media_deletes (object_key, batch_id) SELECT 'photos/' || id || '/' || ? || '.jpg', ? FROM filters WHERE account_id = ?",
    ).bind(kind, batch, a.id)),
    // Other people's points name this account in their ref (maker:actor for a like or a get, filter:buyer for a sale or a
    // purchase): the id is swapped for "deleted-" and a random part, which keeps each ref one of a kind (UNIQUE(kind, ref)).
    // A sale keeps its filter id, so the maker's history still names the look.
    env.DB.prepare(
      `UPDATE points SET ref = substr(ref, 1, length(ref) - 24) || 'deleted-' || lower(hex(randomblob(8)))
       WHERE account_id != ?1 AND kind IN ('like', 'use', 'sale') AND length(ref) > 24 AND substr(ref, -25) = ':' || ?1`,
    ).bind(a.id),
    env.DB.prepare(
      `UPDATE points SET ref = 'deleted-' || lower(hex(randomblob(8))) || substr(ref, 25)
       WHERE account_id != ?1 AND kind IN ('purchase', 'sale') AND substr(ref, 1, 24) IN (SELECT id FROM filters WHERE account_id = ?1)`,
    ).bind(a.id),
    // Other people's filters this account liked, used or reported lose those counts and their score: counted in the batch
    // without its rows, so a like still on its way when the account goes is not left in a count.
    env.DB.prepare(
      `UPDATE filters SET likes = (SELECT COUNT(*) FROM likes WHERE filter_id = filters.id AND account_id != ?1),
                          uses = (SELECT COUNT(*) FROM uses WHERE filter_id = filters.id AND account_id != ?1),
                          reports = (SELECT COUNT(*) FROM reports WHERE filter_id = filters.id AND account_id != ?1),
                          score = ${scoreSQL("?2", "?1")}
       WHERE id IN (SELECT filter_id FROM likes WHERE account_id = ?1 UNION SELECT filter_id FROM uses WHERE account_id = ?1
                    UNION SELECT filter_id FROM reports WHERE account_id = ?1)`,
    ).bind(a.id, now() - RULES.recentWindow),
    ...["likes", "uses", "reports"].map((t) => env.DB.prepare(`DELETE FROM ${t} WHERE account_id = ?1 OR filter_id IN (SELECT id FROM filters WHERE account_id = ?1)`).bind(a.id)),
    // A request still open ends with the account; one the admin approved or shipped stays, without the nickname.
    env.DB.prepare("DELETE FROM registrations WHERE account_id = ? AND status NOT IN ('approved', 'shipped')").bind(a.id),
    env.DB.prepare("UPDATE registrations SET account_id = NULL, creator = NULL WHERE account_id = ?").bind(a.id),
    env.DB.prepare("DELETE FROM avatar_reports WHERE owner_id = ?1 OR account_id = ?1").bind(a.id),
    env.DB.prepare("DELETE FROM points WHERE account_id = ?").bind(a.id),
    env.DB.prepare("DELETE FROM unlocks WHERE account_id = ?").bind(a.id),
    env.DB.prepare("DELETE FROM attest_keys WHERE account_id = ?").bind(a.id),
    env.DB.prepare("DELETE FROM blocks WHERE account_id = ?1 OR blocked_id = ?1").bind(a.id),
    env.DB.prepare("DELETE FROM filters WHERE account_id = ?").bind(a.id),
    env.DB.prepare("DELETE FROM accounts WHERE id = ?").bind(a.id),
  ]);
  // The records go first, then the stored photos: a failed batch leaves nothing half gone, and a photo with no record is
  // never served (every read checks D1 first).
  try {
    await drainMediaDeletes(env, batch);
  } catch (e) {
    console.log("photos of a deleted account not removed:", e.message);
  }
  return json({ deleted: true });
}

async function confirmPaid(request, env) {
  const a = await account(request, env);
  const input = await body(request);
  const result = await confirmUnlock(env, input.signedTransaction);
  // A definite no is notPaid (the app stops sending that purchase); anything else (Apple busy or unreachable, no key set
  // up) is busy, to try again later.
  if (!result.ok) {
    if (DEFINITE_REFUSALS.has(result.reason)) fail(403, "notPaid", "The unlock could not be confirmed with the App Store.");
    fail(503, "busy", "The App Store can't be reached right now. Try again in a moment.");
  }
  // One purchase opens a few accounts (a reinstall, a new phone), not any number. One statement counts and writes, so
  // several at once cannot all pass the count.
  const marked = await env.DB.prepare(
    `UPDATE accounts SET paid = 1, paid_transaction = ?1
     WHERE id = ?2 AND (SELECT COUNT(*) FROM accounts WHERE paid_transaction = ?1 AND id != ?2) < ?3`,
  ).bind(result.transactionId, a.id, RULES.accountsPerPurchase).run();
  if (!marked.meta.changes) fail(409, "purchaseUsed", "That purchase is already used on other accounts.");
  return json({ paid: true });
}

// MARK: Filters

function displayName(f, creator) {
  return `${creator.nickname} · ${f.official_name ?? f.city}`;
}

/** SQL for a filter's popular score (`filters.id`), from its rows: likes and gets so far, and those since `since` (a bind,
 *  the start of the recent week) `RULES.recentWeight` times over, so a new look can climb past an old one. `except` (a bind)
 *  leaves out an account whose rows are on their way out. Kept in `filters.score` (migration 0007). */
function scoreSQL(since, except = null) {
  const not = except ? ` AND account_id != ${except}` : "";
  const n = (table, extra = "") => `(SELECT COUNT(*) FROM ${table} WHERE filter_id = filters.id${extra}${not})`;
  const recent = ` AND created_at >= ${since}`;
  return `${n("likes")} + ${n("uses")} + ${RULES.recentWeight} * (${n("likes", recent)} + ${n("uses", recent)})`;
}

/** Counts and score of a filter, made again from the rows that hold them (after an account's likes, uses and reports are gone). */
function recount(env, filterId) {
  return env.DB.prepare(
    `UPDATE filters SET likes = (SELECT COUNT(*) FROM likes WHERE filter_id = filters.id),
                        uses = (SELECT COUNT(*) FROM uses WHERE filter_id = filters.id),
                        reports = (SELECT COUNT(*) FROM reports WHERE filter_id = filters.id),
                        score = ${scoreSQL("?2")} WHERE id = ?1`,
  ).bind(filterId, now() - RULES.recentWindow);
}

/** The cron's work (wrangler.toml, every 15 minutes): a score with likes or gets from the recent week is worked out again, so
 *  the ones whose week has passed come down; a score that is just the counts has nothing left to lose and is not read. Also
 *  drops the day counters that have run out. */
export async function rescore(env) {
  const t = now();
  await env.DB.prepare(`UPDATE filters SET score = ${scoreSQL("?1")} WHERE score != likes + uses`).bind(t - RULES.recentWindow).run();
  await env.DB.prepare("DELETE FROM limits WHERE expires_at < ?").bind(t).run();
}

const creatorOf = (f) => ({
  id: f.account_id, nickname: f.nickname, country: f.creator_country,
  avatar: avatarPath(f.account_id, f.creator_avatar, f.creator_avatar_hidden),
});

/** A creator's shown avatar: given by `creatorOf`, or worked out from an account row. */
const creatorAvatar = (creator) => creator.avatar !== undefined
  ? creator.avatar : avatarPath(creator.id, creator.avatar_version, creator.avatar_hidden);

/** What getting `f` costs: nothing for a look by the BOKKI team, `RULES.getPrice` for anyone else's. */
function priceOf(f, creator) {
  return (f.creator_staff ?? creator?.staff) ? 0 : RULES.getPrice;
}

function summary(f, creator) {
  let advanced = false;
  if (typeof f.recipe === "string") { try { advanced = needsHighPerformance(JSON.parse(f.recipe)); } catch {} }
  return {
    advanced,
    id: f.id,
    name: f.official_name ?? f.city,
    displayName: displayName(f, creator),
    city: f.city,
    cityId: f.city_id,
    cityCountry: f.country,
    official: f.official_name != null,
    creator: { id: creator.id, nickname: creator.nickname, country: creator.country, avatar: creatorAvatar(creator) },
    baseId: f.base_id,
    likes: f.likes,
    uses: f.uses,
    price: priceOf(f, creator),
    hidden: f.hidden !== 0,
    createdAt: f.created_at,
    photos: { after: `/v1/filters/${f.id}/photo/after`, before: `/v1/filters/${f.id}/photo/before` },
  };
}

async function marketViewer(request, env) {
  const token = bearer(request);
  return /^[0-9a-f]{64}$/.test(token)
    ? await env.DB.prepare("SELECT id FROM accounts WHERE token_hash = ?").bind(await sha256(token)).first()
    : null;
}

async function listFilters(request, env, url) {
  const sort = url.searchParams.get("sort") === "new" ? "new" : "popular";
  const offset = Math.max(parseInt(url.searchParams.get("cursor") ?? "0", 10) || 0, 0);
  if (offset > 2000) return json({ filters: [], next: null });
  const viewer = await marketViewer(request, env);
  // Popular: the kept score (`scoreSQL`): everything so far, and the last week three times over.
  const order = sort === "new" ? "f.created_at DESC, f.id" : "f.score DESC, f.created_at DESC, f.id";
  // A person's blocks hold on every list, whatever nickname the blocked account takes; a look they reported stays gone for
  // them, as it went from their screen when they reported it.
  const blocked = viewer
    ? "AND f.account_id NOT IN (SELECT blocked_id FROM blocks WHERE account_id = ?) AND f.id NOT IN (SELECT filter_id FROM reports WHERE account_id = ?)"
    : "";
  const rows = await env.DB.prepare(
    `SELECT f.*, a.nickname, a.country AS creator_country, a.staff AS creator_staff, a.avatar_version AS creator_avatar, a.avatar_hidden AS creator_avatar_hidden FROM filters f JOIN accounts a ON a.id = f.account_id
     WHERE f.hidden = 0 AND a.banned = 0 ${blocked} ORDER BY ${order} LIMIT ? OFFSET ?`,
  ).bind(...(viewer ? [viewer.id, viewer.id] : []), RULES.pageSize + 1, offset).all();
  const page = rows.results.slice(0, RULES.pageSize);
  let liked = new Set();
  if (page.length && viewer) {
    const marks = await env.DB.prepare(`SELECT filter_id FROM likes WHERE account_id = ? AND filter_id IN (${page.map(() => "?").join(",")})`)
      .bind(viewer.id, ...page.map((f) => f.id)).all();
    liked = new Set(marks.results.map((m) => m.filter_id));
  }
  const owned = await ownedOf(env, viewer, page);
  const unseen = await reportedAvatars(env, viewer, page.map((f) => f.account_id));
  return json({
    filters: page.map((f) => ({ ...summary(f, creatorFor(f, unseen)), liked: liked.has(f.id), owned: owned.has(f.id) })),
    next: rows.results.length > RULES.pageSize && offset + RULES.pageSize <= 2000 ? String(offset + RULES.pageSize) : null,
  });
}

/** The makers among `ids` whose profile photo the viewer reported: it stays gone for them, as it went when they reported. */
async function reportedAvatars(env, viewer, ids) {
  const unique = [...new Set(ids)];
  if (!viewer || !unique.length) return new Set();
  const rows = await env.DB.prepare(`SELECT owner_id FROM avatar_reports WHERE account_id = ? AND owner_id IN (${unique.map(() => "?").join(",")})`)
    .bind(viewer.id, ...unique).all();
  return new Set(rows.results.map((r) => r.owner_id));
}

/** `creatorOf(f)`, without the photo when the viewer reported it. */
const creatorFor = (f, unseen) => (unseen.has(f.account_id) ? { ...creatorOf(f), avatar: null } : creatorOf(f));

/** The looks among `filters` the viewer can get again without paying: their own, and the ones they got before. */
async function ownedOf(env, viewer, filters) {
  if (!viewer || !filters.length) return new Set();
  const rows = await env.DB.prepare(`SELECT filter_id FROM uses WHERE account_id = ? AND filter_id IN (${filters.map(() => "?").join(",")})`)
    .bind(viewer.id, ...filters.map((f) => f.id)).all();
  return new Set([...rows.results.map((r) => r.filter_id), ...filters.filter((f) => f.account_id === viewer.id).map((f) => f.id)]);
}

/** One maker's shown filters (the page behind a nickname on a card). */
async function creatorPage(request, env, id) {
  if (!/^[0-9a-f]{24}$/.test(id)) fail(404, "notFound", "That person is gone.");
  const maker = await env.DB.prepare("SELECT id, nickname, country, banned, avatar_version, avatar_hidden FROM accounts WHERE id = ?").bind(id).first();
  if (!maker || maker.banned) fail(404, "notFound", "That person is gone.");
  const rows = await env.DB.prepare(
    `SELECT f.*, a.nickname, a.country AS creator_country, a.staff AS creator_staff, a.avatar_version AS creator_avatar, a.avatar_hidden AS creator_avatar_hidden FROM filters f JOIN accounts a ON a.id = f.account_id
     WHERE f.account_id = ? AND f.hidden = 0 ORDER BY f.created_at DESC LIMIT 60`,
  ).bind(id).all();
  const viewer = await marketViewer(request, env);
  if (viewer && rows.results.length) {
    // As on the lists: the looks this viewer reported stay gone for them.
    const reported = await env.DB.prepare(`SELECT filter_id FROM reports WHERE account_id = ? AND filter_id IN (${rows.results.map(() => "?").join(",")})`)
      .bind(viewer.id, ...rows.results.map((f) => f.id)).all();
    const gone = new Set(reported.results.map((r) => r.filter_id));
    rows.results = rows.results.filter((f) => !gone.has(f.id));
  }
  const unseen = await reportedAvatars(env, viewer, [maker.id]);
  let liked = new Set();
  if (rows.results.length && viewer) {
    const marks = await env.DB.prepare(`SELECT filter_id FROM likes WHERE account_id = ? AND filter_id IN (${rows.results.map(() => "?").join(",")})`)
      .bind(viewer.id, ...rows.results.map((f) => f.id)).all();
    liked = new Set(marks.results.map((m) => m.filter_id));
  }
  const owned = await ownedOf(env, viewer, rows.results);
  return json({
    creator: { id: maker.id, nickname: maker.nickname, country: maker.country, avatar: unseen.has(maker.id) ? null : creatorAvatar(maker) },
    filters: rows.results.map((f) => ({ ...summary(f, creatorFor(f, unseen)), liked: liked.has(f.id), owned: owned.has(f.id) })),
  });
}

async function setBlock(request, env, id, on) {
  const a = await account(request, env);
  if (!/^[0-9a-f]{24}$/.test(id)) fail(404, "notFound", "That person is gone.");
  if (id === a.id) fail(400, "self", "You can't block yourself.");
  if (on) {
    if (!(await env.DB.prepare("SELECT 1 FROM accounts WHERE id = ?").bind(id).first())) fail(404, "notFound", "That person is gone.");
    await env.DB.prepare("INSERT OR IGNORE INTO blocks (account_id, blocked_id, created_at) VALUES (?, ?, ?)").bind(a.id, id, now()).run();
  } else {
    await env.DB.prepare("DELETE FROM blocks WHERE account_id = ? AND blocked_id = ?").bind(a.id, id).run();
  }
  return json({ blocked: on });
}

async function shownFilter(env, id) {
  if (!/^[0-9a-f]{24}$/.test(id)) fail(404, "notFound", "That filter is gone.");
  const f = await env.DB.prepare(
    `SELECT f.*, a.nickname, a.country AS creator_country, a.staff AS creator_staff, a.avatar_version AS creator_avatar, a.avatar_hidden AS creator_avatar_hidden, a.banned FROM filters f JOIN accounts a ON a.id = f.account_id WHERE f.id = ?`,
  ).bind(id).first();
  if (!f || f.hidden || f.banned) fail(404, "notFound", "That filter is gone.");
  return f;
}

/** One filter. The recipe comes only with a free look: a priced one is had through Get (`use`), which takes the points. */
async function getFilter(request, env, id) {
  const f = await shownFilter(env, id);
  const viewer = await marketViewer(request, env);
  const owned = await ownedOf(env, viewer, [f]);
  const unseen = await reportedAvatars(env, viewer, [f.account_id]);
  const out = { ...summary(f, creatorFor(f, unseen)), owned: owned.has(id) };
  return json(out.price > 0 ? out : { ...out, recipe: JSON.parse(f.recipe) });
}

/** How long a market photo is kept in Cloudflare's cache near the reader. A filter's photos never change (a new share is a
 *  new id), so the copy can't go stale; a hidden or deleted filter is turned away by the D1 check before the cache is read. */
const PHOTO_EDGE_SECONDS = 7 * 24 * 3600;

async function photo(env, id, which, { admin = false, request, ctx } = {}) {
  if (which !== "after" && which !== "before") fail(404, "notFound", "No such photo.");
  if (admin) {
    const object = await env.PHOTOS.get(`photos/${id}/${which}.jpg`);
    if (!object) fail(404, "notFound", "No such photo.");
    return new Response(object.body, { headers: { "content-type": "image/jpeg", "cache-control": "no-store" } });
  }
  await shownFilter(env, id);
  const headers = { "content-type": "image/jpeg", "cache-control": "public, max-age=86400" };
  const cache = request && globalThis.caches?.default;
  const key = cache ? new Request(new URL(`/__photo/${id}/${which}.jpg`, request.url).toString()) : null;
  const hit = cache ? await cache.match(key).catch(() => null) : null;
  if (hit) return new Response(hit.body, { headers: { ...headers, "x-photo-cache": "hit" } });
  const object = await env.PHOTOS.get(`photos/${id}/${which}.jpg`);
  if (!object) fail(404, "notFound", "No such photo.");
  if (!cache) return new Response(object.body, { headers });
  const bytes = await object.arrayBuffer();
  const store = cache.put(key, new Response(bytes, { headers: { "content-type": "image/jpeg", "cache-control": `public, max-age=${PHOTO_EDGE_SECONDS}` } }))
    .catch(() => {});
  if (ctx?.waitUntil) ctx.waitUntil(store); else await store;
  return new Response(bytes, { headers: { ...headers, "x-photo-cache": "miss" } });
}

async function deletePhotos(env, id) {
  await env.PHOTOS.delete([`photos/${id}/after.jpg`, `photos/${id}/before.jpg`]);
}

/** The city a filter may be named after: a real one, of the base look's country (the person's own without a base), with no
 *  bundled look of that name. */
function checkCity(cityId, baseId, accountCountry) {
  const city = cities.get(Number(cityId));
  if (!city) fail(400, "city", "Choose a city from the list.");
  const base = baseId == null ? null : bases.get(baseId);
  if (baseId != null && !base) fail(400, "base", "That look can't be shared.");
  const country = base ? base.country : accountCountry;
  if (city.country !== country) fail(400, "city", "Choose a city in the same country as the look it was made from.");
  if (bundledNames.has(city.name.toLowerCase())) fail(400, "city", "The app already has a look for that city.");
  return city;
}

async function upload(request, env) {
  const a = await account(request, env, { write: true });
  if (!a.terms_at) fail(403, "terms", "Accept the Filter Market terms first.");
  const bytes = await cappedBytes(request, RULES.maxUpload);
  const form = await new Response(bytes, { headers: { "content-type": request.headers.get("content-type") ?? "" } }).formData()
    .catch(() => fail(400, "badRequest", "That upload could not be read."));
  const metaText = form.get("meta");
  if (typeof metaText !== "string" || metaText.length > RULES.maxJSON) fail(400, "badRequest", "That upload could not be read.");
  let meta;
  try { meta = JSON.parse(metaText); } catch { fail(400, "badRequest", "That upload could not be read."); }
  if (!meta || typeof meta !== "object" || Array.isArray(meta)) fail(400, "badRequest", "That upload could not be read.");
  const city = checkCity(meta.cityId, meta.baseId ?? null, a.country);
  const recipe = cleanRecipe(meta.recipe);
  if (!recipe || isIdentity(recipe)) fail(400, "recipe", "Change the look a little before sharing it.");
  const photos = {};
  for (const which of ["after", "before"]) {
    const file = form.get(which);
    const bytes = file && typeof file === "object" ? new Uint8Array(await file.arrayBuffer()) : null;
    const problem = photoProblem(bytes);
    if (problem) fail(400, "photo", `The preview photo can't be used (${problem}).`);
    photos[which] = bytes;
  }
  if (!(await underLimit(env, `upload:${a.id}`, RULES.uploadsPerDay))) fail(429, "tooMany", "That's enough sharing for today. Try again tomorrow.");
  const id = randomHex(12);
  const t = now();
  try {
    await env.DB.prepare(
      "INSERT INTO filters (id, account_id, city_id, city, country, base_id, recipe, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
    ).bind(id, a.id, city.id, city.name, city.country, meta.baseId ?? null, JSON.stringify(recipe), t).run();
  } catch (e) {
    if (String(e).includes("UNIQUE")) fail(409, "cityTaken", `You already shared a look named ${city.name}.`);
    throw e;
  }
  try {
    await Promise.all(Object.entries(photos).map(([which, bytes]) =>
      env.PHOTOS.put(`photos/${id}/${which}.jpg`, bytes, { httpMetadata: { contentType: "image/jpeg" } })));
  } catch (e) {
    // No filter without its photos: take the row (and any photo that did land) back out.
    await deletePhotos(env, id).catch(() => {});
    await env.DB.prepare("DELETE FROM filters WHERE id = ?").bind(id).run();
    throw e;
  }
  const row = await env.DB.prepare("SELECT * FROM filters WHERE id = ?").bind(id).first();
  return json(summary(row, a), 201);
}

async function deleteFilter(request, env, id) {
  const a = await account(request, env);
  const f = await env.DB.prepare("SELECT * FROM filters WHERE id = ? AND account_id = ?").bind(id, a.id).first();
  if (!f) fail(404, "notFound", "That filter is gone.");
  // A request still waiting is given its points back: whatever is open when the batch runs (one sent or answered meanwhile
  // included), in the batch that deletes it.
  const t = now();
  await env.DB.batch([
    env.DB.prepare(
      `INSERT OR IGNORE INTO points (account_id, delta, kind, ref, available_at, created_at)
       SELECT account_id, ?2, 'refund', id, ?3, ?3 FROM registrations WHERE filter_id = ?1 AND status IN ('pending', 'needs_rename')`,
    ).bind(id, RULES.pointsToSpend, t),
    ...["likes", "uses", "reports"].map((t) => env.DB.prepare(`DELETE FROM ${t} WHERE filter_id = ?`).bind(id)),
    // An approved or shipped request keeps its copy of the recipe, so what the admin approved is still there to ship.
    env.DB.prepare("DELETE FROM registrations WHERE filter_id = ? AND status NOT IN ('approved', 'shipped')").bind(id),
    env.DB.prepare("DELETE FROM filters WHERE id = ?").bind(id),
  ]);
  // After the records, as for a deleted account: the photos of a filter that is gone are never served.
  await deletePhotos(env, id).catch((e) => console.log("photos of a deleted filter not removed:", e.message));
  return json({ deleted: true });
}

// MARK: Likes, downloads, reports and the points they earn

/** Pays the filter's maker `RULES.pointsPerAction` points for `kind` by `actor`: once ever for that pair of people, however many looks the maker
 *  shares or shares again (the point is for a new person liking or using the maker's work, not for each look). Not for
 *  their own filter, not past their 100 for today, not from an account that has not accepted the terms or is banned. A new
 *  account's points wait a day. */
async function earn(env, f, actor, kind, fromApp) {
  if (f.account_id === actor.id || !actor.terms_at || actor.banned) return;
  // Counted here, for a new like or get that could earn: repeats and ones that never earn would blur the proven share.
  await count(env, kind, fromApp);
  if (!fromApp && attestRequired(env)) return;
  const t = now();
  const dayStart = Math.floor(t / 86400) * 86400;
  const availableAt = Math.max(t, actor.created_at + RULES.newAccountHold);
  // One statement: the day's 100 is checked and the point written together, so two at once cannot both pass.
  await env.DB.prepare(
    `INSERT OR IGNORE INTO points (account_id, delta, kind, ref, available_at, created_at)
     SELECT ?1, ?8, ?2, ?3, ?4, ?5
     WHERE (SELECT COALESCE(SUM(delta), 0) FROM points WHERE account_id = ?1 AND kind IN ('like', 'use') AND created_at >= ?6) < ?7`,
  ).bind(f.account_id, kind, `${f.account_id}:${actor.id}`, availableAt, t, dayStart, RULES.dailyEarnCap, RULES.pointsPerAction).run();
}

async function writer(request, env) {
  const a = await account(request, env, { write: true });
  if (!a.terms_at) fail(403, "terms", "Accept the Filter Market terms first.");
  return a;
}

async function like(request, env, id, on) {
  const a = await writer(request, env);
  const f = await shownFilter(env, id);
  let rekey;
  if (on && f.account_id === a.id) fail(403, "own", "You can't like your own look.");
  if (on) {
    const proof = await proven(request, env, a);
    rekey = proof.rekey;
    const added = await env.DB.prepare("INSERT OR IGNORE INTO likes (filter_id, account_id, created_at) VALUES (?, ?, ?)").bind(id, a.id, now()).run();
    if (added.meta.changes) {
      await recount(env, id).run();
      await earn(env, f, a, "like", proof.ok);
    }
  } else {
    const removed = await env.DB.prepare("DELETE FROM likes WHERE filter_id = ? AND account_id = ?").bind(id, a.id).run();
    if (removed.meta.changes) await recount(env, id).run();
  }
  // Counted again from the rows, not one up or down: a like and an unlike at once leave the count the rows say.
  const row = await env.DB.prepare("SELECT likes FROM filters WHERE id = ?").bind(id).first();
  if (!row) fail(404, "notFound", "That filter is gone.");
  return json({ liked: on, likes: row.likes, ...(rekey && { rekey }) });
}

/** Get: brings the recipe. A look by the BOKKI team, the person's own look and one they got before cost nothing; any other
 *  look costs `RULES.getPrice` points the first time, `RULES.makerShare` of which go to its maker. The debit, the record of
 *  the get and the maker's share are written together, and only when the balance covers the price. */
async function use(request, env, id) {
  const a = await account(request, env, { write: true });
  const f = await shownFilter(env, id);
  const price = priceOf(f, creatorOf(f));
  const proof = await proven(request, env, a);
  const own = f.account_id === a.id;
  const had = await env.DB.prepare("SELECT 1 FROM uses WHERE filter_id = ? AND account_id = ?").bind(id, a.id).first();
  if (price > 0 && !own && !had) {
    const ref = `${id}:${a.id}`;
    const t = now();
    const [, added] = await env.DB.batch([
      spend(env, a.id, "purchase", ref, price),
      env.DB.prepare(
        "INSERT OR IGNORE INTO uses (filter_id, account_id, created_at) SELECT ?1, ?2, ?3 WHERE EXISTS (SELECT 1 FROM points WHERE kind = 'purchase' AND ref = ?4)",
      ).bind(id, a.id, t, ref),
      env.DB.prepare(
        `INSERT OR IGNORE INTO points (account_id, delta, kind, ref, available_at, created_at)
         SELECT ?1, ?2, 'sale', ?3, ?4, ?4 WHERE EXISTS (SELECT 1 FROM points WHERE kind = 'purchase' AND ref = ?3)`,
      ).bind(f.account_id, RULES.makerShare, ref, t),
    ]);
    if (!(await env.DB.prepare("SELECT 1 FROM uses WHERE filter_id = ? AND account_id = ?").bind(id, a.id).first())) {
      fail(402, "points", `You need ${price} points to get this look.`);
    }
    if (added.meta.changes) await recount(env, id).run();
  } else {
    const added = await env.DB.prepare("INSERT OR IGNORE INTO uses (filter_id, account_id, created_at) VALUES (?, ?, ?)").bind(id, a.id, now()).run();
    if (added.meta.changes) {
      await recount(env, id).run();
      await earn(env, f, a, "use", proof.ok);
    }
  }
  return json({ ...summary(f, creatorOf(f)), recipe: JSON.parse(f.recipe), ...(proof.rekey && { rekey: true }) });
}

async function report(request, env, id) {
  const a = await writer(request, env);
  const input = await body(request);
  const reason = REPORT_REASONS.has(input.reason) ? input.reason : "other";
  await shownFilter(env, id);
  if (!(await underLimit(env, `report:${a.id}`, RULES.reportsPerDay))) fail(429, "tooMany", "Too many reports today.");
  const added = await env.DB.prepare("INSERT OR IGNORE INTO reports (filter_id, account_id, reason, created_at) VALUES (?, ?, ?, ?)")
    .bind(id, a.id, reason, now()).run();
  if (added.meta.changes) {
    // Every report is kept; only those from an account that is a day old and accepted the terms count toward hiding, so a
    // handful of brand-new accounts cannot take a filter down.
    await env.DB.prepare(
      `UPDATE filters SET reports = (SELECT COUNT(*) FROM reports WHERE filter_id = filters.id),
         hidden = CASE WHEN hidden = 0 AND (SELECT COUNT(*) FROM reports r JOIN accounts a ON a.id = r.account_id
                                            WHERE r.filter_id = filters.id AND a.terms_at IS NOT NULL AND a.created_at <= r.created_at - ?1) >= ?2
                       THEN 1 ELSE hidden END
       WHERE id = ?3`,
    ).bind(RULES.reportMinAge, RULES.hideAfterReports, id).run();
  }
  return json({ reported: true });
}

// MARK: Profile photos (src/avatar.js)

async function needAvatarKey(env) {
  const key = await avatarKey(env);
  if (!key) fail(503, "avatarOff", "Profile photos aren't available right now.");
  return key;
}

/** Sets the person's photo: checked like a preview photo (smaller), sealed with the Worker's key, then stored. A new photo
 *  starts shown, with its reports cleared; it is a new address (`v`), so no one keeps seeing the old one. */
async function setAvatar(request, env) {
  const a = await writer(request, env);
  const key = await needAvatarKey(env);
  const bytes = await cappedBytes(request, AVATAR_MAX_BYTES);
  const problem = avatarProblem(bytes);
  if (problem) fail(400, "photo", `That photo can't be used (${problem}).`);
  if (!(await underLimit(env, `avatar:${a.id}`, RULES.avatarChangesPerDay))) fail(429, "tooMany", "That's enough photo changes for today. Try again tomorrow.");
  // Always a newer version than the last, even within the same second.
  const version = Math.max(now(), (a.avatar_version ?? 0) + 1);
  await env.PHOTOS.put(avatarObject(a.id), await sealAvatar(key, a.id, version, bytes),
    { httpMetadata: { contentType: "application/octet-stream" } });
  await env.DB.batch([
    env.DB.prepare("UPDATE accounts SET avatar_version = ?, avatar_hidden = 0, avatar_reports = 0 WHERE id = ?").bind(version, a.id),
    env.DB.prepare("DELETE FROM avatar_reports WHERE owner_id = ?").bind(a.id),
  ]);
  return me(request, env);
}

async function removeAvatar(request, env) {
  const a = await account(request, env);
  await env.PHOTOS.delete(avatarObject(a.id));
  await env.DB.batch([
    env.DB.prepare("UPDATE accounts SET avatar_version = NULL, avatar_hidden = 0, avatar_reports = 0 WHERE id = ?").bind(a.id),
    env.DB.prepare("DELETE FROM avatar_reports WHERE owner_id = ?").bind(a.id),
  ]);
  return me(request, env);
}

/** The photo, opened. Not for a banned account or one moderation hid, except on the admin page and for its owner. */
async function avatarImage(request, env, id, { admin = false } = {}) {
  if (!/^[0-9a-f]{24}$/.test(id)) fail(404, "notFound", "No such photo.");
  const row = await env.DB.prepare("SELECT id, banned, avatar_version, avatar_hidden, token_hash FROM accounts WHERE id = ?").bind(id).first();
  if (!row || row.avatar_version == null) fail(404, "notFound", "No such photo.");
  let mine = false;
  if (!admin && (row.banned || row.avatar_hidden)) {
    const token = bearer(request);
    mine = /^[0-9a-f]{64}$/.test(token) && (await sha256(token)) === row.token_hash;
    if (!mine) fail(404, "notFound", "No such photo.");
  }
  const key = await needAvatarKey(env);
  const object = await env.PHOTOS.get(avatarObject(id));
  if (!object) fail(404, "notFound", "No such photo.");
  const bytes = await openAvatar(key, id, row.avatar_version, new Uint8Array(await object.arrayBuffer()));
  if (!bytes) fail(404, "notFound", "No such photo.");
  // Opened here for each viewer: kept only in their own cache, never in a shared one.
  return new Response(bytes, {
    headers: { "content-type": "image/jpeg", "cache-control": admin || mine ? "no-store" : "private, max-age=86400", "x-content-type-options": "nosniff" },
  });
}

async function reportAvatar(request, env, id) {
  const a = await writer(request, env);
  const input = await body(request);
  const reason = REPORT_REASONS.has(input.reason) ? input.reason : "other";
  if (id === a.id) fail(400, "self", "You can't report your own photo.");
  const owner = /^[0-9a-f]{24}$/.test(id)
    ? await env.DB.prepare("SELECT id, avatar_version, avatar_hidden, banned FROM accounts WHERE id = ?").bind(id).first() : null;
  if (!owner || owner.avatar_version == null || owner.avatar_hidden || owner.banned) fail(404, "notFound", "No such photo.");
  if (!(await underLimit(env, `report:${a.id}`, RULES.reportsPerDay))) fail(429, "tooMany", "Too many reports today.");
  const added = await env.DB.prepare("INSERT OR IGNORE INTO avatar_reports (owner_id, account_id, reason, created_at) VALUES (?, ?, ?, ?)")
    .bind(id, a.id, reason, now()).run();
  if (added.meta.changes) {
    // The same rule as a look: only reports from accounts a day old that accepted the terms count toward hiding.
    await env.DB.prepare(
      `UPDATE accounts SET avatar_reports = (SELECT COUNT(*) FROM avatar_reports WHERE owner_id = accounts.id),
         avatar_hidden = CASE WHEN avatar_hidden = 0 AND (SELECT COUNT(*) FROM avatar_reports r JOIN accounts x ON x.id = r.account_id
                                                   WHERE r.owner_id = accounts.id AND x.terms_at IS NOT NULL AND x.created_at <= r.created_at - ?1) >= ?2
                              THEN 1 ELSE avatar_hidden END
       WHERE id = ?3`,
    ).bind(RULES.reportMinAge, RULES.hideAfterReports, id).run();
  }
  return json({ reported: true });
}

// MARK: Spending points

/** One statement: the points come off only when the balance covers them (D1 runs writes one at a time). Run in a batch with
 *  the record they pay for, so either both are written or neither. A debit that is already there (an earlier try that was cut
 *  short) is not taken twice. With `ownShownLook` (a filter id) they come off only while that look is still there, still the
 *  account's own and not hidden: what was read before the batch may have been deleted or hidden since. */
function spend(env, accountId, kind, ref, amount = RULES.pointsToSpend, { ownShownLook = null } = {}) {
  const t = now();
  return env.DB.prepare(
    `INSERT OR IGNORE INTO points (account_id, delta, kind, ref, available_at, created_at)
     SELECT ?1, ?2, ?3, ?4, ?5, ?5
     WHERE (SELECT COALESCE(SUM(delta), 0) FROM points WHERE account_id = ?1 AND available_at <= ?5) >= ?6
       AND (?7 IS NULL OR EXISTS (SELECT 1 FROM filters WHERE id = ?7 AND account_id = ?1 AND hidden = 0))`,
  ).bind(accountId, -amount, kind, ref, t, amount, ownShownLook);
}

async function unlock(request, env) {
  const a = await account(request, env, { write: true });
  const input = await body(request);
  const look = bases.get(input.lookId);
  if (!look) fail(400, "look", "That look can't be opened with points.");
  if (!look.pro) fail(400, "free", "That look is free already.");
  const kept = () => env.DB.prepare("SELECT 1 FROM unlocks WHERE account_id = ? AND look_id = ?").bind(a.id, look.id).first();
  if (!(await kept())) {
    const ref = `${a.id}:${look.id}`;
    // The points and the opened look go in together; the look is written only where its debit is.
    await env.DB.batch([
      spend(env, a.id, "unlock", ref),
      env.DB.prepare(
        "INSERT OR IGNORE INTO unlocks (account_id, look_id, created_at) SELECT ?1, ?2, ?3 WHERE EXISTS (SELECT 1 FROM points WHERE kind = 'unlock' AND ref = ?4)",
      ).bind(a.id, look.id, now(), ref),
    ]);
    if (!(await kept())) fail(402, "points", `You need ${RULES.pointsToSpend} points.`);
  }
  return me(request, env);
}

function registrationOut(r) {
  return { id: r.id, filterId: r.filter_id, name: r.name, country: r.country, status: r.status, note: r.note, shippedVersion: r.shipped_version, createdAt: r.created_at };
}

function checkRegistrationName(text) {
  const problem = registrationProblem(text);
  if (problem) fail(400, problem, problem === "characters" ? "Use letters and spaces only, no emoji or symbols." : MESSAGES[problem]);
  return tidied(text);
}

async function register(request, env) {
  const a = await account(request, env, { write: true });
  if (!a.paid) fail(403, "notPaid", "Registering a filter is for people who bought BOKKI Filter.");
  const input = await body(request);
  const name = checkRegistrationName(input.name);
  const country = checkCountry(input.country);
  // Only a string is an id: D1 can't bind an object (a 500).
  const filterId = typeof input.filterId === "string" ? input.filterId : "";
  const f = await env.DB.prepare("SELECT * FROM filters WHERE id = ? AND account_id = ?").bind(filterId, a.id).first();
  if (!f) fail(404, "notFound", "That filter is gone.");
  // A look hidden by reports or by the admin can't go toward the app until the admin shows it again.
  if (f.hidden) fail(409, "hidden", "That look is hidden while it is reviewed, so it can't be registered now.");
  // The purchase must still stand (a refund takes the market's paid side away).
  const standing = await checkTransaction(env, a.paid_transaction);
  if (!standing.ok) {
    if (DEFINITE_REFUSALS.has(standing.reason)) {
      await env.DB.prepare("UPDATE accounts SET paid = 0 WHERE id = ?").bind(a.id).run();
      fail(403, "notPaid", "Registering a filter is for people who bought BOKKI Filter.");
    }
    fail(503, "busy", "The App Store can't be reached right now. Try again in a moment.");
  }
  const open = await env.DB.prepare("SELECT 1 FROM registrations WHERE filter_id = ? AND status IN ('pending', 'needs_rename', 'approved', 'shipped')").bind(f.id).first();
  if (open) fail(409, "alreadyRequested", "That filter has a request already.");
  const id = randomHex(12);
  const t = now();
  // The points and the request go in together. The look was read a few awaits ago (the App Store was asked meanwhile), so the
  // debit is taken only while the look is still there, still this person's and still shown, and the request is written only
  // where its debit is, with the look as it is then: a look deleted or hidden meanwhile costs nothing and leaves no request.
  // Two requests at once both pass the check above: the index of one open request per filter (0004) fails the second batch,
  // which takes its debit back.
  try {
    await env.DB.batch([
      spend(env, a.id, "registration", id, RULES.pointsToSpend, { ownShownLook: f.id }),
      env.DB.prepare(
        `INSERT INTO registrations (id, account_id, filter_id, name, country, status, created_at, updated_at, creator, city, base_id, recipe)
         SELECT ?1, ?2, f.id, ?4, ?5, 'pending', ?6, ?6, ?7, f.city, f.base_id, f.recipe FROM filters f
         WHERE f.id = ?3 AND f.account_id = ?2 AND f.hidden = 0 AND EXISTS (SELECT 1 FROM points WHERE kind = 'registration' AND ref = ?1)`,
      ).bind(id, a.id, f.id, name, country, t, a.nickname),
    ]);
  } catch (e) {
    if (String(e).includes("UNIQUE")) fail(409, "alreadyRequested", "That filter has a request already.");
    throw e;
  }
  const made = await env.DB.prepare("SELECT * FROM registrations WHERE id = ?").bind(id).first();
  if (made) return json(registrationOut(made), 201);
  // Nothing was written, or the look was deleted the moment after (its request went with it, and the points came back).
  // Read back why, in the order the checks above answer.
  const still = await env.DB.prepare("SELECT hidden FROM filters WHERE id = ? AND account_id = ?").bind(f.id, a.id).first();
  if (!still) fail(404, "notFound", "That filter is gone.");
  if (still.hidden) fail(409, "hidden", "That look is hidden while it is reviewed, so it can't be registered now.");
  fail(402, "points", `You need ${RULES.pointsToSpend} points.`);
}

/** A new name after the admin asked for one: back to waiting, with no more points. */
async function rename(request, env, id) {
  const a = await account(request, env, { write: true });
  const input = await body(request);
  const r = await env.DB.prepare("SELECT * FROM registrations WHERE id = ? AND account_id = ?").bind(id, a.id).first();
  if (!r) fail(404, "notFound", "That request is gone.");
  if (r.status !== "needs_rename") fail(409, "notWaiting", "That request isn't waiting for a new name.");
  const name = checkRegistrationName(input.name);
  const country = input.country === undefined ? r.country : checkCountry(input.country);
  // Only while it still waits for a name: the admin may have turned it down meanwhile (and given the points back).
  const moved = await env.DB.prepare("UPDATE registrations SET name = ?, country = ?, status = 'pending', updated_at = ? WHERE id = ? AND status = 'needs_rename'")
    .bind(name, country, now(), id).run();
  if (!moved.meta.changes) fail(409, "notWaiting", "That request isn't waiting for a new name.");
  const renamed = await env.DB.prepare("SELECT * FROM registrations WHERE id = ?").bind(id).first();
  if (!renamed) fail(404, "notFound", "That request is gone.");
  return json(registrationOut(renamed));
}

// MARK: Admin

function admin(request, env) {
  if (!env.ADMIN_TOKEN || env.ADMIN_TOKEN.length < 32 || !constantTimeEqual(bearer(request), env.ADMIN_TOKEN)) fail(401, "admin", "Not allowed.");
}

async function adminRoute(request, env, url, parts) {
  admin(request, env);
  const [what, id, sub, which] = parts;
  const method = request.method;
  if (what === "registrations" && method === "GET" && !id) {
    const status = url.searchParams.get("status") ?? "pending";
    const rows = await env.DB.prepare(
      `SELECT r.*, f.likes, f.uses, f.hidden, f.reports FROM registrations r LEFT JOIN filters f ON f.id = r.filter_id WHERE r.status = ? ORDER BY r.created_at LIMIT 200`,
    ).bind(status).all();
    const out = [];
    for (const r of rows.results) {
      let duplicate = null;
      if (bundledNames.has(r.name.toLowerCase())) duplicate = "the app already has a look with this name";
      else if (await env.DB.prepare("SELECT 1 FROM registrations WHERE lower(name) = lower(?) AND id != ? AND status IN ('pending', 'approved', 'shipped')").bind(r.name, r.id).first()) {
        duplicate = "another request or an approved filter has this name";
      }
      out.push({ ...registrationOut(r), city: r.city, baseId: r.base_id, recipe: JSON.parse(r.recipe), likes: r.likes ?? 0, uses: r.uses ?? 0, hidden: !!r.hidden, reports: r.reports ?? 0, nickname: r.creator ?? "(account deleted)", duplicate });
    }
    return json({ registrations: out });
  }
  if (what === "registrations" && method === "POST" && id) {
    const input = await body(request);
    const r = await env.DB.prepare("SELECT * FROM registrations WHERE id = ?").bind(id).first();
    if (!r) fail(404, "notFound", "No such request.");
    const note = typeof input.note === "string" ? input.note.slice(0, 500) : null;
    const t = now();
    if (input.action === "approve") {
      if (r.status !== "pending") fail(409, "state", "Only a waiting request can be approved.");
      const market = await env.DB.prepare("SELECT hidden FROM filters WHERE id = ?").bind(r.filter_id ?? "").first();
      // A waiting request whose look is gone: deleting a look takes its waiting request along, so this is a request left by
      // an older race, or one being deleted right now. What the person took back is not approved; turning it down gives the
      // points back. (A look deleted after the approval is another matter: that request keeps its copy and still ships.)
      if (!market) fail(409, "lookGone", "The look was deleted. Turn the request down to give the points back.");
      if (market.hidden) fail(409, "hidden", "The look is hidden on the market. Show it again first, or turn the request down.");
      // Each answer moves the request only from the state it was read in, so two answers at once (or one and the person's
      // deleting the look) can't both stand: an approved request that was also refunded, say.
      const [moved] = await env.DB.batch([
        env.DB.prepare(
          `UPDATE registrations SET status = 'approved', note = ?1, updated_at = ?2 WHERE id = ?3 AND status = 'pending'
           AND EXISTS (SELECT 1 FROM filters WHERE id = ?4 AND hidden = 0)`,
        ).bind(note, t, id, r.filter_id ?? ""),
        // The market copy takes the registered name: "U_MO_C · Daegu" becomes "U_MO_C · Hwarang".
        env.DB.prepare("UPDATE filters SET official_name = ?1 WHERE id = ?2 AND EXISTS (SELECT 1 FROM registrations WHERE id = ?3 AND status = 'approved')")
          .bind(r.name, r.filter_id ?? "", id),
      ]);
      if (!moved.meta.changes) fail(409, "state", "Only a waiting request of a shown look can be approved.");
    } else if (input.action === "rename") {
      if (r.status !== "pending") fail(409, "state", "Only a waiting request can be sent back.");
      const moved = await env.DB.prepare("UPDATE registrations SET status = 'needs_rename', note = ?, updated_at = ? WHERE id = ? AND status = 'pending'")
        .bind(note, t, id).run();
      if (!moved.meta.changes) fail(409, "state", "Only a waiting request can be sent back.");
    } else if (input.action === "reject") {
      if (!["pending", "needs_rename"].includes(r.status)) fail(409, "state", "Only an open request can be turned down.");
      const [moved] = await env.DB.batch([
        env.DB.prepare("UPDATE registrations SET status = 'rejected', note = ?, updated_at = ? WHERE id = ? AND status IN ('pending', 'needs_rename')").bind(note, t, id),
        // The points go back only with this turning down (a refund is once per request, whoever writes it).
        env.DB.prepare(
          `INSERT OR IGNORE INTO points (account_id, delta, kind, ref, available_at, created_at)
           SELECT account_id, ?2, 'refund', id, ?3, ?3 FROM registrations WHERE id = ?1 AND status = 'rejected' AND account_id IS NOT NULL`,
        ).bind(id, RULES.pointsToSpend, t),
      ]);
      if (!moved.meta.changes) fail(409, "state", "Only an open request can be turned down.");
    } else fail(400, "action", "approve, rename or reject");
    // Gone meanwhile: the person deleted the look (and was given the points back).
    const after = await env.DB.prepare("SELECT * FROM registrations WHERE id = ?").bind(id).first();
    if (!after) fail(404, "notFound", "No such request.");
    return json(registrationOut(after));
  }
  if (what === "approved" && method === "GET") {
    const rows = await env.DB.prepare("SELECT * FROM registrations WHERE status = 'approved' ORDER BY updated_at").all();
    return json({ filters: rows.results.map((r) => ({ registrationId: r.id, filterId: r.filter_id, name: r.name, country: r.country, creator: r.creator, baseId: r.base_id, recipe: JSON.parse(r.recipe) })) });
  }
  if (what === "shipped" && method === "POST") {
    const input = await body(request);
    const ids = Array.isArray(input.ids) ? input.ids.filter((x) => typeof x === "string").slice(0, 200) : [];
    const version = typeof input.version === "string" ? input.version.slice(0, 32) : "";
    if (!ids.length || !version) fail(400, "badRequest", "ids and version");
    await env.DB.batch(ids.map((rid) => env.DB.prepare("UPDATE registrations SET status = 'shipped', shipped_version = ?, updated_at = ? WHERE id = ? AND status = 'approved'").bind(version, now(), rid)));
    return json({ shipped: ids.length });
  }
  if (what === "filters" && method === "GET" && !id) {
    // The newest 50 (every photo is looked at by someone), or the reported and hidden ones.
    const where = url.searchParams.get("recent") ? "1 = 1" : "f.reports > 0 OR f.hidden != 0";
    const order = url.searchParams.get("recent") ? "f.created_at DESC" : "f.reports DESC, f.created_at DESC";
    const rows = await env.DB.prepare(
      `SELECT f.*, a.nickname, a.country AS creator_country, a.staff AS creator_staff, a.avatar_version AS creator_avatar, a.avatar_hidden AS creator_avatar_hidden, a.id AS creator_id, a.banned,
              (SELECT GROUP_CONCAT(reason) FROM reports WHERE filter_id = f.id) AS reasons
       FROM filters f JOIN accounts a ON a.id = f.account_id WHERE ${where} ORDER BY ${order} LIMIT ${url.searchParams.get("recent") ? 50 : 200}`,
    ).all();
    return json({ filters: rows.results.map((f) => ({ ...summary(f, creatorOf(f)), reports: f.reports, reasons: f.reasons, creatorId: f.creator_id, banned: !!f.banned })) });
  }
  if (what === "filters" && id && sub === "photo" && method === "GET") return photo(env, id, which, { admin: true });
  if (what === "filters" && id && method === "POST") {
    const input = await body(request);
    if (!["hide", "show"].includes(input.action)) fail(400, "action", "hide or show");
    if (input.action === "hide") {
      await env.DB.prepare("UPDATE filters SET hidden = 2 WHERE id = ?").bind(id).run();
    } else {
      // Shown after a look: the reports it was hidden for are done with, so it takes three new ones to hide it again.
      await env.DB.batch([
        env.DB.prepare("DELETE FROM reports WHERE filter_id = ?").bind(id),
        env.DB.prepare("UPDATE filters SET hidden = 0, reports = 0 WHERE id = ?").bind(id),
      ]);
    }
    return json({ ok: true });
  }
  if (what === "accounts" && id && method === "POST") {
    const input = await body(request);
    if (!["ban", "unban"].includes(input.action)) fail(400, "action", "ban or unban");
    await env.DB.prepare("UPDATE accounts SET banned = ? WHERE id = ?").bind(input.action === "ban" ? 1 : 0, id).run();
    return json({ ok: true });
  }
  if (what === "avatars" && method === "GET" && !id) {
    // The newest 50 (every photo is looked at by someone), or the reported and hidden ones.
    const recent = url.searchParams.get("recent");
    const rows = await env.DB.prepare(
      `SELECT a.id, a.nickname, a.avatar_version, a.avatar_hidden, a.avatar_reports, a.banned,
              (SELECT GROUP_CONCAT(reason) FROM avatar_reports WHERE owner_id = a.id) AS reasons
       FROM accounts a WHERE a.avatar_version IS NOT NULL AND ${recent ? "1 = 1" : "(a.avatar_reports > 0 OR a.avatar_hidden != 0)"}
       ORDER BY ${recent ? "a.avatar_version DESC" : "a.avatar_reports DESC, a.avatar_version DESC"} LIMIT ${recent ? 50 : 200}`,
    ).all();
    return json({ avatars: rows.results.map((r) => ({ id: r.id, nickname: r.nickname, version: r.avatar_version, hidden: r.avatar_hidden !== 0, reports: r.avatar_reports, reasons: r.reasons, banned: !!r.banned })) });
  }
  if (what === "avatars" && id && method === "GET") return avatarImage(request, env, id, { admin: true });
  if (what === "avatars" && id && method === "POST") {
    const input = await body(request);
    if (input.action === "remove") {
      await env.PHOTOS.delete(avatarObject(id));
      await env.DB.batch([
        env.DB.prepare("UPDATE accounts SET avatar_version = NULL, avatar_hidden = 0, avatar_reports = 0 WHERE id = ?").bind(id),
        env.DB.prepare("DELETE FROM avatar_reports WHERE owner_id = ?").bind(id),
      ]);
    } else if (input.action === "hide") {
      await env.DB.prepare("UPDATE accounts SET avatar_hidden = 2 WHERE id = ?").bind(id).run();
    } else if (input.action === "show") {
      // As for a look: the reports are done with once the admin has looked.
      await env.DB.batch([
        env.DB.prepare("DELETE FROM avatar_reports WHERE owner_id = ?").bind(id),
        env.DB.prepare("UPDATE accounts SET avatar_hidden = 0, avatar_reports = 0 WHERE id = ?").bind(id),
      ]);
    } else fail(400, "action", "hide, show or remove");
    return json({ ok: true });
  }
  if (what === "attest" && method === "GET") {
    const rows = await env.DB.prepare("SELECT day, action, proven, count FROM attest_stats WHERE day >= ? ORDER BY day DESC, action, proven")
      .bind(Math.floor(now() / 86400) - 13).all();
    return json({ required: attestRequired(env), days: rows.results });
  }
  if (what === "points" && method === "GET") {
    const since = now() - 7 * 86400;
    const rows = await env.DB.prepare(
      `SELECT a.id, a.nickname, a.created_at, SUM(p.delta) AS earned, COUNT(*) AS events
       FROM points p JOIN accounts a ON a.id = p.account_id WHERE p.kind IN ('like', 'use') AND p.created_at >= ?
       GROUP BY a.id ORDER BY earned DESC LIMIT 50`,
    ).bind(since).all();
    return json({ earners: rows.results });
  }
  fail(404, "notFound", "No such page.");
}

// MARK: Routing

async function route(request, env, ctx) {
  const url = new URL(request.url);
  const parts = url.pathname.split("/").filter(Boolean);
  const method = request.method;
  if (parts[0] === "admin" && parts.length === 1 && method === "GET") {
    return new Response(adminPage, {
      headers: {
        "content-type": "text/html; charset=utf-8",
        "cache-control": "no-store",
        "content-security-policy": "default-src 'self'; img-src 'self' blob:; style-src 'unsafe-inline'; script-src 'unsafe-inline'; frame-ancestors 'none'",
        "x-content-type-options": "nosniff",
        "referrer-policy": "no-referrer",
      },
    });
  }
  if (parts[0] !== "v1") fail(404, "notFound", "No such page.");
  const [, what, id, sub, which] = parts;
  if (what === "admin") return adminRoute(request, env, url, parts.slice(2));
  if (what === "accounts" && !id && method === "POST") return createAccount(request, env);
  if (what === "me" && !id) {
    if (method === "GET") return me(request, env);
    if (method === "PUT") return updateMe(request, env);
    if (method === "DELETE") return deleteMe(request, env);
  }
  if (what === "me" && id === "paid" && method === "POST") return confirmPaid(request, env);
  if (what === "me" && id === "attest" && method === "POST") return attest(request, env);
  if (what === "attest" && id === "challenge" && method === "POST") return challenge(env);
  if (what === "me" && id === "avatar" && !sub) {
    if (method === "PUT") return setAvatar(request, env);
    if (method === "DELETE") return removeAvatar(request, env);
  }
  if (what === "filters" && !id) {
    if (method === "GET") return listFilters(request, env, url);
    if (method === "POST") return upload(request, env);
  }
  if (what === "filters" && id) {
    if (!sub && method === "GET") return getFilter(request, env, id);
    if (!sub && method === "DELETE") return deleteFilter(request, env, id);
    if (sub === "photo" && method === "GET") return photo(env, id, which, { request, ctx });
    if (sub === "like" && method === "PUT") return like(request, env, id, true);
    if (sub === "like" && method === "DELETE") return like(request, env, id, false);
    if (sub === "use" && method === "POST") return use(request, env, id);
    if (sub === "report" && method === "POST") return report(request, env, id);
  }
  if (what === "creators" && id && !sub && method === "GET") return creatorPage(request, env, id);
  if (what === "creators" && id && sub === "avatar" && !which && method === "GET") return avatarImage(request, env, id);
  if (what === "creators" && id && sub === "avatar" && which === "report" && method === "POST") return reportAvatar(request, env, id);
  if (what === "blocks" && id && method === "PUT") return setBlock(request, env, id, true);
  if (what === "blocks" && id && method === "DELETE") return setBlock(request, env, id, false);
  if (what === "unlocks" && method === "POST") return unlock(request, env);
  if (what === "registrations" && !id && method === "POST") return register(request, env);
  if (what === "registrations" && id && method === "PUT") return rename(request, env, id);
  fail(404, "notFound", "No such page.");
}

/** The website's card for a shared filter link (`https://bokkiyaw.com/f/<id>`) reads that one shown filter from the browser:
 *  only `GET /v1/filters/:id`, and only for the site itself and its preview deployments. Everything else stays app-only. */
const SITE_ORIGIN = /^https:\/\/((www\.)?bokkiyaw\.com|([a-z0-9-]+\.)?bokkiyaw\.pages\.dev)$/;
function forSite(request, response) {
  const origin = request.headers.get("origin") ?? "";
  if (request.method !== "GET" || !SITE_ORIGIN.test(origin) || !/^\/v1\/filters\/[^/]+$/.test(routeOf(request))) return response;
  const out = new Response(response.body, response);
  out.headers.set("access-control-allow-origin", origin);
  out.headers.append("vary", "origin");
  return out;
}

/** The path of a request for the log: no query (a query may carry what a person typed). */
function routeOf(request) {
  try { return new URL(request.url).pathname; } catch { return "?"; }
}

/** The photo store with its backup (2026-12-04, 대표): every photo written to `PHOTOS` is written to `PHOTOS_BACKUP` too, and
 *  every delete deletes both, so the backup does not keep a photo a person removed (privacy policy unchanged). It guards
 *  against a bucket or object lost by mistake, not against a wrong delete in this code. A photo missing from `PHOTOS` is
 *  read from the backup, and logged as an error so the dashboard's alert says the main bucket lost something. A backup
 *  write or delete that fails does not fail the request: it is logged as an error for the same alert, and a marker
 *  `BACKUP_SYNC` + key goes into `PHOTOS`, so the cron (`syncPhotoBackup`) makes the backup match again: a removed photo is
 *  then removed from the backup too, a missed copy is written. Without the binding (tests, local runs) the store is
 *  `PHOTOS` alone. */
// Not exported: a Worker module may export only handlers (and objects); a plain string stops the runtime from starting.
const BACKUP_SYNC = "backup-sync/";
export function withPhotoBackup(env) {
  const main = env.PHOTOS, copy = env.PHOTOS_BACKUP;
  if (!main || !copy) return env;
  // The key's first part only (photos, avatars): no look or account id in the log.
  const area = (key) => String(key).split("/")[0];
  const later = async (what, keys, e) => {
    console.error(`photo backup ${what} failed (${area(keys[0])}): ${e?.message ?? e}`);
    for (const key of keys) {
      await main.put(BACKUP_SYNC + key, "").catch((m) => console.error(`photo backup marker failed (${area(key)}): ${m?.message ?? m}`));
    }
  };
  const photos = {
    async get(key, options) {
      const object = await main.get(key, options);
      if (object) return object;
      const saved = await copy.get(key, options).catch((e) => { console.error(`photo backup read failed (${area(key)}): ${e?.message ?? e}`); });
      if (saved) console.error(`photo read from backup (${area(key)}): missing from the main bucket`);
      return saved ?? null;
    },
    async put(key, value, options) {
      const stored = await main.put(key, value, options);
      await copy.put(key, value, options).catch((e) => later("write", [key], e));
      return stored;
    },
    async delete(keys) {
      await main.delete(keys);
      await copy.delete(keys).catch((e) => later("delete", [keys].flat(), e));
    },
  };
  return { ...env, PHOTOS: photos };
}

/** The cron's backup repair: for each marker left by a failed backup write or delete, the backup is made to match the main
 *  bucket (the photo copied if it is there, deleted if it is not) and the marker goes. A marker that still fails stays for
 *  the next run, logged as an error. */
export async function syncPhotoBackup(env) {
  const main = env.PHOTOS, copy = env.PHOTOS_BACKUP;
  if (!main || !copy) return;
  let cursor;
  do {
    const page = await main.list({ prefix: BACKUP_SYNC, cursor, limit: 100 });
    for (const marker of page.objects) {
      const key = marker.key.slice(BACKUP_SYNC.length);
      try {
        const object = await main.get(key);
        if (object) await copy.put(key, await object.arrayBuffer(), { httpMetadata: object.httpMetadata });
        else await copy.delete(key);
        await main.delete(marker.key);
      } catch (e) {
        console.error(`photo backup repair failed (${key.split("/")[0]}): ${e?.message ?? e}`);
      }
    }
    cursor = page.truncated ? page.cursor : undefined;
  } while (cursor);
}

export default {
  async fetch(request, env, ctx) {
    return forSite(request, await answer(request, withPhotoBackup(env), ctx));
  },
  async scheduled(event, env, ctx) {
    // Logged as an error, so the dashboard's error alert sees a cron that failed.
    const run = (name, job) => job.catch((e) => console.error(`cron failed (${name}): ${e?.message ?? e}`));
    ctx.waitUntil(Promise.all([run("rescore", rescore(env)), run("photo backup", syncPhotoBackup(env)), run("media cleanup", drainMediaDeletes(withPhotoBackup(env)))]));
  },
};

/** The answer to a request, a refusal included (`Failure` as `{error, message}`). */
async function answer(request, env, ctx) {
  try {
    return await route(request, env, ctx);
  } catch (e) {
    if (e instanceof Failure) return json({ error: e.code, message: e.message }, e.status);
    // What the request wrote about (a look, an account) was deleted while it ran; nothing was written.
    if (String(e?.message).includes("FOREIGN KEY constraint failed")) {
      // Expected only for that race; logged so a real foreign-key mistake in a statement leaves a trace.
      console.error(`foreign key: ${request.method} ${routeOf(request)}: ${e.message}`);
      return json({ error: "notFound", message: "That is gone now." }, 404);
    }
    console.error(`server error: ${request.method} ${routeOf(request)}:`, e);
    return json({ error: "server", message: "Something went wrong. Try again." }, 500);
  }
}
