/**
 * Gift outbox reconciliation (spec BƯỚC 4 / "reconciliation job", 1 minute).
 *
 * ## The failure this exists for
 *
 * The money transaction commits, then the process dies before the gift is
 * published. The sender has been charged, `gift_events` has the row, and the
 * receiver never sees an overlay. Without this job that gift is simply lost.
 *
 * Because the outbox row was written *inside* the money transaction, the crash
 * leaves a PENDING row behind — a durable to-do list. This job walks it and
 * republishes.
 *
 * ## What it does not do
 *
 * It never re-charges, never re-inserts and never touches a balance. Publishing
 * is idempotent on the client side (the event id is the dedup key), so a
 * republish of an event that actually did go out is harmless: the app drops the
 * duplicate. That is what makes "at least once" the right semantic here —
 * "exactly once" would need the receiver to ack, which a live overlay has no
 * reason to do.
 *
 * A row older than `STALE_AFTER_MS` is counted and left alone: republishing an
 * eleven-minute-old gift would make the overlay appear out of nowhere, long
 * after the moment it was for. The metric is the signal that something upstream
 * is broken.
 */
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { logger } from '../lib/logger.ts';
import { incCounter, observeHistogram, setGauge } from '../lib/metrics.ts';
import { emitRoom } from '../realtime/broadcast.ts';

export const OUTBOX_INTERVAL_MS = 60_000;
/**
 * Rows older than this are not republished.
 *
 * Two minutes covers a slow restart plus one missed tick, and is still short
 * enough that a republished gift belongs to something a viewer just watched.
 */
export const STALE_AFTER_MS = 2 * 60_000;
/** Bounded batch: one run must never try to republish an unbounded backlog. */
export const MAX_PER_RUN = 200;

interface OutboxRow {
  id: string;
  event_id: string;
  room_id: string;
  topic: string;
  payload: string;
  status: string;
  attempts: number;
  created_at: number;
}

export interface ReconcileResult {
  scanned: number;
  republished: number;
  stale: number;
  failed: number;
}

/**
 * One reconciliation pass.
 *
 * Exported so tests can drive it directly instead of waiting a minute, and so
 * a boot-time sweep can reuse it.
 */
export async function reconcileGiftOutbox(db: Db, now = nowMs()): Promise<ReconcileResult> {
  const rows = await db.all<OutboxRow>(
    `SELECT id, event_id, room_id, topic, payload, status, attempts, created_at
       FROM outbox_events
      WHERE status = 'PENDING'
      ORDER BY created_at ASC
      LIMIT ?`,
    [MAX_PER_RUN],
  );

  const result: ReconcileResult = { scanned: rows.length, republished: 0, stale: 0, failed: 0 };
  const cutoff = now - STALE_AFTER_MS;

  for (const row of rows) {
    if (Number(row.created_at) < cutoff) {
      result.stale += 1;
      incCounter('dnk_gift_outbox_stale_total');
      logger.warn('gift_outbox_stale', {
        outboxId: row.id,
        eventId: row.event_id,
        ageMs: now - Number(row.created_at),
        attempts: Number(row.attempts),
      });
      continue;
    }

    try {
      const payload = JSON.parse(row.payload) as { result?: { event?: unknown } };
      const event = payload.result?.event;
      if (!event) throw new Error('payload has no event');
      emitRoom(row.room_id, 'gift:event', event);
      await db.run(
        'UPDATE outbox_events SET status = ?, published_at = ?, attempts = attempts + 1 WHERE id = ? AND status = ?',
        ['PUBLISHED', nowMs(), row.id, 'PENDING'],
      );
      result.republished += 1;
      incCounter('dnk_gift_outbox_republished_total');
    } catch (err) {
      result.failed += 1;
      // The row stays PENDING and the next tick tries again; `last_error` is
      // what makes a persistent failure visible without reading every log line.
      await db.run('UPDATE outbox_events SET attempts = attempts + 1, last_error = ? WHERE id = ?', [
        err instanceof Error ? err.message.slice(0, 500) : 'unknown',
        row.id,
      ]);
      logger.warn('gift_outbox_republish_failed', {
        outboxId: row.id,
        eventId: row.event_id,
        error: err instanceof Error ? err.message : 'unknown',
      });
    }
  }

  if (rows.length > 0) {
    observeHistogram('dnk_job_batch_size', rows.length, { job: 'gift_outbox' });
    setGauge('dnk_gift_outbox_pending', rows.length - result.republished);
  }

  return result;
}
