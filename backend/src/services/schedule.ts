/** Scheduled live rooms + 15-minute reminder fan-out (additive). */
import type { Db } from '../db/types.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { badRequest, forbidden, notFound } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { isAdmin } from '../lib/roles.ts';
import { loadUserRows, type UserRow } from '../lib/shapes.ts';
import { emitUser } from '../realtime/broadcast.ts';
import { createNotification } from './notifications.ts';

export const SCHEDULE_REMINDER_MS = 15 * 60_000;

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
  maxListeners: number;
  scheduledAt: string;
  status: string;
  reminderSent: boolean;
  createdAt: string;
}

interface ScheduleRow {
  id: string;
  dj_id: string;
  title: string;
  topic: string;
  category: string;
  max_listeners: number;
  scheduled_at: number;
  status: string;
  reminder_sent: number;
  created_at: number;
}

async function mapSchedules(db: Db, rows: ScheduleRow[]): Promise<ScheduleDto[]> {
  const djs = await loadUserRows(db, rows.map((row) => row.dj_id));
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
      maxListeners: Number(row.max_listeners),
      scheduledAt: iso(row.scheduled_at) as string,
      status: row.status,
      reminderSent: Number(row.reminder_sent) === 1,
      createdAt: iso(row.created_at) as string,
    };
  });
}

/** GET /rooms/schedule — upcoming scheduled shows (public). */
export async function listSchedule(db: Db): Promise<{ items: ScheduleDto[] }> {
  const rows = await db.all<ScheduleRow>(
    "SELECT * FROM room_schedule WHERE status = 'scheduled' AND scheduled_at >= ? ORDER BY scheduled_at ASC LIMIT 50",
    [nowMs() - 60 * 60_000],
  );
  return { items: await mapSchedules(db, rows) };
}

export interface CreateScheduleInput {
  title: string;
  scheduledAt: string;
  topic?: string;
  category?: string;
  maxListeners?: number;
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
  let maxListeners = Number.isFinite(input.maxListeners) ? Math.floor(Number(input.maxListeners)) : 100;
  maxListeners = Math.min(10_000, Math.max(2, maxListeners));
  const id = uuid();
  await db.run(
    `INSERT INTO room_schedule (id, dj_id, title, topic, category, max_listeners, scheduled_at, status, reminder_sent, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, 'scheduled', 0, ?)`,
    [
      id,
      user.id,
      title,
      (input.topic ?? '').trim().slice(0, 60),
      (input.category ?? '').trim().slice(0, 40),
      maxListeners,
      when,
      now,
    ],
  );
  const row = await db.one<ScheduleRow>('SELECT * FROM room_schedule WHERE id = ?', [id]);
  const [schedule] = await mapSchedules(db, [row!]);
  return { schedule };
}

export async function cancelSchedule(db: Db, actor: UserRow, scheduleId: string): Promise<{ ok: true }> {
  const row = await db.one<ScheduleRow>('SELECT * FROM room_schedule WHERE id = ?', [scheduleId]);
  if (!row) throw notFound('Không tìm thấy lịch phát sóng');
  if (row.dj_id !== actor.id && !isAdmin(actor)) throw forbidden('Chỉ người tạo lịch mới có thể huỷ');
  await db.run("UPDATE room_schedule SET status = 'cancelled' WHERE id = ?", [scheduleId]);
  return { ok: true };
}

/**
 * Reminder scan: every schedule starting in the next 15 minutes that has not
 * been announced yet → persistent notification + `schedule:reminder` socket event.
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
    emitUser(row.dj_id, 'schedule:reminder', { schedule });
    await createNotification(db, {
      userId: row.dj_id,
      type: 'schedule_reminder',
      title: 'Sắp đến giờ phát sóng',
      body: `${schedule.title} bắt đầu lúc ${new Date(schedule.scheduledAt).toLocaleTimeString('vi-VN', {
        hour: '2-digit',
        minute: '2-digit',
      })}`,
      data: { scheduleId: row.id, title: row.title, scheduledAt: schedule.scheduledAt },
      actor: null,
    });
    sent += 1;
  }
  return sent;
}
