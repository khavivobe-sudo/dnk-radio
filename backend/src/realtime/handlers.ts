/**
 * Socket.IO event handlers (contract §3). Handshake auth: `{ token: accessToken }`.
 * Ghost-mode rule: ghost admins never cause `room:viewer_join`, never increment
 * the listener count, never appear in viewer lists and never create join messages.
 */
import type { Server, Socket } from 'socket.io';
import type { Config } from '../config.ts';
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { isApiError } from '../lib/errors.ts';
import { logger } from '../lib/logger.ts';
import { RateLimiter } from '../lib/rateLimit.ts';
import { findRoom, flag, loadRoomDto, loadUserPrivate, loadUserRows, type ChatMessageDto, type UserRow } from '../lib/shapes.ts';
import { isAdmin, isGhostUser } from '../lib/roles.ts';
import { loadUserForToken } from '../middleware/auth.ts';
import { extractVerifiedEdgeClientIp } from '../middleware/edgeOriginGuard.ts';
import { cancelSeatDisconnectGrace, presence, scheduleSeatDisconnectGrace } from './presence.ts';
import { updateLiveKitParticipantPermission } from '../services/livekit.ts';
import { registerAudioLevelHandler } from './audioLevel.ts';
import { sanitiseRequestId, trackSocketConnection } from '../middleware/observability.ts';
import { uuid } from '../lib/ids.ts';
import {
  clearHttpUserPresence,
  detectClientPlatform,
  isUserOnline,
  markUserOffline,
  markUserOnline,
  noteLastSeenDbWritten,
  presenceChannel,
  touchSocketActivity,
} from './userPresence.ts';
import {
  ADMINS_CHANNEL,
  clearAllRoomBatchers,
  emitBroadcast,
  emitRoom,
  emitRoomExcept,
  emitUser,
  enqueueRoomChat,
  enqueueRoomPriority,
  enqueueRoomReaction,
  roomChannel,
  teamChannel,
  userChannel,
} from './broadcast.ts';
import {
  announcePresenceJoin,
  assertRoomOnAir,
  backdateDjHeartbeatOnGone,
  emitRtcPeers,
  emitSeatUpdate,
  getRoomRowOrThrow,
  isRoomManager,
  leaveRoom,
  refreshPresentDjHeartbeats,
  sendHearts,
  touchDjHeartbeat,
} from '../services/rooms.ts';
import { assertDecree147ForCoreUgc } from '../services/v6SuperApp.ts';
import { registerJob } from '../jobs/scheduler.ts';
import { sweepStaleSeats } from '../jobs/roomReaper.ts';
import { createMessage, recentMessages } from '../services/chat.ts';
import { forgetRoomMember } from '../services/giftPipeline/validation.ts';
import {
  clearEphemeralRoom,
  createEphemeralMessage,
  ephemeralDto,
  ephemeralSince,
  pushEphemeral,
  type EphemeralAuthor,
  type EphemeralGiftDef,
} from '../services/liveChat.ts';
import { createReport, REPORT_REASONS } from '../services/reports.ts';
import { buildPresenceSummary } from '../services/presence.ts';
import { canSendRoomMessage, onlineStatusVisible, privacyMap } from '../services/privacy.ts';
import { isChatLocked } from '../services/moderation.ts';
import { clearRoomMusicOnDjGone, currentRoomMusic, type RoomMusicState } from '../services/roomMusic.ts';
import { scanScheduleReminders } from '../services/schedule.ts';
import { clearDmActive, markDmActive, setDmTyping } from '../services/dm.ts';
import { listActiveGlobalBroadcasts } from '../services/liveAnnouncements.ts';

interface SocketUser extends UserRow {}

// --- real presence ticker (additive): `presence:update` every N ms ---------
let presenceTicker: NodeJS.Timeout | null = null;
let scheduleTicker: NodeJS.Timeout | null = null;

/** Stop the presence ticker (runtime shutdown / test cleanup). */
export function stopRealtimeTickers(): void {
  if (presenceTicker) {
    clearInterval(presenceTicker);
    presenceTicker = null;
  }
  if (scheduleTicker) {
    clearInterval(scheduleTicker);
    scheduleTicker = null;
  }
  clearAllRoomBatchers();
}

function startPresenceTicker(io: Server, db: Db, config: Config): void {
  if (presenceTicker) return;
  const intervalMs = Math.max(250, config.presenceUpdateIntervalMs);
  presenceTicker = setInterval(() => {
    void (async () => {
      try {
        // Only while at least one client is connected.
        if (io.sockets.sockets.size === 0) return;
        const summary = await buildPresenceSummary(db);
        emitBroadcast('presence:update', summary);
        // Piggyback on the ticker: a DJ who is merely present (quiet show, no
        // renegotiation) must keep their room alive. Without this their room
        // crossed the two-minute window and vanished mid-session.
        await refreshPresentDjHeartbeats(db);
      } catch (err) {
        logger.warn('presence_update_failed', { error: (err as Error).message });
      }
    })();
  }, intervalMs);
  presenceTicker.unref?.();
}

/** 15-minute schedule reminder scan (additive). */
function startScheduleTicker(db: Db, config: Config): void {
  if (scheduleTicker) return;
  scheduleTicker = setInterval(() => {
    void scanScheduleReminders(db).catch((err) => {
      logger.warn('schedule_reminder_scan_failed', { error: (err as Error).message });
    });
  }, Math.max(250, config.scheduleTickerIntervalMs));
  scheduleTicker.unref?.();
}

function fail(socket: Socket, code: string, message: string, details?: unknown): void {
  // v3.9.0: socket errors carry the same correlation id the client sees on REST
  // responses, so a failed action can be traced to a log line. The id is stamped
  // on the socket at connection time (see the connection handler).
  const correlationId = (socket.data as { requestId?: string }).requestId ?? null;
  socket.emit('error', {
    code,
    message,
    ...(details !== undefined ? { details } : {}),
    requestId: correlationId,
  });
}

function toErrorPayload(err: unknown): { code: string; message: string; details?: unknown } {
  if (isApiError(err) && err.status < 500) {
    return {
      code: err.code !== 'INTERNAL' ? err.code : 'INTERNAL',
      message: err.message,
      ...(err.details !== undefined ? { details: err.details } : {}),
    };
  }
  logger.error('socket_handler_internal_error', {
    error: err instanceof Error ? err.message : String(err),
  });
  return {
    code: 'INTERNAL',
    message: 'Lỗi hệ thống, vui lòng thử lại sau',
  };
}

function asString(value: unknown): string | null {
  return typeof value === 'string' && value.length > 0 ? value : null;
}

export function registerRealtimeHandlers(io: Server, deps: { db: Db; config: Config }): void {
  const { db } = deps;
  startPresenceTicker(io, db, deps.config);
  startScheduleTicker(db, deps.config);
  registerJob({
    name: 'seat_reaper',
    intervalMs: 15_000,
    timeoutMs: 10_000,
    run: async () => {
      await sweepStaleSeats(db);
    },
  });

  // ---- chat flood guard (v3.6 perf) ---------------------------------------
  // `chat:send` had no limit at all: a client could emit thousands of messages
  // per second and every one of them fanned out to every viewer in the room, so
  // a single abusive socket could saturate the egress of a 1 000-seat room. The
  // limit is keyed per user id (not per socket) so reconnecting does not reset
  // the budget.
  //
  // 20 messages / 10 s = 2/s sustained, which is well above a human typing fast
  // and far below a flood. `chatRateLimiter` is shared across sockets by design.
  const chatRateLimiter = new RateLimiter(Math.max(5, deps.config.rateLimitChatRpm), 60_000);
  const chatBurstLimiter = new RateLimiter(20, 10_000);
  const heartBurstLimiter = new RateLimiter(30, 10_000);
  const seatSyncLimiter = new RateLimiter(15, 10_000);
  const rtcSignalLimiter = new RateLimiter(120, 10_000);
  const dmTypingLimiter = new RateLimiter(20, 10_000);
  const roomJoinLimiter = new RateLimiter(25, 10_000);
  const roomResyncLimiter = new RateLimiter(15, 10_000);
  const roomPingLimiter = new RateLimiter(30, 10_000);
  const rtcAnnounceLimiter = new RateLimiter(25, 10_000);
  const reportSocketLimiter = new RateLimiter(5, 60_000);
  const presenceWatchLimiter = new RateLimiter(20, 10_000);
  const appPingLimiter = new RateLimiter(60, 10_000);

  // --- handshake authentication ---
  io.use(async (socket, next) => {
    try {
      const auth = (socket.handshake.auth ?? {}) as { token?: string };
      const headerToken =
        typeof socket.handshake.headers.authorization === 'string' &&
        socket.handshake.headers.authorization.startsWith('Bearer ')
          ? socket.handshake.headers.authorization.slice(7)
          : null;
      const token = asString(auth.token) ?? headerToken;
      if (!token) {
        next(new Error('UNAUTHORIZED'));
        return;
      }
      const { user, claims } = await loadUserForToken(db, token);
      socket.data.user = user;
      socket.data.sessionId = claims.sid ?? null;
      socket.data.jti = claims.jti ?? null;
      socket.data.rooms = new Set<string>();
      next();
    } catch (err) {
      logger.warn('socket_auth_failed', { error: (err as Error).message });
      next(new Error('UNAUTHORIZED'));
    }
  });

  io.on('connection', (socket) => {
    const user = socket.data.user as SocketUser;
    // v3.9.0 observability: one gauge increment per socket, decremented in the
    // disconnect handler. Cheap (a single Map update) and it is what makes the
    // `dnk_ws_connections` gauge meaningful during a deploy.
    trackSocketConnection(1);
    // Correlation id for this connection: a client may send one in the handshake
    // auth payload (the app reuses its REST `X-Request-Id`), otherwise we mint
    // one. It is stamped into `socket.data` so `fail()` can echo it.
    const handshakeId = (socket.handshake.auth as { requestId?: unknown } | undefined)?.requestId;
    (socket.data as { requestId?: string }).requestId =
      sanitiseRequestId(handshakeId) ?? uuid();
    const clientPlatform = detectClientPlatform({
      explicitPlatform: (socket.handshake.auth as { clientPlatform?: unknown; platform?: unknown } | undefined)?.clientPlatform
        ?? (socket.handshake.auth as { platform?: unknown } | undefined)?.platform,
      headerPlatform: socket.handshake.headers['x-client-platform'],
      userAgent: socket.handshake.headers['user-agent'],
      origin: socket.handshake.headers.origin,
    });
    (socket.data as { clientPlatform?: string }).clientPlatform = clientPlatform;
    const verifiedEdgeIp = extractVerifiedEdgeClientIp(socket.handshake.headers, deps.config.edgeOriginSecret);
    let socketClientIp = verifiedEdgeIp;
    if (!socketClientIp && deps.config.trustProxy && typeof socket.handshake.headers['x-forwarded-for'] === 'string') {
      const parts = socket.handshake.headers['x-forwarded-for']
        .split(',')
        .map((p) => p.trim())
        .filter(Boolean);
      if (parts.length > 0) socketClientIp = parts[parts.length - 1] ?? null;
    }
    if (!socketClientIp) {
      socketClientIp = socket.handshake.address ?? null;
    }
    (socket.data as { clientIp?: string | null }).clientIp = socketClientIp;
    socket.join(userChannel(user.id));
    if (isAdmin(user)) socket.join(ADMINS_CHANNEL);
    const firstConnection = markUserOnline(user.id, socket.id, {
      platform: clientPlatform,
      isGhost: isGhostUser(user),
      ip: socketClientIp,
    });
    const connectAt = nowMs();
    noteLastSeenDbWritten(user.id, connectAt);
    void db.run('UPDATE users SET last_seen_at = ? WHERE id = ?', [connectAt, user.id]).catch(() => undefined);
    if (firstConnection && !isGhostUser(user)) {
      io.to(presenceChannel(user.id)).emit('user:presence', {
        userId: user.id,
        online: true,
        lastSeenAt: connectAt,
        serverTimeMs: connectAt,
      });
    }

    void (async () => {
      try {
        const privateUser = await loadUserPrivate(db, user.id);
        socket.emit('session:ready', {
          user: privateUser,
          serverTimeMs: nowMs(),
          ghostMode: isGhostUser(user),
          activeGlobalBroadcasts: listActiveGlobalBroadcasts(),
        });
      } catch (err) {
        fail(socket, 'INTERNAL', toErrorPayload(err).message);
      }
    })();

    // Fresh presence snapshot immediately on connect (then every ~10 s via ticker).
    void buildPresenceSummary(db)
      .then((summary) => socket.emit('presence:update', summary))
      .catch(() => undefined);

    const joinedRooms = (): Set<string> => (socket.data.rooms as Set<string>) ?? new Set<string>();
    const pendingJoins = new Map<string, Promise<void>>();
    async function awaitPendingJoin(roomId: string): Promise<void> {
      const pending = pendingJoins.get(roomId);
      if (pending) {
        try {
          await pending;
        } catch {
          // Join already reported its own error.
        }
      }
    }

    /**
     * Sends the room snapshot for the person who just joined.
     *
     * v3.4.0 — live chat is **ephemeral**, so `messages` is intentionally empty:
     *  * someone who walks in must not see what was said before they arrived
     *    ("ai vô sau thì thấy những thứ diễn ra từ sau đó");
     *  * someone who leaves and comes back starts from a clean chat.
     *
     * The join line for this user is *not* included either — `announcePresenceJoin`
     * already broadcasts it to the room, and re-sending it in the snapshot made
     * the joiner see a stale line above an otherwise empty chat.
     *
     * `messageCursorMs` tells the client the server time at which its view of the
     * room begins, so a reconnect can ask for `room:resync` and receive only what
     * it genuinely missed (see the `room:resync` handler).
     *
     * v3.5.0 — `music` carries the room's background track (or `null`). It is the
     * only way someone who walks in mid-song learns what is playing and where:
     * the track row holds the `startedAtMs` anchor, so the client just seeks to
     * `(now - startedAtMs + positionMs)` and is immediately in sync with the DJ.
     * A failure to read it must not break the snapshot — music is an extra.
     */
    async function emitSnapshot(roomId: string): Promise<void> {
      const row = await getRoomRowOrThrow(db, roomId);
      const room = await loadRoomDto(db, row, user.id);
      let music: RoomMusicState | null = null;
      try {
        music = await currentRoomMusic(db, roomId);
      } catch (err) {
        logger.warn('room_music_snapshot_failed', { roomId, error: (err as Error).message });
      }
      const seatVersion = Number((row as typeof row & { seat_version?: number | null }).seat_version ?? 1);
      socket.emit('room:snapshot', {
        room,
        seatVersion,
        messages: [] as ChatMessageDto[],
        serverTimeMs: nowMs(),
        messageCursorMs: nowMs(),
        ephemeralChat: true,
        music,
        activeGlobalBroadcasts: listActiveGlobalBroadcasts(),
      });
    }

    /** Author payload for an ephemeral message, built from a UserRow with VIP metadata preserved. */
    function authorOf(userRow: UserRow): EphemeralAuthor {
      return {
        id: userRow.id,
        username: userRow.username,
        displayName: userRow.display_name ?? userRow.username,
        avatarUrl: userRow.avatar_url ?? null,
      };
    }

    /** Enriches an ephemeral DTO's user field with vipTier/level/role for VIP chat rendering. */
    function enrichChatAuthor(dto: ChatMessageDto, authorRow: UserRow | null | undefined): ChatMessageDto {
      if (!dto.user || !authorRow) return dto;
      return {
        ...dto,
        user: {
          ...dto.user,
          vipTier: Number(authorRow.vip_tier ?? 0),
          level: Number(authorRow.level ?? 1),
          role: authorRow.role,
        } as ChatMessageDto['user'],
      };
    }

    socket.on('room:join', (payload: unknown) => {
      const roomId = asString((payload as { roomId?: unknown })?.roomId);
      const run = (async () => {
        try {
          if (!roomJoinLimiter.check(`u:${user.id}`).allowed) {
            fail(socket, 'RATE_LIMITED', 'Thao tác vào phòng quá nhanh, vui lòng chờ giây lát');
            return;
          }
          if (!roomId) {
            fail(socket, 'VALIDATION_ERROR', 'roomId là bắt buộc');
            return;
          }
          const room = await getRoomRowOrThrow(db, roomId);
          // Abandoned rooms are refused too: the row may still say `live` while
          // the DJ's app is gone, and a device holding a stale room id must not
          // be able to subscribe to it.
          assertRoomOnAir(room, user.id);
          const banned = await db.one('SELECT 1 AS x FROM role_bans WHERE room_id = ? AND user_id = ?', [roomId, user.id]);
          if (banned) {
            fail(socket, 'FORBIDDEN', 'Bạn đã bị chặn khỏi phòng này');
            return;
          }
          const announced = await announcePresenceJoin(db, room, user, { socketId: socket.id });
          socket.join(roomChannel(roomId));
          joinedRooms().add(roomId);
          await emitSnapshot(roomId);
          // Refresh the RTC mesh: a silent ghost listener receives the peer list
          // privately without broadcasting room-wide (avoids timing leaks and stops
          // active speakers from pruning the ghost listener's WebRTC connection).
          if (announced.ghost && !announced.hidden) {
            const ghostSeat = await db.one(
              "SELECT 1 AS x FROM seats WHERE room_id = ? AND user_id = ? AND state = 'occupied'",
              [roomId, user.id],
            );
            if (ghostSeat) {
              await emitRtcPeers(db, roomId);
            } else {
              await emitRtcPeers(db, roomId, { targetUserId: user.id });
            }
          } else {
            await emitRtcPeers(db, roomId);
          }
        } catch (err) {
          const payloadErr = toErrorPayload(err);
          fail(socket, payloadErr.code, payloadErr.message, payloadErr.details);
        }
      })();
      if (roomId) {
        pendingJoins.set(roomId, run);
        void run.finally(() => {
          if (pendingJoins.get(roomId) === run) pendingJoins.delete(roomId);
        });
      }
    });

    // v7.2: client keepalive ping while in a room so quiet connected users never time out.
    socket.on('room:ping', (payload: unknown) => {
      void (async () => {
        if (!roomPingLimiter.check(`u:${user.id}`).allowed) return;
        const roomId = asString((payload as { roomId?: unknown })?.roomId);
        if (!roomId) return;
        await awaitPendingJoin(roomId);
        if (!presence.isPresent(roomId, user.id)) return;
        presence.touch(roomId, user.id);
        await touchDjHeartbeat(db, roomId, user.id);
      })();
    });

    socket.on('room:leave', (payload: unknown) => {
      void (async () => {
        try {
          const roomId = asString((payload as { roomId?: unknown })?.roomId);
          if (!roomId) return;
          socket.leave(roomChannel(roomId));
          joinedRooms().delete(roomId);
          await leaveRoom(db, user, roomId);
          // v3.5.0 — "DJ mất kết nối → nhạc dừng". This is the *deliberate* exit
          // path: the DJ tapped back. The accidental one (socket drops) is
          // handled in `disconnect`, and only when the LAST socket for that user
          // closes — otherwise a phone switching Wi-Fi → 4G would silence the
          // room's music mid-song.
          await clearRoomMusicOnDjGone(db, roomId, user.id);
          // Ephemeral chat dies with the room: when nobody is left in it there is
          // no one to resync, and keeping the buffer would let a later session
          // inherit stale messages.
          if (presence.count(roomId) === 0) clearEphemeralRoom(roomId);
        } catch (err) {
          const payloadErr = toErrorPayload(err);
          fail(socket, payloadErr.code, payloadErr.message);
        }
      })();
    });

    /**
     * Reconnect fill-in for ephemeral chat (v3.4.0).
     *
     * The client sends the server time up to which it already has messages; the
     * server returns only what was said after that. This is the *only* way to
     * read buffered chat — there is deliberately no "history" endpoint, because
     * a person walking into the room must start empty.
     */
    socket.on('room:resync', (payload: unknown) => {
      void (async () => {
        try {
          if (!roomResyncLimiter.check(`u:${user.id}`).allowed) return;
          const data = payload as { roomId?: unknown; afterMs?: unknown };
          const roomId = asString(data?.roomId);
          if (!roomId) return;
          await awaitPendingJoin(roomId);
          if (!presence.isPresent(roomId, user.id)) return;
          const afterMs = Number(data?.afterMs);
          if (!Number.isFinite(afterMs)) return;
          const rows = ephemeralSince(roomId, afterMs);
          if (rows.length === 0) {
            socket.emit('room:resync', {
              roomId,
              messages: [] as ChatMessageDto[],
              serverTimeMs: nowMs(),
            });
            return;
          }
          // Resolve REAL message authors & gift receivers (never stamp the reconnecting
          // viewer onto other people's missed messages).
          const userIds = new Set<string>();
          const giftCodes = new Set<string>();
          for (const row of rows) {
            if (row.user_id) userIds.add(row.user_id);
            if (row.gift_receiver_id) userIds.add(row.gift_receiver_id);
            if (row.gift_code) giftCodes.add(row.gift_code);
          }
          const authorRows = await loadUserRows(db, [...userIds]);
          const giftDefs = new Map<string, EphemeralGiftDef>();
          if (giftCodes.size > 0) {
            const codes = [...giftCodes];
            const placeholders = codes.map(() => '?').join(',');
            const gRows = await db.all<{ code: string; name: string }>(
              `SELECT code, name FROM gifts WHERE code IN (${placeholders})`,
              codes,
            );
            for (const g of gRows) giftDefs.set(g.code, { code: g.code, name: g.name });
          }
          const messages = rows.map((row) => {
            const authorRow = row.user_id ? authorRows.get(row.user_id) ?? null : null;
            const receiverRow = row.gift_receiver_id ? authorRows.get(row.gift_receiver_id) ?? null : null;
            const base = ephemeralDto(
              row,
              authorRow ? authorOf(authorRow) : null,
              giftDefs,
              receiverRow ? authorOf(receiverRow) : null,
            );
            const enriched = enrichChatAuthor(base, authorRow);
            if (enriched.gift && receiverRow && !enriched.gift.receiver) {
              return {
                ...enriched,
                gift: {
                  ...enriched.gift,
                  receiver: authorOf(receiverRow),
                },
              };
            }
            return enriched;
          });
          socket.emit('room:resync', {
            roomId,
            messages,
            serverTimeMs: nowMs(),
          });
        } catch {
          // Resync is best-effort; a failure must never disconnect the socket.
        }
      })();
    });

    socket.on('chat:send', (payload: any, ack?: (response: unknown) => void) => {
      void (async () => {
        try {
          const roomId = asString(payload?.roomId);
          const type = payload?.type === 'image' ? 'image' : payload?.type === 'voice' ? 'voice' : 'text';
          const text = typeof payload?.text === 'string' ? payload.text : null;
          const imageUrl = typeof payload?.imageUrl === 'string' ? payload.imageUrl : null;
          const mediaUrl = typeof payload?.mediaUrl === 'string' ? payload.mediaUrl : null;
          const rawDuration = payload?.durationMs;
          const durationMs =
            rawDuration === undefined || rawDuration === null || rawDuration === '' ? undefined : Number(rawDuration);
          const clientMsgId = typeof payload?.clientMsgId === 'string' ? payload.clientMsgId.slice(0, 100) : null;
          if (!roomId) {
            fail(socket, 'VALIDATION_ERROR', 'roomId là bắt buộc');
            if (typeof ack === 'function') ack({ error: { code: 'VALIDATION_ERROR', message: 'roomId là bắt buộc' } });
            return;
          }
          // ---- flood guard: per user, both a sustained and a burst budget ----
          const burst = chatBurstLimiter.check(`u:${user.id}`);
          if (!burst.allowed) {
            fail(socket, 'RATE_LIMITED', 'Bạn gửi tin nhắn quá nhanh, chờ một chút nhé');
            if (typeof ack === 'function') {
              ack({
                error: { code: 'RATE_LIMITED', message: 'Bạn gửi tin nhắn quá nhanh, chờ một chút nhé' },
                retryAfterSec: burst.retryAfterSec,
              });
            }
            return;
          }
          const sustained = chatRateLimiter.check(`u:${user.id}`);
          if (!sustained.allowed) {
            fail(socket, 'RATE_LIMITED', 'Bạn đã gửi quá nhiều tin nhắn trong phút này');
            if (typeof ack === 'function') {
              ack({
                error: { code: 'RATE_LIMITED', message: 'Bạn đã gửi quá nhiều tin nhắn trong phút này' },
                retryAfterSec: sustained.retryAfterSec,
              });
            }
            return;
          }
          const room = await getRoomRowOrThrow(db, roomId);
          assertRoomOnAir(room, user.id);
          const banned = await db.one('SELECT 1 AS x FROM role_bans WHERE room_id = ? AND user_id = ?', [roomId, user.id]);
          if (banned) {
            fail(socket, 'FORBIDDEN', 'Bạn đã bị chặn khỏi phòng này');
            if (typeof ack === 'function') ack({ error: { code: 'FORBIDDEN', message: 'Bạn đã bị chặn khỏi phòng này' } });
            return;
          }
          await assertDecree147ForCoreUgc(db, user.id, deps.config);
          if (
            (await isChatLocked(db, roomId)) &&
            user.id !== room.dj_id &&
            !isAdmin(user) &&
            !(await isRoomManager(db, roomId, user.id))
          ) {
            fail(socket, 'CHAT_LOCKED', 'DJ đã tạm khoá trò chuyện trong phòng');
            if (typeof ack === 'function') {
              ack({ error: { code: 'CHAT_LOCKED', message: 'DJ đã tạm khoá trò chuyện trong phòng' } });
            }
            return;
          }
          const muted = await db.one('SELECT 1 AS x FROM room_mutes WHERE room_id = ? AND user_id = ?', [roomId, user.id]);
          if (muted) {
            fail(socket, 'FORBIDDEN', 'Bạn đã bị tắt tiếng trong phòng này');
            if (typeof ack === 'function') ack({ error: { code: 'FORBIDDEN', message: 'Bạn đã bị tắt tiếng trong phòng này' } });
            return;
          }
          if (!(await canSendRoomMessage(db, user, (room as typeof room & { room_dj_id?: string }).room_dj_id ?? room.dj_id))) {
            fail(socket, 'FORBIDDEN', 'Người dẫn phòng đã giới hạn người được nhắn tin');
            if (typeof ack === 'function') {
              ack({ error: { code: 'FORBIDDEN', message: 'Người dẫn phòng đã giới hạn người được nhắn tin' } });
            }
            return;
          }
          if (!presence.isPresent(roomId, user.id)) {
            await announcePresenceJoin(db, room, user, { socketId: socket.id });
            socket.join(roomChannel(roomId));
            joinedRooms().add(roomId);
          } else {
            presence.touch(roomId, user.id);
          }
          // v3.4.0 — ephemeral chat: validate + broadcast, never persist.
          // The row is kept in a small per-room ring buffer so a client that
          // lost signal for a moment can `room:resync` the gap, but no join
          // snapshot ever replays it and nothing reaches the database.
          const row = createEphemeralMessage({
            roomId,
            userId: user.id,
            type,
            text,
            imageUrl,
            mediaUrl,
            durationMs,
            clientMsgId,
          });
          pushEphemeral(roomId, row);
          const giftDefs = new Map<string, EphemeralGiftDef>();
          if (row.gift_code) {
            const giftRow = await db.one<{ code: string; name: string }>(
              'SELECT code, name FROM gifts WHERE code = ?',
              [row.gift_code],
            );
            if (giftRow) giftDefs.set(giftRow.code, { code: giftRow.code, name: giftRow.name });
          }
          const message: ChatMessageDto = enrichChatAuthor(
            ephemeralDto(row, authorOf(user), giftDefs, null),
            user,
          );
          const userVipTier = Number(user.vip_tier ?? 0);
          const { accepted } = enqueueRoomChat(roomId, {
            id: message.id,
            userId: user.id,
            displayName: user.display_name || user.username,
            kind: type === 'image' ? 'image_webp' : type,
            text: message.text ?? '',
            imageUrl: message.imageUrl ?? null,
            crownTier: Math.max(Number((user as UserRow & { crown_tier?: number }).crown_tier ?? 0), userVipTier),
            vipTier: userVipTier,
            teamBadge: null,
            isHostOrSpeaker: user.id === room.dj_id,
            ts: Number(row.created_at),
          });
          // Individual `chat:message` stays emitted for backward-compat / immediate delivery
          // within the Lane-1 20-line/250ms budget; mobile dedupes `room:batch` by `message.id`.
          if (accepted) {
            emitRoom(roomId, 'chat:message', { message });
          }
          if (typeof ack === 'function') ack({ clientMsgId, message });
          else socket.emit('chat:ack', { clientMsgId, message });
        } catch (err) {
          const payloadErr = toErrorPayload(err);
          fail(socket, payloadErr.code, payloadErr.message, payloadErr.details);
          if (typeof ack === 'function') ack({ error: payloadErr });
        }
      })();
    });

    socket.on('heart:send', (payload: any) => {
      void (async () => {
        try {
          const roomId = asString(payload?.roomId);
          const count = Number(payload?.count ?? 1);
          if (!roomId) {
            fail(socket, 'VALIDATION_ERROR', 'roomId là bắt buộc');
            return;
          }
          const heartRate = heartBurstLimiter.check(`u:${user.id}`);
          if (!heartRate.allowed) {
            fail(socket, 'RATE_LIMITED', 'Bạn thả tim quá nhanh, chờ một chút nhé');
            return;
          }
          const banned = await db.one('SELECT 1 AS x FROM role_bans WHERE room_id = ? AND user_id = ?', [roomId, user.id]);
          if (banned) {
            fail(socket, 'FORBIDDEN', 'Bạn đã bị chặn khỏi phòng này');
            return;
          }
          presence.touch(roomId, user.id);
          await sendHearts(db, user, roomId, Number.isFinite(count) ? Math.floor(count) : 1);
          if (typeof payload?.ack === 'function') payload.ack({ ok: true });
        } catch (err) {
          const payloadErr = toErrorPayload(err);
          fail(socket, payloadErr.code, payloadErr.message, payloadErr.details);
        }
      })();
    });

    // ---- floating reactions (v3.9.0) ---------------------------------------
    //
    // Client taps an emoji in the live room; every other client paints it
    // floating upward. Ephemeral by design: no DB write, no history, so the cost
    // is a single room broadcast. Rate-limited per socket (not per IP) because a
    // room legitimately shares one IP behind CGNAT.
    socket.on('room:reaction', (payload: any) => {
      const roomId = asString(payload?.roomId);
      if (!roomId) return;
      const rawEmoji = asString(payload?.emoji) ?? '';
      const emoji = rawEmoji
        .replace(/<[^>]*>/g, '')
        .replace(/[\u0000-\u001F\u007F\u200E\u200F\u202A-\u202E\u2066-\u2069<>]/g, '')
        .trim();
      if (emoji.length === 0 || emoji.length > 8) return;

      // Per-socket token bucket: burst 8, refill 4/s. A user can spam a burst
      // (that is the fun of it) but cannot sustain a flood.
      const nowMs = Date.now();
      const bucket = (socket.data.reactionBucket ??= { tokens: 8, at: nowMs });
      const elapsed = nowMs - bucket.at;
      bucket.at = nowMs;
      bucket.tokens = Math.min(8, bucket.tokens + (elapsed / 1000) * 4);
      if (bucket.tokens < 1) return;
      bucket.tokens -= 1;

      // Only members who are actually in the room may react — otherwise any
      // authenticated socket could paint emoji in any room.
      if (!presence.isPresent(roomId, user.id)) return;
      presence.touch(roomId, user.id);

      const count = Number(payload?.count ?? 1);
      const clampedCount = Number.isFinite(count) ? Math.max(1, Math.min(5, Math.floor(count))) : 1;
      emitRoomExcept(roomId, [socket.id], 'room:reaction', {
        roomId,
        userId: user.id,
        displayName: user.display_name || user.username,
        emoji,
        count: clampedCount,
        serverTimeMs: nowMs,
      });
      enqueueRoomReaction(roomId, emoji, clampedCount);
    });

    socket.on('rtc:announce', (payload: any) => {
      void (async () => {
        try {
          if (!rtcAnnounceLimiter.check(`u:${user.id}`).allowed) return;
          const roomId = asString(payload?.roomId);
          if (!roomId) return;
          const requestedMicOn = Boolean(payload?.micOn);
          const renegotiate = Boolean(payload?.renegotiate);
          await awaitPendingJoin(roomId);
          if (!presence.isPresent(roomId, user.id)) return;

          // Only the room DJ or an occupied unmuted seat holder may claim micOn = true.
          const roomRow = await findRoom(db, roomId);
          const isHost = roomRow?.dj_id === user.id;
          const seatRow = isHost
            ? null
            : await db.one<{ host_muted: number | boolean | null }>(
                "SELECT host_muted FROM seats WHERE room_id = ? AND user_id = ? AND state = 'occupied'",
                [roomId, user.id],
              );
          const isSeated = Boolean(seatRow);
          const micOn = requestedMicOn && (isHost || (isSeated && !flag(seatRow?.host_muted)));
          socket.data.micOn = micOn;
          presence.setLiveMic(roomId, user.id, micOn, renegotiate || micOn);
          await touchDjHeartbeat(db, roomId, user.id);
          if (isGhostUser(user) && !isHost && !isSeated) {
            await emitRtcPeers(db, roomId, { targetUserId: user.id });
          } else {
            await emitRtcPeers(db, roomId);
          }
        } catch (err) {
          const payloadErr = toErrorPayload(err);
          fail(socket, payloadErr.code, payloadErr.message);
        }
      })();
    });

    const relaySignal = (kind: 'offer' | 'answer' | 'ice' | 'bye') => (payload: any) => {
      void (async () => {
        try {
          const roomId = asString(payload?.roomId);
          const toUserId = asString(payload?.toUserId);
          if (!roomId || !toUserId) {
            fail(socket, 'VALIDATION_ERROR', 'roomId và toUserId là bắt buộc');
            return;
          }
          await awaitPendingJoin(roomId);
          if (!presence.isPresent(roomId, user.id) && !isGhostUser(user)) {
            if (kind === 'ice' || kind === 'bye') return;
            fail(socket, 'FORBIDDEN', 'Bạn chưa vào phòng');
            return;
          }
          if (!presence.isPresent(roomId, toUserId)) {
            // Late ICE candidates or teardown `rtc:bye` after a peer leaves/refreshes are
            // normal WebRTC lifecycle noise; emitting a Socket.IO `error` event here can
            // trip client error listeners into a stuck "reconnecting" banner.
            if (kind === 'ice' || kind === 'bye') return;
            fail(socket, 'NOT_FOUND', 'Người nhận không còn trong phòng');
            return;
          }
          if (!rtcSignalLimiter.check(`u:${user.id}`).allowed) {
            return;
          }
          const signalPayload = kind === 'offer' || kind === 'answer' ? payload?.sdp : kind === 'ice' ? payload?.candidate : null;
          if (typeof signalPayload === 'string' && signalPayload.length > 65_536) {
            fail(socket, 'VALIDATION_ERROR', 'Tín hiệu RTC quá lớn');
            return;
          }
          if (
            signalPayload &&
            typeof signalPayload === 'object' &&
            typeof (signalPayload as { sdp?: unknown }).sdp === 'string' &&
            ((signalPayload as { sdp: string }).sdp.length > 65_536)
          ) {
            fail(socket, 'VALIDATION_ERROR', 'Tín hiệu RTC quá lớn');
            return;
          }
          emitUser(toUserId, 'rtc:signal', {
            roomId,
            fromUserId: user.id,
            kind,
            payload: signalPayload ?? null,
          });
        } catch (err) {
          const payloadErr = toErrorPayload(err);
          fail(socket, payloadErr.code, payloadErr.message);
        }
      })();
    };

    socket.on('rtc:offer', relaySignal('offer'));
    socket.on('rtc:answer', relaySignal('answer'));
    socket.on('rtc:ice', relaySignal('ice'));
    socket.on('rtc:bye', relaySignal('bye'));

    // Per-speaker microphone level (v4.1). Relayed, never persisted: the client
    // reads it from WebRTC stats where available and falls back to this broadcast
    // where it is not, so the speaking indicator is correct on every platform.
    registerAudioLevelHandler(socket, user.id);

    socket.on('seat:changed', (payload: any) => {
      void (async () => {
        try {
          const roomId = asString(payload?.roomId);
          if (!roomId) return;
          await awaitPendingJoin(roomId);
          if (!presence.isPresent(roomId, user.id)) return;
          if (!seatSyncLimiter.check(`u:${user.id}`).allowed) return;
          await emitRtcPeers(db, roomId);
        } catch {
          // ignore
        }
      })();
    });

    // ---- direct messages (DM) ---------------------------------------------
    socket.on('dm:open', (payload: any) => {
      const conversationId = asString(payload?.conversationId);
      if (!conversationId) return;
      void db
        .one('SELECT 1 AS x FROM conversation_participants WHERE conversation_id = ? AND user_id = ?', [
          conversationId,
          user.id,
        ])
        .then((member) => {
          if (member) markDmActive(user.id, conversationId);
        })
        .catch(() => undefined);
    });

    socket.on('dm:close', (payload: any) => {
      const conversationId = asString(payload?.conversationId);
      clearDmActive(user.id, conversationId ?? undefined);
    });

    socket.on('dm:typing', (payload: any) => {
      void (async () => {
        try {
          const conversationId = asString(payload?.conversationId);
          if (!conversationId) {
            fail(socket, 'VALIDATION_ERROR', 'conversationId là bắt buộc');
            return;
          }
          if (!dmTypingLimiter.check(`u:${user.id}`).allowed) return;
          await setDmTyping(db, user, conversationId, Boolean(payload?.isTyping));
        } catch (err) {
          const payloadErr = toErrorPayload(err);
          fail(socket, payloadErr.code, payloadErr.message, payloadErr.details);
        }
      })();
    });
    socket.on('ping:app', (payload: any) => {
      if (!appPingLimiter.check(`u:${user.id}`).allowed) return;
      touchSocketActivity(user.id, socket.id);
      socket.emit('pong:app', { t: payload?.t ?? null, serverTimeMs: nowMs() });
    });

    // --- Gia tộc (Family) realtime group chat room (strict DB membership check) ---
    socket.on('team:join', (payload: any, ack?: (response: unknown) => void) => {
      void (async () => {
        try {
          if (!roomJoinLimiter.check(`u:${user.id}`).allowed) {
            if (typeof ack === 'function') ack({ error: { code: 'RATE_LIMITED', message: 'Thao tác quá nhanh' } });
            return;
          }
          const teamId = asString(payload?.teamId);
          if (!teamId || teamId.length > 64) {
            if (typeof ack === 'function') ack({ error: { code: 'VALIDATION', message: 'Mã gia tộc không hợp lệ' } });
            return;
          }
          const member = await db.one<{ role: string }>(
            'SELECT role FROM team_members WHERE team_id = ? AND user_id = ?',
            [teamId, user.id],
          );
          if (!member) {
            if (typeof ack === 'function') ack({ error: { code: 'FORBIDDEN', message: 'Bạn không phải thành viên của gia tộc này' } });
            return;
          }
          socket.join(teamChannel(teamId));
          if (typeof ack === 'function') ack({ ok: true, teamId, role: member.role });
        } catch (err) {
          if (typeof ack === 'function') ack({ error: toErrorPayload(err) });
        }
      })();
    });

    socket.on('team:leave', (payload: any) => {
      const teamId = asString(payload?.teamId);
      if (teamId && teamId.length <= 64) {
        void socket.leave(teamChannel(teamId));
      }
    });

    socket.on('viewer:report', (payload: any) => {
      void (async () => {
        try {
          if (!reportSocketLimiter.check(`u:${user.id}`).allowed) {
            fail(socket, 'RATE_LIMITED', 'Bạn gửi báo cáo quá nhanh, vui lòng thử lại sau');
            return;
          }
          const targetUserId = asString(payload?.targetUserId);
          const reason = typeof payload?.reason === 'string' && REPORT_REASONS.has(payload.reason) ? payload.reason : 'other';
          if (!targetUserId) {
            fail(socket, 'VALIDATION_ERROR', 'targetUserId là bắt buộc');
            return;
          }
          const result = await createReport(db, deps.config, user, {
            targetType: 'user',
            targetId: targetUserId,
            reason,
            description: typeof payload?.description === 'string' ? payload.description : undefined,
          });
          socket.emit('viewer:report_ack', { ok: true, reportId: result.report.id });
        } catch (err) {
          const payloadErr = toErrorPayload(err);
          fail(socket, payloadErr.code, payloadErr.message);
        }
      })();
    });

    // --- DM presence: watch / unwatch peers, answered with an immediate snapshot ---
    socket.on('presence:watch', (payload: any, ack?: (response: unknown) => void) => {
      void (async () => {
        try {
          if (!presenceWatchLimiter.check(`u:${user.id}`).allowed) {
            if (typeof ack === 'function') ack({ error: { code: 'RATE_LIMITED', message: 'Quá nhiều yêu cầu theo dõi trạng thái' } });
            return;
          }
          const raw = Array.isArray(payload?.userIds) ? payload.userIds : [];
          const ids = Array.from(
            new Set(raw.filter((id: unknown): id is string => typeof id === 'string' && id.length > 0 && id.length <= 64)),
          ).slice(0, 100);
          if (ids.length === 0) {
            if (typeof ack === 'function') ack({ states: [], serverTimeMs: nowMs() });
            return;
          }
          const placeholders = ids.map(() => '?').join(',');
          const rows = await db.all<{ id: string; last_seen_at: number; last_logout_at: number | null; role: string; ghost_mode: number }>(
            `SELECT id, last_seen_at, last_logout_at, role, ghost_mode FROM users WHERE id IN (${placeholders})`,
            ids,
          );
          const privacy = await privacyMap(db, ids);
          const rowMap = new Map(rows.map((row) => [row.id, row]));
          const watchedSet: Set<string> = (socket.data.watchedPresence ??= new Set<string>());
          const states = ids.map((targetId) => {
            const target = rowMap.get(targetId);
            const ghostHidden = target && isGhostUser(target) && !isAdmin(user) && targetId !== user.id;
            const visible = Boolean(target) && !ghostHidden && onlineStatusVisible(privacy.get(targetId), user.id, targetId, user.role);
            // Privacy guard: ONLY subscribe to live `user:presence` broadcasts for targets whose online status is visible!
            if (visible && watchedSet.size < 200) {
              watchedSet.add(targetId);
              socket.join(presenceChannel(targetId));
            }
            return {
              userId: targetId,
              online: visible ? isUserOnline(targetId) : false,
              lastSeenAt: visible ? Number(target?.last_seen_at ?? 0) : 0,
              lastLogoutAt: visible && target?.last_logout_at ? Number(target.last_logout_at) : null,
            };
          });
          if (typeof ack === 'function') ack({ states, serverTimeMs: nowMs() });
          else socket.emit('presence:state', { states, serverTimeMs: nowMs() });
        } catch (err) {
          if (typeof ack === 'function') ack({ error: toErrorPayload(err) });
        }
      })();
    });

    socket.on('presence:unwatch', (payload: any) => {
      const raw = Array.isArray(payload?.userIds) ? payload.userIds : [];
      const watchedSet = socket.data.watchedPresence as Set<string> | undefined;
      for (const id of raw) {
        if (typeof id === 'string' && id.length > 0 && id.length <= 64) {
          socket.leave(presenceChannel(id));
          watchedSet?.delete(id);
        }
      }
    });

    // --- disconnect: multi-socket presence + 25s Wi-Fi→4G guest seat grace ---
    socket.on('disconnecting', () => {
      const ghost = isGhostUser(user);
      const closingRooms = [...joinedRooms()];
      for (const roomId of closingRooms) {
        const delta = presence.remove(roomId, user.id, socket.id);
        if (!delta.removed) continue;
        forgetRoomMember(roomId, user.id);
        if (!ghost && !delta.hidden) {
          emitRoom(roomId, 'room:viewer_leave', { roomId, userId: user.id, count: delta.count });
          enqueueRoomPriority(roomId, 'room:count', { roomId, count: delta.count });
        }
        void (async () => {
          try {
            // 1. Pending seat requests clear immediately so stale requests don't block seats.
            const reqSeat = await db.one<{ seat_index: number }>(
              "SELECT seat_index FROM seats WHERE room_id = ? AND user_id = ? AND state = 'requested'",
              [roomId, user.id],
            );
            if (reqSeat) {
              await db.tx(async (tx) => {
                await tx.run(
                  "UPDATE seats SET state = 'empty', user_id = NULL, mic_muted = 0, host_muted = 0, last_heartbeat_at = NULL, updated_at = ? WHERE room_id = ? AND seat_index = ? AND state = 'requested' AND user_id = ?",
                  [nowMs(), roomId, reqSeat.seat_index, user.id],
                );
                await tx.run('UPDATE rooms SET seat_version = COALESCE(seat_version, 1) + 1 WHERE id = ?', [roomId]);
              }, { immediate: true });
              await emitSeatUpdate(db, roomId, 'cancel', user.id, null, reqSeat.seat_index);
            }

            // 2. Occupied guest seats get a 25s Wi-Fi→4G reconnect grace timer instead
            //    of immediate eviction; if the room already ended, clean up right away.
            const occSeat = await db.one<{ seat_index: number }>(
              "SELECT seat_index FROM seats WHERE room_id = ? AND user_id = ? AND state = 'occupied'",
              [roomId, user.id],
            );
            if (occSeat) {
              const roomRow = await findRoom(db, roomId);
              if (!roomRow || roomRow.status !== 'live') {
                cancelSeatDisconnectGrace(roomId, user.id);
                await db.run(
                  "UPDATE seats SET state = 'empty', user_id = NULL, mic_muted = 0, host_muted = 0, last_heartbeat_at = NULL, updated_at = ? WHERE room_id = ? AND seat_index = ?",
                  [nowMs(), roomId, occSeat.seat_index],
                );
              } else {
                scheduleSeatDisconnectGrace(roomId, user.id, async () => {
                  if (presence.isPresent(roomId, user.id)) return;
                  const freshRoom = await findRoom(db, roomId);
                  if (!freshRoom || freshRoom.status !== 'live') return;
                  const freedIdx = await db.tx(async (tx) => {
                    const seatNow = await tx.one<{ seat_index: number }>(
                      "SELECT seat_index FROM seats WHERE room_id = ? AND user_id = ? AND state = 'occupied'",
                      [roomId, user.id],
                    );
                    if (!seatNow) return null;
                    await tx.run(
                      "UPDATE seats SET state = 'empty', user_id = NULL, mic_muted = 0, host_muted = 0, last_heartbeat_at = NULL, updated_at = ? WHERE room_id = ? AND seat_index = ? AND user_id = ? AND state = 'occupied'",
                      [nowMs(), roomId, seatNow.seat_index, user.id],
                    );
                    await tx.run('UPDATE rooms SET seat_version = COALESCE(seat_version, 1) + 1 WHERE id = ?', [roomId]);
                    await tx.run(
                      "UPDATE room_queue SET status = 'left', updated_at = ? WHERE room_id = ? AND user_id = ? AND status = 'approved'",
                      [nowMs(), roomId, user.id],
                    );
                    return seatNow.seat_index;
                  }, { immediate: true });
                  if (freedIdx !== null) {
                    void updateLiveKitParticipantPermission(roomId, user.id, false);
                    await emitSeatUpdate(db, roomId, 'leave', user.id, null, freedIdx);
                    await emitRtcPeers(db, roomId);
                  }
                });
              }
            }

            const roomForRtc = await findRoom(db, roomId);
            const isDjLeaving = roomForRtc?.dj_id === user.id;
            if (!ghost || isDjLeaving || Boolean(reqSeat) || Boolean(occSeat)) {
              await emitRtcPeers(db, roomId);
            }
          } catch (err) {
            logger.warn('socket_disconnect_cleanup_failed', { roomId, error: (err as Error).message });
          }
        })();
      }
      // Remember the rooms for the `disconnect` handler below: by then the room
      // set has been cleared, and music cleanup must only run for the user's
      // LAST socket (see the comment there).
      socket.data.closingRooms = closingRooms;
      joinedRooms().clear();
    });

    // Seamless in-band JWT refresh: lets long-lived live-room sockets rotate
    // their 15-minute access token WITHOUT tearing down the WebSocket (which
    // previously triggered false DJ `stale` / viewer `viewer_leave` drops).
    socket.on('auth:refresh', (payload: { token?: unknown } | undefined, ack?: (res: Record<string, unknown>) => void) => {
      void (async () => {
        const nextToken = typeof payload?.token === 'string' ? payload.token.trim() : '';
        if (!nextToken || nextToken.length > 8192) {
          ack?.({ ok: false, code: 'UNAUTHORIZED' });
          return;
        }
        try {
          const verified = await loadUserForToken(db, nextToken);
          if (verified.user.id !== user.id) {
            ack?.({ ok: false, code: 'UNAUTHORIZED' });
            socket.disconnect(true);
            return;
          }
          socket.data.user = verified.user;
          socket.data.auth = verified.claims;
          socket.data.sessionId = verified.claims.sid ?? null;
          touchSocketActivity(user.id, socket.id);
          const reply = { ok: true, serverTimeMs: nowMs() };
          socket.emit('auth:refreshed', reply);
          ack?.(reply);
        } catch {
          ack?.({ ok: false, code: 'UNAUTHORIZED' });
          fail(socket, 'UNAUTHORIZED', 'Phiên đăng nhập đã hết hạn');
          socket.disconnect(true);
        }
      })();
    });

    socket.on('disconnect', () => {
      trackSocketConnection(-1);
      logger.debug('socket_disconnected', { userId: user.id });
      if (markUserOffline(user.id, socket.id)) {
        const at = nowMs();
        // Clear any trailing HTTP active-window marker when the user's last live socket drops
        // so peers & Admin Portal immediately observe offline status with exact `lastSeenAt`.
        clearHttpUserPresence(user.id);
        noteLastSeenDbWritten(user.id, at);
        void db.run('UPDATE users SET last_seen_at = ? WHERE id = ?', [at, user.id]).catch(() => undefined);
        if (!isGhostUser(user)) {
          io.to(presenceChannel(user.id)).emit('user:presence', {
            userId: user.id,
            online: false,
            lastSeenAt: at,
            serverTimeMs: at,
          });
        }
        // v3.5.0 — the DJ's last socket is gone ⇒ stop the room's music so the
        // listeners do not keep hearing a track nobody is driving. Gated on
        // `markUserOffline` returning true on purpose: a phone switching
        // Wi-Fi → 4G opens the replacement socket before the old one dies, so
        // this must not fire for a transient drop.
        const closing = (socket.data.closingRooms as string[] | undefined) ?? [];
        for (const roomId of closing) {
          void clearRoomMusicOnDjGone(db, roomId, user.id);
          // v5.0.1 — a DJ whose app was killed stops proving presence, but the
          // heartbeat column kept the room "on air" for the full 2 minutes. Pull
          // the stamp down to the short socket grace so every list (lobby,
          // leaderboard, discover, people-nearby) drops it within ~25 s, and the
          // reaper ends the row for good on its next sweep. A DJ who comes back
          // within that window re-stamps and keeps the room.
          void backdateDjHeartbeatOnGone(db, roomId, user.id);
        }
      }
    });
  });

  logger.info('realtime_handlers_registered', { path: '/rt' });
}

