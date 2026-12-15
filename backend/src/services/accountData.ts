/**
 * Account data rights: full JSON export and soft-delete/anonymise.
 */
import type { Db } from '../db/types.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { badRequest, forbidden, unauthorized } from '../lib/errors.ts';
import { id8 } from '../lib/ids.ts';
import { verifyPassword } from '../lib/password.ts';
import { flag } from '../lib/shapes.ts';
import {
  loadCommentDtos,
  loadPostDtos,
  loadTransactionDtos,
  loadUserPrivate,
  loadUserPublics,
  loadUserRows,
  mapNotification,
  mapWalletOrder,
  type CommentRow,
  type NotificationRow,
  type PostRow,
  type TransactionRow,
  type UserPublicDto,
  type UserRow,
} from '../lib/shapes.ts';
import { writeAudit } from './audit.ts';
import { getPrivacy } from './privacy.ts';
import { listSessions } from './sessions.ts';
import { twoFactorStatus } from './twoFactor.ts';
import { disconnectUserSockets } from '../realtime/broadcast.ts';

const MAX_EXPORT_ROWS = 1000;

function isoOrNull(value: unknown): string | null {
  const num = Number(value);
  return Number.isFinite(num) && num > 0 ? iso(num) : null;
}

async function allRows<T>(db: Db, sql: string, params: Array<string | number>): Promise<T[]> {
  return db.all<T>(`${sql} LIMIT ?`, [...params, MAX_EXPORT_ROWS]);
}

/** GET /api/v1/me/export — everything the user owns, as one JSON document. */
export async function exportAccountData(
  db: Db,
  user: UserRow,
  currentSessionId?: string | null,
): Promise<Record<string, unknown>> {
  const userId = user.id;
  const [privateUser, privacy, twoFactor, sessions] = await Promise.all([
    loadUserPrivate(db, userId),
    getPrivacy(db, userId),
    twoFactorStatus(db, userId),
    listSessions(db, userId, currentSessionId),
  ]);

  const devices = await db.all(
    'SELECT device_id, fingerprint, platform, app_version, created_at, last_seen_at FROM devices WHERE user_id = ?',
    [userId],
  );
  const postRows = await db.all<PostRow>(
    'SELECT * FROM posts WHERE author_id = ? AND deleted = 0 ORDER BY created_at DESC LIMIT ?',
    [userId, MAX_EXPORT_ROWS],
  );
  const commentRows = await db.all<CommentRow>(
    'SELECT * FROM comments WHERE author_id = ? AND deleted = 0 ORDER BY created_at DESC LIMIT ?',
    [userId, MAX_EXPORT_ROWS],
  );
  const transactionRows = await db.all<TransactionRow>(
    'SELECT * FROM transactions WHERE user_id = ? ORDER BY created_at DESC LIMIT ?',
    [userId, MAX_EXPORT_ROWS],
  );
  const notificationRows = await db.all<NotificationRow>(
    'SELECT * FROM notifications WHERE user_id = ? ORDER BY created_at DESC LIMIT ?',
    [userId, MAX_EXPORT_ROWS],
  );
  const walletOrderRows = await db.all<Record<string, unknown>>(
    'SELECT * FROM wallet_orders WHERE user_id = ? ORDER BY created_at DESC LIMIT ?',
    [userId, MAX_EXPORT_ROWS],
  );
  const followingRows = await db.all<{ following_id: string }>(
    'SELECT following_id FROM follows WHERE follower_id = ? LIMIT ?',
    [userId, MAX_EXPORT_ROWS],
  );
  const followerRows = await db.all<{ follower_id: string }>(
    'SELECT follower_id FROM follows WHERE following_id = ? LIMIT ?',
    [userId, MAX_EXPORT_ROWS],
  );
  const publics = await loadUserPublics(db, [
    ...followingRows.map((row) => row.following_id),
    ...followerRows.map((row) => row.follower_id),
  ]);
  const blockRows = await db.all<{ blocked_id: string }>('SELECT blocked_id FROM blocks WHERE blocker_id = ?', [userId]);
  const blocks = await loadUserPublics(db, blockRows.map((row) => row.blocked_id));
  const likedRows = await db.all<{ post_id: string }>(
    'SELECT post_id FROM post_likes WHERE user_id = ? LIMIT ?',
    [userId, MAX_EXPORT_ROWS],
  );
  const sentGifts = await db.all<Record<string, unknown>>(
    'SELECT * FROM gift_events WHERE sender_id = ? ORDER BY created_at DESC LIMIT ?',
    [userId, MAX_EXPORT_ROWS],
  );
  const receivedGifts = await db.all<Record<string, unknown>>(
    'SELECT * FROM gift_events WHERE receiver_id = ? ORDER BY created_at DESC LIMIT ?',
    [userId, MAX_EXPORT_ROWS],
  );
  const rooms = await db.all<Record<string, unknown>>(
    'SELECT id, title, topic, status, started_at, ended_at FROM rooms WHERE dj_id = ? ORDER BY started_at DESC LIMIT ?',
    [userId, MAX_EXPORT_ROWS],
  );
  const reports = await db.all<Record<string, unknown>>(
    'SELECT id, target_type, target_id, target_label, reason, status, created_at, resolved_at FROM reports WHERE reporter_id = ? ORDER BY created_at DESC LIMIT ?',
    [userId, MAX_EXPORT_ROWS],
  );
  const feedback = await db.all<Record<string, unknown>>(
    'SELECT id, subject, content, status, created_at FROM feedback WHERE user_id = ? ORDER BY created_at DESC LIMIT ?',
    [userId, MAX_EXPORT_ROWS],
  );
  const messages = await db.all<Record<string, unknown>>(
    'SELECT id, room_id, type, text, image_url, created_at FROM messages WHERE user_id = ? ORDER BY created_at DESC LIMIT ?',
    [userId, MAX_EXPORT_ROWS],
  );
  const auditRows = await db.all<Record<string, unknown>>(
    'SELECT action, target_type, target_id, ip, created_at FROM audit_logs WHERE actor_id = ? ORDER BY created_at DESC LIMIT ?',
    [userId, MAX_EXPORT_ROWS],
  );

  const [posts, comments, transactions, notifications] = await Promise.all([
    loadPostDtos(db, postRows, userId),
    loadCommentDtos(db, commentRows),
    loadTransactionDtos(db, transactionRows),
    Promise.resolve(notificationRows.map(mapNotification)),
  ]);

  const toUserList = (rows: Array<{ id?: string; following_id?: string; follower_id?: string }>): Array<UserPublicDto | null> =>
    rows.map((row) => publics.get(String(row.following_id ?? row.follower_id ?? row.id)) ?? null);

  const result = {
    formatVersion: '1.0',
    exportedAt: iso(nowMs()),
    user: privateUser,
    privacy,
    twoFactor,
    sessions: sessions.items,
    devices,
    posts,
    comments,
    likedPostIds: likedRows.map((row) => row.post_id),
    follows: {
      following: toUserList(followingRows),
      followers: toUserList(followerRows),
    },
    blocks: blockRows.map((row) => blocks.get(row.blocked_id) ?? null),
    transactions,
    walletOrders: walletOrderRows.map((row) => mapWalletOrder(row as never)),
    giftEvents: { sent: sentGifts, received: receivedGifts },
    rooms,
    notifications,
    reports,
    feedback,
    messages,
    auditLogs: auditRows,
  };
  return result;
}

export const DELETE_ACCOUNT_PHRASE = 'XÓA TÀI KHOẢN';

function normalizePhrase(value: unknown): string {
  return String(value ?? '')
    .trim()
    .toUpperCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/\s+/g, ' ');
}

// Keep an unused helper import warning-free in strict runtimes.
void allRows;
void flag;
void unauthorized;
void isoOrNull;
void loadUserRows;

export interface DeleteAccountInput {
  password?: string | null;
  confirmPhrase?: string;
  ip?: string;
  userAgent?: string | null;
}

/** DELETE /api/v1/me/delete — verify credentials, then soft-delete + anonymise. */
export async function deleteAccount(
  db: Db,
  user: UserRow,
  input: DeleteAccountInput,
): Promise<{ ok: true; deletedAt: string; anonymisedUsername: string }> {
  if (user.role === 'admin' || user.role === 'superadmin') {
    throw forbidden('Tài khoản quản trị không thể tự xoá. Hãy dùng một superadmin khác để vô hiệu hoá.');
  }
  if (user.deleted_at) throw forbidden('Tài khoản này đã bị xoá');
  if (normalizePhrase(input.confirmPhrase) !== normalizePhrase(DELETE_ACCOUNT_PHRASE)) {
    throw badRequest(`Vui lòng nhập đúng cụm xác nhận: "${DELETE_ACCOUNT_PHRASE}"`, {
      fields: { confirmPhrase: `Cụm xác nhận phải là "${DELETE_ACCOUNT_PHRASE}"` },
    });
  }
  if (user.password_hash) {
    const ok = await verifyPassword(String(input.password ?? ''), user.password_hash);
    if (!ok) throw badRequest('Mật khẩu không đúng', { fields: { password: 'Mật khẩu không đúng' } });
  }

  const now = nowMs();
  const anonymisedUsername = `deleted_${id8(user.id)}`;
  const anonymisedEmail = null;

  await db.tx(async (tx) => {
    await tx.run(
      `UPDATE users SET
         deleted_at = ?, is_banned = 1, ban_reason = 'Tài khoản đã được xoá theo yêu cầu',
         username = ?, email = ?, display_name = 'Tài khoản đã xoá', bio = '',
         avatar_url = NULL, cover_url = NULL, password_hash = NULL,
         diamonds = 0, coins = 0, ghost_mode = 0, is_unlimited_diamonds = 0,
         last_seen_at = ?, updated_at = ?
       WHERE id = ?`,
      [now, anonymisedUsername, anonymisedEmail, now, now, user.id],
    );
    await tx.run('DELETE FROM devices WHERE user_id = ?', [user.id]);
    await tx.run('DELETE FROM user_e2ee_backups WHERE user_id = ?', [user.id]);
    await tx.run('DELETE FROM user_e2ee_keys WHERE user_id = ?', [user.id]);
    await tx.run('DELETE FROM refresh_tokens WHERE user_id = ?', [user.id]);
    await tx.run('DELETE FROM privacy_settings WHERE user_id = ?', [user.id]);
    await tx.run('DELETE FROM two_factor WHERE user_id = ?', [user.id]);
    await tx.run('DELETE FROM recovery_codes WHERE user_id = ?', [user.id]);
    await tx.run('DELETE FROM otp_challenges WHERE user_id = ?', [user.id]);
    await tx.run('DELETE FROM follows WHERE follower_id = ? OR following_id = ?', [user.id, user.id]);
    await tx.run('DELETE FROM blocks WHERE blocker_id = ? OR blocked_id = ?', [user.id, user.id]);
    await tx.run('DELETE FROM post_likes WHERE user_id = ?', [user.id]);
    await tx.run('DELETE FROM post_reactions WHERE user_id = ?', [user.id]);
    await tx.run('DELETE FROM post_saves WHERE user_id = ?', [user.id]);
    await tx.run('DELETE FROM saved_items WHERE user_id = ?', [user.id]);
    await tx.run('DELETE FROM saved_collections WHERE user_id = ?', [user.id]);
    await tx.run('UPDATE stories SET deleted = 1 WHERE author_id = ?', [user.id]);
    await tx.run('UPDATE posts SET deleted = 1 WHERE author_id = ?', [user.id]);
    await tx.run('UPDATE comments SET deleted = 1 WHERE author_id = ?', [user.id]);
    await tx.run('UPDATE messages SET user_id = NULL WHERE user_id = ?', [user.id]);
    await tx.run('DELETE FROM notifications WHERE user_id = ?', [user.id]);
    await tx.run('DELETE FROM room_mutes WHERE user_id = ?', [user.id]);
    await tx.run('DELETE FROM role_bans WHERE user_id = ?', [user.id]);
    await tx.run("DELETE FROM seat_invites WHERE user_id = ?", [user.id]);
    await tx.run("UPDATE seats SET state = 'empty', user_id = NULL, mic_muted = 0 WHERE user_id = ?", [user.id]);
    await tx.run("UPDATE rooms SET status = 'ended', ended_at = ?, end_reason = 'account_deleted' WHERE dj_id = ? AND status = 'live'", [now, user.id]);
  });

  // Immediately sever any active Socket.IO sessions for the deleted account.
  disconnectUserSockets(user.id, { reason: 'account_deleted' });

  await writeAudit(db, {
    actorId: user.id,
    action: 'account_delete',
    targetType: 'user',
    targetId: user.id,
    ip: input.ip,
    userAgent: input.userAgent,
    metadata: { anonymisedUsername },
  });

  return { ok: true, deletedAt: iso(now) as string, anonymisedUsername };
}
