/**
 * Periodic 24-hour ephemeral content reaper for "Dòng trôi" (`moments_24h` & `stories`).
 *
 * Guarantees expired 24-hour items are actively purged from the database on a
 * fixed cadence (in addition to strict `expires_at > now` read filtering),
 * preventing stale rows from lingering in storage or appearing in any feed.
 */
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { logger } from '../lib/logger.ts';

export const CONTENT_REAPER_INTERVAL_MS = 5 * 60_000;

export interface ContentSweepResult {
  momentsDeleted: number;
  storiesDeleted: number;
}

export async function sweepExpired24hContent(db: Db, now = nowMs()): Promise<ContentSweepResult> {
  const momentsRes = await db.run('DELETE FROM moments_24h WHERE expires_at <= ?', [now]);

  // Clean story_views referencing expired stories first, then remove expired stories.
  await db
    .run('DELETE FROM story_views WHERE story_id IN (SELECT id FROM stories WHERE expires_at <= ?)', [now])
    .catch(() => undefined);
  const storiesRes = await db.run('DELETE FROM stories WHERE expires_at <= ?', [now]);

  const momentsDeleted = Number(momentsRes.changes ?? 0);
  const storiesDeleted = Number(storiesRes.changes ?? 0);
  if (momentsDeleted > 0 || storiesDeleted > 0) {
    logger.info('content_reaper_swept', { momentsDeleted, storiesDeleted });
  }
  return { momentsDeleted, storiesDeleted };
}

export function startContentReaper(db: Db, intervalMs = CONTENT_REAPER_INTERVAL_MS): () => void {
  let running = false;
  const tick = () => {
    if (running) return;
    running = true;
    void sweepExpired24hContent(db)
      .catch((err) => {
        logger.warn('content_reaper_failed', { error: err instanceof Error ? err.message : String(err) });
      })
      .finally(() => {
        running = false;
      });
  };
  const timer = setInterval(tick, intervalMs);
  timer.unref();
  return () => clearInterval(timer);
}
