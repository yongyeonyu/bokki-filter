// A preview photo from the app is not trusted. It must be a baseline or progressive JPEG, at most MAX_BYTES, no side longer
// than MAX_SIDE, and carry nothing about the person: no EXIF or XMP (APP1), no IPTC (APP13), no comment. The colour
// profile (APP2) and the JFIF and Adobe markers stay. The app re-encodes from pixels, so a photo with any of these did not
// come from it.
export const MAX_BYTES = 600 * 1024;
export const MAX_SIDE = 1080;

/** Null when the photo is acceptable, else a short reason. */
export function photoProblem(bytes, { maxBytes = MAX_BYTES, maxSide = MAX_SIDE } = {}) {
  if (!(bytes instanceof Uint8Array) || bytes.length < 4) return "missing";
  if (bytes.length > maxBytes) return "too large";
  if (bytes[0] !== 0xff || bytes[1] !== 0xd8) return "not a JPEG";
  let i = 2;
  let size = null;
  while (i + 4 <= bytes.length) {
    if (bytes[i] !== 0xff) return "broken";
    const marker = bytes[i + 1];
    if (marker === 0xd9 || marker === 0xda) break; // end, or the start of the picture data
    if (marker === 0xff) { i += 1; continue; }
    if (marker >= 0xd0 && marker <= 0xd7) { i += 2; continue; }
    const length = (bytes[i + 2] << 8) | bytes[i + 3];
    if (length < 2 || i + 2 + length > bytes.length) return "broken";
    if (marker === 0xe1 || marker === 0xed) return "metadata"; // APP1 (EXIF, XMP), APP13 (IPTC)
    if (marker === 0xfe) return "metadata"; // comment
    if ((marker >= 0xc0 && marker <= 0xc3) || (marker >= 0xc5 && marker <= 0xc7) || (marker >= 0xc9 && marker <= 0xcb) || (marker >= 0xcd && marker <= 0xcf)) {
      const height = (bytes[i + 5] << 8) | bytes[i + 6];
      const width = (bytes[i + 7] << 8) | bytes[i + 8];
      size = { width, height };
    }
    i += 2 + length;
  }
  if (!size || size.width === 0 || size.height === 0) return "broken";
  if (Math.max(size.width, size.height) > maxSide) return "too large";
  return null;
}

// Queue rows are written in the same D1 transaction that removes the account.
// R2 delete is idempotent, so it is safe to replay after a failed acknowledgement.
export async function drainMediaDeletes(env, batch = null) {
  const query = batch === null
    ? env.DB.prepare("SELECT object_key FROM pending_media_deletes ORDER BY attempts, rowid LIMIT 40")
    : env.DB.prepare("SELECT object_key FROM pending_media_deletes WHERE batch_id = ? LIMIT 40").bind(batch);
  const { results } = await query.all();
  if (!results.length) return;
  const updates = [];
  for (const { object_key: key } of results) {
    try {
      await env.PHOTOS.delete(key);
      updates.push(env.DB.prepare("DELETE FROM pending_media_deletes WHERE object_key = ?").bind(key));
    } catch {
      console.error("Account media deletion deferred");
      updates.push(env.DB.prepare("UPDATE pending_media_deletes SET attempts = attempts + 1 WHERE object_key = ?").bind(key));
    }
  }
  await env.DB.batch(updates);
}
