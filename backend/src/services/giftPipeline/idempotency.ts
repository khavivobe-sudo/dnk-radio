/**
 * Idempotency state machine for gift sending (spec BƯỚC 1).
 *
 * A request key moves through exactly four states:
 *
 * ```
 *   (absent) --claim--> PROCESSING --commit--> COMMITTED --publish--> SUCCESS
 *                            |                        |
 *                            +-------fail------------>+--> FAILED
 * ```
 *
 * * **PROCESSING** — a request holds the key. Another request with the same key
 *   gets `409` + `Retry-After: 1`. This is what stops a double-tap from charging
 *   twice while the first request is still inside its DB transaction.
 * * **COMMITTED** — the money moved and the outbox row exists, but the event has
 *   not been published yet. A replay reads the outbox payload and answers from
 *   it; if the row is still PENDING the replay gets `409`, because returning a
 *   response for an event nobody has been told about yet would be a lie.
 * * **SUCCESS** — published. The stored response is replayed verbatim for 24 h.
 * * **FAILED** — the request threw. The same error is returned again; a client
 *   retrying with the same key must not get a *different* outcome than the one
 *   that actually happened.
 *
 * Why an in-memory state machine *and* a database index: the state machine makes
 * the common replay cheap and gives a clean 409 while work is in flight; the
 * unique index on `gift_transactions(sender_id, idempotency_key)` is the hard
 * guarantee. A process restart loses the states but not the index, and the DB
 * lookup in `resolveExisting` is what recovers the answer.
 */
import type { Db } from '../../db/types.ts';
import { conflict } from '../../lib/errors.ts';
import { logger } from '../../lib/logger.ts';
import { idemKey, TTL } from './keys.ts';
import { ttlStore } from './stores.ts';

export type IdemState = 'PROCESSING' | 'COMMITTED' | 'SUCCESS' | 'FAILED';

export interface IdemRecord {
  state: IdemState;
  /** Set once the DB commit succeeded. */
  eventId?: string;
  /** The outbox row the commit wrote; a COMMITTED replay reads its payload. */
  outboxEventId?: string;
  /** The exact response body, stored on SUCCESS. */
  response?: unknown;
  /** The error to reproduce, stored on FAILED. */
  error?: { status: number; code: string; message: string; details?: unknown };
}

/** 409 with `Retry-After: 1` — the spec's answer for work already in flight. */
export function inFlightError(message = 'Yêu cầu đang được xử lý, vui lòng thử lại'): Error {
  const err = conflict(message);
  // Attach the header without widening ApiError's public shape: the error
  // handler reads `retryAfterSec` off the details bag for 429 today, and the
  // route layer sets the header from here.
  (err as Error & { retryAfterSec?: number }).retryAfterSec = 1;
  return err;
}

export function peeking(userId: string, key: string): IdemRecord | undefined {
  return ttlStore.get<IdemRecord>(idemKey(userId, key));
}

/**
 * Claim a key for this request. Returns the existing record when another
 * request already owns it, otherwise stores PROCESSING and returns null.
 */
export function claim(userId: string, key: string): IdemRecord | null {
  const storeKey = idemKey(userId, key);
  const existing = ttlStore.get<IdemRecord>(storeKey);
  if (existing) return existing;
  ttlStore.set<IdemRecord>(storeKey, { state: 'PROCESSING' }, TTL.idemProcessing);
  return null;
}

export function markCommitted(userId: string, key: string, eventId: string, outboxEventId: string): void {
  ttlStore.set<IdemRecord>(
    idemKey(userId, key),
    { state: 'COMMITTED', eventId, outboxEventId },
    TTL.idemCommitted,
  );
}

export function markSuccess(userId: string, key: string, eventId: string, response: unknown): void {
  ttlStore.set<IdemRecord>(
    idemKey(userId, key),
    { state: 'SUCCESS', eventId, response },
    TTL.idemSuccess,
  );
}

export function markFailed(
  userId: string,
  key: string,
  error: { status: number; code: string; message: string; details?: unknown },
): void {
  ttlStore.set<IdemRecord>(idemKey(userId, key), { state: 'FAILED', error }, TTL.idemFailed);
}

/** Release a key that never got as far as a commit (validation rejected it). */
export function release(userId: string, key: string): void {
  ttlStore.delete(idemKey(userId, key));
}

/**
 * The database recovery path: the process may have restarted, or this may be a
 * second instance that never saw the PROCESSING write.
 *
 * Returns the committed row (if any) so the caller can replay from the outbox,
 * or null when the key is genuinely new. This is the *only* correct guard
 * against a double charge across restarts, which is why it runs before the
 * transaction even when the in-memory state said "absent".
 */
export async function findCommitted(
  db: Db,
  senderId: string,
  key: string,
): Promise<{ eventId: string; transactionId: string; comboCount: number; totalCoin: number } | null> {
  const row = await db.one<{
    id: string;
    event_id: string;
    combo_count: number;
    total_coin: number;
  }>(
    'SELECT id, event_id, combo_count, total_coin FROM gift_transactions WHERE sender_id = ? AND idempotency_key = ?',
    [senderId, key],
  );
  if (!row) return null;
  return {
    eventId: String(row.event_id),
    transactionId: String(row.id),
    comboCount: Number(row.combo_count),
    totalCoin: Number(row.total_coin),
  };
}

/** Read the stored outbox payload for a committed event (replay source). */
export async function readOutboxPayload(
  db: Db,
  eventId: string,
): Promise<{ id: string; status: string; payload: string } | null> {
  const row = await db.one<{ id: string; status: string; payload: string }>(
    'SELECT id, status, payload FROM outbox_events WHERE event_id = ? ORDER BY created_at DESC LIMIT 1',
    [eventId],
  );
  return row ? { id: String(row.id), status: String(row.status), payload: String(row.payload) } : null;
}

/**
 * Turn a stored outbox row into the replay answer.
 *
 * If it is already PUBLISHED the payload is the authoritative response, so the
 * client gets *exactly* the combo count and total the event was announced with
 * — not the live counter, which has moved on. If it is still PENDING the honest
 * answer is 409: the event exists but nobody has been told about it yet.
 */
export function replayFromOutbox(outbox: { status: string; payload: string }): unknown {
  if (outbox.status !== 'PUBLISHED') {
    throw inFlightError('Sự kiện quà đang được phát, vui lòng thử lại');
  }
  try {
    return JSON.parse(outbox.payload);
  } catch (err) {
    logger.warn('gift_outbox_payload_corrupt', {
      error: err instanceof Error ? err.message : 'unknown',
    });
    throw inFlightError('Sự kiện quà đang được phát, vui lòng thử lại');
  }
}
