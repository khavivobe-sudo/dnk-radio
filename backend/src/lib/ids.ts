/** Identifier / token helpers. IDs are UUID v4 lowercase strings (contract §0). */
import { createHash, randomBytes, randomUUID } from 'node:crypto';

export function uuid(): string {
  return randomUUID().toLowerCase();
}

/**
 * UUID v7 — time-ordered, lowercase, 36 chars.
 *
 * The gift pipeline needs an event id that **sorts by time**. Two reasons:
 *
 *  1. `gift_transactions` and `outbox_events` are appended to constantly and
 *     read by range ("everything after the last reconciled id"). A random v4
 *     key makes every one of those reads a full index scan and keeps the B-tree
 *     permanently fragmented, because new keys land at random pages.
 *  2. Reconciliation walks the outbox in creation order. With v7 that is the
 *     primary key order, so the walk is a forward index scan instead of a sort.
 *
 * Layout (RFC 9562 §5.7): 48-bit Unix ms | version 7 | 12-bit rand_a |
 * variant | 62-bit rand_b. `crypto.randomUUID()` cannot produce a v7, so the
 * bytes are built by hand. The `rand_a` field is used as a counter within a
 * millisecond — with more than 4096 events in the same millisecond the counter
 * wraps, which is still monotonic enough for an index and never collides in
 * practice (a collision would need the same ms AND the same 62 random bits).
 */
let _v7LastMs = 0;
let _v7Counter = 0;

export function uuidv7(now: number = Date.now()): string {
  const bytes = randomBytes(16);

  // 48-bit big-endian timestamp.
  const ms = Math.max(0, Math.trunc(now));
  bytes[0] = (ms / 2 ** 40) & 0xff;
  bytes[1] = (ms / 2 ** 32) & 0xff;
  bytes[2] = (ms / 2 ** 24) & 0xff;
  bytes[3] = (ms / 2 ** 16) & 0xff;
  bytes[4] = (ms / 2 ** 8) & 0xff;
  bytes[5] = ms & 0xff;

  // rand_a: a 12-bit counter that increments while the clock stands still, so
  // two events in the same millisecond still sort in creation order.
  if (ms === _v7LastMs) {
    _v7Counter = (_v7Counter + 1) & 0x0fff;
  } else {
    _v7LastMs = ms;
    _v7Counter = 0;
  }
  bytes[6] = 0x70 | ((_v7Counter >> 8) & 0x0f); // version 7 + counter high
  bytes[7] = _v7Counter & 0xff;

  // Variant 10xx (RFC 4122/9562).
  bytes[8] = (bytes[8]! & 0x3f) | 0x80;

  const hex = bytes.toString('hex');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
}

/** Test seam: reset the v7 in-millisecond counter. */
export function resetUuidV7State(): void {
  _v7LastMs = 0;
  _v7Counter = 0;
}

/** URL-safe random token, `bytes` of entropy. */
export function randomToken(bytes = 32): string {
  return randomBytes(bytes).toString('base64url');
}

export function sha256Hex(value: string): string {
  return createHash('sha256').update(value).digest('hex');
}

/** Short human-friendly suffix, e.g. `#a1b2c3d4` for user search by id8. */
export function id8(id: string): string {
  return id.replace(/-/g, '').slice(0, 8);
}

/** Deterministic room-ish slug used for demo data / tests. */
export function slug(text: string): string {
  return text
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 48);
}
