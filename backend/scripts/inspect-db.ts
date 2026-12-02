/**
 * Read-only inspection of a DNK Radio SQLite database (safe while the server runs).
 *
 * Usage: node scripts/inspect-db.ts [--db=./data/dnk.db]
 */
import { DatabaseSync } from 'node:sqlite';
import path from 'node:path';

const dbArg = process.argv.find((arg) => arg.startsWith('--db='));
const dbPath = path.resolve(dbArg ? dbArg.slice('--db='.length) : 'data/dnk.db');

const db = new DatabaseSync(dbPath, { readOnly: false });
db.exec('PRAGMA busy_timeout = 15000;');

const TABLES = [
  'users',
  'devices',
  'refresh_tokens',
  'banned_devices',
  'rooms',
  'seats',
  'seat_invites',
  'role_bans',
  'room_mutes',
  'messages',
  'gifts',
  'gift_events',
  'transactions',
  'idempotency_keys',
  'follows',
  'blocks',
  'posts',
  'post_likes',
  'comments',
  'notifications',
  'reports',
  'feedback',
  'wallet_orders',
];

const counts: Record<string, number> = {};
for (const table of TABLES) {
  try {
    const row = db.prepare(`SELECT COUNT(*) AS c FROM ${table}`).get() as { c: number };
    counts[table] = Number(row.c);
  } catch (err) {
    counts[table] = -1;
    void err;
  }
}

const users = db
  .prepare(
    `SELECT username, email, display_name, role, provider, diamonds, is_unlimited_diamonds, ghost_mode,
            is_banned, created_at
     FROM users ORDER BY created_at ASC`,
  )
  .all() as Array<Record<string, unknown>>;

const rooms = db
  .prepare(
    `SELECT r.title, r.status, u.username AS dj, r.started_at
     FROM rooms r LEFT JOIN users u ON u.id = r.dj_id ORDER BY r.started_at ASC`,
  )
  .all() as Array<Record<string, unknown>>;

const posts = db
  .prepare(`SELECT p.content, u.username AS author FROM posts p LEFT JOIN users u ON u.id = p.author_id`)
  .all() as Array<Record<string, unknown>>;

process.stdout.write(
  `${JSON.stringify(
    {
      dbPath,
      counts,
      users: users.map((u) => ({
        ...u,
        created_at: new Date(Number(u.created_at)).toISOString(),
      })),
      rooms: rooms.map((r) => ({ ...r, started_at: new Date(Number(r.started_at)).toISOString() })),
      posts,
    },
    null,
    2,
  )}\n`,
);
db.close();
