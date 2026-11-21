// The sealing in src/avatar.js on its own: no key means the feature is off, and a sealed photo opens only for its account
// and version.
import { test } from "node:test";
import assert from "node:assert/strict";
import { avatarKey, avatarPath, openAvatar, sealAvatar } from "../src/avatar.js";

const keyText = btoa(String.fromCharCode(...Array.from({ length: 32 }, (_, i) => i)));

test("no key, or a key of the wrong size, turns profile photos off", async () => {
  assert.equal(await avatarKey({}), null);
  assert.equal(await avatarKey({ AVATAR_KEY: btoa("short") }), null);
  assert.equal(await avatarKey({ AVATAR_KEY: "not base64 !!" }), null);
  assert.notEqual(await avatarKey({ AVATAR_KEY: keyText }), null);
});

test("a sealed photo opens only with its key, account and version", async () => {
  const key = await avatarKey({ AVATAR_KEY: keyText });
  const other = await avatarKey({ AVATAR_KEY: btoa(String.fromCharCode(...Array.from({ length: 32 }, (_, i) => 255 - i))) });
  const photo = new Uint8Array([0xff, 0xd8, 1, 2, 3, 0xff, 0xd9]);
  const sealed = await sealAvatar(key, "a".repeat(24), 100, photo);
  assert.deepEqual(await openAvatar(key, "a".repeat(24), 100, sealed), photo);
  assert.equal(await openAvatar(key, "b".repeat(24), 100, sealed), null);
  assert.equal(await openAvatar(key, "a".repeat(24), 101, sealed), null);
  assert.equal(await openAvatar(other, "a".repeat(24), 100, sealed), null);
  const tampered = sealed.slice();
  tampered[20] ^= 1;
  assert.equal(await openAvatar(key, "a".repeat(24), 100, tampered), null);
  // Two seals of the same photo differ (a fresh IV each time).
  assert.notDeepEqual(await sealAvatar(key, "a".repeat(24), 100, photo), sealed);
});

test("the avatar address: none without a photo or while hidden", () => {
  assert.equal(avatarPath("c".repeat(24), null, 0), null);
  assert.equal(avatarPath("c".repeat(24), 5, 1), null);
  assert.equal(avatarPath("c".repeat(24), 5, 0), `/v1/creators/${"c".repeat(24)}/avatar?v=5`);
});
