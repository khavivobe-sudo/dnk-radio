/**
 * Privacy preferences + enforcement helpers.
 *
 * Stored in the additive `privacy_settings` table (defaults: everything open).
 * Enforcement is intentionally cheap and applied on the read/write paths that
 * matter: profile & user-posts reads, follower/following lists, online status
 * (lastSeenAt), room chat ("who can message me") and mic invites.
 */
import type { Db } from '../db/types.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { forbidden } from '../lib/errors.ts';
import type { UserRow } from '../lib/shapes.ts';

export type SeeProfileWho = 'everyone' | 'followers';
export type PermissionWho = 'everyone' | 'followers' | 'nobody';

export interface PrivacyDto {
  whoCanSeeProfile: SeeProfileWho;
  whoCanMessage: PermissionWho;
  whoCanInviteToMic: PermissionWho;
  hideOnlineStatus: boolean;
  updatedAt: string | null;
}

export const DEFAULT_PRIVACY: PrivacyDto = {
  whoCanSeeProfile: 'everyone',
  whoCanMessage: 'everyone',
  whoCanInviteToMic: 'everyone',
  hideOnlineStatus: false,
  updatedAt: null,
};

const SEE_VALUES = new Set<SeeProfileWho>(['everyone', 'followers']);
const PERM_VALUES = new Set<PermissionWho>(['everyone', 'followers', 'nobody']);

interface PrivacyRow {
  user_id: string;
  who_can_see_profile: string;
  who_can_message: string;
  who_can_invite_to_mic: string;
  hide_online_status: number;
  updated_at: number;
}

function mapRow(row: PrivacyRow | null | undefined): PrivacyDto {
  if (!row) return { ...DEFAULT_PRIVACY };
  return {
    whoCanSeeProfile: row.who_can_see_profile === 'followers' ? 'followers' : 'everyone',
    whoCanMessage: PERM_VALUES.has(row.who_can_message as PermissionWho) ? (row.who_can_message as PermissionWho) : 'everyone',
    whoCanInviteToMic: PERM_VALUES.has(row.who_can_invite_to_mic as PermissionWho)
      ? (row.who_can_invite_to_mic as PermissionWho)
      : 'everyone',
    hideOnlineStatus: row.hide_online_status === 1,
    updatedAt: iso(row.updated_at),
  };
}

export async function getPrivacy(db: Db, userId: string): Promise<PrivacyDto> {
  const row = await db.one<PrivacyRow>('SELECT * FROM privacy_settings WHERE user_id = ?', [userId]);
  return mapRow(row);
}

/** Batch-load privacy settings (defaults for users without a row). */
export async function privacyMap(db: Db, userIds: string[]): Promise<Map<string, PrivacyDto>> {
  const unique = [...new Set(userIds.filter(Boolean))];
  const out = new Map<string, PrivacyDto>();
  for (const id of unique) out.set(id, { ...DEFAULT_PRIVACY });
  if (unique.length === 0) return out;
  const placeholders = unique.map(() => '?').join(',');
  const rows = await db.all<PrivacyRow>(
    `SELECT * FROM privacy_settings WHERE user_id IN (${placeholders})`,
    unique,
  );
  for (const row of rows) out.set(row.user_id, mapRow(row));
  return out;
}

export type PrivacyPatch = Partial<Omit<PrivacyDto, 'updatedAt'>>;

export async function updatePrivacy(
  db: Db,
  userId: string,
  patch: PrivacyPatch,
): Promise<{ before: PrivacyDto; after: PrivacyDto }> {
  const before = await getPrivacy(db, userId);
  const next: PrivacyDto = {
    whoCanSeeProfile: patch.whoCanSeeProfile ?? before.whoCanSeeProfile,
    whoCanMessage: patch.whoCanMessage ?? before.whoCanMessage,
    whoCanInviteToMic: patch.whoCanInviteToMic ?? before.whoCanInviteToMic,
    hideOnlineStatus: patch.hideOnlineStatus ?? before.hideOnlineStatus,
    updatedAt: null,
  };
  if (!SEE_VALUES.has(next.whoCanSeeProfile)) throw forbidden('Giá trị whoCanSeeProfile không hợp lệ');
  if (!PERM_VALUES.has(next.whoCanMessage)) throw forbidden('Giá trị whoCanMessage không hợp lệ');
  if (!PERM_VALUES.has(next.whoCanInviteToMic)) throw forbidden('Giá trị whoCanInviteToMic không hợp lệ');
  const now = nowMs();
  await db.run(
    `INSERT INTO privacy_settings (user_id, who_can_see_profile, who_can_message, who_can_invite_to_mic, hide_online_status, updated_at)
     VALUES (?, ?, ?, ?, ?, ?)
     ON CONFLICT (user_id) DO UPDATE SET
       who_can_see_profile = excluded.who_can_see_profile,
       who_can_message = excluded.who_can_message,
       who_can_invite_to_mic = excluded.who_can_invite_to_mic,
       hide_online_status = excluded.hide_online_status,
       updated_at = excluded.updated_at`,
    [userId, next.whoCanSeeProfile, next.whoCanMessage, next.whoCanInviteToMic, next.hideOnlineStatus ? 1 : 0, now],
  );
  return { before, after: { ...next, updatedAt: iso(now) } };
}

export async function isFollowing(db: Db, followerId: string, targetId: string): Promise<boolean> {
  if (followerId === targetId) return true;
  const row = await db.one('SELECT 1 AS x FROM follows WHERE follower_id = ? AND following_id = ?', [
    followerId,
    targetId,
  ]);
  return Boolean(row);
}

function isAdminUser(viewer: { role: string } | null | undefined): boolean {
  return viewer?.role === 'admin' || viewer?.role === 'superadmin';
}

/** Can `viewer` open `targetId`'s profile / posts / follower lists? */
export async function canViewProfile(
  db: Db,
  viewer: { id: string; role: string } | null | undefined,
  targetId: string,
): Promise<boolean> {
  if (!viewer) return false;
  if (viewer.id === targetId || isAdminUser(viewer)) return true;
  const privacy = await getPrivacy(db, targetId);
  if (privacy.whoCanSeeProfile === 'everyone') return true;
  return isFollowing(db, viewer.id, targetId);
}

/** Throws 403 when the profile is followers-only and the viewer is not allowed. */
export async function assertCanViewProfile(
  db: Db,
  viewer: { id: string; role: string } | null | undefined,
  targetId: string,
): Promise<void> {
  if (!(await canViewProfile(db, viewer, targetId))) {
    throw forbidden('Hồ sơ này ở chế độ riêng tư', 'PROFILE_PRIVATE');
  }
}

/** Should `lastSeenAt` be visible to this viewer? */
export function onlineStatusVisible(
  privacy: PrivacyDto | undefined,
  viewerId: string | null | undefined,
  targetId: string,
  viewerRole?: string,
): boolean {
  if (!privacy || !privacy.hideOnlineStatus) return true;
  if (viewerId === targetId) return true;
  if (viewerRole === 'admin' || viewerRole === 'superadmin') return true;
  return false;
}

/** May `sender` post chat messages in a room hosted by `djId`? */
export async function canSendRoomMessage(
  db: Db,
  sender: UserRow,
  djId: string,
): Promise<boolean> {
  if (sender.id === djId) return true;
  if (sender.role === 'admin' || sender.role === 'superadmin') return true;
  const privacy = await getPrivacy(db, djId);
  if (privacy.whoCanMessage === 'everyone') return true;
  if (privacy.whoCanMessage === 'nobody') return false;
  return isFollowing(db, sender.id, djId);
}

/** May `inviter` send a mic-seat invite to `targetId`? */
export async function canInviteToMic(db: Db, inviter: UserRow, targetId: string): Promise<boolean> {
  if (inviter.id === targetId) return true;
  if (inviter.role === 'admin' || inviter.role === 'superadmin') return true;
  const privacy = await getPrivacy(db, targetId);
  if (privacy.whoCanInviteToMic === 'everyone') return true;
  if (privacy.whoCanInviteToMic === 'nobody') return false;
  // "followers" = only accounts the target already follows may invite them.
  return isFollowing(db, targetId, inviter.id);
}

/** May `sender` send a 1:1 DM to `recipientId`? (privacy `whoCanMessage`). */
export async function canDirectMessage(db: Db, sender: UserRow, recipientId: string): Promise<boolean> {
  if (sender.id === recipientId) return true;
  if (sender.role === 'admin' || sender.role === 'superadmin') return true;
  const privacy = await getPrivacy(db, recipientId);
  if (privacy.whoCanMessage === 'everyone') return true;
  if (privacy.whoCanMessage === 'nobody') return false;
  return isFollowing(db, sender.id, recipientId);
}