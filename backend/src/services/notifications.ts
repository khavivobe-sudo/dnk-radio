/** Notifications: creation (with realtime push), listing and read receipts. */
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { uuid } from '../lib/ids.ts';
import {
  mapNotification,
  type NotificationActorDto,
  type NotificationDto,
  type NotificationRow,
  type UserRow,
} from '../lib/shapes.ts';
import { decodeCursor, parsePageQuery } from '../lib/validate.ts';
import { descCursorClause, paginateDesc } from '../lib/paging.ts';
import { emitUser } from '../realtime/broadcast.ts';

/**
 * Stable notification `type` values consumed by the Flutter client:
 * follow · like · comment · mention · room_live · gift · seat_request · report · admin · login
 * (plus the legacy warning / system kinds).
 */
export type NotificationType =
  | 'follow'
  | 'like'
  | 'comment'
  | 'mention'
  | 'room_live'
  | 'gift'
  | 'seat_request'
  | 'report'
  | 'admin'
  | 'login'
  | 'schedule_reminder'
  | 'queue_approved'
  | 'warning'
  | 'system'
  | 'repost'
  | 'community_invite'
  | 'poll_vote'
  | 'team_invite'
  | 'team_role'
  | 'team_kicked';

export type NotificationActor = NotificationActorDto;

/** Build the `actor {id, displayName, avatarUrl}` payload from a user row. */
export function actorOf(user: UserRow): NotificationActor {
  return {
    id: user.id,
    displayName: user.display_name || user.username,
    avatarUrl: user.avatar_url ?? null,
  };
}

export interface CreateNotificationInput {
  userId: string;
  type: NotificationType;
  title: string;
  body?: string;
  data?: Record<string, unknown>;
  /** Optional actor rendered by the app ("X did …"). */
  actor?: NotificationActor | null;
}

/** Create a notification row + push `notification:new` to the user's socket room. */
export async function createNotification(
  db: Db,
  input: CreateNotificationInput,
  opts: { emit?: boolean } = {},
): Promise<NotificationDto> {
  const now = nowMs();
  // The actor is stored inside the JSON `data` column (no extra join needed on
  // list; it is a point-in-time snapshot as notification UIs expect).
  const data: Record<string, unknown> = { ...(input.data ?? {}) };
  if (input.actor) data.actor = input.actor;
  const row: NotificationRow = {
    id: uuid(),
    user_id: input.userId,
    type: input.type,
    title: input.title,
    body: input.body ?? '',
    data: JSON.stringify(data),
    read: 0,
    created_at: now,
  };
  await db.run(
    'INSERT INTO notifications (id, user_id, type, title, body, data, read, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
    [row.id, row.user_id, row.type, row.title, row.body, row.data, row.read, row.created_at],
  );
  const dto = mapNotification(row);
  if (opts.emit !== false) emitUser(input.userId, 'notification:new', { notification: dto });
  return dto;
}

export async function listNotifications(
  db: Db,
  userId: string,
  query: Record<string, unknown>,
): Promise<{ items: NotificationDto[]; nextCursor: string | null }> {
  const { limit, cursor: rawCursor } = parsePageQuery(query);
  const cursor = decodeCursor(rawCursor);
  const c = descCursorClause(cursor);
  const rows = await db.all<NotificationRow>(
    `SELECT * FROM notifications WHERE user_id = ?${c.sql} ORDER BY created_at DESC, id DESC LIMIT ?`,
    [userId, ...c.params, limit + 1],
  );
  const { items, nextCursor } = paginateDesc(rows, limit);
  return { items: items.map(mapNotification), nextCursor };
}

export async function markNotificationsRead(
  db: Db,
  userId: string,
  input: { ids?: string[] | null; all?: boolean | null },
): Promise<{ ok: true; updated: number }> {
  const now = nowMs();
  if (input.all) {
    const result = await db.run('UPDATE notifications SET read = 1 WHERE user_id = ? AND read = 0', [userId]);
    void now;
    return { ok: true, updated: result.changes };
  }
  const ids = input.ids ?? [];
  if (ids.length === 0) return { ok: true, updated: 0 };
  const placeholders = ids.map(() => '?').join(',');
  const result = await db.run(`UPDATE notifications SET read = 1 WHERE user_id = ? AND id IN (${placeholders})`, [
    userId,
    ...ids,
  ]);
  return { ok: true, updated: result.changes };
}

export async function unreadCount(db: Db, userId: string): Promise<number> {
  const row = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM notifications WHERE user_id = ? AND read = 0', [
    userId,
  ]);
  return Number(row?.c ?? 0);
}

/** Delete a single notification owned strictly by `userId` (anti-IDOR). */
export async function deleteNotification(
  db: Db,
  userId: string,
  notificationId: string,
): Promise<{ ok: true; deleted: number }> {
  const result = await db.run('DELETE FROM notifications WHERE id = ? AND user_id = ?', [notificationId, userId]);
  return { ok: true, deleted: result.changes };
}

/**
 * Flexible bulk notification deletion scoped strictly to `userId`:
 *  - `all: true`      -> delete every notification for this user
 *  - `readOnly: true` -> delete all already-read notifications for this user
 *  - `ids: [...]`     -> delete specific notification IDs owned by this user
 */
export async function deleteNotifications(
  db: Db,
  userId: string,
  input: { ids?: string[] | null; all?: boolean | null; readOnly?: boolean | null },
): Promise<{ ok: true; deleted: number }> {
  if (input.all) {
    const result = await db.run('DELETE FROM notifications WHERE user_id = ?', [userId]);
    return { ok: true, deleted: result.changes };
  }
  if (input.readOnly) {
    const result = await db.run('DELETE FROM notifications WHERE user_id = ? AND read = 1', [userId]);
    return { ok: true, deleted: result.changes };
  }
  const ids = (input.ids ?? []).filter((id) => typeof id === 'string' && id.trim().length > 0).slice(0, 200);
  if (ids.length === 0) return { ok: true, deleted: 0 };
  const placeholders = ids.map(() => '?').join(',');
  const result = await db.run(`DELETE FROM notifications WHERE user_id = ? AND id IN (${placeholders})`, [
    userId,
    ...ids,
  ]);
  return { ok: true, deleted: result.changes };
}

/** Follower ids of a user — used for `room_live` / `room:started` fan-out. */
export async function followerIds(db: Db, userId: string): Promise<string[]> {
  const rows = await db.all<{ follower_id: string }>('SELECT follower_id FROM follows WHERE following_id = ?', [userId]);
  return rows.map((row) => row.follower_id);
}
