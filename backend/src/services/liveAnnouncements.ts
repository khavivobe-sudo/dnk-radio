/**
 * Live-room gift reactions (v3.4.0).
 *
 * Three things happen on top of `gift:event`, all of them *additive* — an old
 * client that knows only `gift:event` keeps working exactly as before:
 *
 *   1. `room:gift_banner`  — one small payload the app can render as a top
 *      banner/toast while the big effect plays. It carries the sender and the
 *      receiver names because the effect overlay itself only says the gift name.
 *   2. `gift:leaderboard`  — top gifters of the live session, throttled to at
 *      most one emission per room per second (a heavy combo must not flood the
 *      socket).
 *   3. `room:milestone` / `room:announcement` — every 10 000 💎 the whole room
 *      gets a milestone moment; a legendary gift additionally gets a full
 *      announcement payload so the UI can make a bigger deal of it.
 *
 * State is deliberately in-memory and per-process: these are *live session*
 * numbers, not accounting. The ledger is the source of truth for money and lives
 * in the database; if the process restarts, the session leaderboard restarting
 * is correct behaviour, not a bug.
 *
 * Memory safety: every map is keyed by room and swept on a timer, so a server
 * that runs for weeks cannot leak one entry per room ever created.
 */
import type { Db } from '../db/types.ts';
import { emitBroadcast, emitRoom } from '../realtime/broadcast.ts';
import { nowMs } from '../lib/clock.ts';
import { uuid } from '../lib/ids.ts';

/** How long a room's in-memory announcement state is kept without activity. */
const ROOM_STATE_TTL_MS = 6 * 60 * 60 * 1000;

/** Milestone step in diamonds. */
const MILESTONE_STEP = 10_000;

/** Minimum gap between two `gift:leaderboard` emissions for the same room. */
const LEADERBOARD_THROTTLE_MS = 1000;

/** How many top gifters the leaderboard carries. */
const LEADERBOARD_SIZE = 5;

export interface GiftAnnouncementInput {
  roomId: string;
  giftCode: string;
  giftName: string;
  emoji: string;
  rarity: string;
  senderId: string;
  senderName: string;
  receiverId: string;
  receiverName: string;
  count: number;
  totalDiamonds: number;
  isLegendary: boolean;
}

export interface TopGifter {
  userId: string;
  displayName: string;
  diamonds: number;
}

interface Cumulative {
  userId: string;
  displayName: string;
  diamonds: number;
}

interface RoomState {
  /** Total diamonds spent in this live session. */
  totalDiamonds: number;
  /** Highest milestone already announced (0 until the first 10 000). */
  lastMilestone: number;
  /** Per-user cumulative spend for the session leaderboard. */
  spenders: Map<string, Cumulative>;
  /** Throttle bookkeeping for the leaderboard emit. */
  lastLeaderboardAt: number;
  leaderboardTimer: NodeJS.Timeout | null;
  /** Last time this room produced any activity (for the TTL sweep). */
  touchedAt: number;
}

const rooms = new Map<string, RoomState>();

function stateOf(roomId: string): RoomState {
  const existing = rooms.get(roomId);
  if (existing) {
    existing.touchedAt = nowMs();
    return existing;
  }
  const created: RoomState = {
    totalDiamonds: 0,
    lastMilestone: 0,
    spenders: new Map<string, Cumulative>(),
    lastLeaderboardAt: 0,
    leaderboardTimer: null,
    touchedAt: nowMs(),
  };
  rooms.set(roomId, created);
  return created;
}

/**
 * Records a gift and emits the live reactions.
 *
 * Called AFTER the money has moved: a throw here must never roll back a paid
 * gift, so the whole body is defensive and the caller does not await it.
 */
export function announceGift(input: GiftAnnouncementInput): void {
  const state = stateOf(input.roomId);
  const now = nowMs();

  // ---- cumulative accounting -------------------------------------------------
  state.totalDiamonds += Math.max(0, input.totalDiamonds);
  const spender = state.spenders.get(input.senderId);
  if (spender) {
    spender.diamonds += Math.max(0, input.totalDiamonds);
    spender.displayName = input.senderName;
  } else {
    state.spenders.set(input.senderId, {
      userId: input.senderId,
      displayName: input.senderName,
      diamonds: Math.max(0, input.totalDiamonds),
    });
  }

  // ---- 1) banner -------------------------------------------------------------
  emitRoom(input.roomId, 'room:gift_banner', {
    roomId: input.roomId,
    giftCode: input.giftCode,
    giftName: input.giftName,
    emoji: input.emoji,
    rarity: input.rarity,
    senderId: input.senderId,
    senderName: input.senderName,
    receiverId: input.receiverId,
    receiverName: input.receiverName,
    count: input.count,
    totalDiamonds: input.totalDiamonds,
    isLegendary: input.isLegendary,
    serverTimeMs: now,
  });

  // ---- 2) legendary announcement --------------------------------------------
  // A legendary gift is the room's moment: send a dedicated payload so the UI
  // can go full-width instead of reusing the small banner.
  if (input.isLegendary) {
    emitRoom(input.roomId, 'room:announcement', {
      kind: 'legendary_gift',
      roomId: input.roomId,
      giftCode: input.giftCode,
      giftName: input.giftName,
      emoji: input.emoji,
      senderId: input.senderId,
      senderName: input.senderName,
      receiverName: input.receiverName,
      count: input.count,
      totalDiamonds: input.totalDiamonds,
      message: `${input.senderName} vừa tặng ${input.giftName} cho ${input.receiverName}!`,
      serverTimeMs: now,
    });
  }

  // ---- 3) milestone ----------------------------------------------------------
  const milestone = Math.floor(state.totalDiamonds / MILESTONE_STEP) * MILESTONE_STEP;
  if (milestone > state.lastMilestone && milestone > 0) {
    state.lastMilestone = milestone;
    emitRoom(input.roomId, 'room:milestone', {
      roomId: input.roomId,
      totalDiamonds: state.totalDiamonds,
      milestone,
      serverTimeMs: now,
    });
  }

  // ---- 4) throttled leaderboard ---------------------------------------------
  scheduleLeaderboard(input.roomId);
}

/** Top spenders of the current live session, highest first. */
export function topGifters(roomId: string, limit = LEADERBOARD_SIZE): TopGifter[] {
  const state = rooms.get(roomId);
  if (!state) return [];
  return [...state.spenders.values()]
    .sort((a, b) => b.diamonds - a.diamonds || a.userId.localeCompare(b.userId))
    .slice(0, Math.max(1, limit))
    .map((entry) => ({
      userId: entry.userId,
      displayName: entry.displayName,
      diamonds: entry.diamonds,
    }));
}

/** Total diamonds for the session (exposed for room insights / tests). */
export function roomGiftTotal(roomId: string): number {
  return rooms.get(roomId)?.totalDiamonds ?? 0;
}

function scheduleLeaderboard(roomId: string): void {
  const state = stateOf(roomId);
  if (state.leaderboardTimer) return; // already scheduled
  const now = nowMs();
  const wait = Math.max(0, LEADERBOARD_THROTTLE_MS - (now - state.lastLeaderboardAt));
  const timer = setTimeout(() => {
    state.leaderboardTimer = null;
    state.lastLeaderboardAt = nowMs();
    // Re-check: the room may have been reset while we waited.
    if (!rooms.has(roomId)) return;
    emitRoom(roomId, 'gift:leaderboard', {
      roomId,
      top: topGifters(roomId),
      totalDiamonds: roomGiftTotal(roomId),
      serverTimeMs: nowMs(),
    });
  }, wait);
  // Never keep the event loop alive just for a throttle timer.
  timer.unref?.();
  state.leaderboardTimer = timer;
}

/**
 * Drops a room's session state (call when a room ends).
 *
 * Not strictly required — the TTL sweep handles it — but calling it immediately
 * frees the memory and guarantees a re-used room id starts from zero.
 */
export function resetRoomAnnouncements(roomId: string): void {
  const state = rooms.get(roomId);
  if (!state) return;
  if (state.leaderboardTimer) clearTimeout(state.leaderboardTimer);
  rooms.delete(roomId);
}

/** Test seam: wipe everything. */
export function resetAllAnnouncements(): void {
  for (const state of rooms.values()) {
    if (state.leaderboardTimer) clearTimeout(state.leaderboardTimer);
  }
  rooms.clear();
  activeGlobalBroadcasts.length = 0;
}

// ---------------------------------------------------------------------------
// v8.1: Global 15-Second Server-Wide Announcements (Admin Broadcast + VIP Gift)
// ---------------------------------------------------------------------------

export type GlobalBroadcastStyle = 'imperial_gold' | 'royal_crimson' | 'celestial_sakura';

export interface GlobalBroadcastPayload {
  id: string;
  kind: 'admin_broadcast' | 'vip_gift';
  senderId: string;
  senderName: string;
  senderVipTier: number;
  message: string;
  style: GlobalBroadcastStyle;
  roomId: string | null;
  roomTitle: string | null;
  receiverId: string | null;
  receiverName: string | null;
  giftCode: string | null;
  giftName: string | null;
  giftEmoji: string | null;
  count: number;
  totalDiamonds: number;
  isVfxTest: boolean;
  durationMs: number;
  createdAt: number;
  expiresAt: number;
  serverTimeMs: number;
}

const DEFAULT_GLOBAL_BROADCAST_MS = 15_000;
const MAX_ACTIVE_GLOBAL_BROADCASTS = 20;
const activeGlobalBroadcasts: GlobalBroadcastPayload[] = [];

function pruneExpiredGlobalBroadcasts(now = nowMs()): void {
  for (let i = activeGlobalBroadcasts.length - 1; i >= 0; i -= 1) {
    if (activeGlobalBroadcasts[i].expiresAt <= now) {
      activeGlobalBroadcasts.splice(i, 1);
    }
  }
}

export function listActiveGlobalBroadcasts(): Array<GlobalBroadcastPayload & { remainingMs: number }> {
  const now = nowMs();
  pruneExpiredGlobalBroadcasts(now);
  return activeGlobalBroadcasts.map((item) => ({
    ...item,
    remainingMs: Math.max(500, item.expiresAt - now),
    serverTimeMs: now,
  }));
}

async function persistGlobalBroadcast(db: Db | null | undefined, item: GlobalBroadcastPayload): Promise<void> {
  if (!db) return;
  try {
    await db.run(
      `INSERT INTO global_broadcasts (
        id, kind, sender_id, sender_name, message, style, room_id, room_title,
        receiver_name, gift_code, gift_name, duration_ms, created_at, expires_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        item.id,
        item.kind,
        item.senderId,
        item.senderName,
        item.message,
        item.style,
        item.roomId,
        item.roomTitle,
        item.receiverName,
        item.giftCode,
        item.giftName,
        item.durationMs,
        item.createdAt,
        item.expiresAt,
      ],
    );
  } catch {
    // Non-fatal: real-time delivery must never fail over history table write.
  }
}

/**
 * Publishes an Admin-only global broadcast displayed across ALL live radio rooms
 * for `durationMs` (default 15 seconds) in the luxury petal + fairy-dust banner.
 */
export async function publishAdminGlobalBroadcast(
  db: Db | null | undefined,
  input: {
    senderId: string;
    senderName: string;
    message: string;
    durationMs?: number;
    style?: GlobalBroadcastStyle;
  },
): Promise<GlobalBroadcastPayload> {
  const now = nowMs();
  const durationMs = Math.max(5_000, Math.min(30_000, Math.trunc(Number(input.durationMs ?? DEFAULT_GLOBAL_BROADCAST_MS))));
  const cleanMsg = input.message.replace(/\s+/g, ' ').trim().slice(0, 280);
  const style: GlobalBroadcastStyle =
    input.style === 'royal_crimson' || input.style === 'celestial_sakura' ? input.style : 'imperial_gold';

  const payload: GlobalBroadcastPayload = {
    id: uuid(),
    kind: 'admin_broadcast',
    senderId: input.senderId,
    senderName: input.senderName.trim() || 'Admin DNK Radio',
    senderVipTier: 10,
    message: cleanMsg,
    style,
    roomId: null,
    roomTitle: null,
    receiverId: null,
    receiverName: null,
    giftCode: null,
    giftName: null,
    giftEmoji: '📢',
    count: 1,
    totalDiamonds: 0,
    isVfxTest: false,
    durationMs,
    createdAt: now,
    expiresAt: now + durationMs,
    serverTimeMs: now,
  };

  pruneExpiredGlobalBroadcasts(now);
  activeGlobalBroadcasts.push(payload);
  if (activeGlobalBroadcasts.length > MAX_ACTIVE_GLOBAL_BROADCASTS) {
    activeGlobalBroadcasts.shift();
  }

  await persistGlobalBroadcast(db, payload);
  emitBroadcast('app:global_announcement', payload);
  return payload;
}

/**
 * Publishes a cross-room exclusive VIP gift banner to EVERY live room on the
 * server (TikTok Universe style) naming sender, receiver, gift, and target room!
 */
export async function publishGlobalVipGiftBroadcast(
  db: Db | null | undefined,
  input: {
    roomId: string;
    roomTitle: string;
    senderId: string;
    senderName: string;
    senderVipTier?: number;
    receiverId: string;
    receiverName: string;
    giftCode: string;
    giftName: string;
    giftEmoji: string;
    count: number;
    totalDiamonds: number;
    isVfxTest?: boolean;
    durationMs?: number;
  },
): Promise<GlobalBroadcastPayload> {
  const now = nowMs();
  const durationMs = Math.max(8_000, Math.min(20_000, Math.trunc(Number(input.durationMs ?? DEFAULT_GLOBAL_BROADCAST_MS))));
  const roomTitle = input.roomTitle.trim() || 'Phòng Live DNK Radio';
  const qtySuffix = input.count > 1 ? ` ×${input.count}` : '';
  const message =
    `🌠 ${input.senderName} vừa tặng quà VIP độc quyền ${input.giftName}${qtySuffix} đến ${input.receiverName} tại phòng 「${roomTitle}」!`;

  const payload: GlobalBroadcastPayload = {
    id: uuid(),
    kind: 'vip_gift',
    senderId: input.senderId,
    senderName: input.senderName,
    senderVipTier: Number(input.senderVipTier ?? 0),
    message,
    style: 'celestial_sakura',
    roomId: input.roomId,
    roomTitle,
    receiverId: input.receiverId,
    receiverName: input.receiverName,
    giftCode: input.giftCode,
    giftName: input.giftName,
    giftEmoji: input.giftEmoji || '🌠',
    count: input.count,
    totalDiamonds: input.totalDiamonds,
    isVfxTest: Boolean(input.isVfxTest),
    durationMs,
    createdAt: now,
    expiresAt: now + durationMs,
    serverTimeMs: now,
  };

  pruneExpiredGlobalBroadcasts(now);
  activeGlobalBroadcasts.push(payload);
  if (activeGlobalBroadcasts.length > MAX_ACTIVE_GLOBAL_BROADCASTS) {
    activeGlobalBroadcasts.shift();
  }

  await persistGlobalBroadcast(db, payload);
  emitBroadcast('app:global_vip_gift', payload);
  // Keep legacy event enriched so older mobile clients also display sender/receiver/room!
  emitBroadcast('app:global_gift_marquee', {
    ...payload,
    giftCode: input.giftCode,
    giftName: input.giftName,
    senderName: input.senderName,
    receiverName: input.receiverName,
    roomId: input.roomId,
    roomTitle,
    text: message,
  });
  return payload;
}

export async function listRecentGlobalBroadcasts(db: Db, limit = 30): Promise<Array<Record<string, unknown>>> {
  const safeLimit = Math.max(1, Math.min(100, Math.trunc(limit)));
  const rows = await db.all<{
    id: string;
    kind: string;
    sender_id: string;
    sender_name: string;
    message: string;
    style: string;
    room_id: string | null;
    room_title: string | null;
    receiver_name: string | null;
    gift_code: string | null;
    gift_name: string | null;
    duration_ms: number;
    created_at: number;
    expires_at: number;
  }>('SELECT * FROM global_broadcasts ORDER BY created_at DESC LIMIT ?', [safeLimit]);
  const now = nowMs();
  return rows.map((r) => ({
    id: r.id,
    kind: r.kind,
    senderId: r.sender_id,
    senderName: r.sender_name,
    message: r.message,
    style: r.style,
    roomId: r.room_id,
    roomTitle: r.room_title,
    receiverName: r.receiver_name,
    giftCode: r.gift_code,
    giftName: r.gift_name,
    durationMs: Number(r.duration_ms),
    createdAt: Number(r.created_at),
    expiresAt: Number(r.expires_at),
    isActive: Number(r.expires_at) > now,
  }));
}

// ---------------------------------------------------------------- TTL sweep
let sweepTimer: NodeJS.Timeout | null = null;

function ensureSweep(): void {
  if (sweepTimer) return;
  sweepTimer = setInterval(() => {
    const cutoff = nowMs() - ROOM_STATE_TTL_MS;
    for (const [roomId, state] of rooms) {
      if (state.touchedAt < cutoff) {
        if (state.leaderboardTimer) clearTimeout(state.leaderboardTimer);
        rooms.delete(roomId);
      }
    }
  }, 10 * 60 * 1000);
  sweepTimer.unref?.();
}

ensureSweep();
