/**
 * One-off, SAFE clean-up of already-stored markup (stored-XSS payloads from the pen-test).
 *
 *   node scripts/sanitize-existing-data.ts            # dry-run: only prints what WOULD change
 *   node scripts/sanitize-existing-data.ts --apply    # rewrites the offending fields
 *
 * It never deletes rows. It only rewrites text fields to their sanitised plain-text form
 * (and nulls image URLs that fail the allow-list). Test accounts / rooms are listed in the
 * dry-run output so the owner can decide what to remove.
 */
import { config } from '../src/config.ts';
import { createDb } from '../src/db/index.ts';
import { sanitizeImageUrl, sanitizeText } from '../src/lib/sanitize.ts';

const apply = process.argv.includes('--apply');
const db = createDb(config);
const policy = { publicBaseUrl: config.publicBaseUrl, r2PublicBaseUrl: config.r2PublicBaseUrl, isProd: config.isProd };
const MARKUP = /<[^>]*>|[<>]|javascript:|onerror\s*=/i;

let changes = 0;
const note = (table: string, id: string, field: string, before: string, after: string | null) => {
  changes += 1;
  process.stdout.write(`${apply ? 'FIX ' : 'WOULD FIX '}${table}.${field} id=${id}\n   before: ${before.slice(0, 120)}\n   after : ${String(after).slice(0, 120)}\n`);
};

try {
  // ---- text columns -----------------------------------------------------------
  const textTargets: Array<[table: string, idCol: string, cols: string[]]> = [
    ['users', 'id', ['display_name', 'bio']],
    ['posts', 'id', ['content']],
    ['comments', 'id', ['content']],
    ['rooms', 'id', ['title']],
  ];
  for (const [table, idCol, cols] of textTargets) {
    for (const col of cols) {
      const rows = await db.all<{ id: string; v: string }>(
        `SELECT ${idCol} AS id, ${col} AS v FROM ${table} WHERE ${col} LIKE '%<%' OR ${col} LIKE '%>%' OR LOWER(${col}) LIKE '%javascript:%'`,
        [],
      );
      for (const r of rows) {
        if (typeof r.v !== 'string' || !MARKUP.test(r.v)) continue;
        let clean = sanitizeText(r.v, { multiline: col !== 'display_name' && col !== 'title' });
        if (clean === '' && (col === 'display_name' || col === 'title')) clean = 'Người dùng';
        note(table, r.id, col, r.v, clean);
        if (apply) await db.run(`UPDATE ${table} SET ${col} = ? WHERE ${idCol} = ?`, [clean, r.id]);
      }
    }
  }

  // ---- image URLs -------------------------------------------------------------
  for (const col of ['avatar_url', 'cover_url']) {
    const rows = await db.all<{ id: string; v: string }>(`SELECT id, ${col} AS v FROM users WHERE ${col} IS NOT NULL AND ${col} <> ''`, []);
    for (const r of rows) {
      try {
        sanitizeImageUrl(r.v, policy, col);
      } catch {
        // Only touch obviously dangerous values; leave unknown-but-benign CDN links alone.
        if (!/^\s*(javascript|data|vbscript):/i.test(r.v) && !/[<>"'`]/.test(r.v)) continue;
        note('users', r.id, col, r.v, null);
        if (apply) await db.run(`UPDATE users SET ${col} = NULL WHERE id = ?`, [r.id]);
      }
    }
  }

  // ---- report only: likely test leftovers (never deleted here) ----------------------
  const suspects = await db.all<{ id: string; username: string; email: string }>(
    `SELECT id, username, email FROM users
      WHERE role = 'user' AND (LOWER(email) LIKE '%@dnk.test' OR LOWER(username) IN ('admin','pwn') OR LOWER(display_name) LIKE '%pwn%')`,
    [],
  );
  for (const s of suspects) process.stdout.write(`REVIEW (not deleted) user ${s.id} @${s.username} ${s.email}\n`);

  process.stdout.write(`\n${apply ? 'Applied' : 'Dry-run:'} ${changes} field(s). ${apply ? '' : 'Re-run with --apply to write.'}\n`);
} finally {
  await db.close();
}
