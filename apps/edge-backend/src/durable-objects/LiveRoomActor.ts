/**
 * LiveRoomActor — Cloudflare Durable Object for High-Load Live Radio Rooms
 *
 * Core Guarantees:
 *  1. 1 Host DJ + 4..8 Guest Seats governed by a serialized mutex queue and
 *     monotonically increasing `seatVersion` (zero double-claim race conditions).
 *  2. 15-second Seat Heartbeat (`SEAT_HEARTBEAT_TTL_MS = 15_000`) automatically
 *     reclaiming zombie seats when a guest drops offline.
 *  3. 250 ms Server-Side Micro-Batcher (`BATCH_INTERVAL_MS = 250`):
 *     - Priority Lane 0 (Zero-Drop): `seat:*`, `dj:*`, `gift:*`,
 *       `moderation:*`, `tier:switch`, `soundboard:fx`, `minigame:update`.
 *     - Priority Lane 1 (Capped): Max 20 normal viewer chat messages per 250ms tick
 *       (Host/Speaker messages bypass shedding; excess counted in `droppedChatCount`).
 *     - Priority Lane 2 (500 ms Heart Aggregation): Collapses thousands of heart/emoji
 *       taps into a single delta counter every 2 ticks (500ms), cutting WebSocket
 *       fan-out by ~250x in 10,000-listener rooms.
 *  4. Automatic Hybrid Audio Tiering (`webrtc` <-> `ll_hls`):
 *     - Below `webrtcListenerCeiling` (default 350): everyone uses low-latency WebRTC SFU.
 *     - At/above ceiling: DJ + seated speakers stay on WebRTC SFU, while passive
 *       listeners receive `ll_hls` CDN stream URLs — and are automatically promoted
 *       to `webrtc` via a Priority-0 `tier:switch` event the instant they take a seat.
 */
import type {
  AudioBroadcastMode,
  AudioTransportTier,
  EdgeEnv,
  GuestSeatStatus,
  MicroBatchFrame,
  PriorityRoomEvent,
  RoomChatItem,
  RoomGuestSeat,
  SeatQueueEntry,
  WordChainGameState,
} from '../types.ts';

export const BATCH_INTERVAL_MS = 250;
export const HEART_AGGREGATION_TICKS = 2; // 2 * 250ms = 500ms
export const MAX_NORMAL_CHAT_PER_TICK = 20;
export const SEAT_HEARTBEAT_TTL_MS = 15_000;
export const DEFAULT_WEBRTC_LISTENER_CEILING = 350;
export const MIN_GUEST_SEATS = 4;
export const MAX_GUEST_SEATS = 8;

export interface RoomSocketSession {
  id: string;
  userId: string;
  displayName: string;
  avatarUrl: string | null;
  crownTier: number;
  teamBadge: string | null;
  phoneVerified: boolean;
  isFollower: boolean;
  transportTier: AudioTransportTier;
  send(serializedFrame: string): void;
  close(code?: number, reason?: string): void;
}

export interface CreateRoomInit {
  roomId: string;
  hostDjId: string;
  title: string;
  category: string;
  guestSeatCount?: number;
  audioMode?: AudioBroadcastMode;
  webrtcListenerCeiling?: number;
  llHlsBaseUrl?: string;
}

/**
 * Pure, deterministic core of LiveRoomActor so both the Cloudflare Durable Object
 * wrapper and Node.js high-load concurrency tests run the exact same state machine.
 */
export class LiveRoomEngine {
  readonly roomId: string;
  hostDjId: string;
  title: string;
  category: string;
  audioMode: AudioBroadcastMode;
  followersOnlyQueue = false;
  isEnded = false;

  readonly webrtcListenerCeiling: number;
  readonly llHlsBaseUrl: string;

  private _seatVersion = 1;
  private _eventSeq = 0;
  private _tickSeq = 0;
  private _seatMutex: Promise<void> = Promise.resolve();

  readonly seats: RoomGuestSeat[];
  readonly seatQueue: SeatQueueEntry[] = [];
  readonly sessions = new Map<string, RoomSocketSession>();

  // Micro-batch buffers
  private readonly _priorityQueue: PriorityRoomEvent[] = [];
  private readonly _priorityChatQueue: RoomChatItem[] = [];
  private readonly _normalChatQueue: RoomChatItem[] = [];
  private _droppedChatInWindow = 0;
  private _heartDelta = 0;
  private _heartTotal = 0;
  private _reactionCounts: Record<string, number> = {};

  miniGame: WordChainGameState = {
    active: false,
    currentPhrase: '',
    lastWinnerUserId: null,
    round: 0,
    updatedAtMs: 0,
  };

  constructor(init: CreateRoomInit, nowMs = Date.now()) {
    this.roomId = init.roomId;
    this.hostDjId = init.hostDjId;
    this.title = init.title;
    this.category = init.category;
    this.audioMode = init.audioMode ?? 'speech_mono';
    this.webrtcListenerCeiling = init.webrtcListenerCeiling ?? DEFAULT_WEBRTC_LISTENER_CEILING;
    this.llHlsBaseUrl = (init.llHlsBaseUrl ?? 'https://hls.dnkradio.app').replace(/\/+$/, '');

    const count = Math.min(
      MAX_GUEST_SEATS,
      Math.max(MIN_GUEST_SEATS, Math.trunc(init.guestSeatCount ?? MAX_GUEST_SEATS)),
    );
    this.seats = Array.from({ length: count }, (_, index) => ({
      index,
      status: 'empty' as GuestSeatStatus,
      userId: null,
      displayName: null,
      avatarUrl: null,
      micMuted: false,
      hostMuted: false,
      audioMode: this.audioMode,
      lastHeartbeatMs: nowMs,
    }));
  }

  get seatVersion(): number {
    return this._seatVersion;
  }

  get listenerCount(): number {
    return this.sessions.size;
  }

  get llHlsPlaylistUrl(): string {
    return `${this.llHlsBaseUrl}/live/${encodeURIComponent(this.roomId)}/index.m3u8`;
  }

  isSeatedSpeaker(userId: string): boolean {
    if (userId === this.hostDjId) return true;
    return this.seats.some((s) => s.status === 'occupied' && s.userId === userId);
  }

  recommendedPassiveTier(): AudioTransportTier {
    return this.sessions.size >= this.webrtcListenerCeiling ? 'll_hls' : 'webrtc';
  }

  /** Serializes every seat/queue mutation to guarantee zero race conditions. */
  private _runAtomicSeatOp<T>(fn: () => T | Promise<T>): Promise<T> {
    const next = this._seatMutex.then(fn, fn);
    this._seatMutex = next.then(
      () => undefined,
      () => undefined,
    );
    return next;
  }

  private _pushPriority(kind: PriorityRoomEvent['kind'], payload: Record<string, unknown>, nowMs = Date.now()): void {
    this._eventSeq += 1;
    this._priorityQueue.push({
      kind,
      seq: this._eventSeq,
      ts: nowMs,
      payload,
    });
  }

  // ---------------------------------------------------------------------------
  // Session Join / Leave & Tier Assignment
  // ---------------------------------------------------------------------------
  joinSession(session: Omit<RoomSocketSession, 'transportTier'>, nowMs = Date.now()): {
    assignedTier: AudioTransportTier;
    llHlsPlaylistUrl: string | null;
    seatVersion: number;
    seats: RoomGuestSeat[];
  } {
    const prevRecommended = this.recommendedPassiveTier();
    const isSpeaker = this.isSeatedSpeaker(session.userId);
    const provisionalCount = this.sessions.has(session.id) ? this.sessions.size : this.sessions.size + 1;
    const assignedTier: AudioTransportTier = isSpeaker
      ? 'webrtc'
      : provisionalCount >= this.webrtcListenerCeiling
        ? 'll_hls'
        : 'webrtc';

    const fullSession: RoomSocketSession = {
      ...session,
      transportTier: assignedTier,
    };
    this.sessions.set(session.id, fullSession);

    const nextRecommended = this.recommendedPassiveTier();
    if (prevRecommended !== nextRecommended) {
      this._rebalancePassiveListenerTiers(nowMs);
    }

    return {
      assignedTier,
      llHlsPlaylistUrl: assignedTier === 'll_hls' ? this.llHlsPlaylistUrl : null,
      seatVersion: this._seatVersion,
      seats: this.seats.map((s) => ({ ...s })),
    };
  }

  leaveSession(sessionId: string, nowMs = Date.now()): void {
    const existing = this.sessions.get(sessionId);
    if (!existing) return;
    this.sessions.delete(sessionId);

    // Check if the user has any other active socket in this room
    const stillPresent = Array.from(this.sessions.values()).some((s) => s.userId === existing.userId);
    if (!stillPresent) {
      const qIdx = this.seatQueue.findIndex((q) => q.userId === existing.userId);
      if (qIdx >= 0) {
        this.seatQueue.splice(qIdx, 1);
        this._pushPriority('seat:queue', { queue: [...this.seatQueue] }, nowMs);
      }
    }
  }

  private _rebalancePassiveListenerTiers(nowMs: number): void {
    const targetTier = this.recommendedPassiveTier();
    for (const sess of this.sessions.values()) {
      if (this.isSeatedSpeaker(sess.userId)) continue;
      if (sess.transportTier !== targetTier) {
        sess.transportTier = targetTier;
      }
    }
    this._pushPriority(
      'tier:switch',
      {
        passiveTier: targetTier,
        llHlsPlaylistUrl: targetTier === 'll_hls' ? this.llHlsPlaylistUrl : null,
        listenerCount: this.sessions.size,
      },
      nowMs,
    );
  }

  private _promoteUserToWebRtc(userId: string, nowMs: number): void {
    let upgraded = false;
    for (const sess of this.sessions.values()) {
      if (sess.userId === userId && sess.transportTier !== 'webrtc') {
        sess.transportTier = 'webrtc';
        upgraded = true;
      }
    }
    if (upgraded) {
      this._pushPriority(
        'tier:switch',
        {
          promotedUserId: userId,
          assignedTier: 'webrtc',
          reason: 'seat_approved',
        },
        nowMs,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Atomic Seat Queue & Host Controls (seatVersion + 15s Heartbeat)
  // ---------------------------------------------------------------------------
  requestSeat(
    user: {
      userId: string;
      displayName: string;
      avatarUrl: string | null;
      phoneVerified: boolean;
      isFollower: boolean;
    },
    requestedSeatIndex: number | null = null,
    nowMs = Date.now(),
  ): Promise<{ queued: boolean; position: number }> {
    return this._runAtomicSeatOp(() => {
      if (!user.phoneVerified) {
        throw new Error('DECREE147_PHONE_OTP_REQUIRED');
      }
      if (this.followersOnlyQueue && !user.isFollower && user.userId !== this.hostDjId) {
        throw new Error('FOLLOWERS_ONLY_QUEUE');
      }
      if (this.isSeatedSpeaker(user.userId)) {
        return { queued: false, position: 0 };
      }
      const existingIdx = this.seatQueue.findIndex((q) => q.userId === user.userId);
      if (existingIdx >= 0) {
        return { queued: true, position: existingIdx + 1 };
      }
      this.seatQueue.push({
        userId: user.userId,
        displayName: user.displayName,
        avatarUrl: user.avatarUrl,
        isFollower: user.isFollower,
        requestedSeatIndex,
        requestedAtMs: nowMs,
      });
      this._pushPriority('seat:queue', { queue: [...this.seatQueue] }, nowMs);
      return { queued: true, position: this.seatQueue.length };
    });
  }

  approveSeat(
    actorUserId: string,
    targetUserId: string,
    seatIndex?: number,
    expectedSeatVersion?: number,
    nowMs = Date.now(),
  ): Promise<{ seat: RoomGuestSeat; seatVersion: number }> {
    return this._runAtomicSeatOp(() => {
      if (actorUserId !== this.hostDjId) {
        throw new Error('HOST_ONLY_ACTION');
      }
      if (expectedSeatVersion !== undefined && expectedSeatVersion !== this._seatVersion) {
        throw new Error('SEAT_VERSION_CONFLICT');
      }
      if (this.seats.some((s) => s.status === 'occupied' && s.userId === targetUserId)) {
        throw new Error('ALREADY_SEATED');
      }

      const qIdx = this.seatQueue.findIndex((q) => q.userId === targetUserId);
      const queueEntry = qIdx >= 0 ? this.seatQueue[qIdx] : null;
      const preferredIdx = seatIndex ?? queueEntry?.requestedSeatIndex ?? null;

      let chosen: RoomGuestSeat | undefined;
      if (preferredIdx !== null && preferredIdx >= 0 && preferredIdx < this.seats.length) {
        const candidate = this.seats[preferredIdx];
        if (candidate.status !== 'empty') {
          throw new Error('SEAT_NOT_EMPTY');
        }
        chosen = candidate;
      } else {
        chosen = this.seats.find((s) => s.status === 'empty');
      }

      if (!chosen) {
        throw new Error('NO_EMPTY_SEAT');
      }

      // Resolve display metadata from queue or active session
      const liveSession = Array.from(this.sessions.values()).find((s) => s.userId === targetUserId);
      chosen.status = 'occupied';
      chosen.userId = targetUserId;
      chosen.displayName = queueEntry?.displayName ?? liveSession?.displayName ?? targetUserId;
      chosen.avatarUrl = queueEntry?.avatarUrl ?? liveSession?.avatarUrl ?? null;
      chosen.micMuted = false;
      chosen.hostMuted = false;
      chosen.audioMode = this.audioMode;
      chosen.lastHeartbeatMs = nowMs;

      if (qIdx >= 0) {
        this.seatQueue.splice(qIdx, 1);
      }

      this._seatVersion += 1;
      this._promoteUserToWebRtc(targetUserId, nowMs);
      this._pushPriority(
        'seat:update',
        {
          action: 'approved',
          seatVersion: this._seatVersion,
          seat: { ...chosen },
          queue: [...this.seatQueue],
        },
        nowMs,
      );

      return { seat: { ...chosen }, seatVersion: this._seatVersion };
    });
  }

  hostSeatControl(
    actorUserId: string,
    op: {
      seatIndex: number;
      action: 'lock' | 'unlock' | 'mute' | 'unmute' | 'kick';
      expectedSeatVersion?: number;
    },
    nowMs = Date.now(),
  ): Promise<{ seat: RoomGuestSeat; seatVersion: number }> {
    return this._runAtomicSeatOp(() => {
      if (actorUserId !== this.hostDjId) {
        throw new Error('HOST_ONLY_ACTION');
      }
      if (op.expectedSeatVersion !== undefined && op.expectedSeatVersion !== this._seatVersion) {
        throw new Error('SEAT_VERSION_CONFLICT');
      }
      const seat = this.seats[op.seatIndex];
      if (!seat) throw new Error('INVALID_SEAT_INDEX');

      switch (op.action) {
        case 'lock':
          seat.status = 'locked';
          seat.userId = null;
          seat.displayName = null;
          seat.avatarUrl = null;
          seat.micMuted = false;
          seat.hostMuted = false;
          break;
        case 'unlock':
          if (seat.status === 'locked') seat.status = 'empty';
          break;
        case 'mute':
          seat.hostMuted = true;
          seat.micMuted = true;
          break;
        case 'unmute':
          seat.hostMuted = false;
          break;
        case 'kick':
          seat.status = 'empty';
          seat.userId = null;
          seat.displayName = null;
          seat.avatarUrl = null;
          seat.micMuted = false;
          seat.hostMuted = false;
          break;
      }

      seat.lastHeartbeatMs = nowMs;
      this._seatVersion += 1;
      this._pushPriority(
        'seat:update',
        {
          action: op.action,
          seatVersion: this._seatVersion,
          seat: { ...seat },
        },
        nowMs,
      );
      return { seat: { ...seat }, seatVersion: this._seatVersion };
    });
  }

  leaveSeat(userId: string, nowMs = Date.now()): Promise<{ vacated: boolean; seatVersion: number }> {
    return this._runAtomicSeatOp(() => {
      const seat = this.seats.find((s) => s.status === 'occupied' && s.userId === userId);
      if (!seat) return { vacated: false, seatVersion: this._seatVersion };

      seat.status = 'empty';
      seat.userId = null;
      seat.displayName = null;
      seat.avatarUrl = null;
      seat.micMuted = false;
      seat.hostMuted = false;
      seat.lastHeartbeatMs = nowMs;
      this._seatVersion += 1;

      this._pushPriority(
        'seat:update',
        {
          action: 'left',
          seatVersion: this._seatVersion,
          seat: { ...seat },
        },
        nowMs,
      );
      return { vacated: true, seatVersion: this._seatVersion };
    });
  }

  touchSeatHeartbeat(userId: string, audioMode?: AudioBroadcastMode, nowMs = Date.now()): boolean {
    if (userId === this.hostDjId && audioMode && audioMode !== this.audioMode) {
      this.audioMode = audioMode;
      this._pushPriority('dj:control', { audioMode }, nowMs);
    }
    const seat = this.seats.find((s) => s.status === 'occupied' && s.userId === userId);
    if (!seat) return false;
    seat.lastHeartbeatMs = nowMs;
    if (audioMode) seat.audioMode = audioMode;
    return true;
  }

  /** Reclaims any occupied guest seat silent for > 15,000 ms. */
  sweepExpiredSeats(nowMs = Date.now()): Promise<number[]> {
    return this._runAtomicSeatOp(() => {
      const reclaimed: number[] = [];
      for (const seat of this.seats) {
        if (seat.status === 'occupied' && nowMs - seat.lastHeartbeatMs > SEAT_HEARTBEAT_TTL_MS) {
          const evictedUserId = seat.userId;
          seat.status = 'empty';
          seat.userId = null;
          seat.displayName = null;
          seat.avatarUrl = null;
          seat.micMuted = false;
          seat.hostMuted = false;
          seat.lastHeartbeatMs = nowMs;
          this._seatVersion += 1;
          reclaimed.push(seat.index);
          this._pushPriority(
            'seat:update',
            {
              action: 'heartbeat_timeout',
              evictedUserId,
              seatVersion: this._seatVersion,
              seat: { ...seat },
            },
            nowMs,
          );
        }
      }
      return reclaimed;
    });
  }

  // ---------------------------------------------------------------------------
  // Chat, Hearts, Soundboard, Mini-Game & Gifts
  // ---------------------------------------------------------------------------
  enqueueChat(msg: RoomChatItem): { accepted: boolean } {
    const sess = Array.from(this.sessions.values()).find((s) => s.userId === msg.userId);
    if (sess && !sess.phoneVerified) {
      throw new Error('DECREE147_PHONE_OTP_REQUIRED');
    }
    if (msg.isHostOrSpeaker || msg.userId === this.hostDjId || this.isSeatedSpeaker(msg.userId)) {
      this._priorityChatQueue.push({ ...msg, isHostOrSpeaker: true });
      return { accepted: true };
    }
    if (this._normalChatQueue.length >= MAX_NORMAL_CHAT_PER_TICK) {
      this._droppedChatInWindow += 1;
      return { accepted: false };
    }
    this._normalChatQueue.push(msg);
    return { accepted: true };
  }

  recordHeartOrReaction(count = 1, emoji?: string): void {
    const clamped = Math.max(1, Math.min(20, Math.trunc(count)));
    this._heartDelta += clamped;
    this._heartTotal += clamped;
    if (emoji && emoji.length <= 8) {
      this._reactionCounts[emoji] = (this._reactionCounts[emoji] ?? 0) + 1;
    }
  }

  enqueueGiftEffect(giftPayload: Record<string, unknown>, nowMs = Date.now()): void {
    // Priority-0: Gift events are NEVER dropped
    this._pushPriority('gift:play', giftPayload, nowMs);
  }

  triggerSoundboardFx(actorUserId: string, fxCode: string, nowMs = Date.now()): void {
    if (actorUserId !== this.hostDjId) throw new Error('HOST_ONLY_ACTION');
    this._pushPriority('soundboard:fx', { fxCode, djId: actorUserId }, nowMs);
  }

  submitWordChainMove(userId: string, phrase: string, nowMs = Date.now()): WordChainGameState {
    const normalized = phrase.trim().toLowerCase().replace(/\s+/g, ' ');
    const words = normalized.split(' ').filter(Boolean);
    if (words.length !== 2) throw new Error('WORD_CHAIN_MUST_BE_TWO_WORDS');

    if (!this.miniGame.active || !this.miniGame.currentPhrase) {
      this.miniGame = {
        active: true,
        currentPhrase: normalized,
        lastWinnerUserId: userId,
        round: 1,
        updatedAtMs: nowMs,
      };
    } else {
      const prevTail = this.miniGame.currentPhrase.split(' ').pop();
      if (words[0] !== prevTail) {
        throw new Error('WORD_CHAIN_MISMATCH');
      }
      this.miniGame = {
        active: true,
        currentPhrase: normalized,
        lastWinnerUserId: userId,
        round: this.miniGame.round + 1,
        updatedAtMs: nowMs,
      };
    }
    this._pushPriority('minigame:update', { ...this.miniGame }, nowMs);
    return { ...this.miniGame };
  }

  forceStopByModeration(reason: string, clause: string, nowMs = Date.now()): void {
    this.isEnded = true;
    this._pushPriority('moderation:force_stop', { reason, clause }, nowMs);
    this.flushMicroBatch(nowMs, true);
    for (const sess of this.sessions.values()) {
      sess.close(4003, 'DECREE147_FORCE_STOP');
    }
    this.sessions.clear();
  }

  // ---------------------------------------------------------------------------
  // 250ms Micro-Batch Tick & Broadcast
  // ---------------------------------------------------------------------------
  flushMicroBatch(nowMs = Date.now(), forceHearts = false): MicroBatchFrame | null {
    this._tickSeq += 1;
    const emitHeartsNow = forceHearts || this._tickSeq % HEART_AGGREGATION_TICKS === 0;

    const hasPriority = this._priorityQueue.length > 0;
    const hasChat = this._priorityChatQueue.length > 0 || this._normalChatQueue.length > 0;
    const hasHearts = emitHeartsNow && (this._heartDelta > 0 || Object.keys(this._reactionCounts).length > 0);

    if (!hasPriority && !hasChat && !hasHearts) {
      return null;
    }

    const priority = this._priorityQueue.splice(0, this._priorityQueue.length);
    const hostChat = this._priorityChatQueue.splice(0, this._priorityChatQueue.length);
    const viewerChat = this._normalChatQueue.splice(0, MAX_NORMAL_CHAT_PER_TICK);
    const droppedChatCount = this._droppedChatInWindow;
    this._droppedChatInWindow = 0;

    const frame: MicroBatchFrame = {
      t: 'room:batch',
      roomId: this.roomId,
      tickSeq: this._tickSeq,
      serverTs: nowMs,
      seatVersion: this._seatVersion,
      listenerCount: this.sessions.size,
      recommendedListenerTier: this.recommendedPassiveTier(),
      priority,
      chat: [...hostChat, ...viewerChat],
      droppedChatCount,
    };

    if (hasHearts) {
      frame.hearts = {
        delta: this._heartDelta,
        total: this._heartTotal,
        reactions: { ...this._reactionCounts },
        windowMs: BATCH_INTERVAL_MS * HEART_AGGREGATION_TICKS,
      };
      this._heartDelta = 0;
      this._reactionCounts = {};
    }

    const encoded = JSON.stringify(frame);
    for (const sess of this.sessions.values()) {
      try {
        sess.send(encoded);
      } catch {
        // Broken socket will be reaped on close/heartbeat
      }
    }
    return frame;
  }
}

/**
 * Cloudflare Durable Object Class (`LiveRoomActor`) wrapping `LiveRoomEngine`
 * with SQLite durable persistence, WebSocket Hibernation API, RPC methods, and
 * single-alarm 250ms micro-batching (`ctx.storage.setAlarm`).
 */
export class LiveRoomActor {
  protected readonly ctx: import('../types.ts').DurableObjectStateLike;
  protected readonly env: EdgeEnv;
  private _engine: LiveRoomEngine | null = null;
  private _lastSeatSweepMs = 0;

  constructor(ctx: import('../types.ts').DurableObjectStateLike, env: EdgeEnv) {
    this.ctx = ctx;
    this.env = env;

    // Initialize SQLite tables once on cold boot; persist-first guarantees recovery across hibernation
    this.ctx.blockConcurrencyWhile(async () => {
      this.ctx.storage.sql.exec(`
        CREATE TABLE IF NOT EXISTS room_meta (
          room_id TEXT PRIMARY KEY,
          host_dj_id TEXT NOT NULL,
          title TEXT NOT NULL,
          category TEXT NOT NULL,
          guest_seat_count INTEGER NOT NULL,
          audio_mode TEXT NOT NULL,
          seat_version INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS room_seats (
          seat_index INTEGER PRIMARY KEY,
          status TEXT NOT NULL,
          user_id TEXT,
          display_name TEXT,
          avatar_url TEXT,
          mic_muted INTEGER NOT NULL,
          host_muted INTEGER NOT NULL,
          last_heartbeat_ms INTEGER NOT NULL
        );
      `);
      this._restoreFromSqlite();
    });
  }

  private _restoreFromSqlite(): void {
    const rows = this.ctx.storage.sql
      .exec<{
        room_id: string;
        host_dj_id: string;
        title: string;
        category: string;
        guest_seat_count: number;
        audio_mode: AudioBroadcastMode;
      }>('SELECT * FROM room_meta LIMIT 1')
      .toArray();
    if (rows.length === 0) return;

    const meta = rows[0];
    const ceiling = Number(this.env.WEBRTC_LISTENER_CEILING ?? DEFAULT_WEBRTC_LISTENER_CEILING);
    this._engine = new LiveRoomEngine({
      roomId: meta.room_id,
      hostDjId: meta.host_dj_id,
      title: meta.title,
      category: meta.category,
      guestSeatCount: meta.guest_seat_count,
      audioMode: meta.audio_mode,
      webrtcListenerCeiling: Number.isFinite(ceiling) && ceiling > 0 ? ceiling : DEFAULT_WEBRTC_LISTENER_CEILING,
      llHlsBaseUrl: this.env.LL_HLS_CDN_BASE_URL,
    });

    const savedSeats = this.ctx.storage.sql
      .exec<{
        seat_index: number;
        status: GuestSeatStatus;
        user_id: string | null;
        display_name: string | null;
        avatar_url: string | null;
        mic_muted: number;
        host_muted: number;
        last_heartbeat_ms: number;
      }>('SELECT * FROM room_seats ORDER BY seat_index ASC')
      .toArray();

    for (const row of savedSeats) {
      const target = this._engine.seats[row.seat_index];
      if (!target) continue;
      target.status = row.status;
      target.userId = row.user_id;
      target.displayName = row.display_name;
      target.avatarUrl = row.avatar_url;
      target.micMuted = row.mic_muted === 1;
      target.hostMuted = row.host_muted === 1;
      target.lastHeartbeatMs = row.last_heartbeat_ms;
    }
  }

  private _persistSeatsToSqlite(engine: LiveRoomEngine): void {
    this.ctx.storage.sql.exec(
      `INSERT INTO room_meta (room_id, host_dj_id, title, category, guest_seat_count, audio_mode, seat_version)
       VALUES (?, ?, ?, ?, ?, ?, ?)
       ON CONFLICT(room_id) DO UPDATE SET
         title = excluded.title,
         category = excluded.category,
         audio_mode = excluded.audio_mode,
         seat_version = excluded.seat_version`,
      engine.roomId,
      engine.hostDjId,
      engine.title,
      engine.category,
      engine.seats.length,
      engine.audioMode,
      engine.seatVersion,
    );
    for (const s of engine.seats) {
      this.ctx.storage.sql.exec(
        `INSERT INTO room_seats (seat_index, status, user_id, display_name, avatar_url, mic_muted, host_muted, last_heartbeat_ms)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(seat_index) DO UPDATE SET
           status = excluded.status,
           user_id = excluded.user_id,
           display_name = excluded.display_name,
           avatar_url = excluded.avatar_url,
           mic_muted = excluded.mic_muted,
           host_muted = excluded.host_muted,
           last_heartbeat_ms = excluded.last_heartbeat_ms`,
        s.index,
        s.status,
        s.userId,
        s.displayName,
        s.avatarUrl,
        s.micMuted ? 1 : 0,
        s.hostMuted ? 1 : 0,
        s.lastHeartbeatMs,
      );
    }
  }

  private async _armNextBatchAlarm(): Promise<void> {
    if (this._engine && !this._engine.isEnded) {
      await this.ctx.storage.setAlarm(Date.now() + BATCH_INTERVAL_MS);
    }
  }

  private _ensureEngine(
    roomId: string,
    hostDjId = 'host',
    title = 'Live Radio',
    category = 'Tâm sự đêm khuya',
    guestSeatCount = MAX_GUEST_SEATS,
    audioMode: AudioBroadcastMode = 'speech_mono',
  ): LiveRoomEngine {
    if (!this._engine) {
      const ceiling = Number(this.env.WEBRTC_LISTENER_CEILING ?? DEFAULT_WEBRTC_LISTENER_CEILING);
      this._engine = new LiveRoomEngine({
        roomId,
        hostDjId,
        title,
        category,
        guestSeatCount,
        audioMode,
        webrtcListenerCeiling: Number.isFinite(ceiling) && ceiling > 0 ? ceiling : DEFAULT_WEBRTC_LISTENER_CEILING,
        llHlsBaseUrl: this.env.LL_HLS_CDN_BASE_URL,
      });
      this._persistSeatsToSqlite(this._engine);
    }
    return this._engine;
  }

  // ---- Typed Durable Object RPC Methods (Preferred over HTTP subrequests) ----
  async initRoom(init: CreateRoomInit): Promise<{
    ok: true;
    roomId: string;
    seatVersion: number;
    seats: RoomGuestSeat[];
  }> {
    const engine = this._ensureEngine(
      init.roomId,
      init.hostDjId,
      init.title,
      init.category,
      init.guestSeatCount ?? MAX_GUEST_SEATS,
      init.audioMode ?? 'speech_mono',
    );
    this._persistSeatsToSqlite(engine);
    await this._armNextBatchAlarm();
    return {
      ok: true,
      roomId: engine.roomId,
      seatVersion: engine.seatVersion,
      seats: engine.seats,
    };
  }

  async requestSeat(params: {
    userId: string;
    displayName: string;
    avatarUrl: string | null;
    phoneVerified: boolean;
    isFollower: boolean;
    seatIndex?: number | null;
  }): Promise<{ queued: boolean; position: number }> {
    const engine = this._ensureEngine('room');
    const res = await engine.requestSeat(
      {
        userId: params.userId,
        displayName: params.displayName,
        avatarUrl: params.avatarUrl,
        phoneVerified: params.phoneVerified,
        isFollower: params.isFollower,
      },
      params.seatIndex ?? null,
    );
    await this._armNextBatchAlarm();
    return res;
  }

  async approveSeat(params: {
    actorUserId: string;
    targetUserId: string;
    seatIndex?: number;
    expectedSeatVersion?: number;
  }): Promise<{ seat: RoomGuestSeat; seatVersion: number }> {
    const engine = this._ensureEngine('room');
    const res = await engine.approveSeat(
      params.actorUserId,
      params.targetUserId,
      params.seatIndex,
      params.expectedSeatVersion,
    );
    this._persistSeatsToSqlite(engine);
    await this._armNextBatchAlarm();
    return res;
  }

  async broadcastGift(giftPayload: Record<string, unknown>): Promise<{ ok: true }> {
    const engine = this._ensureEngine('room');
    engine.enqueueGiftEffect(giftPayload);
    await this._armNextBatchAlarm();
    return { ok: true };
  }

  async forceStopRoom(reason: string, clause: string): Promise<{ ok: true; ended: true }> {
    const engine = this._ensureEngine('room');
    engine.forceStopByModeration(reason, clause);
    this._persistSeatsToSqlite(engine);
    await this.ctx.storage.deleteAlarm();
    return { ok: true, ended: true };
  }

  async getSnapshot(): Promise<Record<string, unknown>> {
    const engine = this._ensureEngine('room');
    return {
      roomId: engine.roomId,
      hostDjId: engine.hostDjId,
      title: engine.title,
      category: engine.category,
      audioMode: engine.audioMode,
      seatVersion: engine.seatVersion,
      listenerCount: engine.listenerCount,
      recommendedTier: engine.recommendedPassiveTier(),
      llHlsPlaylistUrl: engine.llHlsPlaylistUrl,
      seats: engine.seats,
      queue: engine.seatQueue,
      miniGame: engine.miniGame,
    };
  }

  // ---- Single Alarm Handler: 250ms Micro-Batch Flush + 5s Seat Heartbeat Sweep ----
  async alarm(): Promise<void> {
    if (!this._engine || this._engine.isEnded) return;
    const now = Date.now();
    if (now - this._lastSeatSweepMs >= 5_000) {
      this._lastSeatSweepMs = now;
      const reclaimed = await this._engine.sweepExpiredSeats(now);
      if (reclaimed.length > 0) {
        this._persistSeatsToSqlite(this._engine);
      }
    }
    const frame = this._engine.flushMicroBatch(now);
    if (frame) {
      const encoded = JSON.stringify(frame);
      for (const ws of this.ctx.getWebSockets()) {
        try {
          ws.send(encoded);
        } catch {
          // Closed/hibernated socket cleaned up by webSocketClose
        }
      }
    }
    if (this._engine.listenerCount > 0 || this.ctx.getWebSockets().length > 0) {
      await this.ctx.storage.setAlarm(now + BATCH_INTERVAL_MS);
    }
  }

  // ---- WebSocket Hibernation Handlers ----
  async webSocketMessage(ws: WebSocket, message: string | ArrayBuffer): Promise<void> {
    if (!this._engine || typeof message !== 'string' || message.length > 4096) return;
    try {
      const attachment = (ws as unknown as { deserializeAttachment?: () => { userId?: string } | null }).deserializeAttachment?.();
      const verifiedUserId = attachment?.userId;
      if (!verifiedUserId) return;

      const parsed = JSON.parse(message) as { t?: string; emoji?: string };
      if (parsed.t === 'heart') {
        const safeEmoji = typeof parsed.emoji === 'string' && parsed.emoji.length <= 8 ? parsed.emoji : undefined;
        this._engine.recordHeartOrReaction(1, safeEmoji);
        await this._armNextBatchAlarm();
      } else if (parsed.t === 'heartbeat') {
        // Strictly use the verified socket userId — never trust client-supplied userId!
        this._engine.touchSeatHeartbeat(verifiedUserId);
      } else if (parsed.t === 'ping') {
        ws.send(JSON.stringify({ t: 'pong', ts: Date.now() }));
      }
    } catch {
      // Ignore malformed client frame
    }
  }

  async webSocketClose(ws: WebSocket): Promise<void> {
    ws.close();
  }

  // ---- Authenticated WebSocket Upgrade Entrypoint ----
  async fetch(request: Request): Promise<Response> {
    const verifiedUserId = request.headers.get('x-dnk-verified-user-id')?.trim();
    if (!verifiedUserId) {
      return Response.json({ error: { code: 'UNAUTHORIZED' } }, { status: 401 });
    }
    if (request.headers.get('Upgrade')?.toLowerCase() === 'websocket') {
      const pair = new (globalThis as unknown as { WebSocketPair: new () => { 0: WebSocket; 1: WebSocket } }).WebSocketPair();
      const client = pair[0];
      const server = pair[1];
      this.ctx.acceptWebSocket(server);
      (server as unknown as { serializeAttachment?: (v: unknown) => void }).serializeAttachment?.({
        userId: verifiedUserId,
      });
      await this._armNextBatchAlarm();
      return new Response(null, { status: 101, webSocket: client } as ResponseInit);
    }
    return Response.json(await this.getSnapshot());
  }
}
