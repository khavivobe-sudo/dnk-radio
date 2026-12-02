/** Additive-migration guarantees: an OLD database is upgraded in place, never wiped. */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';

let dir: string;

before(() => {
  dir = mkdtempSync(path.join(tmpdir(), 'dnk-migrations-'));
});

after(() => {
  rmSync(dir, { recursive: true, force: true });
});

test('legacy database gets additive columns/tables without losing data', async () => {
  const dbPath = path.join(dir, 'legacy.db');
  // Simulate an old DB: users + refresh_tokens without the new columns.
  const legacy = new DatabaseSync(dbPath);
  legacy.exec(`
    CREATE TABLE users (
      id TEXT PRIMARY KEY, username TEXT NOT NULL UNIQUE, email TEXT UNIQUE,
      display_name TEXT NOT NULL, bio TEXT NOT NULL DEFAULT '', avatar_url TEXT, cover_url TEXT,
      role TEXT NOT NULL DEFAULT 'user', provider TEXT NOT NULL DEFAULT 'google', password_hash TEXT,
      diamonds INTEGER NOT NULL DEFAULT 0, coins INTEGER NOT NULL DEFAULT 0,
      is_unlimited_diamonds INTEGER NOT NULL DEFAULT 0, ghost_mode INTEGER NOT NULL DEFAULT 0,
      is_banned INTEGER NOT NULL DEFAULT 0, ban_reason TEXT, ban_expires_at INTEGER,
      level INTEGER NOT NULL DEFAULT 1, xp INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL, last_seen_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
    );
    CREATE TABLE refresh_tokens (
      id TEXT PRIMARY KEY, user_id TEXT NOT NULL, token_hash TEXT NOT NULL UNIQUE,
      family_id TEXT NOT NULL, device_id TEXT, expires_at INTEGER NOT NULL,
      revoked INTEGER NOT NULL DEFAULT 0, replaced_by TEXT, created_at INTEGER NOT NULL, last_used_at INTEGER
    );
    INSERT INTO users (id, username, email, display_name, role, provider, created_at, last_seen_at, updated_at)
    VALUES ('00000000-0000-4000-8000-000000000001', 'legacy_user', 'legacy@dnk.test', 'Legacy', 'user', 'google', 1, 1, 1);
    INSERT INTO refresh_tokens (id, user_id, token_hash, family_id, expires_at, revoked, created_at)
    VALUES ('legacy-token', '00000000-0000-4000-8000-000000000001', 'hash', 'family', 9999999999999, 0, 1);
  `);
  legacy.close();

  const { createDb } = await import('../src/db/index.ts');
  const { runMigrations } = await import('../src/db/migrations.ts');
  const db = createDb({ dbDriver: 'sqlite', sqlitePath: dbPath, databaseUrl: '' });
  try {
    const result = await runMigrations(db);
    assert.ok(result.columnsAdded.includes('users.deleted_at'), `columnsAdded=${result.columnsAdded.join(',')}`);
    assert.ok(result.columnsAdded.includes('refresh_tokens.ip'));
    assert.ok(result.columnsAdded.includes('refresh_tokens.user_agent'));
    assert.ok(result.columnsAdded.includes('refresh_tokens.platform'));
    assert.ok(result.columnsAdded.includes('refresh_tokens.app_version'));

    const userColumns = (await db.all<{ name: string }>('PRAGMA table_info(users)')).map((row) => row.name);
    assert.ok(userColumns.includes('deleted_at'));
    const tokenColumns = (await db.all<{ name: string }>('PRAGMA table_info(refresh_tokens)')).map((row) => row.name);
    for (const column of ['ip', 'user_agent', 'platform', 'app_version']) assert.ok(tokenColumns.includes(column));

    // Old rows survive, new additive tables exist.
    const legacyUser = await db.one<{ username: string; deleted_at: number | null }>(
      'SELECT username, deleted_at FROM users WHERE id = ?',
      ['00000000-0000-4000-8000-000000000001'],
    );
    assert.equal(legacyUser?.username, 'legacy_user');
    assert.equal(legacyUser?.deleted_at, null);
    for (const table of ['audit_logs', 'privacy_settings', 'two_factor', 'otp_challenges', 'recovery_codes']) {
      const row = await db.one('SELECT COUNT(*) AS c FROM ' + table);
      assert.equal(Number((row as { c: number }).c), 0, `${table} must be created empty`);
    }

    // Running again is a no-op (idempotent).
    const second = await runMigrations(db);
    assert.deepEqual(second.columnsAdded, []);
  } finally {
    await db.close();
  }
});
