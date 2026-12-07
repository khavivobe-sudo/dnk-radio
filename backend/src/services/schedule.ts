/** Scheduled live rooms + 15-minute reminder fan-out + subscriber reminders (v7.2). */
import type { Db } from '../db/types.ts';
import { getConfig } from '../config.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { badRequest, conflict, forbidden, notFound } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { isAdmin } from '../lib/roles.ts';
import { isSafeMediaUrlString } from '../lib/ssrf.ts';
import { inClause, loadUserRows, type RoomDto, type UserRow } from '../lib/shapes.ts';
import { emitUser } from '../realtime/broadcast.ts';
import { actorOf, createNotification } from './notifications.ts';

export const SCHEDULE_REMINDER_MS = 15 * 60_000;
export const SCHEDULE_LIVE_MATCH_WINDOW_MS = 30 * 60_000;

export interface ScheduleDjDto {
  id: string;
  username: string;
  displayName: string;
  avatarUrl: string | null;
}

export interface ScheduleDto {
  id: string;
  dj: ScheduleDjDto;
  title: string;
  topic: string;
  category: string;
  coverUrl: string | null;
  roomId: string | null;
  maxListeners: number;
  scheduledAt: string;
  status: string;
  reminderSent: boolean;
  subscriberCount: number;
  subscribedByMe: boolean;
  createdAt: string;
}

interface ScheduleRow {
  id: string;
  dj_id: string;
  title: string;
  topic: string;
  category: string;
  cover_url?: string | null;
  room_id?: string | null;
  max_listeners: number;
  scheduled_at: number;
  status: string;
  reminder_sent: number;
  created_at: number;
}

function formatVnTime(isoOrMs: string | number): string {
  return new Date(isoOrMs).toLocaleTimeString('vi-VN', {
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
    timeZone: 'Asia/Ho_Chi_Minh',
  });
}

async function mapSchedules(db: Db, rows: ScheduleRow[], viewerId?: string | null): Promise<ScheduleDto[]> {
  if (rows.length === 0) return [];
  const djs = await loadUserRows(db, rows.map((row) => row.dj_id));
  const ids = rows.map((row) => row.id);
  const inIds = inClause(ids);

  const countBySchedule = new Map<string, number>();
  const mySubs = new Set<string>();
  try {
    const counts = await db.all<{ schedule_id: string; c: number }>(
      `SELECT schedule_id, COUNT(*) AS c FROM room_schedule_reminders WHERE schedule_id IN (${inIds.sql}) GROUP BY schedule_id`,
      inIds.params,
    );
    for (const c of counts) countBySchedule.set(c.schedule_id, Number(c.c));
    if (viewerId) {
      const subs = await db.all<{ schedule_id: string }>(
        `SELECT schedule_id FROM room_schedule_reminders WHERE user_id = ? AND schedule_id IN (${inIds.sql})`,
        [viewerId, ...inIds.params],
      );
      for (const s of subs) mySubs.add(s.schedule_id);
    }
  } catch {
    // Table absent in partial fixture — fall back to 0/false.
  }

  return rows.map((row) => {
    const dj = djs.get(row.dj_id);
    return {
      id: row.id,
      dj: {
        id: row.dj_id,
        username: dj?.username ?? 'unknown',
        displayName: dj?.display_name ?? 'Unknown',
        avatarUrl: dj?.avatar_url ?? null,
      },
      title: row.title,
      topic: row.topic,
      category: row.category,
      coverUrl: row.cover_url ?? null,
      roomId: row.room_id ?? null,
      maxListeners: Number(row.max_listeners),
      scheduledAt: iso(row.scheduled_at) as string,
      status: row.status,
      reminderSent: Number(row.reminder_sent) === 1,
      subscriberCount: countBySchedule.get(row.id) ?? 0,
      subscribedByMe: mySubs.has(row.id),
      createdAt: iso(row.created_at) as string,
    };
  });
}

/** GET /rooms/schedule — upcoming scheduled shows (public / optional auth). */
export async function listSchedule(db: Db, viewerId?: string | null): Promise<{ items: ScheduleDto[] }> {
  const rows = await db.all<ScheduleRow>(
    "SELECT * FROM room_schedule WHERE status = 'scheduled' AND scheduled_at >= ? ORDER BY scheduled_at ASC LIMIT 50",
    [nowMs() - 60 * 60_000],
  );
  return { items: await mapSchedules(db, rows, viewerId) };
}

/** GET /rooms/schedule/upcoming?limit= — upcoming scheduled shows across all DJs for Home. */
export async function listUpcomingSchedules(
  db: Db,
  limitRaw?: unknown,
  viewerId?: string | null,
): Promise<{ items: ScheduleDto[] }> {
  let limit = 20;
  if (limitRaw !== undefined && limitRaw !== '') {
    const parsed = Number(limitRaw);
    if (Number.isFinite(parsed)) limit = Math.min(50, Math.max(1, Math.floor(parsed)));
  }
  const rows = await db.all<ScheduleRow>(
    "SELECT * FROM room_schedule WHERE status = 'scheduled' AND scheduled_at >= ? ORDER BY scheduled_at ASC LIMIT ?",
    [nowMs() - 15 * 60_000, limit],
  );
  return { items: await mapSchedules(db, rows, viewerId) };
}

export interface CreateScheduleInput {
  title: string;
  scheduledAt: string;
  topic?: string | null;
  category?: string | null;
  coverUrl?: string | null;
  maxListeners?: number | null;
}

export async function createSchedule(
  db: Db,
  user: UserRow,
  input: CreateScheduleInput,
): Promise<{ schedule: ScheduleDto }> {
  const title = (input.title ?? '').trim();
  if (title.length < 1 || title.length > 80) throw badRequest('Tiêu đề lịch phải từ 1-80 ký tự');
  const when = Date.parse(String(input.scheduledAt ?? ''));
  if (Number.isNaN(when)) throw badRequest('scheduledAt không hợp lệ (ISO-8601)');
  const now = nowMs();
  if (when < now - 60_000) throw badRequest('scheduledAt phải ở tương lai');
  if (when > now + 90 * 86_400_000) throw badRequest('scheduledAt quá xa (tối đa 90 ngày)');
  let maxListeners =
    input.maxListeners !== undefined && input.maxListeners !== null && Number.isFinite(Number(input.maxListeners))
      ? Math.floor(Number(input.maxListeners))
      : 100;
  maxListeners = Math.min(10_000, Math.max(2, maxListeners));
  const rawCover = input.coverUrl ? String(input.coverUrl).trim().slice(0, 500) : '';
  let coverUrl: string | null = null;
  if (rawCover) {
    const ownBase = (() => { try { return getConfig().publicBaseUrl.replace(/\/+$/, ''); } catch { return ''; } })();
    const ok =
      (ownBase && rawCover.startsWith(`${ownBase}/uploads/`) && !rawCover.includes('..')) ||
      isSafeMediaUrlString(rawCover, { allowRelativeUploads: true, allowHttpInDev: true });
    if (!ok) throw badRequest('coverUrl phải là URL https công khai hợp lệ hoặc đường dẫn /uploads/');
    coverUrl = rawCover;
  }
  const id = uuid();
  await db.run(
    `INSERT INTO room_schedule (id, dj_id, title, topic, category, cover_url, room_id, max_listeners, scheduled_at, status, reminder_sent, created_at)
     VALUES (?, ?, ?, ?, ?, ?, NULL, ?, ?, 'scheduled', 0, ?)`,
    [
      id,
      user.id,
      title,
      (input.topic ?? '').trim().slice(0, 60),
      (input.category ?? '').trim().slice(0, 40),
      coverUrl,
      maxListeners,
      when,
      now,
    ],
  );
  const row = await db.one<ScheduleRow>('SELECT * FROM room_schedule WHERE id = ?', [id]);
  const [schedule] = await mapSchedules(db, [row!], user.id);
  return { schedule };
}

export async function cancelSchedule(db: Db, actor: UserRow, scheduleId: string): Promise<{ ok: true }> {
  const row = await db.one<ScheduleRow>('SELECT * FROM room_schedule WHERE id = ?', [scheduleId]);
  if (!row) throw notFound('Không tìm thấy lịch phát sóng');
  if (row.dj_id !== actor.id && !isAdmin(actor)) throw forbidden('Chỉ người tạo lịch mới có thể huỷ');
  await db.run("UPDATE room_schedule SET status = 'cancelled' WHERE id = ?", [scheduleId]);
  return { ok: true };
}

/** POST /rooms/schedule/:id/remind — toggle reminder subscription for a scheduled show. */
export async function toggleScheduleReminder(
  db: Db,
  user: UserRow,
  scheduleId: string,
): Promise<{ subscribed: boolean; subscriberCount: number }> {
  const row = await db.one<ScheduleRow>('SELECT * FROM room_schedule WHERE id = ?', [scheduleId]);
  if (!row) throw notFound('Không tìm thấy lịch phát sóng');
  if (row.status !== 'scheduled') throw conflict('Lịch phát sóng này không còn ở trạng thái chờ');
  const now = nowMs();
  return db.tx(async (tx) => {
    const existing = await tx.one(
      'SELECT 1 AS x FROM room_schedule_reminders WHERE schedule_id = ? AND user_id = ?',
      [scheduleId, user.id],
    );
    let subscribed: boolean;
    if (existing) {
      await tx.run('DELETE FROM room_schedule_reminders WHERE schedule_id = ? AND user_id = ?', [scheduleId, user.id]);
      subscribed = false;
    } else {
      await tx.run(
        'INSERT INTO room_schedule_reminders (schedule_id, user_id, created_at) VALUES (?, ?, ?) ON CONFLICT (schedule_id, user_id) DO NOTHING',
        [scheduleId, user.id, now],
      );
      subscribed = true;
    }
    const cnt = await tx.one<{ c: number }>(
      'SELECT COUNT(*) AS c FROM room_schedule_reminders WHERE schedule_id = ?',
      [scheduleId],
    );
    return { subscribed, subscriberCount: Number(cnt?.c ?? 0) };
  }, { immediate: true });
}

/**
 * When a DJ goes live (`createRoom`), if they have a `scheduled` show within ±30 min,
 * link it (`status = 'live'`, `room_id = room.id`) and alert every subscriber.
 */
export async function activateMatchingScheduleForRoom(
  db: Db,
  dj: UserRow,
  room: RoomDto,
): Promise<string | null> {
  const now = nowMs();
  const match = await db.one<ScheduleRow>(
    `SELECT * FROM room_schedule
      WHERE dj_id = ? AND status = 'scheduled'
        AND scheduled_at >= ? AND scheduled_at <= ?
      ORDER BY ABS(scheduled_at - ?) ASC
      LIMIT 1`,
    [dj.id, now - SCHEDULE_LIVE_MATCH_WINDOW_MS, now + SCHEDULE_LIVE_MATCH_WINDOW_MS, now],
  );
  if (!match) return null;

  const updated = await db.run(
    "UPDATE room_schedule SET status = 'live', room_id = ? WHERE id = ? AND status = 'scheduled'",
    [room.id, match.id],
  );
  if (updated.changes === 0) return null;

  const subscribers = await db
    .all<{ user_id: string }>('SELECT user_id FROM room_schedule_reminders WHERE schedule_id = ?', [match.id])
    .catch(() => []);

  const actor = actorOf(dj);
  for (const sub of subscribers) {
    if (sub.user_id === dj.id) continue;
    emitUser(sub.user_id, 'schedule:live', {
      scheduleId: match.id,
      roomId: room.id,
      title: match.title,
      room,
      dj: actor,
    });
    await createNotification(db, {
      userId: sub.user_id,
      type: 'schedule_live',
      title: `${actor.displayName} đã lên sóng theo lịch`,
      body: room.title,
      data: { scheduleId: match.id, roomId: room.id, roomTitle: room.title, djId: dj.id },
      actor,
    });
  }
  return match.id;
}

/**
 * Reminder scan: every schedule starting in the next 15 minutes that has not
 * been announced yet → persistent notification + `schedule:reminder` socket event
 * to the DJ AND every subscribed listener, formatted in `Asia/Ho_Chi_Minh`.
 */
export async function scanScheduleReminders(db: Db): Promise<number> {
  const now = nowMs();
  const rows = await db.all<ScheduleRow>(
    `SELECT * FROM room_schedule
     WHERE status = 'scheduled' AND reminder_sent = 0 AND scheduled_at > ? AND scheduled_at - ? <= ?
     ORDER BY scheduled_at ASC LIMIT 50`,
    [now, SCHEDULE_REMINDER_MS, now],
  );
  if (rows.length === 0) return 0;
  const schedules = await mapSchedules(db, rows);
  let sent = 0;
  for (let i = 0; i < rows.length; i += 1) {
    const row = rows[i];
    const schedule = schedules[i];
    const updated = await db.run('UPDATE room_schedule SET reminder_sent = 1 WHERE id = ? AND reminder_sent = 0', [row.id]);
    if (updated.changes === 0) continue;
    const vnTime = formatVnTime(schedule.scheduledAt);
    emitUser(row.dj_id, 'schedule:reminder', { schedule });
    await createNotification(db, {
      userId: row.dj_id,
      type: 'schedule_reminder',
      title: 'Sắp đến giờ phát sóng',
      body: `${schedule.title} bắt đầu lúc ${vnTime}`,
      data: { scheduleId: row.id, title: row.title, scheduledAt: schedule.scheduledAt },
      actor: null,
    });

    const subscribers = await db
      .all<{ user_id: string }>('SELECT user_id FROM room_schedule_reminders WHERE schedule_id = ?', [row.id])
      .catch(() => []);
    for (const sub of subscribers) {
      if (sub.user_id === row.dj_id) continue;
      emitUser(sub.user_id, 'schedule:reminder', { schedule });
      await createNotification(db, {
        userId: sub.user_id,
        type: 'schedule_reminder',
        title: 'Sắp đến giờ phát sóng',
        body: `${schedule.dj.displayName} sắp phát "${schedule.title}" lúc ${vnTime}`,
        data: { scheduleId: row.id, title: row.title, scheduledAt: schedule.scheduledAt, djId: row.dj_id },
        actor: {
          id: schedule.dj.id,
          username: schedule.dj.username,
          displayName: schedule.dj.displayName,
          avatarUrl: schedule.dj.avatarUrl,
        },
      });
    }
    sent += 1;
  }
  return sent;
}
