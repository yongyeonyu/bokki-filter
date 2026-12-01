// App Attest (docs/community.md): is this request from the real app on a real device? Nothing here refuses a request; the
// callers decide what an unproven one may earn. Apple: "Validating apps that connect to your server".
import appleRoot from "./attest-root.js";

export const CHALLENGE_LIFE = 5 * 60;
export const TIME_SLACK = 5 * 60;

const NONCE_OID = "1.2.840.113635.100.8.2";
const encoder = new TextEncoder();

const concat = (...parts) => {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of parts) { out.set(p, at); at += p.length; }
  return out;
};
const digest = async (bytes) => new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));
const same = (a, b) => a.length === b.length && a.every((x, i) => x === b[i]);
const toBase64 = (bytes) => btoa(String.fromCharCode(...bytes));

export function fromBase64(text, limit = 16 * 1024) {
  if (typeof text !== "string" || !text || text.length > limit || !/^[A-Za-z0-9+/]+={0,2}$/.test(text)) throw new Error("base64");
  return Uint8Array.from(atob(text), (c) => c.charCodeAt(0));
}

// MARK: CBOR (only what App Attest sends: definite lengths, no tags or floats)

export function cbor(bytes) {
  let at = 0;
  const take = (n) => {
    if (at + n > bytes.length) throw new Error("cbor: short");
    return bytes.subarray(at, (at += n));
  };
  function item(depth) {
    if (depth > 6) throw new Error("cbor: deep");
    const first = take(1)[0];
    const major = first >> 5, low = first & 31;
    let n = low;
    if (low >= 24) {
      if (low > 26) throw new Error("cbor: length");
      n = take(1 << (low - 24)).reduce((v, b) => v * 256 + b, 0);
    }
    if (major === 0) return n;
    if (major === 1) return -1 - n;
    if (major === 2) return take(n);
    if (major === 3) return new TextDecoder().decode(take(n));
    if (major === 4 || major === 5) {
      if (n > 32) throw new Error("cbor: large");
      if (major === 4) return Array.from({ length: n }, () => item(depth + 1));
      return new Map(Array.from({ length: n }, () => [item(depth + 1), item(depth + 1)]));
    }
    throw new Error("cbor: type");
  }
  const value = item(0);
  if (at !== bytes.length) throw new Error("cbor: trailing");
  return value;
}

// MARK: DER and certificates

/** One DER element at `at`: its tag, its content and the whole of it. */
function element(bytes, at = 0) {
  if (at + 2 > bytes.length) throw new Error("der: short");
  const tag = bytes[at];
  let length = bytes[at + 1], head = 2;
  if (length & 0x80) {
    const count = length & 0x7f;
    if (count < 1 || count > 3 || at + 2 + count > bytes.length) throw new Error("der: length");
    length = bytes.subarray(at + 2, at + 2 + count).reduce((v, b) => v * 256 + b, 0);
    head += count;
  }
  const end = at + head + length;
  if (end > bytes.length) throw new Error("der: short");
  return { tag, content: bytes.subarray(at + head, end), whole: bytes.subarray(at, end), end };
}

function children(content) {
  const out = [];
  for (let at = 0; at < content.length; ) {
    const e = element(content, at);
    out.push(e);
    at = e.end;
  }
  return out;
}

function oid(content) {
  const parts = [];
  let value = 0;
  for (const byte of content) {
    value = value * 128 + (byte & 0x7f);
    if (!(byte & 0x80)) { parts.push(value); value = 0; }
  }
  const first = Math.min(Math.floor(parts[0] / 40), 2);
  return [first, parts[0] - first * 40, ...parts.slice(1)].join(".");
}

function time({ tag, content }) {
  let text = new TextDecoder().decode(content);
  if (tag === 0x17) text = (Number(text.slice(0, 2)) < 50 ? "20" : "19") + text;
  const m = /^(\d{4})(\d\d)(\d\d)(\d\d)(\d\d)(\d\d)Z$/.exec(text);
  if (!m) throw new Error("der: time");
  return Date.UTC(+m[1], m[2] - 1, +m[3], +m[4], +m[5], +m[6]) / 1000;
}

const HASHES = { "1.2.840.10045.4.3.2": "SHA-256", "1.2.840.10045.4.3.3": "SHA-384" };
const CURVES = { "1.2.840.10045.3.1.7": ["P-256", 32], "1.3.132.0.34": ["P-384", 48] };

export function certificate(der) {
  const [tbs, algorithm, signature] = children(element(der).content);
  const fields = children(tbs.content);
  if (fields[0].tag === 0xa0) fields.shift(); // version
  const [, , issuer, validity, subject, spki, ...rest] = fields;
  const [notBefore, notAfter] = children(validity.content).map(time);
  const extensions = new Map();
  const wrapper = rest.find((f) => f.tag === 0xa3);
  if (wrapper) {
    for (const extension of children(element(wrapper.content).content)) {
      const parts = children(extension.content);
      extensions.set(oid(parts[0].content), parts[parts.length - 1].content);
    }
  }
  const [keyAlgorithm, keyBits] = children(spki.content);
  const curve = CURVES[oid(children(keyAlgorithm.content)[1].content)];
  const hash = HASHES[oid(children(algorithm.content)[0].content)];
  if (!curve || !hash) throw new Error("certificate: algorithm");
  return {
    tbs: tbs.whole, hash, signature: signature.content.subarray(1), issuer: issuer.whole, subject: subject.whole,
    spki: spki.whole, point: keyBits.content.subarray(1), curve, notBefore, notAfter, extensions,
  };
}

/** WebCrypto takes r‖s, certificates and App Attest give DER. */
function rawSignature(der, size) {
  // A SEQUENCE of exactly two INTEGERs and nothing after it: any other tag is not a signature.
  const outer = element(der);
  if (outer.tag !== 0x30 || outer.end !== der.length) throw new Error("signature");
  const parts = children(outer.content);
  if (parts.length !== 2 || parts.some((part) => part.tag !== 0x02)) throw new Error("signature");
  return concat(...parts.map(({ content }) => {
    let n = content;
    while (n.length > size && n[0] === 0) n = n.subarray(1);
    if (n.length > size) throw new Error("signature");
    return concat(new Uint8Array(size - n.length), n);
  }));
}

async function verifies(spki, [curve, size], hash, signature, data) {
  const key = await crypto.subtle.importKey("spki", spki, { name: "ECDSA", namedCurve: curve }, false, ["verify"]);
  return crypto.subtle.verify({ name: "ECDSA", hash }, key, rawSignature(signature, size), data);
}

async function issuedBy(child, parent, at) {
  return same(child.issuer, parent.subject) && child.notBefore <= at && at <= child.notAfter
    && (await verifies(parent.spki, parent.curve, child.hash, child.signature, child.tbs));
}

/** A CA's basic constraints are a sequence that starts with TRUE. */
function isCA(cert) {
  const value = cert.extensions.get("2.5.29.19");
  if (!value) return false;
  const first = children(element(value).content)[0];
  return !!first && first.tag === 0x01 && first.content[0] !== 0;
}

function firstOctets(bytes) {
  const e = element(bytes);
  if (e.tag === 0x04) return e.content;
  if (!(e.tag & 0x20)) throw new Error("nonce");
  return firstOctets(e.content);
}

const pemBytes = (pem) => fromBase64(pem.replace(/-----[^-]+-----/g, "").replace(/\s+/g, ""));

// MARK: Challenges

async function mac(env, text) {
  const key = await crypto.subtle.importKey("raw", encoder.encode(env.ATTEST_KEY), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return toBase64(new Uint8Array(await crypto.subtle.sign("HMAC", key, encoder.encode(text))));
}

/** A challenge the server can check without keeping it: random bytes and an end time, signed. */
export async function newChallenge(env, now) {
  const text = `${toBase64(crypto.getRandomValues(new Uint8Array(32)))}.${now + CHALLENGE_LIFE}`;
  return `${text}.${await mac(env, text)}`;
}

export async function challengeStands(env, challenge, now) {
  if (typeof challenge !== "string" || challenge.length > 200) return false;
  const parts = challenge.split(".");
  if (parts.length !== 3 || !(Number(parts[1]) >= now)) return false;
  const expected = await mac(env, `${parts[0]}.${parts[1]}`);
  return same(encoder.encode(expected), encoder.encode(parts[2]));
}

// MARK: Attestation and assertion

/** The root Apple's chain ends in; a local test may name its own (ALLOW_DEV_ATTEST only). */
const rootFor = (env) => pemBytes(env.ALLOW_DEV_ATTEST === "1" && env.ATTEST_TEST_ROOT ? env.ATTEST_TEST_ROOT : appleRoot);

const PRODUCTION = concat(encoder.encode("appattest"), new Uint8Array(7));
const DEVELOPMENT = ["appattestdevelop", "appattestsandbox"].map((t) => encoder.encode(t));

/** Checks a new key's attestation; `{ keyId, publicKey }` (both base64) when it is genuine, else throws. */
export async function checkAttestation(env, { keyId, attestation, challenge }, now) {
  if (!env.ATTEST_KEY || !env.APP_ID) throw new Error("off");
  if (!(await challengeStands(env, challenge, now))) throw new Error("challenge");
  const id = fromBase64(keyId, 64);
  const object = cbor(fromBase64(attestation));
  if (object.get("fmt") !== "apple-appattest") throw new Error("format");
  const chain = object.get("attStmt").get("x5c");
  const authData = object.get("authData");
  if (!Array.isArray(chain) || chain.length !== 2 || !(authData instanceof Uint8Array) || authData.length < 87) throw new Error("shape");
  const [leaf, middle] = chain.map(certificate);
  const root = certificate(rootFor(env));
  if (!isCA(middle) || !(await issuedBy(middle, root, now)) || !(await issuedBy(leaf, middle, now))) throw new Error("chain");
  const nonce = await digest(concat(authData, await digest(encoder.encode(challenge))));
  const named = leaf.extensions.get(NONCE_OID);
  if (!named || !same(firstOctets(named), nonce)) throw new Error("nonce");
  if (!same(await digest(leaf.point), id)) throw new Error("key");
  if (!same(authData.subarray(0, 32), await digest(encoder.encode(env.APP_ID)))) throw new Error("app");
  if (authData.subarray(33, 37).some((b) => b !== 0)) throw new Error("counter");
  const aaguid = authData.subarray(37, 53);
  if (!same(aaguid, PRODUCTION) && !(env.ALLOW_DEV_ATTEST === "1" && DEVELOPMENT.some((d) => same(aaguid, d)))) throw new Error("environment");
  if (authData[53] !== 0 || authData[54] !== 32 || !same(authData.subarray(55, 87), id)) throw new Error("credential");
  return { keyId, publicKey: toBase64(leaf.spki) };
}

/** What the app signs for one request. The same lines are built in MarketAttest.swift. */
export const signedText = ({ method, path, bodyHash, tokenHash, time }) => `${method}\n${path}\n${bodyHash}\n${tokenHash}\n${time}`;

/** The assertion's counter when the signature is this key's over this text for this app, else throws. The caller makes
 *  sure the counter is larger than the last one kept. */
export async function checkAssertion(env, publicKey, assertion, text) {
  const object = cbor(fromBase64(assertion, 2048));
  const signature = object.get("signature"), authData = object.get("authenticatorData");
  if (!(signature instanceof Uint8Array) || !(authData instanceof Uint8Array) || authData.length < 37) throw new Error("shape");
  if (!same(authData.subarray(0, 32), await digest(encoder.encode(env.APP_ID)))) throw new Error("app");
  const nonce = await digest(concat(authData, await digest(encoder.encode(text))));
  if (!(await verifies(fromBase64(publicKey, 400), CURVES["1.2.840.10045.3.1.7"], "SHA-256", signature, nonce))) throw new Error("signature");
  return authData.subarray(33, 37).reduce((v, b) => v * 256 + b, 0);
}
