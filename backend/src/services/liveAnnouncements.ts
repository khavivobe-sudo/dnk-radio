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
import { emitRoom } from '../realtime/broadcast.ts';
import { nowMs } from '../lib/clock.ts';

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
