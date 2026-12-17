/**
 * Rooms & live sessions: CRUD, join/leave presence, hearts, viewers, chat
 * history access, DJ controls and the admin force-stop path.
 */
import type { Db } from '../db/types.ts';
import type { Config } from '../config.ts';
import { DAY_MS, iso, nowMs } from '../lib/clock.ts';
import {
  badRequest,
  conflict,
  forbidden,
  notFound,
  roomEnded,
  roomFull,
} from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { logger } from '../lib/logger.ts';
import { deleteLiveKitRoom, removeLiveKitParticipant } from './livekit.ts';
import { isGhostUser } from '../lib/roles.ts';
import { sanitizeText } from '../lib/sanitize.ts';
import { isSafeMediaUrlString } from '../lib/ssrf.ts';
import {
  flag,
  findRoom,
  inClause,
  loadRoomDto,
  loadRoomDtos,
  loadSeatDtos,
  loadUserPublic,
  loadUserPublics,
  type ChatMessageDto,
  type RoomDto,
  type RoomRow,
  type SeatRow,
  type SeatDto,
  type UserPublicDto,
  type UserRow,
} from '../lib/shapes.ts';
import { decodeCursor, encodeCursor, parsePageQuery } from '../lib/validate.ts';
import { paginateScore } from '../lib/paging.ts';
import { cancelSeatDisconnectGrace, presence } from '../realtime/presence.ts';
import { forgetRoomMember, noteRoomMember } from './giftPipeline/validation.ts';
import {
  clearRoomBatcher,
  emitBroadcast,
  emitRoom,
  emitRoomExcept,
  emitUser,
  enqueueRoomHearts,
  enqueueRoomPriority,
  roomChannel,
  userChannel,
} from '../realtime/broadcast.ts';
import { getIo } from '../realtime/io.ts';
import {
  emitLiveEnded,
  emitLiveStarted,
  emitLiveStale,
  forgetRoomEnded,
  markRoomEnded,
  rememberRoomEnded,
} from '../realtime/liveLifecycle.ts';
import { createJoinMessage, createSystemMessage, listRoomMessages, recentMessages } from './chat.ts';
import { clearEphemeralRoom, createEphemeralMessage, ephemeralDto, pushEphemeral } from './liveChat.ts';
import { resetRoomAnnouncements } from './liveAnnouncements.ts';
import { actorOf, createNotification, followerIds } from './notifications.ts';
import { activateMatchingScheduleForRoom } from './schedule.ts';
import { assertDecree147ForCoreUgc } from './v6SuperApp.ts';
import { DJ_OFFLINE_AFTER_MS, ROOM_MAX_DURATION_MS } from '../jobs/roomReaper.ts';

export const ROOM_SEAT_COUNT = 3;
export const MAX_ROOM_MANAGERS = 3;

export interface LeaderboardItem {
  rank: number;
  room: RoomDto;
  score: number;
  likeTotal: number;
  giftDiamondTotal: number;
}
const LEADERBOARD_EMIT_INTERVAL_MS = 1000;

export interface CreateRoomInput {
  title: string;
  topic?: string;
  coverUrl?: string | null;
  coverScale?: number | null;
  maxListeners?: number;
  guestSeatCount?: number;
  audioMode?: 'speech_mono' | 'dj_music_stereo';
  tags?: string[];
}

export function getRoomRowOrThrow(db: Db, roomId: string): Promise<RoomRow> {
  return findRoom(db, roomId).then((row) => {
    if (!row) throw notFound('Không tìm thấy phòng');
    return row;
  });
}

export function assertRoomLive(row: RoomRow): void {
  if (row.status !== 'live') throw roomEnded();
}

/**
 * True when a room is genuinely on air right now.
 *
 * `status = 'live'` alone is not enough: a DJ whose app was killed leaves the row
 * `live` with a stale heartbeat, and that "ghost" must be invisible and
 * unenterable everywhere — the complaint was that another device could still see
 * and enter the room after the host had ended it. The public list already applied
 * the heartbeat cutoff; this is the same rule for the single-room paths
 * (`GET /rooms/:id`, join, and the socket layer), so the whole API agrees.
 *
 * A row loaded by a query that does not select `dj_heartbeat_at` passes: absent
 * means "not checked", and only the *callers that loaded the full row* can decide.
 */
export function isRoomOnAir(row: RoomRow, viewerId?: string | null): boolean {
  if (row.status !== 'live') return false;
  // The DJ arriving *is* the proof of liveness — their join re-stamps the
  // heartbeat. Refusing them would strand a room they were never able to end.
  if (viewerId && row.dj_id === viewerId) return true;
  if (row.dj_heartbeat_at === undefined) return true;
  if (row.dj_heartbeat_at === null) return false;
  return Number(row.dj_heartbeat_at) >= nowMs() - DJ_OFFLINE_AFTER_MS;
}

/** Rejects an ended *or abandoned* room with the same 410 the client already maps. */
export function assertRoomOnAir(row: RoomRow, viewerId?: string | null): void {
  if (!isRoomOnAir(row, viewerId)) throw roomEnded();
}

export function isRoomDJ(row: RoomRow, user: { id: string } | null | undefined): boolean {
  return Boolean(user && row.dj_id === user.id);
}

export async function assertRoomDJ(db: Db, roomId: string, user: { id: string }): Promise<RoomRow> {
  const row = await getRoomRowOrThrow(db, roomId);
  if (row.dj_id !== user.id) throw forbidden('Chỉ DJ của phòng mới có thể thực hiện thao tác này');
  return row;
}

/** True when `userId` is currently appointed as a room manager for `roomId`. */
export async function isRoomManager(db: Db, roomId: string, userId: string): Promise<boolean> {
  try {
    const row = await db.one('SELECT 1 AS x FROM room_managers WHERE room_id = ? AND user_id = ?', [roomId, userId]);
    return Boolean(row);
  } catch {
    return false;
  }
}

/** True when `actor` is either the room DJ or one of the room's appointed managers. */
export async function canModerateRoom(db: Db, room: RoomRow, actor: { id: string }): Promise<boolean> {
  if (room.dj_id === actor.id) return true;
  return isRoomManager(db, room.id, actor.id);
}

/**
 * Enforces moderation hierarchy: room managers cannot kick, mute, remove, or
 * host-mute the DJ or another room manager (403).
 */
export async function assertCanTargetModeration(
  db: Db,
  room: RoomRow,
  actor: { id: string },
  targetUserId: string,
): Promise<void> {
  if (room.dj_id === actor.id) return;
  if (targetUserId === room.dj_id) {
    throw forbidden('Quản trị phòng không thể thao tác lên DJ chủ phòng');
  }
  if (await isRoomManager(db, room.id, targetUserId)) {
    throw forbidden('Quản trị phòng không thể thao tác lên quản trị phòng khác');
  }
}

/** POST /api/v1/rooms/:id/managers/:userId — DJ only, max 3 managers per room. */
export async function addRoomManager(
  db: Db,
  dj: UserRow,
  roomId: string,
  targetUserId: string,
): Promise<{ managerIds: string[] }> {
  const row = await getRoomRowOrThrow(db, roomId);
  assertRoomLive(row);
  if (row.dj_id !== dj.id) throw forbidden('Chỉ DJ chủ phòng mới có thể bổ nhiệm quản trị phòng');
  if (targetUserId === row.dj_id) throw badRequest('DJ đã là chủ phòng');
  const target = await db.one<{ id: string }>('SELECT id FROM users WHERE id = ? AND deleted_at IS NULL', [targetUserId]);
  if (!target) throw notFound('Không tìm thấy người dùng');
  const banned = await db.one('SELECT 1 AS x FROM role_bans WHERE room_id = ? AND user_id = ?', [roomId, targetUserId]);
  if (banned) throw forbidden('Người dùng đang bị chặn khỏi phòng này');

  const now = nowMs();
  await db.tx(async (tx) => {
    const existing = await tx.all<{ user_id: string }>(
      'SELECT user_id FROM room_managers WHERE room_id = ? ORDER BY created_at ASC',
      [roomId],
    );
    if (existing.some((m) => m.user_id === targetUserId)) return;
    if (existing.length >= MAX_ROOM_MANAGERS) {
      throw conflict(`Mỗi phòng chỉ có tối đa ${MAX_ROOM_MANAGERS} quản trị phòng`);
    }
    await tx.run(
      'INSERT INTO room_managers (room_id, user_id, granted_by, created_at) VALUES (?, ?, ?, ?) ON CONFLICT (room_id, user_id) DO NOTHING',
      [roomId, targetUserId, dj.id, now],
    );
  }, { immediate: true });

  const room = await loadRoomDto(db, row, dj.id);
  emitRoom(roomId, 'room:update', { room });
  enqueueRoomPriority(roomId, 'dj:managers_update', { roomId, managerIds: room.managerIds });
  return { managerIds: room.managerIds };
}

/** DELETE /api/v1/rooms/:id/managers/:userId — DJ only. */
export async function removeRoomManager(
  db: Db,
  dj: UserRow,
  roomId: string,
  targetUserId: string,
): Promise<{ managerIds: string[] }> {
  const row = await getRoomRowOrThrow(db, roomId);
  if (row.dj_id !== dj.id) throw forbidden('Chỉ DJ chủ phòng mới có thể gỡ quản trị phòng');
  await db.run('DELETE FROM room_managers WHERE room_id = ? AND user_id = ?', [roomId, targetUserId]);
  const room = await loadRoomDto(db, row, dj.id);
  emitRoom(roomId, 'room:update', { room });
  enqueueRoomPriority(roomId, 'dj:managers_update', { roomId, managerIds: room.managerIds });
  return { managerIds: room.managerIds };
}

// ---------------------------------------------------------------------------
// Broadcast helpers
// ---------------------------------------------------------------------------

let leaderboardTimer: NodeJS.Timeout | null = null;

function scheduleLeaderboardBroadcast(db: Db): void {
  if (leaderboardTimer) return;
  const timer = setTimeout(() => {
    leaderboardTimer = null;
    void leaderboard(db, { period: 'live', limit: 10 })
      .then(({ items }) => emitBroadcast('leaderboard:update', { items }))
      .catch(() => undefined);
  }, LEADERBOARD_EMIT_INTERVAL_MS);
  timer.unref?.();
  leaderboardTimer = timer;
}

export async function emitSeatUpdate(
  db: Db,
  roomId: string,
  reason: string,
  actorId: string | null,
  viewerId?: string | null,
  changedSeatIndex?: number | null,
): Promise<SeatDto[]> {
  const [seats, verRow] = await Promise.all([
    loadSeatDtos(db, roomId, viewerId),
    db.one<{ seat_version: number | null }>('SELECT seat_version FROM rooms WHERE id = ?', [roomId]).catch(() => null),
  ]);
  const seatVersion = Number(verRow?.seat_version ?? 1);
  emitRoom(roomId, 'seat:update', { roomId, seats, seatVersion, reason, actorId });

  // Lane 0 (zero-drop) micro-batch entry matching `MicroBatchRoomDecoder`'s GuestSeatSnapshot.
  const targetSeat =
    typeof changedSeatIndex === 'number' && seats[changedSeatIndex]
      ? seats[changedSeatIndex]
      : actorId
        ? seats.find((s) => s.user?.id === actorId) ?? seats[0]
        : seats[0];
  enqueueRoomPriority(roomId, 'seat:update', {
    roomId,
    seatVersion,
    reason,
    actorId,
    seats,
    ...(targetSeat
      ? {
          seat: {
            index: targetSeat.index,
            status: targetSeat.locked && targetSeat.state === 'empty' ? 'locked' : targetSeat.state,
            userId: targetSeat.user?.id ?? null,
            displayName: targetSeat.user?.displayName ?? null,
            avatarUrl: targetSeat.user?.avatarUrl ?? null,
            micMuted: Boolean(targetSeat.micMuted),
            hostMuted: Boolean(targetSeat.hostMuted),
          },
        }
      : {}),
  });

  // v3.4.0 — a compact `room:toast` alongside the full seat payload so the client
  // can show "X đã lên ghế" without diffing two seat arrays. The reason strings
  // are the seat-service vocabulary (`request`/`accept`/`invite`/`leave`/`remove`).
  if (actorId) {
    void announceSeatToast(db, roomId, reason, actorId);
  }
  return seats;
}

/** Maps a seat-update reason to the matching toast kind, if any. */
async function announceSeatToast(db: Db, roomId: string, reason: string, actorId: string): Promise<void> {
  // The seat service emits: `request` (asked for a seat), `accept` (DJ accepted,
  // so the user is now on the seat), `leave`, `remove`, `mic` (mute toggle).
  // `request` must NOT announce "lên ghế" — the user is still waiting.
  let kind: 'seat_join' | 'seat_leave' | 'mic_on' | 'mic_off' | null = null;
  if (reason === 'accept') kind = 'seat_join';
  else if (reason === 'leave' || reason === 'remove') kind = 'seat_leave';
  if (!kind && reason === 'mic') {
    // Which way the mic went is only knowable from the seat row, so read it.
    const seat = await db.one<{ mic_muted: number | null }>(
      "SELECT mic_muted FROM seats WHERE room_id = ? AND user_id = ? AND state = 'occupied'",
      [roomId, actorId],
    );
    if (seat) kind = flag(seat.mic_muted) ? 'mic_off' : 'mic_on';
  }
  if (!kind) return;
  try {
    const row = await db.one<{ display_name: string | null; username: string }>(
      'SELECT display_name, username FROM users WHERE id = ?',
      [actorId],
    );
    if (!row) return;
    emitRoom(roomId, 'room:toast', {
      roomId,
      kind,
      userId: actorId,
      displayName: row.display_name ?? row.username,
      serverTimeMs: nowMs(),
    });
  } catch {
    // A toast must never fail a seat operation.
  }
}

export interface RtcPeerDto {
  userId: string;
  micOn: boolean;
  role: 'dj' | 'speaker' | 'listener';
  isSpeaker: boolean;
  micSeq: number;
}

/** Computes authoritative RTC mesh membership: visible viewers + DJ + seated speakers (ghost listeners excluded). */
export async function buildRtcPeers(db: Db, roomId: string): Promise<RtcPeerDto[]> {
  const entries = presence.entries(roomId);
  const [seatRows, room] = await Promise.all([
    db.all<SeatRow>("SELECT * FROM seats WHERE room_id = ? AND state = 'occupied'", [roomId]),
    db.one<{ dj_id: string | null }>('SELECT dj_id FROM rooms WHERE id = ?', [roomId]),
  ]);
  const djId = room?.dj_id ?? null;
  const seatByUser = new Map<string, SeatRow>();
  for (const seat of seatRows) {
    if (seat.user_id) seatByUser.set(seat.user_id, seat);
  }

  const resolvePeer = (userId: string): RtcPeerDto => {
    const isDj = djId !== null && userId === djId;
    const seat = seatByUser.get(userId);
    const role: 'dj' | 'speaker' | 'listener' = isDj ? 'dj' : seat ? 'speaker' : 'listener';
    const isSpeaker = role === 'dj' || role === 'speaker';
    const live = presence.getLiveMic(roomId, userId);

    let micOn = false;
    if (role === 'dj') {
      // DJ defaults to live mic unless they explicitly announced muted.
      micOn = live.micOn === null ? true : live.micOn;
    } else if (seat) {
      const dbBlocked = flag(seat.mic_muted) || flag(seat.host_muted);
      if (dbBlocked) {
        micOn = false;
      } else {
        // Authoritative live hardware mic state if announced; fall back to DB seat state
        // for REST-only callers or before the first `rtc:announce` lands.
        micOn = live.micOn === null ? true : live.micOn;
      }
    }

    return {
      userId,
      micOn,
      role,
      isSpeaker,
      micSeq: live.micSeq,
    };
  };

  const peers = entries.map((entry) => resolvePeer(entry.userId));
  const seen = new Set(peers.map((peer) => peer.userId));

  // The DJ is the audio source of the room, so they must always belong to the
  // RTC mesh even when the presence projection hides them (ghost mode, or the
  // `hidden` flag that keeps the DJ out of the listener count). Ghost mode is
  // about not appearing in viewer lists - not about disappearing from the
  // broadcast: without this the other side never negotiates with the DJ and
  // every listener stays silent on a `new` peer connection.
  if (djId && presence.isPresent(roomId, djId) && !seen.has(djId)) {
    peers.push(resolvePeer(djId));
    seen.add(djId);
  }

  // Occupied seated speakers (including a ghost admin who explicitly stepped onto
  // a guest mic seat) must also appear in the mesh so listeners hear their mic.
  for (const seat of seatRows) {
    if (seat.user_id && presence.isPresent(roomId, seat.user_id) && !seen.has(seat.user_id)) {
      peers.push(resolvePeer(seat.user_id));
      seen.add(seat.user_id);
    }
  }

  return peers;
}

/** Authoritative RTC mesh broadcast (or targeted delivery for silent ghost listeners). */
export async function emitRtcPeers(
  db: Db,
  roomId: string,
  opts: { targetUserId?: string } = {},
): Promise<void> {
  const peers = await buildRtcPeers(db, roomId);
  if (peers.length === 0) return;
  if (opts.targetUserId) {
    emitUser(opts.targetUserId, 'rtc:peers', { roomId, peers });
    return;
  }
  emitRoom(roomId, 'rtc:peers', { roomId, peers });
}

// ---------------------------------------------------------------------------
// Presence join/leave (shared by REST join and WS room:join)
// ---------------------------------------------------------------------------

export interface AnnounceResult {
  ghost: boolean;
  hidden: boolean;
  added: boolean;
  count: number;
  message: ChatMessageDto | null;
}

export async function announcePresenceJoin(
  db: Db,
  room: RoomRow,
  user: UserRow,
  opts: { socketId?: string } = {},
): Promise<AnnounceResult> {
  const ghost = isGhostUser(user);
  const hidden = room.dj_id === user.id;
  // User reconnected before seat disconnect grace expired → cancel grace timer!
  cancelSeatDisconnectGrace(room.id, user.id);
  const delta = presence.add(room.id, user.id, { ghost, hidden, socketId: opts.socketId });
  // The gift pipeline reads this mirror before it charges anything: a gift to
  // somebody who is not in the room is rejected in BƯỚC 0, before a lock is
  // taken. Kept in step here rather than in the socket handler so the REST join
  // path fills it too.
  noteRoomMember(room.id, user.id);
  // A DJ appearing in their own room is the strongest possible proof of life:
  // stamp the heartbeat so the reaper and the room list both see them as online.
  if (hidden) await touchDjHeartbeat(db, room.id, user.id);
  // Keep the real peak listener count for the room history (additive column).
  if (delta.count > 0) {
    await db.run('UPDATE rooms SET peak_listeners = ? WHERE id = ? AND peak_listeners < ?', [
      delta.count,
      room.id,
      delta.count,
    ]);
  }
  let message: ChatMessageDto | null = null;
  // Only DJ/superadmin can turn this off (PATCH /rooms/:id/notice). When off,
  // the room stays quiet: no "X joined" chat line and no viewer_join toast.
  const announceJoin = (room as RoomRow & { announce_join?: number | boolean }).announce_join;
  const quiet = announceJoin === 0 || announceJoin === false;
  if (delta.added && !ghost && !hidden && room.status === 'live' && !quiet) {
    const publicUser = await loadUserPublic(db, user.id);
    // v3.4.0 — the join line is live chat, so it is ephemeral too. It used to be
    // persisted, which had two bad consequences: a joiner reopening the room saw
    // "X joined" lines from people who had left hours ago, and those rows were
    // the only thing keeping the (now removed) history endpoint alive. It is
    // built in memory and broadcast once.
    const joinRow = createEphemeralMessage({ roomId: room.id, userId: user.id, type: 'join' });
    pushEphemeral(room.id, joinRow);
    const baseJoin = ephemeralDto(joinRow, {
      id: publicUser.id,
      username: publicUser.username,
      displayName: publicUser.displayName,
      avatarUrl: publicUser.avatarUrl,
    }, new Map(), null);
    message = {
      ...baseJoin,
      user: {
        ...baseJoin.user!,
        vipTier: publicUser.vipTier,
        level: publicUser.level,
        role: publicUser.role,
      } as ChatMessageDto['user'],
    };
    const except = opts.socketId ? [opts.socketId] : [];
    emitRoomExcept(room.id, except, 'room:viewer_join', {
      roomId: room.id,
      user: publicUser,
      count: delta.count,
      ghost: false,
    });
    if (message) emitRoomExcept(room.id, except, 'chat:message', { message });
    enqueueRoomPriority(room.id, 'room:count', { roomId: room.id, count: delta.count });
  } else if (!ghost && !hidden && room.status === 'live' && (delta.added || opts.socketId)) {
    // Keep live listener counts strictly synchronized when join toasts are muted OR
    // when a client's socket attaches right after REST POST /rooms/:id/join (added=false).
    enqueueRoomPriority(room.id, 'room:count', { roomId: room.id, count: delta.count });
  }
  // Any new visible/speaker presence can change the mesh (the DJ may be the one
  // joining), so broadcast to the room. A silent ghost listener receives the peer
  // list privately so they never leak timing or trigger peer pruning on speakers.
  if (delta.added) {
    if (ghost && !hidden) {
      const ghostSeat = await db.one(
        "SELECT 1 AS x FROM seats WHERE room_id = ? AND user_id = ? AND state = 'occupied'",
        [room.id, user.id],
      );
      if (ghostSeat) {
        await emitRtcPeers(db, room.id);
      } else {
        await emitRtcPeers(db, room.id, { targetUserId: user.id });
      }
    } else {
      await emitRtcPeers(db, room.id);
    }
  }
  return { ghost, hidden, added: delta.added, count: delta.count, message };
}

// ---------------------------------------------------------------------------
// DJ heartbeat (v3.4.0 — abandoned-room detection)
// ---------------------------------------------------------------------------

/** How often the heartbeat may be written for one room. */
export const DJ_HEARTBEAT_THROTTLE_MS = 30_000;

/**
 * Records that [userId] is really present in [roomId] **if** they are the DJ.
 *
 * Called from every path that proves liveness (presence join, `rtc:announce`,
 * mic toggles). Throttled to one write per 30 s so a chatty client cannot turn a
 * heartbeat into a write storm: the room is considered alive for 2 minutes, so a
 * 30 s granularity has four chances to land before the reaper would act.
 *
 * A non-DJ caller is a no-op — listeners joining must not keep an abandoned room
 * alive.
 */
export async function touchDjHeartbeat(db: Db, roomId: string, userId: string): Promise<void> {
  const now = nowMs();
  try {
    await db.run(
      `UPDATE rooms SET dj_heartbeat_at = ?
        WHERE id = ? AND dj_id = ? AND status = 'live'
          AND (dj_heartbeat_at IS NULL OR dj_heartbeat_at < ?)`,
      [now, roomId, userId, now - DJ_HEARTBEAT_THROTTLE_MS],
    );
  } catch {
    // Liveness bookkeeping must never break joining a room.
  }
}

/**
 * Re-stamps the heartbeat of every live room whose DJ is still connected.
 *
 * The heartbeat used to be written only on join and on `rtc:announce`, which
 * happens when the mesh is (re)built — not when a DJ simply sits in a quiet room
 * between tracks. A calm show could therefore cross the two-minute window and be
 * hidden from lists, then reaped, while its host was still on air. Presence is
 * the ground truth that the DJ's socket is up, so anything present gets stamped;
 * a DJ whose app is gone is not present and is left to expire.
 *
 * Writes stay cheap: `touchDjHeartbeat` drops anything inside its 30 s throttle,
 * and with the ticker at 10 s that is at most two writes per room per minute.
 */
export async function refreshPresentDjHeartbeats(db: Db): Promise<void> {
  try {
    const live = await db.all<{ id: string; dj_id: string }>(
      "SELECT id, dj_id FROM rooms WHERE status = 'live'",
    );
    const presentIds: string[] = [];
    for (const room of live) {
      if (!presence.isPresent(room.id, room.dj_id)) continue;
      presence.touch(room.id, room.dj_id);
      presentIds.push(room.id);
    }
    // Single batched UPDATE eliminates N+1 queries on every 10s presence tick.
    if (presentIds.length === 0) return;
    const now = nowMs();
    const cutoff = now - DJ_HEARTBEAT_THROTTLE_MS;
    const CHUNK = 200;
    for (let i = 0; i < presentIds.length; i += CHUNK) {
      const slice = presentIds.slice(i, i + CHUNK);
      const inIds = inClause(slice);
      await db.run(
        `UPDATE rooms SET dj_heartbeat_at = ?
          WHERE status = 'live' AND id IN (${inIds.sql})
            AND (dj_heartbeat_at IS NULL OR dj_heartbeat_at < ?)`,
        [now, ...inIds.params, cutoff],
      );
    }
  } catch (err) {
    logger.warn('refresh_dj_heartbeats_failed', { error: err instanceof Error ? err.message : String(err) });
  }
}

/**
 * Grace period granted to a DJ whose last socket just died before the room row
 * is ended for good.
 *
 * A phone switching Wi-Fi → 4G, a laptop sleeping for a moment, or the OS
 * suspending a backgrounded app kills the socket and opens a new one a few
 * seconds later. Ending the room on the spot would punish that; waiting the full
 * 2 minutes leaves a dead room in the lobby long after the app is gone, which is
 * the complaint this exists to fix.
 *
 * The two halves are deliberately separate:
 *
 *  * **visibility** — the room leaves every list the instant the stamp is
 *    backdated below [DJ_OFFLINE_AFTER_MS], so nobody sees a room whose host is
 *    gone;
 *  * **existence** — the row survives [DJ_SOCKET_GRACE_MS] longer so the DJ can
 *    come back and keep the same room.
 *
 * That split is what makes a handover survivable *and* the lobby honest. Ending
 * the row immediately would kill a show on a 3-second dead spot; leaving it in
 * the list would repeat the bug.
 */
export const DJ_SOCKET_GRACE_MS = 45_000;

/** How long a dead-DJ room may stay `live` before the reaper ends the row. */
export const DJ_ROW_EXPIRY_MS = DJ_OFFLINE_AFTER_MS + DJ_SOCKET_GRACE_MS;

/**
 * Called when the DJ's **last** socket disconnects.
 *
 * Backdates `dj_heartbeat_at` *below the list cutoff* so the room leaves every
 * lobby, Discover rail and leaderboard in the same breath, while the row itself
 * stays `live` for [DJ_SOCKET_GRACE_MS]. If the DJ comes back before that, their
 * next join / rtc announce re-stamps the heartbeat (the backdated value is far
 * past the 30 s throttle) and the room reappears exactly where it was.
 *
 * The stamp is written to the cutoff rather than to "cutoff minus grace" on
 * purpose: `listRooms` hides a room on `dj_heartbeat_at < now - DJ_OFFLINE_AFTER_MS`
 * with a strict comparison, so the value has to be *at or below* the cutoff to be
 * excluded on the very next read.
 *
 * No timer and no extra state: the timestamp alone encodes the deadline, so a
 * server restart cannot strand a pending job.
 */
export async function backdateDjHeartbeatOnGone(db: Db, roomId: string, djId: string): Promise<void> {
  const now = nowMs();
  const hiddenAt = now - DJ_OFFLINE_AFTER_MS;
  let rowsChanged = 0;
  try {
    const result = await db.run(
      `UPDATE rooms SET dj_heartbeat_at = ?
        WHERE id = ? AND dj_id = ? AND status = 'live'
          AND (dj_heartbeat_at IS NULL OR dj_heartbeat_at > ?)`,
      [hiddenAt, roomId, djId, hiddenAt],
    );
    rowsChanged = result.changes;
  } catch {
    // Best effort — the reaper's own sweep still cleans this up.
  }
  // Tell every client the room just left the lobby **now**, not 60 s from now when
  // the reaper happens to sweep. Without this the room stayed on Home until the
  // next reaper tick — which is the "tắt live nó vẫn hiện" symptom. Only emitted
  // when the backdate actually applied, so a second dead socket for the same DJ
  // cannot spam the bus.
  if (rowsChanged > 0) {
    emitLiveStale({ roomId, djId });
  }
}

// ---------------------------------------------------------------------------
// Room lifecycle
// ---------------------------------------------------------------------------

async function endRoomInternal(
  db: Db,
  row: RoomRow,
  reason: 'dj_ended' | 'admin_stop' | 'timeout',
  stoppedByAdmin: boolean,
  message?: string,
): Promise<number> {
  const now = nowMs();
  const result = await db.run(
    "UPDATE rooms SET status = 'ended', ended_at = ?, end_reason = ? WHERE id = ? AND status = 'live'",
    [now, reason, row.id],
  );
  if (result.changes === 0) {
    const fresh = await findRoom(db, row.id);
    // Even the no-op path must make sure the in-memory mirror agrees, otherwise a
    // room ended by another process (or by the reaper) would stay "live" here and
    // a later DTO read would lie for as long as this process lives.
    markRoomEnded(row.id);
    return fresh?.ended_at ?? now;
  }
  presence.clear(row.id);
  void deleteLiveKitRoom(row.id);
  clearEphemeralRoom(row.id);
  clearRoomBatcher(row.id);
  resetRoomAnnouncements(row.id);
  await db
    .run(
      "UPDATE seats SET state = 'empty', user_id = NULL, mic_muted = 0, host_muted = 0, last_heartbeat_at = NULL, updated_at = ? WHERE room_id = ?",
      [now, row.id],
    )
    .catch(() => undefined);
  await db.run('DELETE FROM seat_invites WHERE room_id = ?', [row.id]).catch(() => undefined);
  const musicDel = await db.run('DELETE FROM room_music WHERE room_id = ?', [row.id]).catch(() => ({ changes: 0 }));
  if (musicDel.changes > 0) {
    emitRoom(row.id, 'room:music_stop', {
      roomId: row.id,
      reason: 'dj_gone',
      byUserId: row.dj_id,
      serverTimeMs: now,
    });
  }
  const djRow = await db
    .one<{ display_name: string | null; username: string | null }>('SELECT display_name, username FROM users WHERE id = ?', [
      row.dj_id,
    ])
    .catch(() => null);
  const djName = (djRow?.display_name ?? djRow?.username ?? '').trim() || null;
  const endMessage =
    message ??
    (reason === 'admin_stop'
      ? 'Phòng đã bị dừng bởi ban quản trị'
      : reason === 'timeout'
        ? 'Phòng đã tự động kết thúc'
        : djName
          ? `DJ ${djName} đã kết thúc phòng Live.`
          : 'DJ đã kết thúc phòng Live.');

  // The single fan-out that reaches every surface. `emitLiveEnded` emits
  // `room:ended` to listeners inside the room FIRST (with DJ name & title) and
  // broadcasts `live:state` + `user:live` + `rooms:changed` to EVERY socket.
  emitLiveEnded({
    roomId: row.id,
    djId: row.dj_id,
    djName,
    title: row.title,
    reason,
    endedAtMs: now,
    message: endMessage,
    stoppedByAdmin,
  });
  // Remember it locally for a short window so a `userStats` read that races the
  // UPDATE cannot re-publish `isLive: true` for this room (see shapes.ts).
  rememberRoomEnded(row.id);

  // Followers' *notification rails* (not just their sockets) still want the
  // richer event on their personal channel; `emitLiveEnded` already sent the
  // bare `room:ended` there, so this covers the historical per-follower fan-out
  // that older clients may still key off.
  for (const followerId of await followerIds(db, row.dj_id)) {
    emitUser(followerId, 'room:ended', { roomId: row.id, reason, stoppedByAdmin, message: endMessage });
  }
  const fresh = await findRoom(db, row.id);
  if (fresh) emitRoom(row.id, 'room:update', { room: await loadRoomDto(db, fresh) });
  scheduleLeaderboardBroadcast(db);
  return now;
}

/** Notify every follower that the DJ just went live (`room_live` + `room:started`). */
async function fanOutRoomStarted(db: Db, user: UserRow, room: RoomDto): Promise<void> {
  // Global "the lobby changed" + the authoritative `live:state true` + the DJ's
  // identity flip. `emitLiveStarted` replaces the bare `rooms:changed` this used
  // to send, so a device that is not a follower and not in the room still learns
  // the room exists (Discover, ranking, another device on the same account).
  emitLiveStarted({ roomId: room.id, djId: user.id, dj: actorOf(user), title: room.title });
  const followers = await followerIds(db, user.id);
  if (followers.length === 0) return;
  const actor = actorOf(user);

  // 0-delay Socket.IO fan-out FIRST (pure in-memory emit before DB persistence)
  // so 50..1,000+ followers receive the live alert instantaneously with <10ms jitter.
  for (const followerId of followers) {
    emitUser(followerId, 'room:started', { roomId: room.id, room, dj: actor });
  }

  // Persist notification rows in bounded parallel batches so inbox history stays
  // complete without blocking realtime broadcast.
  const CHUNK = 25;
  for (let i = 0; i < followers.length; i += CHUNK) {
    const slice = followers.slice(i, i + CHUNK);
    await Promise.all(
      slice.map((followerId) =>
        createNotification(db, {
          userId: followerId,
          type: 'room_live',
          title: `${actor.displayName} đang phát sóng`,
          body: room.title,
          data: { roomId: room.id, roomTitle: room.title, djId: user.id },
          actor,
        }),
      ),
    );
  }
}

export async function createRoom(db: Db, user: UserRow, input: CreateRoomInput, cfg?: Config): Promise<RoomDto> {
  await assertDecree147ForCoreUgc(db, user.id, cfg);
  const title = sanitizeText(input.title ?? '');
  if (title.length < 1 || title.length > 80) throw badRequest('Tiêu đề phòng phải từ 1-80 ký tự');
  const topic = sanitizeText(input.topic ?? '').slice(0, 60);
  const coverUrl = input.coverUrl ? String(input.coverUrl).trim().slice(0, 500) || null : null;
  if (coverUrl && !isSafeMediaUrlString(coverUrl, { ownOrigin: cfg?.publicBaseUrl })) {
    throw badRequest('Đường dẫn ảnh bìa phòng không hợp lệ');
  }
  const coverScale =
    input.coverScale !== undefined && input.coverScale !== null && Number.isFinite(Number(input.coverScale))
      ? Math.min(1, Math.max(0.65, Number(input.coverScale)))
      : 1;
  let maxListeners = Number.isFinite(input.maxListeners) ? Math.floor(input.maxListeners as number) : 100;
  maxListeners = Math.min(10_000, Math.max(2, maxListeners));
  const tags = (input.tags ?? [])
    .filter((tag): tag is string => typeof tag === 'string')
    .map((tag) => sanitizeText(tag).toLowerCase())
    .filter((tag) => tag.length > 0 && tag.length <= 24)
    .slice(0, 5);
  const now = nowMs();
  const roomId = uuid();

  // One live room per DJ: end any previously live room cleanly, then atomically re-close
  // any concurrent race rows inside the immediate write transaction so parallel requests
  // from the same DJ can never keep >1 live room open simultaneously.
  const previous = await db.all<RoomRow>("SELECT * FROM rooms WHERE dj_id = ? AND status = 'live'", [user.id]);
  for (const old of previous) {
    await endRoomInternal(db, old, 'dj_ended', false, 'DJ đã mở phòng mới');
  }

  const seatCount = Number.isFinite(input.guestSeatCount)
    ? Math.min(8, Math.max(3, Math.floor(input.guestSeatCount as number)))
    : ROOM_SEAT_COUNT;
  const audioMode = input.audioMode === 'dj_music_stereo' ? 'dj_music_stereo' : 'speech_mono';

  await db.tx(async (tx) => {
    await tx.run(
      `UPDATE rooms
          SET status = 'ended', ended_at = ?, end_reason = 'dj_ended'
        WHERE dj_id = ? AND status = 'live'`,
      [now, user.id],
    );
    await tx.run(
      `INSERT INTO rooms (id, dj_id, title, topic, cover_url, cover_scale, status, max_listeners, like_total, gift_diamond_total,
        score, tags, guest_seat_count, audio_mode, started_at, ended_at, end_reason, created_at, dj_heartbeat_at)
       VALUES (?, ?, ?, ?, ?, ?, 'live', ?, 0, 0, 0, ?, ?, ?, ?, NULL, NULL, ?, ?)`,
      [roomId, user.id, title, topic, coverUrl, coverScale, maxListeners, JSON.stringify(tags), seatCount, audioMode, now, now, now],
    );
    for (let index = 0; index < seatCount; index += 1) {
      await tx.run(
        "INSERT INTO seats (room_id, seat_index, state, user_id, mic_muted, updated_at) VALUES (?, ?, 'empty', NULL, 0, ?)",
        [roomId, index, now],
      );
    }
  }, { immediate: true });

  const row = await getRoomRowOrThrow(db, roomId);
  const room = await loadRoomDto(db, row, user.id);
  // A DJ reopening after a prior room was ended on this same id (rare, but a
  // retried create can reuse an id in a test) must not stay blacklisted.
  forgetRoomEnded(roomId);
  scheduleLeaderboardBroadcast(db);
  await fanOutRoomStarted(db, user, room);
  await activateMatchingScheduleForRoom(db, user, room).catch(() => null);
  return room;
}

/**
 * Unix-ms deadline at which a live room is force-ended by the reaper.
 *
 * Exposed so the room DTO/UI can show a countdown ("còn 4:12") instead of the
 * room silently disappearing at the 5-hour mark. `started_at` is the anchor, and
 * `ROOM_MAX_DURATION_MS` is the single source of truth for the cap.
 */
export function roomExpiresAtMs(startedAtMs: number | null | undefined): number | null {
  if (!startedAtMs) return null;
  return Number(startedAtMs) + ROOM_MAX_DURATION_MS;
}

/**
 * Room detail.
 *
 * An ended room is still readable — the recap sheet and the "phòng đã kết thúc"
 * screen need its final numbers — but an *abandoned* one (status live, heartbeat
 * stale) is answered with the same 410 as joining it. Otherwise a stale card on
 * another device could still be opened and would look like a running show.
 *
 * The DJ is exempt: their own app may legitimately read the detail while the
 * heartbeat is being re-established after a network flap.
 */
export async function getRoom(db: Db, roomId: string, viewer: UserRow | null): Promise<RoomDto & { viewerCount: number; isGhostViewer: boolean }> {
  const row = await getRoomRowOrThrow(db, roomId);
  // An *ended* room stays readable (the recap needs its final numbers). An
  // abandoned one — row still `live`, heartbeat stale — is treated exactly like
  // ended, otherwise a stale card on another device could still be opened and
  // would look like a running show.
  if (row.status === 'live' && !isRoomOnAir(row, viewer?.id)) throw roomEnded();
  const dto = await loadRoomDto(db, row, viewer?.id);
  return {
    ...dto,
    viewerCount: dto.listenerCount,
    isGhostViewer: Boolean(viewer && isGhostUser(viewer)),
  };
}

async function assertJoinable(db: Db, row: RoomRow, user: UserRow): Promise<void> {
  // Live *and* heartbeating: a room whose DJ's app is gone must not be enterable,
  // even though its row still says `live` until the reaper gets to it. The DJ
  // themselves is exempt — coming back is what re-stamps the heartbeat.
  assertRoomOnAir(row, user.id);
  const banned = await db.one('SELECT 1 AS x FROM role_bans WHERE room_id = ? AND user_id = ?', [row.id, user.id]);
  if (banned) throw forbidden('Bạn đã bị chặn khỏi phòng này');
  if (isGhostUser(user) || row.dj_id === user.id) return;
  if (presence.isPresent(row.id, user.id)) return;
  if (presence.count(row.id) >= Number(row.max_listeners)) {
    const seated = await db.one(
      "SELECT 1 AS x FROM seats WHERE room_id = ? AND user_id = ? AND state = 'occupied'",
      [row.id, user.id],
    );
    if (!seated) throw roomFull();
  }
}

export interface JoinRoomResult {
  room: RoomDto;
  messages: ChatMessageDto[];
  serverTimeMs: number;
  liveEdge: { startedAtMs: number };
}

export async function joinRoom(db: Db, config: Config, user: UserRow, roomId: string): Promise<JoinRoomResult> {
  const row = await getRoomRowOrThrow(db, roomId);
  await assertJoinable(db, row, user);
  const announced = await announcePresenceJoin(db, row, user);
  const room = await loadRoomDto(db, row, user.id);
  // v3.4.0 — the join response carries only the joiner's own join line, never
  // history. That keeps the REST join path consistent with the socket snapshot
  // (`emitSnapshot` sends `messages: []`): someone who walks in starts with an
  // empty chat, and someone who leaves and returns sees nothing from before.
  const messages: ChatMessageDto[] = announced.message ? [announced.message] : [];
  void config;
  return {
    room,
    messages,
    serverTimeMs: nowMs(),
    liveEdge: { startedAtMs: Number(row.started_at) },
  };
}

/**
 * A user leaving a room.
 *
 * For a listener this is presence bookkeeping only: seats are freed and the
 * viewer count drops.
 *
 * For the **DJ** it also ends the show. That is the fix for "ấn dấu X thì mất
 * trạng thái đang live nhưng danh sách phòng chờ vẫn hiện": `leaveRoom` used to
 * clear presence and the socket's room set while never touching the `rooms` row,
 * so the room kept its freshly stamped heartbeat and stayed in every lobby for
 * the full two-minute window. Leaving *is* stopping for a host — they cannot
 * broadcast from outside the room — so the row is ended here, in the same call,
 * and nowhere else.
 *
 * Collapsing the host screen is a different path (`LiveRoomPage` always goes
 * through `miniPlayer.leaveRoom()`, which keeps the session attached and does
 * not leave the room), so a host who minimises to the floating bar is untouched
 * and stays on air.
 */
export async function leaveRoom(db: Db, user: UserRow, roomId: string): Promise<{ ok: true }> {
  const row = await findRoom(db, roomId);
  if (!row) return { ok: true };
  const ghost = isGhostUser(user);
  const isDj = row.dj_id === user.id;
  cancelSeatDisconnectGrace(roomId, user.id);
  // Free any occupied or requested seat held by this user atomically.
  const seat = await db.tx(async (tx) => {
    const found = await tx.one<SeatRow>(
      "SELECT * FROM seats WHERE room_id = ? AND user_id = ? AND state IN ('occupied', 'requested')",
      [roomId, user.id],
    );
    if (!found) return null;
    await tx.run(
      "UPDATE seats SET state = 'empty', user_id = NULL, mic_muted = 0, host_muted = 0, last_heartbeat_at = NULL, updated_at = ? WHERE room_id = ? AND seat_index = ?",
      [nowMs(), roomId, found.seat_index],
    );
    await tx.run('UPDATE rooms SET seat_version = COALESCE(seat_version, 1) + 1 WHERE id = ?', [roomId]);
    return found;
  }, { immediate: true });
  if (seat) {
    await emitSeatUpdate(db, roomId, seat.state === 'occupied' ? 'leave' : 'cancel', user.id, null, seat.seat_index);
  }
  const delta = presence.remove(roomId, user.id);
  forgetRoomMember(roomId, user.id);
  if ((delta.removed || seat?.state === 'occupied') && !isDj) {
    void removeLiveKitParticipant(roomId, user.id);
  }
  if (delta.removed && !ghost && !delta.hidden) {
    emitRoom(roomId, 'room:viewer_leave', { roomId, userId: user.id, count: delta.count });
    enqueueRoomPriority(roomId, 'room:count', { roomId, count: delta.count });
  }
  if ((delta.removed && (!ghost || isDj)) || seat) {
    await emitRtcPeers(db, roomId);
  }
  // The host walking out ends the show. `endRoomInternal` owns the guard against
  // a double end (its UPDATE is conditional on `status = 'live'`) and the single
  // global fan-out that every lobby, profile badge and mini-player listens to.
  if (isDj && row.status === 'live') {
    await endRoomInternal(db, row, 'dj_ended', false, 'DJ đã rời phòng');
  }
  return { ok: true };
}

/**
 * "Kết thúc live" — idempotent by contract.
 *
 * ## Why this must never fail
 *
 * The owner's report was: leave a live room, tap "Kết thúc", get an error, and
 * the screen stays stuck. The cause was the ghost-room lifecycle itself:
 *
 *   1. the DJ's app died (battery, process kill, tunnel), so `POST /end` never ran;
 *   2. the reaper or the heartbeat sweeper ended the room server-side;
 *   3. the DJ reopens the app and taps "Kết thúc" on a room that is already gone.
 *
 * Step 3 used to throw `404 Không tìm thấy phòng` (row deleted) or `409 room ended`
 * (row still there). Both are *correct about state* and completely wrong about the
 * user's intent: the user asked for the room to stop, and it is stopped. Refusing
 * the call leaves them trapped on a dead screen with no way out.
 *
 * So the contract is: **ending an already-ended (or already-deleted) room is a
 * success**, and the response carries `alreadyEnded: true` so the client can tell
 * the two cases apart if it ever needs to.
 *
 * Authorisation is still enforced when the row exists: only the DJ may end their
 * own room. A deleted row has nobody to impersonate, so there is nothing to
 * protect, and returning success leaks nothing (the caller already had the id).
 */
export async function endRoom(
  db: Db,
  user: UserRow,
  roomId: string,
  reason?: string,
): Promise<{ ok: true; alreadyEnded: boolean }> {
  const row = await findRoom(db, roomId);

  // Room is already gone: the caller's intent is satisfied. Nothing to authorise
  // against, nothing to emit.
  if (!row) return { ok: true, alreadyEnded: true };

  if (row.dj_id !== user.id) throw forbidden('Chỉ DJ của phòng mới có thể kết thúc phòng');
  if (row.status !== 'live') return { ok: true, alreadyEnded: true };

  await endRoomInternal(db, row, 'dj_ended', false, reason);
  return { ok: true, alreadyEnded: false };
}

/** Admin "Force stop stream" — immediate, idempotent, warns the DJ. */
export async function adminStopRoom(
  db: Db,
  admin: UserRow,
  roomId: string,
  reason: string,
): Promise<{ ok: true; stoppedAt: string }> {
  const row = await getRoomRowOrThrow(db, roomId);
  if (row.status !== 'live') {
    return { ok: true, stoppedAt: iso(row.ended_at ?? nowMs()) as string };
  }
  const stopReason = reason.trim() || 'Vi phạm quy định cộng đồng';
  const systemMessage = await createSystemMessage(
    db,
    roomId,
    'Phòng đang được ban quản trị kiểm duyệt và sẽ dừng lại.',
  );
  emitRoom(roomId, 'chat:message', { message: systemMessage });

  const stoppedAt = await endRoomInternal(db, row, 'admin_stop', true, stopReason);

  emitRoom(roomId, 'admin:force_stop', {
    roomId,
    reason: stopReason,
    by: { id: admin.id, username: admin.username, displayName: admin.display_name },
  });
  const djPublic = await loadUserPublic(db, row.dj_id);
  emitUser(row.dj_id, 'admin:warning', { message: stopReason, roomId, at: iso(stoppedAt) });
  await createNotification(db, {
    userId: row.dj_id,
    type: 'warning',
    title: 'Phòng của bạn đã bị dừng bởi ban quản trị',
    body: stopReason,
    data: { roomId, reason: stopReason, by: admin.username },
    actor: actorOf(admin),
  });
  void djPublic;
  return { ok: true, stoppedAt: iso(stoppedAt) as string };
}

// ---------------------------------------------------------------------------
// Moderation (DJ)
// ---------------------------------------------------------------------------

export async function kickFromRoom(
  db: Db,
  actor: UserRow,
  roomId: string,
  input: { userId: string; ban?: boolean; reason?: string | null },
): Promise<{ ok: true }> {
  const row = await getRoomRowOrThrow(db, roomId);
  if (!(await canModerateRoom(db, row, actor))) {
    throw forbidden('Chỉ DJ hoặc quản trị phòng mới có thể mời người khác ra khỏi phòng');
  }
  await assertCanTargetModeration(db, row, actor, input.userId);
  if (input.userId === row.dj_id) throw badRequest('Không thể mời DJ ra khỏi phòng');
  const target = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [input.userId]);
  if (!target) throw notFound('Không tìm thấy người dùng');

  const ban = Boolean(input.ban);
  const reason = input.reason ?? null;
  cancelSeatDisconnectGrace(roomId, input.userId);

  const freedSeat = await db.tx(async (tx) => {
    const now = nowMs();
    if (ban) {
      await tx.run(
        'INSERT INTO role_bans (room_id, user_id, reason, created_at) VALUES (?, ?, ?, ?) ON CONFLICT (room_id, user_id) DO NOTHING',
        [roomId, input.userId, reason, now],
      );
    }
    const seat = await tx.one<SeatRow>(
      "SELECT * FROM seats WHERE room_id = ? AND user_id = ? AND state IN ('occupied', 'requested')",
      [roomId, input.userId],
    );
    if (seat) {
      await tx.run(
        "UPDATE seats SET state = 'empty', user_id = NULL, mic_muted = 0, host_muted = 0, last_heartbeat_at = NULL, updated_at = ? WHERE room_id = ? AND seat_index = ?",
        [now, roomId, seat.seat_index],
      );
      await tx.run('UPDATE rooms SET seat_version = COALESCE(seat_version, 1) + 1 WHERE id = ?', [roomId]);
      await tx.run(
        "UPDATE room_queue SET status = 'left', updated_at = ? WHERE room_id = ? AND user_id = ? AND status IN ('waiting', 'approved')",
        [now, roomId, input.userId],
      );
      return seat;
    }
    return null;
  }, { immediate: true });

  if (freedSeat) {
    await emitSeatUpdate(
      db,
      roomId,
      freedSeat.state === 'occupied' ? 'remove' : 'cancel',
      input.userId,
      null,
      freedSeat.seat_index,
    );
  }

  // Evict all of the kicked user's sockets from the room channel immediately.
  const io = getIo();
  if (io) {
    try {
      const userSockets = await io.in(userChannel(input.userId)).fetchSockets();
      for (const s of userSockets) {
        (s.data?.rooms as Set<string> | undefined)?.delete(roomId);
      }
    } catch {
      // best effort
    }
    io.in(userChannel(input.userId)).socketsLeave(roomChannel(roomId));
  }

  const delta = presence.remove(roomId, input.userId);
  forgetRoomMember(roomId, input.userId);
  void removeLiveKitParticipant(roomId, input.userId);
  if (delta.removed) {
    emitRoom(roomId, 'room:viewer_leave', { roomId, userId: input.userId, count: delta.count });
  }
  if (delta.removed || freedSeat) {
    await emitRtcPeers(db, roomId);
  }

  emitUser(input.userId, 'room:kicked', {
    roomId,
    reason,
    by: actor.id,
    banned: ban,
  });
  enqueueRoomPriority(roomId, 'moderation:kick', {
    roomId,
    userId: input.userId,
    banned: ban,
    by: actor.id,
  });
  return { ok: true };
}

export async function muteUserInRoom(
  db: Db,
  actor: UserRow,
  roomId: string,
  input: { userId: string; muted: boolean },
): Promise<{ ok: true }> {
  const row = await getRoomRowOrThrow(db, roomId);
  if (!(await canModerateRoom(db, row, actor))) {
    throw forbidden('Chỉ DJ hoặc quản trị phòng mới có thể tắt tiếng chat');
  }
  await assertCanTargetModeration(db, row, actor, input.userId);
  if (input.userId === row.dj_id) throw badRequest('Không thể tắt tiếng DJ của phòng');
  const target = await db.one('SELECT id FROM users WHERE id = ?', [input.userId]);
  if (!target) throw notFound('Không tìm thấy người dùng');

  // Chat-mute is strictly decoupled from seat mic-mute: unmuting chat must NEVER
  // flip `seats.mic_muted = 0` on a seated guest (use `setSeatHostMute` for mic).
  if (input.muted) {
    await db.run(
      'INSERT INTO room_mutes (room_id, user_id, muted_by, created_at) VALUES (?, ?, ?, ?) ON CONFLICT (room_id, user_id) DO NOTHING',
      [roomId, input.userId, actor.id, nowMs()],
    );
  } else {
    await db.run('DELETE FROM room_mutes WHERE room_id = ? AND user_id = ?', [roomId, input.userId]);
  }
  emitUser(input.userId, 'admin:warning', {
    message: input.muted ? 'Bạn đã bị tắt chat trong phòng' : 'Bạn đã được mở chat trở lại',
    roomId,
    at: iso(nowMs()),
  });
  enqueueRoomPriority(roomId, 'moderation:mute', {
    roomId,
    userId: input.userId,
    muted: input.muted,
    by: actor.id,
  });
  return { ok: true };
}

/// Admin/DJ-only: turn the "X joined" announcements on or off for one room.
/// Ordinary viewers cannot change it; the socket layer simply stops emitting
/// `room:viewer_join` and the join chat line when it is off.
export async function setRoomJoinNotice(
  db: Db,
  user: UserRow,
  roomId: string,
  enabled: boolean,
): Promise<{ ok: true; announceJoin: boolean }> {
  const row = await getRoomRowOrThrow(db, roomId);
  const isAdmin = user.role === 'superadmin' || user.role === 'admin';
  if (row.dj_id !== user.id && !isAdmin) {
    throw forbidden('Chỉ DJ hoặc quản trị viên mới đổi được thông báo tham gia');
  }
  await db.run('UPDATE rooms SET announce_join = ? WHERE id = ?', [enabled ? 1 : 0, roomId]);
  emitRoom(roomId, 'room:notice_setting', { roomId, announceJoin: enabled });
  return { ok: true, announceJoin: enabled };
}

// ---------------------------------------------------------------------------
// Hearts, viewers, chat history
// ---------------------------------------------------------------------------

export async function sendHearts(
  db: Db,
  user: UserRow,
  roomId: string,
  count: number,
): Promise<{ likeTotal: number; score: number }> {
  if (!Number.isInteger(count) || count < 1 || count > 50) throw badRequest('count phải là số nguyên từ 1 đến 50');
  const row = await getRoomRowOrThrow(db, roomId);
  // Hearts are free but they move the room's score and, through it, the
  // leaderboard. A room whose DJ is gone is off the air, so a heart from a ghost
  // viewer must not rank it.
  assertRoomOnAir(row, user.id);
  presence.touch(roomId, user.id);
  const result = await db.tx(async (tx) => {
    await tx.run('UPDATE rooms SET like_total = like_total + ?, score = like_total + gift_diamond_total + ? WHERE id = ?', [
      count,
      count,
      roomId,
    ]);
    const fresh = await tx.one<{ like_total: number; score: number }>(
      'SELECT like_total, score FROM rooms WHERE id = ?',
      [roomId],
    );
    return { likeTotal: Number(fresh?.like_total ?? 0), score: Number(fresh?.score ?? 0) };
  });
  emitRoom(roomId, 'heart:update', { roomId, likeTotal: result.likeTotal, score: result.score, byUserId: user.id });
  enqueueRoomHearts(roomId, count, result.likeTotal);
  scheduleLeaderboardBroadcast(db);
  return result;
}

/**
 * Room chat history endpoint.
 *
 * v3.4.0 — live-room chat is ephemeral, so this returns an **empty page** on
 * purpose. The route is kept (rather than removed) because:
 *  * old app builds still call it when opening a room, and a 404 would surface as
 *    an error toast on a screen that is working correctly;
 *  * the shape (`items` + `nextCursor`) is a stable contract.
 *
 * There is no by-design way to read a live room's chat after the fact. The only
 * gap-filling path is the `room:resync` socket event, which serves messages a
 * *currently present* client missed while its socket was down.
 */
export async function getMessages(
  db: Db,
  roomId: string,
  query: Record<string, unknown>,
  viewerId?: string | null,
): Promise<{ items: ChatMessageDto[]; nextCursor: string | null }> {
  const room = await getRoomRowOrThrow(db, roomId);
  if (viewerId) {
    const banned = await db.one('SELECT 1 AS x FROM role_bans WHERE room_id = ? AND user_id = ?', [roomId, viewerId]);
    if (banned) throw forbidden('Bạn đã bị chặn khỏi phòng này');
  }
  if (room.status === 'live') {
    return { items: [], nextCursor: null };
  }
  // A room that already ended may still expose its persisted history from before
  // v3.4.0 — those rows are a record of a finished session, not live chat.
  return listRoomMessages(db, roomId, query);
}

export async function getViewers(
  db: Db,
  roomId: string,
  viewerId: string,
): Promise<{ items: UserPublicDto[]; count: number }> {
  await getRoomRowOrThrow(db, roomId);
  const ids = presence.userIds(roomId);
  if (ids.length === 0) return { items: [], count: 0 };
  const byId = await loadUserPublics(db, ids, viewerId);
  const out: UserPublicDto[] = [];
  for (const id of ids) {
    const user = byId.get(id);
    if (user) out.push(user);
  }
  return { items: out, count: ids.length };
}

// ---------------------------------------------------------------------------
// Lists & leaderboard
// ---------------------------------------------------------------------------

function normalizeTopicSlug(raw: string): string {
  return raw
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd')
    .replace(/Đ/g, 'd')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '');
}

function matchesTopicFilter(row: RoomRow, topicLower: string, topicSlug: string): boolean {
  const rowTopic = (row.topic ?? '').trim();
  if (rowTopic.toLowerCase() === topicLower) return true;
  if (topicSlug && normalizeTopicSlug(rowTopic) === topicSlug) return true;
  try {
    const tags = JSON.parse(row.tags || '[]') as unknown;
    if (Array.isArray(tags)) {
      for (const t of tags) {
        if (typeof t !== 'string') continue;
        if (t.trim().toLowerCase() === topicLower) return true;
        if (topicSlug && normalizeTopicSlug(t) === topicSlug) return true;
      }
    }
  } catch {
    // ignore invalid json tags
  }
  return false;
}

export async function listRooms(
  db: Db,
  query: Record<string, unknown>,
  viewerId?: string | null,
): Promise<{ items: RoomDto[]; nextCursor: string | null }> {
  const { limit, cursor: rawCursor } = parsePageQuery(query);
  const cursor = decodeCursor(rawCursor);
  const sortRaw = typeof query.sort === 'string' ? query.sort.trim().toLowerCase() : 'popular';
  const sort: 'popular' | 'new' | 'listeners' =
    sortRaw === 'new' ? 'new' : sortRaw === 'listeners' ? 'listeners' : 'popular';

  // Hide orphan rooms and ghost rooms whose DJ stopped proving presence > 2 min ago.
  const heartbeatCutoff = nowMs() - DJ_OFFLINE_AFTER_MS;
  const conditions: string[] = [
    "status = 'live'",
    'dj_id IN (SELECT id FROM users WHERE deleted_at IS NULL)',
    'dj_heartbeat_at IS NOT NULL',
    'dj_heartbeat_at >= ?',
  ];
  const params: Array<string | number> = [heartbeatCutoff];
  const q = typeof query.q === 'string' ? query.q.trim() : '';
  if (q) {
    conditions.push('(LOWER(title) LIKE ? OR LOWER(topic) LIKE ?)');
    params.push(`%${q.toLowerCase()}%`, `%${q.toLowerCase()}%`);
  }
  const rawTopic = typeof query.topic === 'string' ? query.topic.trim() : '';
  const topicLower = rawTopic.toLowerCase();
  const topicSlug = normalizeTopicSlug(rawTopic);
  const hasTopicFilter = Boolean(rawTopic) && topicLower !== 'all' && topicSlug !== 'all' && topicSlug !== 'tat-ca';

  // Fast SQL path when no JS topic normalization and no in-memory listener sort is required.
  if (!hasTopicFilter && sort === 'popular') {
    if (cursor) {
      conditions.push('(score < ? OR (score = ? AND id < ?))');
      params.push(cursor.k, cursor.k, cursor.id);
    }
    const rows = await db.all<RoomRow>(
      `SELECT * FROM rooms WHERE ${conditions.join(' AND ')} ORDER BY score DESC, id DESC LIMIT ?`,
      [...params, limit + 1],
    );
    const { items: pageRows, nextCursor } = paginateScore(rows, limit);
    return { items: await loadRoomDtos(db, pageRows, viewerId), nextCursor };
  }

  if (!hasTopicFilter && sort === 'new') {
    if (cursor) {
      conditions.push('(started_at < ? OR (started_at = ? AND id < ?))');
      params.push(cursor.k, cursor.k, cursor.id);
    }
    const rows = await db.all<RoomRow>(
      `SELECT * FROM rooms WHERE ${conditions.join(' AND ')} ORDER BY started_at DESC, id DESC LIMIT ?`,
      [...params, limit + 1],
    );
    const hasMore = rows.length > limit;
    const pageRows = hasMore ? rows.slice(0, limit) : rows;
    const last = pageRows[pageRows.length - 1];
    const nextCursor = hasMore && last ? encodeCursor({ k: Number(last.started_at), id: last.id }) : null;
    return { items: await loadRoomDtos(db, pageRows, viewerId), nextCursor };
  }

  // Normalized topic filter and/or in-memory listener count sort.
  const allRows = await db.all<RoomRow>(
    `SELECT * FROM rooms WHERE ${conditions.join(' AND ')} ORDER BY score DESC, started_at DESC, id DESC LIMIT 500`,
    params,
  );
  let filtered = hasTopicFilter
    ? allRows.filter((row) => matchesTopicFilter(row, topicLower, topicSlug))
    : allRows;

  if (sort === 'new') {
    filtered.sort((a, b) => Number(b.started_at) - Number(a.started_at) || (b.id < a.id ? -1 : b.id > a.id ? 1 : 0));
    if (cursor) {
      filtered = filtered.filter(
        (r) => Number(r.started_at) < cursor.k || (Number(r.started_at) === cursor.k && r.id < cursor.id),
      );
    }
    const hasMore = filtered.length > limit;
    const pageRows = hasMore ? filtered.slice(0, limit) : filtered;
    const last = pageRows[pageRows.length - 1];
    const nextCursor = hasMore && last ? encodeCursor({ k: Number(last.started_at), id: last.id }) : null;
    return { items: await loadRoomDtos(db, pageRows, viewerId), nextCursor };
  }

  if (sort === 'listeners') {
    const counts = presence.counts(filtered.map((r) => r.id));
    filtered.sort((a, b) => {
      const ca = counts.get(a.id) ?? 0;
      const cb = counts.get(b.id) ?? 0;
      if (cb !== ca) return cb - ca;
      const sa = Number(a.score);
      const sb = Number(b.score);
      if (sb !== sa) return sb - sa;
      return b.id < a.id ? -1 : b.id > a.id ? 1 : 0;
    });
    if (cursor) {
      filtered = filtered.filter((r) => {
        const c = counts.get(r.id) ?? 0;
        return c < cursor.k || (c === cursor.k && r.id < cursor.id);
      });
    }
    const hasMore = filtered.length > limit;
    const pageRows = hasMore ? filtered.slice(0, limit) : filtered;
    const last = pageRows[pageRows.length - 1];
    const nextCursor = hasMore && last ? encodeCursor({ k: counts.get(last.id) ?? 0, id: last.id }) : null;
    return { items: await loadRoomDtos(db, pageRows, viewerId), nextCursor };
  }

  // sort === 'popular' with topic filter
  if (cursor) {
    filtered = filtered.filter(
      (r) => Number(r.score) < cursor.k || (Number(r.score) === cursor.k && r.id < cursor.id),
    );
  }
  const { items: pageRows, nextCursor } = paginateScore(filtered, limit);
  return { items: await loadRoomDtos(db, pageRows, viewerId), nextCursor };
}

export async function leaderboard(
  db: Db,
  query: Record<string, unknown>,
): Promise<{ items: LeaderboardItem[] }> {
  const periodRaw = typeof query.period === 'string' ? query.period : 'live';
  const period = ['live', 'daily', 'weekly'].includes(periodRaw) ? periodRaw : 'live';
  const limitRaw = Number(typeof query.limit === 'string' ? query.limit : 20);
  const limit = Number.isFinite(limitRaw) ? Math.min(50, Math.max(1, Math.floor(limitRaw))) : 20;
  const now = nowMs();
  const where: string[] = [];
  const params: Array<number | string> = [];
  if (period === 'daily') {
    where.push('started_at >= ?');
    params.push(now - DAY_MS);
  } else if (period === 'weekly') {
    where.push('started_at >= ?');
    params.push(now - 7 * DAY_MS);
  } else {
    // Same ghost filter as `listRooms` — the "live" board must not rank a room
    // whose DJ stopped proving presence, or the board and the lobby disagree
    // about what is on air. Daily/weekly are historical lists and stay unfiltered.
    where.push("status = 'live'");
    where.push('dj_heartbeat_at IS NOT NULL');
    where.push('dj_heartbeat_at >= ?');
    params.push(now - DJ_OFFLINE_AFTER_MS);
  }
  const rows = await db.all<RoomRow>(
    `SELECT * FROM rooms WHERE ${where.join(' AND ')} ORDER BY score DESC, started_at DESC LIMIT ?`,
    [...params, limit],
  );
  const rooms = await loadRoomDtos(db, rows);
  return {
    items: rooms.map((room, index) => ({
      rank: index + 1,
      room,
      score: room.score,
      likeTotal: room.likeTotal,
      giftDiamondTotal: room.giftDiamondTotal,
    })),
  };
}

/** Admin live-room rail (ghost viewers never counted, same projection). */
export async function adminLiveRooms(db: Db): Promise<{ items: RoomDto[] }> {
  const rows = await db.all<RoomRow>(
    `SELECT * FROM rooms
      WHERE status = 'live'
        AND dj_heartbeat_at IS NOT NULL
        AND dj_heartbeat_at >= ?
      ORDER BY started_at DESC`,
    [nowMs() - DJ_OFFLINE_AFTER_MS],
  );
  return { items: await loadRoomDtos(db, rows) };
}

export async function adminRoomStats(db: Db): Promise<{ liveRooms: number; listeners: number }> {
  const cutoff = nowMs() - DJ_OFFLINE_AFTER_MS;
  const row = await db.one<{ c: number }>(
    `SELECT COUNT(*) AS c FROM rooms
      WHERE status = 'live' AND dj_heartbeat_at IS NOT NULL AND dj_heartbeat_at >= ?`,
    [cutoff],
  );
  const liveRooms = Number(row?.c ?? 0);
  // Listeners = visible presence in live rooms only.
  const liveRoomIds = await db.all<{ id: string }>(
    `SELECT id FROM rooms
      WHERE status = 'live' AND dj_heartbeat_at IS NOT NULL AND dj_heartbeat_at >= ?`,
    [cutoff],
  );
  let listeners = 0;
  for (const room of liveRoomIds) listeners += presence.count(room.id);
  return { liveRooms, listeners };
}

/**
 * DJ-only live room 2:3 cover photo & display scale (`0.65..1.0`) update.
 * Enforces `assertRoomDJ` ownership (anti-IDOR) and `isSafeMediaUrlString` SSRF guard.
 */
export async function updateRoomCover(
  db: Db,
  user: UserRow,
  roomId: string,
  input: { coverUrl?: string | null; coverScale?: number | null },
  cfg?: Config,
): Promise<{ room: RoomDto }> {
  const row = await assertRoomDJ(db, roomId, user);
  assertRoomLive(row);

  const updates: string[] = [];
  const params: Array<string | number | null> = [];

  if (input.coverUrl !== undefined) {
    const cleanUrl = input.coverUrl ? String(input.coverUrl).trim().slice(0, 500) || null : null;
    if (cleanUrl && !isSafeMediaUrlString(cleanUrl, { ownOrigin: cfg?.publicBaseUrl })) {
      throw badRequest('Đường dẫn ảnh bìa phòng không hợp lệ');
    }
    updates.push('cover_url = ?');
    params.push(cleanUrl);
  }
  if (input.coverScale !== undefined) {
    const clamped =
      input.coverScale !== null && Number.isFinite(Number(input.coverScale))
        ? Math.min(1, Math.max(0.65, Number(input.coverScale)))
        : 1;
    updates.push('cover_scale = ?');
    params.push(clamped);
  }
  if (updates.length === 0) {
    throw badRequest('Cần truyền coverUrl hoặc coverScale');
  }
  params.push(roomId);
  await db.run(`UPDATE rooms SET ${updates.join(', ')} WHERE id = ?`, params);

  const fresh = await getRoomRowOrThrow(db, roomId);
  const room = await loadRoomDto(db, fresh, user.id);
  emitRoom(roomId, 'room:cover_updated', {
    roomId,
    coverUrl: room.coverUrl,
    coverScale: room.coverScale ?? 1,
  });
  emitRoom(roomId, 'room:update', { room });
  return { room };
}
