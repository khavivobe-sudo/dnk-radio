/** Reports & feedback: user fan-out to admins and the moderation resolution flow. */
import type { Db } from '../db/types.ts';
import { getConfig, type Config } from '../config.ts';
import { DAY_MS, iso, nowMs } from '../lib/clock.ts';
import { badRequest, forbidden, notFound } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { isAdmin } from '../lib/roles.ts';
import { sanitizeText } from '../lib/sanitize.ts';
import { isSafeMediaUrlString } from '../lib/ssrf.ts';
import {
  flag,
  loadReportDto,
  loadReportDtos,
  loadUserPublics,
  type CommentRow,
  type PostRow,
  type ReportDto,
  type ReportRow,
  type UserRow,
} from '../lib/shapes.ts';
import { decodeCursor, parsePageQuery } from '../lib/validate.ts';
import { descCursorClause, paginateDesc } from '../lib/paging.ts';
import { disconnectUserSockets, emitAdmins } from '../realtime/broadcast.ts';
import { actorOf, createNotification } from './notifications.ts';
import { adminStopRoom } from './rooms.ts';

export const TARGET_TYPES = new Set(['user', 'room', 'post', 'comment']);
export const REPORT_REASONS = new Set(['spam', 'abuse', 'nudity', 'violence', 'scam', 'copyright', 'other']);
export const RESOLUTION_ACTIONS = new Set(['warn', 'ban_user', 'stop_room', 'delete_post', 'none']);

async function targetLabel(db: Db, targetType: string, targetId: string): Promise<string> {
  if (targetType === 'user') {
    const row = await db.one<{ display_name: string; username: string }>(
      'SELECT display_name, username FROM users WHERE id = ?',
      [targetId],
    );
    return `User: ${row?.display_name ?? targetId}`;
  }
  if (targetType === 'room') {
    const row = await db.one<{ title: string }>('SELECT title FROM rooms WHERE id = ?', [targetId]);
    return `Room: ${row?.title ?? targetId}`;
  }
  if (targetType === 'post') {
    const row = await db.one<Pick<PostRow, 'content'>>('SELECT content FROM posts WHERE id = ?', [targetId]);
    return `Post: ${(row?.content ?? targetId).slice(0, 40)}`;
  }
  const row = await db.one<Pick<CommentRow, 'content'>>('SELECT content FROM comments WHERE id = ?', [targetId]);
  return `Comment: ${(row?.content ?? targetId).slice(0, 40)}`;
}

export interface CreateReportInput {
  targetType: string;
  targetId: string;
  reason: string;
  description?: string | null;
  screenshotUrl?: string | null;
}

export async function createReport(
  db: Db,
  config: Config,
  reporter: UserRow,
  input: CreateReportInput,
): Promise<{ report: ReportDto }> {
  const targetType = String(input.targetType ?? '');
  if (!TARGET_TYPES.has(targetType)) throw badRequest('targetType không hợp lệ');
  const reason = String(input.reason ?? '');
  if (!REPORT_REASONS.has(reason)) throw badRequest('reason không hợp lệ');
  const targetId = String(input.targetId ?? '');
  if (!targetId) throw badRequest('targetId là bắt buộc');
  const description = input.description
    ? sanitizeText(String(input.description), { multiline: true }).slice(0, 1000) || null
    : null;
  let screenshotUrl: string | null = null;
  if (input.screenshotUrl) {
    const rawUrl = String(input.screenshotUrl).trim().slice(0, 500);
    if (rawUrl) {
      if (!isSafeMediaUrlString(rawUrl, { allowRelativeUploads: true, allowHttpInDev: true, ownOrigin: config.publicBaseUrl })) {
        throw badRequest('screenshotUrl phải là URL http(s) công khai hợp lệ hoặc đường dẫn /uploads/');
      }
      screenshotUrl = rawUrl;
    }
  }

  // Validate the reported entity exists.
  const table = targetType === 'user' ? 'users' : targetType === 'room' ? 'rooms' : targetType === 'post' ? 'posts' : 'comments';
  const target = await db.one(`SELECT id FROM ${table} WHERE id = ?`, [targetId]);
  if (!target) throw notFound('Không tìm thấy nội dung bị báo cáo');
  if (targetType === 'user' && targetId === reporter.id) throw badRequest('Không thể tự báo cáo chính mình');

  const label = await targetLabel(db, targetType, targetId);
  const id = uuid();
  const now = nowMs();
  await db.run(
    `INSERT INTO reports (id, reporter_id, target_type, target_id, target_label, reason, description, screenshot_url, status, resolution_action, admin_note, resolved_by, created_at, resolved_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'pending', NULL, NULL, NULL, ?, NULL)`,
    [id, reporter.id, targetType, targetId, label, reason, description, screenshotUrl, now],
  );
  const row = await db.one<ReportRow>('SELECT * FROM reports WHERE id = ?', [id]);
  const report = await loadReportDto(db, row!);

  // Fan out to every admin immediately (thuyduy + chubosua included).
  emitAdmins('report:new', { report });
  const admins = await db.all<{ id: string }>("SELECT id FROM users WHERE role IN ('admin', 'superadmin')");
  const reporterPublic = (await loadUserPublics(db, [reporter.id])).get(reporter.id);
  for (const admin of admins) {
    await createNotification(db, {
      userId: admin.id,
      type: 'report',
      title: 'Báo cáo mới cần xử lý',
      body: `${reporterPublic?.displayName ?? reporter.username} báo cáo ${label}`,
      data: { reportId: report.id, targetType, targetId, targetLabel: label },
      actor: actorOf(reporter),
    });
  }
  void config;
  return { report };
}

export async function createFeedback(
  db: Db,
  user: UserRow,
  input: { subject: string; content: string; contact?: string | null; screenshotUrl?: string | null },
  cfg?: Pick<Config, 'publicBaseUrl'>,
): Promise<{ ok: true }> {
  const subject = sanitizeText(String(input.subject ?? ''));
  const content = sanitizeText(String(input.content ?? ''), { multiline: true });
  if (subject.length < 1 || subject.length > 200) throw badRequest('Tiêu đề phản hồi phải từ 1-200 ký tự');
  if (content.length < 1 || content.length > 2000) throw badRequest('Nội dung phản hồi phải từ 1-2000 ký tự');
  const contact = input.contact ? sanitizeText(String(input.contact)).slice(0, 200) || null : null;
  let screenshotUrl: string | null = null;
  if (input.screenshotUrl) {
    const rawUrl = String(input.screenshotUrl).trim().slice(0, 500);
    if (rawUrl) {
      const ownOrigin = cfg?.publicBaseUrl ?? (() => { try { return getConfig().publicBaseUrl; } catch { return undefined; } })();
      if (!isSafeMediaUrlString(rawUrl, { allowRelativeUploads: true, allowHttpInDev: true, ownOrigin })) {
        throw badRequest('screenshotUrl phải là URL http(s) công khai hợp lệ hoặc đường dẫn /uploads/');
      }
      screenshotUrl = rawUrl;
    }
  }
  await db.run(
    'INSERT INTO feedback (id, user_id, subject, content, contact, screenshot_url, status, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
    [
      uuid(),
      user.id,
      subject,
      content,
      contact,
      screenshotUrl,
      'open',
      nowMs(),
    ],
  );
  return { ok: true };
}

export async function adminListReports(
  db: Db,
  query: Record<string, unknown>,
): Promise<{ items: ReportDto[]; nextCursor: string | null }> {
  const { limit, cursor: rawCursor } = parsePageQuery(query);
  const cursor = decodeCursor(rawCursor);
  const conditions: string[] = ['1 = 1'];
  const params: Array<string | number> = [];
  const status = typeof query.status === 'string' && query.status ? query.status : '';
  if (status) {
    conditions.push('status = ?');
    params.push(status);
  }
  const targetType = typeof query.targetType === 'string' && query.targetType ? query.targetType : '';
  if (targetType) {
    conditions.push('target_type = ?');
    params.push(targetType);
  }
  const c = descCursorClause(cursor);
  if (c.sql) {
    conditions.push(c.sql.replace(/^ AND /, ''));
    params.push(...c.params);
  }
  const rows = await db.all<ReportRow>(
    `SELECT * FROM reports WHERE ${conditions.join(' AND ')} ORDER BY created_at DESC, id DESC LIMIT ?`,
    [...params, limit + 1],
  );
  const { items, nextCursor } = paginateDesc(rows, limit);
  return { items: await loadReportDtos(db, items), nextCursor };
}

export async function adminGetReport(db: Db, reportId: string): Promise<ReportDto> {
  const row = await db.one<ReportRow>('SELECT * FROM reports WHERE id = ?', [reportId]);
  if (!row) throw notFound('Không tìm thấy báo cáo');
  return loadReportDto(db, row);
}

async function resolveTargetUserId(db: Db, report: ReportRow): Promise<string | null> {
  if (report.target_type === 'user') return report.target_id;
  if (report.target_type === 'room') {
    const row = await db.one<{ dj_id: string }>('SELECT dj_id FROM rooms WHERE id = ?', [report.target_id]);
    return row?.dj_id ?? null;
  }
  if (report.target_type === 'post') {
    const row = await db.one<{ author_id: string }>('SELECT author_id FROM posts WHERE id = ?', [report.target_id]);
    return row?.author_id ?? null;
  }
  const row = await db.one<{ author_id: string }>('SELECT author_id FROM comments WHERE id = ?', [report.target_id]);
  return row?.author_id ?? null;
}

export interface ResolveReportInput {
  status: string;
  action?: string;
  note?: string;
}

export async function resolveReport(
  db: Db,
  admin: UserRow,
  reportId: string,
  input: ResolveReportInput,
): Promise<{ report: ReportDto }> {
  const row = await db.one<ReportRow>('SELECT * FROM reports WHERE id = ?', [reportId]);
  if (!row) throw notFound('Không tìm thấy báo cáo');
  const status = String(input.status ?? '');
  if (!['resolved', 'dismissed'].includes(status)) throw badRequest('status phải là resolved hoặc dismissed');
  const action = input.action ? String(input.action) : 'none';
  if (!RESOLUTION_ACTIONS.has(action)) throw badRequest('action không hợp lệ');
  const note = input.note ? sanitizeText(String(input.note), { multiline: true }).slice(0, 1000) || null : null;

  if (row.status !== 'pending') {
    return { report: await loadReportDto(db, row) };
  }

  const now = nowMs();
  const targetUserId = await resolveTargetUserId(db, row);
  const adminActor = actorOf(admin);

  if (status === 'resolved') {
    if (action === 'warn' && targetUserId) {
      await createNotification(db, {
        userId: targetUserId,
        type: 'warning',
        title: 'Cảnh cáo từ ban quản trị',
        body: note ?? `Nội dung của bạn bị báo cáo vì: ${row.reason}`,
        data: { reportId: row.id, action, reason: row.reason },
        actor: adminActor,
      });
    }
    if (action === 'ban_user' && targetUserId) {
      const target = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [targetUserId]);
      if (!target) throw notFound('Không tìm thấy người dùng');
      if (isAdmin(target)) throw forbidden('Không thể khoá tài khoản quản trị');
      await db.run('UPDATE users SET is_banned = 1, ban_reason = ?, ban_expires_at = NULL, updated_at = ? WHERE id = ?', [
        note ?? `Vi phạm: ${row.reason}`,
        now,
        targetUserId,
      ]);
      await db.run('UPDATE refresh_tokens SET revoked = 1 WHERE user_id = ? AND revoked = 0', [targetUserId]);
      disconnectUserSockets(targetUserId, { reason: 'account_banned' });
      await createNotification(db, {
        userId: targetUserId,
        type: 'admin',
        title: 'Tài khoản của bạn đã bị khóa',
        body: note ?? `Lý do: ${row.reason}`,
        data: { reportId: row.id },
        actor: adminActor,
      });
    }
    if (action === 'stop_room') {
      let roomId: string | null = row.target_type === 'room' ? row.target_id : null;
      if (!roomId && targetUserId) {
        const live = await db.one<{ id: string }>("SELECT id FROM rooms WHERE dj_id = ? AND status = 'live'", [targetUserId]);
        roomId = live?.id ?? null;
      }
      if (roomId) {
        await adminStopRoom(db, admin, roomId, note ?? `Bị dừng do báo cáo: ${row.reason}`);
      }
    }
    if (action === 'delete_post') {
      if (row.target_type === 'post') {
        await db.run('UPDATE posts SET deleted = 1 WHERE id = ?', [row.target_id]);
      } else if (row.target_type === 'comment') {
        await db.run('UPDATE comments SET deleted = 1 WHERE id = ?', [row.target_id]);
      }
    }
  }

  await db.run(
    'UPDATE reports SET status = ?, resolution_action = ?, admin_note = ?, resolved_by = ?, resolved_at = ? WHERE id = ?',
    [status, status === 'resolved' ? action : null, note, admin.id, now, reportId],
  );
  // Close the loop with the reporter: their report was handled (or dismissed).
  if (row.reporter_id !== admin.id) {
    await createNotification(db, {
      userId: row.reporter_id,
      type: 'report',
      title: status === 'resolved' ? 'Báo cáo của bạn đã được xử lý' : 'Báo cáo của bạn đã được xem xét',
      body:
        note ??
        (status === 'resolved'
          ? `Ban quản trị đã xử lý báo cáo về: ${row.target_label}`
          : `Ban quản trị đã xem xét báo cáo về: ${row.target_label}`),
      data: {
        reportId: row.id,
        status,
        action: status === 'resolved' ? action : null,
        targetType: row.target_type,
        targetId: row.target_id,
      },
      actor: adminActor,
    });
  }
  const fresh = await db.one<ReportRow>('SELECT * FROM reports WHERE id = ?', [reportId]);
  return { report: await loadReportDto(db, fresh!) };
}

export async function listFeedback(
  db: Db,
  query: Record<string, unknown>,
): Promise<{ items: Array<Record<string, unknown>>; nextCursor: string | null }> {
  const { limit, cursor: rawCursor } = parsePageQuery(query);
  const cursor = decodeCursor(rawCursor);
  const c = descCursorClause(cursor);
  const rows = await db.all<{
    id: string;
    user_id: string | null;
    subject: string;
    content: string;
    contact: string | null;
    status: string;
    created_at: number;
  }>(`SELECT * FROM feedback WHERE 1 = 1${c.sql} ORDER BY created_at DESC, id DESC LIMIT ?`, [...c.params, limit + 1]);
  const { items, nextCursor } = paginateDesc(rows, limit);
  const users = await loadUserPublics(db, rows.map((r) => r.user_id).filter((v): v is string => Boolean(v)));
  return {
    items: items.map((row) => ({
      id: row.id,
      user: row.user_id ? users.get(row.user_id) ?? null : null,
      subject: row.subject,
      content: row.content,
      contact: row.contact ?? null,
      status: row.status,
      createdAt: iso(row.created_at),
    })),
    nextCursor,
  };
}

export { DAY_MS, flag };
