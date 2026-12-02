/**
 * Ledger reconciliation job (contract: 03-docs/API_DM_V2.md §4.5).
 *
 * IMPORTANT ORDERING: `backfillLedger` runs ONCE **synchronously at boot**
 * (see createRuntime) and must complete before the server accepts traffic.
 * Running it concurrently with live money transactions would let a topup write
 * its own journal rows while the backfill also derived rows for the same
 * transaction — double-posting and breaking invariant I2. The recurring job
 * therefore only *audits*; it never backfills.
 */
import type { Db } from '../db/types.ts';
import { logger } from '../lib/logger.ts';
import { runLedgerAudit } from '../services/ledger.ts';

export const LEDGER_AUDIT_INTERVAL_MS = 5 * 60 * 1000;

let timer: NodeJS.Timeout | null = null;

/** Run one reconciliation pass. Exported so tests can call it directly. */
export async function runLedgerJobOnce(db: Db): Promise<void> {
  try {
    const audit = await runLedgerAudit(db);
    if (!audit.ok) {
      logger.warn('ledger_audit', {
        ok: false,
        unbalancedTransactions: audit.unbalancedTransactions.slice(0, 10),
        driftedUsers: audit.driftedUsers.slice(0, 10),
        checkedTransactions: audit.checkedTransactions,
        checkedUsers: audit.checkedUsers,
      });
    } else {
      logger.info('ledger_audit', {
        ok: true,
        checkedUsers: audit.checkedUsers,
      });
    }
  } catch (error) {
    // Never let a reconciliation failure take down the API process.
    logger.error('ledger_audit_failed', {
      error: error instanceof Error ? error.message : String(error),
    });
  }
}

/**
 * Start a dedicated 5-minute audit loop. Does NOT backfill.
 *
 * **Superseded by `jobs/scheduler.ts` (v3.9.0).** The runtime now registers the
 * audit as the `ledger_audit` job, which adds the scheduler's overlap guard, a
 * per-run timeout and stable jitter. This function is kept only so an out-of-tree
 * caller keeps working; new code should call `registerJob({ name: 'ledger_audit',
 * … })` instead.
 */
export function startLedgerJob(db: Db): void {
  if (timer) return;
  timer = setInterval(() => {
    void runLedgerJobOnce(db);
  }, LEDGER_AUDIT_INTERVAL_MS);
  timer.unref?.();
}

export function stopLedgerJob(): void {
  if (!timer) return;
  clearInterval(timer);
  timer = null;
}
