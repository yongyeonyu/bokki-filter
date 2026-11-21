// Profile photos (2026-11-21, 대표): checked like the market's preview photos, then kept in R2 encrypted with AES-GCM under
// the Worker secret AVATAR_KEY (32 bytes, base64). What is stored is iv (12 bytes) followed by the ciphertext; the account
// id and version are bound in as additional data, so one person's stored photo can't be served as another's.
import { photoProblem } from "./photo.js";

export const AVATAR_MAX_BYTES = 300 * 1024;
export const AVATAR_MAX_SIDE = 512;

/** Null when the photo is acceptable, else a short reason. */
export function avatarProblem(bytes) {
  return photoProblem(bytes, { maxBytes: AVATAR_MAX_BYTES, maxSide: AVATAR_MAX_SIDE });
}

export const avatarObject = (accountId) => `avatars/${accountId}.bin`;
const aad = (accountId, version) => new TextEncoder().encode(`avatar:${accountId}:${version}`);

/** The key, or null when the secret is missing or not 32 bytes (the feature is then off). */
export async function avatarKey(env) {
  if (typeof env.AVATAR_KEY !== "string") return null;
  let raw;
  try { raw = Uint8Array.from(atob(env.AVATAR_KEY.trim()), (c) => c.charCodeAt(0)); } catch { return null; }
  if (raw.length !== 32) return null;
  return crypto.subtle.importKey("raw", raw, "AES-GCM", false, ["encrypt", "decrypt"]);
}

export async function sealAvatar(key, accountId, version, bytes) {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const sealed = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: aad(accountId, version) }, key, bytes));
  const out = new Uint8Array(12 + sealed.length);
  out.set(iv);
  out.set(sealed, 12);
  return out;
}

/** The JPEG, or null when the stored bytes don't open with this key for this account and version. */
export async function openAvatar(key, accountId, version, stored) {
  if (!(stored instanceof Uint8Array) || stored.length < 12 + 16) return null;
  try {
    const plain = await crypto.subtle.decrypt({ name: "AES-GCM", iv: stored.slice(0, 12), additionalData: aad(accountId, version) }, key, stored.slice(12));
    return new Uint8Array(plain);
  } catch {
    return null;
  }
}

/** Where the app fetches a shown avatar; the version makes a new photo a new address. */
export function avatarPath(accountId, version, hidden) {
  return version == null || hidden ? null : `/v1/creators/${accountId}/avatar?v=${version}`;
}
