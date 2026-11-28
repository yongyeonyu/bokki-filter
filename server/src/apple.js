// Is this the unlock, bought and not refunded? The app sends StoreKit's signed transaction (JWS). Its payload is only read
// for the transaction id; the answer comes from Apple's App Store Server API over TLS, called with the key kept in the
// Worker's secrets. Without the key the check fails closed. ALLOW_UNVERIFIED_UNLOCK=1 (local .dev.vars only) skips Apple.

const PRODUCTION = "https://api.storekit.itunes.apple.com";
const SANDBOX = "https://api.storekit-sandbox.itunes.apple.com";

function base64UrlDecode(text) {
  const padded = text.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(text.length / 4) * 4, "=");
  return Uint8Array.from(atob(padded), (c) => c.charCodeAt(0));
}

const base64Url = (bytes) => btoa(String.fromCharCode(...new Uint8Array(bytes))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

export function jwsPayload(jws) {
  if (typeof jws !== "string" || jws.length > 20000) return null;
  const parts = jws.split(".");
  if (parts.length !== 3) return null;
  try {
    return JSON.parse(new TextDecoder().decode(base64UrlDecode(parts[1])));
  } catch {
    return null;
  }
}

async function appleToken(env) {
  const pem = env.ASC_PRIVATE_KEY.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const key = await crypto.subtle.importKey("pkcs8", base64UrlDecode(pem),
    { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const now = Math.floor(Date.now() / 1000);
  const header = base64Url(new TextEncoder().encode(JSON.stringify({ alg: "ES256", kid: env.ASC_KEY_ID, typ: "JWT" })));
  const claims = base64Url(new TextEncoder().encode(JSON.stringify({
    iss: env.ASC_ISSUER_ID, iat: now, exp: now + 600, aud: "appstoreconnect-v1", bid: env.BUNDLE_ID,
  })));
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(`${header}.${claims}`));
  return `${header}.${claims}.${base64Url(signature)}`;
}

/** { ok: true, transactionId } when Apple confirms the unlock; { ok: false, reason } otherwise. */
export async function confirmUnlock(env, jws, fetcher = fetch) {
  const claimed = jwsPayload(jws);
  if (!claimed || claimed.productId !== env.UNLOCK_PRODUCT_ID || claimed.bundleId !== env.BUNDLE_ID) return { ok: false, reason: "not the unlock" };
  const id = String(claimed.transactionId ?? "");
  if (!/^\d{1,32}$/.test(id)) return { ok: false, reason: "not the unlock" };
  return checkTransaction(env, id, fetcher);
}

/** Asks Apple about a transaction id again (a request to register a filter checks that the purchase still stands). */
export async function checkTransaction(env, id, fetcher = fetch) {
  if (env.ALLOW_UNVERIFIED_UNLOCK === "1") return { ok: true, transactionId: id };
  if (!/^\d{1,32}$/.test(String(id ?? ""))) return { ok: false, reason: "not the unlock" };
  if (!env.ASC_PRIVATE_KEY || !env.ASC_KEY_ID || !env.ASC_ISSUER_ID) return { ok: false, reason: "not configured" };
  const token = await appleToken(env);
  for (const host of [PRODUCTION, SANDBOX]) {
    // A network failure or an answer that can't be read is "can't tell now" (the caller's busy path), never a 500.
    let response, answer;
    try {
      response = await fetcher(`${host}/inApps/v1/transactions/${id}`, { headers: { Authorization: `Bearer ${token}` } });
      if (response.status === 404) continue;
      if (!response.ok) return { ok: false, reason: `apple ${response.status}` };
      answer = await response.json();
    } catch {
      return { ok: false, reason: "network" };
    }
    const info = jwsPayload(answer?.signedTransactionInfo);
    if (!info || info.productId !== env.UNLOCK_PRODUCT_ID || info.bundleId !== env.BUNDLE_ID) return { ok: false, reason: "not the unlock" };
    if (info.revocationDate) return { ok: false, reason: "refunded" };
    return { ok: true, transactionId: id };
  }
  return { ok: false, reason: "unknown transaction" };
}
