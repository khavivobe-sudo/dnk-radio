/**
 * Lightweight security audit trail.
 *
 * Every sensitive action (login, 2FA, password change, session revoke, data
 * export, account deletion, …) writes one row. Admins read it via
 * `GET /api/v1/admin/audit`. Writes are best-effort: an audit failure must never
 * break the user-facing action.
 */
import type { Db } from '../db/types.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { uuid } from '../lib/ids.ts';
import { loadUserRows } from '../lib/shapes.ts';
import { logger } from '../lib/logger.ts';
import { decodeCursor, parsePageQuery } from '../lib/validate.ts';
import { descCursorClause, paginateDesc } from '../lib/paging.ts';

export type AuditAction =
  | 'login'
  | 'login_failed'
  | 'google_login'
  | 'dev_login'
  | 'admin_login'
  | 'login_2fa_challenge'
  | 'login_2fa_success'
  | 'login_2fa_failed'
  | 'logout'
  | 'session_revoked'
  | 'sessions_revoked'
  | 'password_changed'
  | '2fa_enabled'
  | '2fa_disabled'
  | 'privacy_updated'
  | 'account_export'
  | 'account_delete'
  | 'admin_ban'
  | 'admin_unban'
  | 'admin_diamond_grant'
  | 'report_resolved';

export interface AuditInput {
  actorId?: string | null;
  action: AuditAction | string;
  targetType?: string | null;
  targetId?: string | null;
  ip?: string | null;
  userAgent?: string | null;
  metadata?: Record<string, unknown>;
}

export async function writeAudit(db: Db, input: AuditInput): Promise<void> {
  try {
    await db.run(
      `INSERT INTO audit_logs (id, actor_id, action, target_type, target_id, ip, user_agent, metadata, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        uuid(),
        input.actorId ?? null,
        input.action,
        input.targetType ?? null,
        input.targetId ?? null,
        input.ip ?? null,
        String(input.userAgent ?? '').slice(0, 500) || null,
        JSON.stringify(input.metadata ?? {}),
        nowMs(),
      ],
    );
  } catch (err) {
    logger.warn('audit_write_failed', { action: input.action, error: (err as Error).message });
  }
}

export interface AuditItemDto {
  id: string;
  action: string;
  actorId: string | null;
  actor: { id: string; username: string; displayName: string } | null;
  targetType: string | null;
  targetId: string | null;
  ip: string | null;
  userAgent: string | null;
  metadata: Record<string, unknown>;
  createdAt: string;
}

interface AuditRow {
  id: string;
  actor_id: string | null;
  action: string;
  target_type: string | null;
  target_id: string | null;
  ip: string | null;
  user_agent: string | null;
  metadata: string;
  created_at: number;
}

function parseMetadata(raw: string): Record<string, unknown> {
  try {
    const parsed = JSON.parse(raw) as unknown;
    return parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? (parsed as Record<string, unknown>) : {};
  } catch {
    return {};
  }
}

export async function listAudit(
  db: Db,
  query: Record<string, unknown>,
): Promise<{ items: AuditItemDto[]; nextCursor: string | null }> {
  const { limit, cursor: rawCursor } = parsePageQuery(query, 20, 100);
  const cursor = decodeCursor(rawCursor);
  const conditions: string[] = ['1 = 1'];
  const params: Array<string | number> = [];
  if (typeof query.action === 'string' && query.action.length > 0) {
    conditions.push('action = ?');
    params.push(query.action);
  }
  if (typeof query.actorId === 'string' && query.actorId.length > 0) {
    conditions.push('actor_id = ?');
    params.push(query.actorId);
  }
  if (typeof query.targetType === 'string' && query.targetType.length > 0) {
    conditions.push('target_type = ?');
    params.push(query.targetType);
  }
  const c = descCursorClause(cursor);
  if (c.sql) {
    conditions.push(c.sql.replace(/^ AND /, ''));
    params.push(...c.params);
  }
  const rows = await db.all<AuditRow>(
    `SELECT * FROM audit_logs WHERE ${conditions.join(' AND ')} ORDER BY created_at DESC, id DESC LIMIT ?`,
    [...params, limit + 1],
  );
  const { items, nextCursor } = paginateDesc(rows, limit);
  const actors = await loadUserRows(
    db,
    items.map((row) => row.actor_id).filter((id): id is string => Boolean(id)),
  );
  return {
    items: items.map((row) => {
      const actorRow = row.actor_id ? actors.get(row.actor_id) : null;
      return {
        id: row.id,
        action: row.action,
        actorId: row.actor_id,
        actor: actorRow
          ? { id: actorRow.id, username: actorRow.username, displayName: actorRow.display_name }
          : null,
        targetType: row.target_type,
        targetId: row.target_id,
        ip: row.ip,
        userAgent: row.user_agent,
        metadata: parseMetadata(row.metadata),
        createdAt: iso(row.created_at) as string,
      };
    }),
    nextCursor,
  };
}
