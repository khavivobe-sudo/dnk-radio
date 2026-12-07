/**
 * Group conversations (contract: 03-docs/API_DM_V2.md §3).
 *
 * Additive layer on top of the existing 1:1 DM tables:
 *  - `conversations.kind` = 'direct' | 'group'
 *  - `conversations.title` / `avatar_url` / `created_by`
 *  - `conversation_participants.role` = 'owner' | 'admin' | 'member'
 *
 * Sending messages stays on `POST /conversations/:id/messages` (services/dm.ts),
 * which is already group-aware. This module only owns membership + metadata.
 */
import type { Db } from '../db/types.ts';
import { getConfig } from '../config.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { badRequest, badRequestCode, conflict, forbidden, notFound } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { isSafeMediaUrlString } from '../lib/ssrf.ts';
import { loadUserPublics, type UserPublicDto, type UserRow } from '../lib/shapes.ts';
import { emitUser } from '../realtime/broadcast.ts';

export const MAX_GROUP_MEMBERS = 50;
export const MAX_ADD_PER_REQUEST = 20;

export interface GroupConversationDto {
  id: string;
  kind: 'direct' | 'group';
  title: string | null;
  avatarUrl: string | null;
  memberCount: number;
  myRole: 'owner' | 'admin' | 'member';
  participants: UserPublicDto[];
  createdAt: string;
  lastActivityAt: string;
}

interface ConversationRow {
  id: string;
  created_at: number;
  updated_at: number;
  last_message_id: string | null;
  last_message_at: number | null;
  kind?: string | null;
  title?: string | null;
  avatar_url?: string | null;
  created_by?: string | null;
}

interface ParticipantRow {
  conversation_id: string;
  user_id: string;
  role?: string | null;
  joined_at?: number | null;
}

async function participantsOf(db: Db, conversationId: string): Promise<ParticipantRow[]> {
  return db.all<ParticipantRow>('SELECT * FROM conversation_participants WHERE conversation_id = ?', [conversationId]);
}

async function loadRow(db: Db, conversationId: string): Promise<ConversationRow> {
  const row = await db.one<ConversationRow>('SELECT * FROM conversations WHERE id = ?', [conversationId]);
  if (!row) throw notFound('Không tìm thấy hội thoại');
  return row;
}

export async function groupDto(db: Db, row: ConversationRow, viewerId: string): Promise<GroupConversationDto> {
  const participants = await participantsOf(db, row.id);
  const users = await loadUserPublics(db, participants.map((part) => part.user_id), viewerId);
  const selfPart = participants.find((part) => part.user_id === viewerId);
  const role = (selfPart?.role ?? 'member') as string;
  return {
    id: row.id,
    kind: row.kind === 'group' ? 'group' : 'direct',
    title: row.title ?? null,
    avatarUrl: row.avatar_url ?? null,
    memberCount: participants.length,
    myRole: role === 'owner' || role === 'admin' ? role : 'member',
    participants: participants.map((part) => users.get(part.user_id)).filter(Boolean) as UserPublicDto[],
    createdAt: iso(row.created_at) as string,
    lastActivityAt: iso(row.last_message_at ?? row.updated_at) as string,
  };
}

/** Assert the viewer is an owner/admin of a group; returns the row. */
async function assertGroupAdmin(
  db: Db,
  conversationId: string,
  userId: string,
): Promise<{ row: ConversationRow; role: 'owner' | 'admin' }> {
  const row = await loadRow(db, conversationId);
  if (row.kind !== 'group') throw badRequest('Hội thoại này không phải nhóm');
  const participants = await participantsOf(db, conversationId);
  const self = participants.find((part) => part.user_id === userId);
  if (!self) throw forbidden('Bạn không phải thành viên của hội thoại này');
  const role = (self.role ?? 'member') as string;
  if (role !== 'owner' && role !== 'admin') {
    throw forbidden('Chỉ quản trị nhóm mới có thể thực hiện thao tác này', 'NOT_GROUP_ADMIN');
  }
  return { row, role };
}

async function emitConversationUpdate(db: Db, conversationId: string, row: ConversationRow): Promise<void> {
  const participants = await participantsOf(db, conversationId);
  for (const participant of participants) {
    emitUser(participant.user_id, 'conversation:update', {
      conversation: await groupDto(db, row, participant.user_id),
    });
  }
}

/** POST /conversations/groups */
export async function createGroup(
  db: Db,
  me: UserRow,
  input: { title: unknown; participantIds: unknown; avatarUrl?: unknown },
): Promise<{ conversation: GroupConversationDto }> {
  const title = String(input.title ?? '').trim();
  if (title.length < 1 || title.length > 60) throw badRequest('Tên nhóm phải từ 1 đến 60 ký tự');

  const rawIds = Array.isArray(input.participantIds) ? input.participantIds : [];
  const ids = [...new Set(rawIds.map((id) => String(id)).filter((id) => id && id !== me.id))];
  if (ids.length < 1) throw badRequest('Nhóm cần ít nhất 2 thành viên');
  if (ids.length > MAX_GROUP_MEMBERS - 1) {
    throw badRequest(`Nhóm chỉ được tối đa ${MAX_GROUP_MEMBERS} thành viên`);
  }

  // Every member must exist, and the creator must not be blocking them.
  for (const id of ids) {
    const exists = await db.one('SELECT id FROM users WHERE id = ? AND deleted_at IS NULL', [id]);
    if (!exists) throw notFound('Không tìm thấy người dùng để thêm vào nhóm');
    const blocked = await db.one(
      'SELECT 1 AS x FROM blocks WHERE (blocker_id = ? AND blocked_id = ?) OR (blocker_id = ? AND blocked_id = ?)',
      [me.id, id, id, me.id],
    );
    if (blocked) throw forbidden('Không thể thêm người dùng đã chặn vào nhóm', 'BLOCKED');
  }

  const avatarUrlRaw = typeof input.avatarUrl === 'string' ? input.avatarUrl.trim() : '';
  if (avatarUrlRaw.length > 0) {
    const ownBase = (() => { try { return getConfig().publicBaseUrl.replace(/\/+$/, ''); } catch { return ''; } })();
    const ok =
      (ownBase && avatarUrlRaw.startsWith(`${ownBase}/uploads/`) && !avatarUrlRaw.includes('..')) ||
      isSafeMediaUrlString(avatarUrlRaw, { allowRelativeUploads: true, allowHttpInDev: true });
    if (!ok) {
      throw badRequest('avatarUrl phải là URL https công khai hợp lệ hoặc đường dẫn /uploads/');
    }
  }

  const id = uuid();
  const now = nowMs();
  await db.tx(async (tx) => {
    await tx.run(
      `INSERT INTO conversations (id, created_at, updated_at, last_message_id, last_message_at, kind, title, avatar_url, created_by)
       VALUES (?, ?, ?, NULL, NULL, 'group', ?, ?, ?)`,
      [id, now, now, title, avatarUrlRaw || null, me.id],
    );
    await tx.run(
      `INSERT INTO conversation_participants (conversation_id, user_id, last_read_message_id, last_read_at, role, joined_at, muted)
       VALUES (?, ?, NULL, 0, 'owner', ?, 0)`,
      [id, me.id, now],
    );
    for (const participantId of ids) {
      await tx.run(
        `INSERT INTO conversation_participants (conversation_id, user_id, last_read_message_id, last_read_at, role, joined_at, muted)
         VALUES (?, ?, NULL, 0, 'member', ?, 0)`,
        [id, participantId, now],
      );
    }
  });

  const row = await loadRow(db, id);
  await emitConversationUpdate(db, id, row);
  return { conversation: await groupDto(db, row, me.id) };
}

/** PATCH /conversations/:id */
export async function updateGroup(
  db: Db,
  me: UserRow,
  conversationId: string,
  input: { title?: unknown; avatarUrl?: unknown },
): Promise<{ conversation: GroupConversationDto }> {
  await assertGroupAdmin(db, conversationId, me.id);

  const updates: string[] = [];
  const params: Array<string | number | null> = [];
  if (input.title !== undefined) {
    const title = String(input.title).trim();
    if (title.length < 1 || title.length > 60) throw badRequest('Tên nhóm phải từ 1 đến 60 ký tự');
    updates.push('title = ?');
    params.push(title);
  }
  if (input.avatarUrl !== undefined) {
    const avatarUrl = String(input.avatarUrl ?? '').trim();
    if (avatarUrl.length > 0) {
      const ownBase = (() => { try { return getConfig().publicBaseUrl.replace(/\/+$/, ''); } catch { return ''; } })();
      const ok =
        (ownBase && avatarUrl.startsWith(`${ownBase}/uploads/`) && !avatarUrl.includes('..')) ||
        isSafeMediaUrlString(avatarUrl, { allowRelativeUploads: true, allowHttpInDev: true });
      if (!ok) {
        throw badRequest('avatarUrl phải là URL https công khai hợp lệ hoặc đường dẫn /uploads/');
      }
    }
    updates.push('avatar_url = ?');
    params.push(avatarUrl || null);
  }
  if (updates.length === 0) throw badRequest('Không có thông tin nào để cập nhật');

  updates.push('updated_at = ?');
  params.push(nowMs());
  params.push(conversationId);
  await db.run(`UPDATE conversations SET ${updates.join(', ')} WHERE id = ?`, params);

  const fresh = await loadRow(db, conversationId);
  await emitConversationUpdate(db, conversationId, fresh);
  return { conversation: await groupDto(db, fresh, me.id) };
}

/** POST /conversations/:id/members */
export async function addMembers(
  db: Db,
  me: UserRow,
  conversationId: string,
  rawUserIds: unknown,
): Promise<{ conversation: GroupConversationDto }> {
  await assertGroupAdmin(db, conversationId, me.id);
  const requested = Array.isArray(rawUserIds) ? rawUserIds.map((id) => String(id)) : [];
  const ids = [...new Set(requested.filter((id) => id && id !== me.id))];
  if (ids.length === 0) throw badRequest('Cần chỉ định ít nhất một người dùng');
  if (ids.length > MAX_ADD_PER_REQUEST) {
    throw badRequest(`Mỗi lần chỉ được thêm tối đa ${MAX_ADD_PER_REQUEST} người`);
  }

  const current = await participantsOf(db, conversationId);
  if (current.length + ids.length > MAX_GROUP_MEMBERS) {
    throw badRequest(`Nhóm chỉ được tối đa ${MAX_GROUP_MEMBERS} thành viên`);
  }
  const existingIds = new Set(current.map((part) => part.user_id));

  for (const id of ids) {
    const exists = await db.one('SELECT id FROM users WHERE id = ? AND deleted_at IS NULL', [id]);
    if (!exists) throw notFound('Không tìm thấy người dùng');
    if (existingIds.has(id)) throw conflict('Người dùng này đã ở trong nhóm', 'ALREADY_MEMBER');
    const blocked = await db.one(
      'SELECT 1 AS x FROM blocks WHERE (blocker_id = ? AND blocked_id = ?) OR (blocker_id = ? AND blocked_id = ?)',
      [me.id, id, id, me.id],
    );
    if (blocked) throw forbidden('Không thể thêm người dùng đã chặn vào nhóm', 'BLOCKED');
  }

  const now = nowMs();
  await db.tx(async (tx) => {
    for (const id of ids) {
      await tx.run(
        `INSERT INTO conversation_participants (conversation_id, user_id, last_read_message_id, last_read_at, role, joined_at, muted)
         VALUES (?, ?, NULL, 0, 'member', ?, 0)`,
        [conversationId, id, now],
      );
    }
    await tx.run('UPDATE conversations SET updated_at = ? WHERE id = ?', [now, conversationId]);
  });

  const fresh = await loadRow(db, conversationId);
  await emitConversationUpdate(db, conversationId, fresh);
  return { conversation: await groupDto(db, fresh, me.id) };
}

/** DELETE /conversations/:id/members/:userId */
export async function removeMember(
  db: Db,
  me: UserRow,
  conversationId: string,
  targetUserId: string,
): Promise<{ conversation: GroupConversationDto }> {
  const row = await loadRow(db, conversationId);
  if (row.kind !== 'group') throw badRequest('Hội thoại này không phải nhóm');

  const participants = await participantsOf(db, conversationId);
  const self = participants.find((part) => part.user_id === me.id);
  if (!self) throw forbidden('Bạn không phải thành viên của hội thoại này');
  const target = participants.find((part) => part.user_id === targetUserId);
  if (!target) throw notFound('Người dùng không ở trong nhóm này');

  const isSelf = targetUserId === me.id;
  const selfRole = (self.role ?? 'member') as string;
  if (!isSelf && selfRole !== 'owner' && selfRole !== 'admin') {
    throw forbidden('Chỉ quản trị nhóm mới có thể xoá thành viên', 'NOT_GROUP_ADMIN');
  }
  if (!isSelf && (target.role ?? 'member') === 'owner') {
    throw forbidden('Không thể xoá trưởng nhóm', 'NOT_GROUP_ADMIN');
  }
  if (isSelf && selfRole === 'owner' && participants.length > 1) {
    throw badRequestCode('Trưởng nhóm phải chuyển quyền hoặc xoá nhóm trước khi rời', 'CANNOT_LEAVE_GROUP');
  }

  await db.tx(async (tx) => {
    await tx.run('DELETE FROM conversation_participants WHERE conversation_id = ? AND user_id = ?', [
      conversationId,
      targetUserId,
    ]);
    await tx.run('UPDATE conversations SET updated_at = ? WHERE id = ?', [nowMs(), conversationId]);
  });

  const fresh = await loadRow(db, conversationId);
  await emitConversationUpdate(db, conversationId, fresh);
  return { conversation: await groupDto(db, fresh, me.id) };
}
