/**
 * ONE-OFF maintenance script — strip seeded demo / QA content from a DNK Radio
 * database so the app only ever shows real activity.
 *
 * Safe to run while the server is live (SQLite WAL + busy_timeout, single
 * short IMMEDIATE transaction; the server keeps serving reads/writes).
 *
 * KEEPS: schema, `gifts` catalog, the 2 seeded super-admins (and their sessions),
 *        and any genuinely registered account (e.g. provider=email with a real
 *        domain such as @dnkradio.app that is not a known test marker).
 * DELETES: every room/seat/chat/gift event/transaction/order/follow/block/
 *          post/like/comment/notification/report/feedback row, plus all seeded
 *          demo users (@dnkradio.demo) and QA/e2e accounts
 *          (@dnkradio.test, pub_rt*, pw_change*, Public Tester, ...).
 *
 * Usage:
 *   node scripts/purge-demo-data.ts                  # dry run: report only
 *   node scripts/purge-demo-data.ts --apply          # perform the cleanup
 *   node scripts/purge-demo-data.ts --db=./data/dnk.db --apply
 *   node scripts/purge-demo-data.ts --all-users --apply   # keep admins only
 */
import { existsSync, rmSync } from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';

const args = process.argv.slice(2);
const dbArg = args.find((a) => a.startsWith('--db='));
const dbPath = path.resolve(dbArg ? dbArg.slice('--db='.length) : 'data/dnk.db');
const apply = args.includes('--apply');
const dropAllNonAdmins = args.includes('--all-users');
const uploadsDir = path.resolve('data/uploads');

/** User-generated content tables (wiped completely — every row is demo/QA today). */
const CONTENT_TABLES = [
  'messages',
  'gift_events',
  'transactions',
  'idempotency_keys',
  'wallet_orders',
  'seat_invites',
  'role_bans',
  'room_mutes',
  'seats',
  'rooms',
  'post_likes',
  'comments',
  'posts',
  // ---- v3.5.0 tables -------------------------------------------------------
  // These were added after this script was written, so a purge silently left
  // orphan rows behind (a fresh `post_reactions` row with no post, a
  // `room_music` row pointing at a deleted room). Both are keyed by a parent id
  // and have no cascade, hence the explicit cleanup.
  'post_reactions',
  'post_shares',
  'room_music',
  'follows',
  'blocks',
  'notifications',
  'reports',
  'feedback',
];

const DEMO_EMAIL_SUFFIXES = ['@dnkradio.demo', '@dnkradio.test', '@dnk.test', '@dnkradio.local'];
const DEMO_USERNAMES = ['lan_ngoc', 'minh_tuan', 'hoa_sen', 'thuy_linh'];
const TEST_USERNAME_PREFIXES = ['pub_rt', 'pw_change'];
const TEST_DISPLAY_NAMES = ['Public Tester', 'Listener Two', 'PW Tester 2'];

interface UserRow {
  id: string;
  username: string;
  email: string | null;
  display_name: string;
  role: string;
  provider: string;
}

function count(db: DatabaseSync, table: string): number {
  const row = db.prepare(`SELECT COUNT(*) AS c FROM ${table}`).get() as { c: number };
  return Number(row.c);
}

function deleteWhereIn(db: DatabaseSync, table: string, column: string, ids: string[]): number {
  if (ids.length === 0) return 0;
  const placeholders = ids.map(() => '?').join(',');
  const result = db.prepare(`DELETE FROM ${table} WHERE ${column} IN (${placeholders})`).run(...ids);
  return Number(result.changes);
}

dbPathCheck();
function dbPathCheck(): void {
  if (!existsSync(dbPath)) {
    process.stderr.write(`Database not found: ${dbPath}\n`);
    process.exit(1);
  }
}

const db = new DatabaseSync(dbPath);
db.exec('PRAGMA busy_timeout = 20000;');
db.exec('PRAGMA journal_mode = WAL;');

// ---------------------------------------------------------------------------
// 1) decide which accounts to remove
// ---------------------------------------------------------------------------
const beforeUsers = db.prepare('SELECT * FROM users').all() as unknown as UserRow[];
const admins = beforeUsers.filter((u) => u.role === 'admin' || u.role === 'superadmin');
const candidates = beforeUsers.filter((u) => !admins.some((a) => a.id === u.id));

const toDelete: UserRow[] = [];
const kept: UserRow[] = [];
for (const user of candidates) {
  const email = (user.email ?? '').toLowerCase();
  const username = user.username.toLowerCase();
  const displayName = user.display_name;
  const synthetic =
    dropAllNonAdmins ||
    DEMO_EMAIL_SUFFIXES.some((suffix) => email.endsWith(suffix)) ||
    DEMO_USERNAMES.includes(username) ||
    TEST_USERNAME_PREFIXES.some((prefix) => username.startsWith(prefix)) ||
    TEST_DISPLAY_NAMES.includes(displayName);
  if (synthetic) toDelete.push(user);
  else kept.push(user);
}
const toDeleteIds = toDelete.map((u) => u.id);

// ---------------------------------------------------------------------------
// 2) compute what will be removed
// ---------------------------------------------------------------------------
const beforeCounts: Record<string, number> = {};
for (const table of CONTENT_TABLES) beforeCounts[table] = count(db, table);
const devicesToDelete = toDeleteIds.length
  ? Number(
      (db.prepare(
        `SELECT COUNT(*) AS c FROM devices WHERE user_id IN (${toDeleteIds.map(() => '?').join(',')})`,
      ).get(...toDeleteIds) as { c: number }).c,
    )
  : 0;
const refreshTokensToDelete = toDeleteIds.length
  ? Number(
      (db.prepare(
        `SELECT COUNT(*) AS c FROM refresh_tokens WHERE user_id IN (${toDeleteIds.map(() => '?').join(',')})`,
      ).get(...toDeleteIds) as { c: number }).c,
    )
  : 0;

const report = {
  dbPath,
  mode: apply ? 'APPLY' : 'DRY-RUN',
  dropAllNonAdmins,
  usersBefore: beforeUsers.length,
  adminsKept: admins.map((u) => ({ username: u.username, email: u.email, role: u.role })),
  registeredKept: kept.map((u) => ({ username: u.username, email: u.email, provider: u.provider })),
  syntheticUsersToDelete: toDelete.map((u) => ({ username: u.username, email: u.email })),
  contentRows: beforeCounts,
  devicesToDelete,
  refreshTokensToDelete,
  uploadsSeedDir: path.join(uploadsDir, 'seed'),
};

// ---------------------------------------------------------------------------
// 3) apply
// ---------------------------------------------------------------------------
type DeletedCounts = Record<string, number>;
const deleted: DeletedCounts = {};

if (apply) {
  db.exec('BEGIN IMMEDIATE');
  try {
    for (const table of CONTENT_TABLES) {
      const result = db.prepare(`DELETE FROM ${table}`).run();
      deleted[table] = Number(result.changes);
    }
    if (toDeleteIds.length > 0) {
      deleted.devices = deleteWhereIn(db, 'devices', 'user_id', toDeleteIds);
      deleted.refresh_tokens = deleteWhereIn(db, 'refresh_tokens', 'user_id', toDeleteIds);
      deleted.users = deleteWhereIn(db, 'users', 'id', toDeleteIds);
    } else {
      deleted.devices = 0;
      deleted.refresh_tokens = 0;
      deleted.users = 0;
    }
    // Keep the two superadmins on a clean, consistent "unlimited" balance.
    db.prepare("UPDATE users SET diamonds = 999999 WHERE is_unlimited_diamonds = 1 AND role IN ('admin', 'superadmin')").run();
    db.exec('COMMIT');
  } catch (err) {
    try {
      db.exec('ROLLBACK');
    } catch {
      // ignore
    }
    db.close();
    process.stderr.write(`Purge failed: ${(err as Error).message}\n`);
    process.exit(1);
  }

  // Demo cover/avatar files created by the old seed.
  let seedUploadsRemoved = false;
  try {
    if (existsSync(report.uploadsSeedDir)) {
      rmSync(report.uploadsSeedDir, { recursive: true, force: true });
      seedUploadsRemoved = true;
    }
  } catch {
    seedUploadsRemoved = false;
  }

  const afterCounts: Record<string, number> = {};
  for (const table of CONTENT_TABLES) afterCounts[table] = count(db, table);
  const afterUsers = db.prepare('SELECT username, role, is_unlimited_diamonds, ghost_mode, is_banned FROM users').all();
  const remaining = db.prepare('SELECT username FROM users ORDER BY username').all() as Array<{ username: string }>;

  process.stdout.write(
    `${JSON.stringify(
      {
        ...report,
        applied: true,
        deleted,
        after: { users: afterUsers, remainingUsernames: remaining.map((u) => u.username), contentRows: afterCounts },
        seedUploadsRemoved,
        ok: afterCounts.rooms === 0 && afterCounts.posts === 0 && afterCounts.messages === 0,
      },
      null,
      2,
    )}\n`,
  );
} else {
  process.stdout.write(`${JSON.stringify({ ...report, applied: false }, null, 2)}\n`);
}

db.close();
