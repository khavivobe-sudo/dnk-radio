/** Fan-out helpers + 250ms per-room micro-batcher. Every emit is a no-op when the realtime server is not up (REST-only tests). */
import type { Server } from 'socket.io';
import { getIo } from './io.ts';
import { presence } from './presence.ts';
import { clearHttpUserPresence } from './userPresence.ts';

export function roomChannel(roomId: string): string {
  return `room:${roomId}`;
}

export function userChannel(userId: string): string {
  return `user:${userId}`;
}

export function teamChannel(teamId: string): string {
  return `team:${teamId}`;
}

export const ADMINS_CHANNEL = 'admins';

export function emitRoom(roomId: string, event: string, payload: unknown): void {
  const io = getIo();
  if (!io) return;
  io.to(roomChannel(roomId)).emit(event, payload);
}

export function emitRoomExcept(roomId: string, exceptSocketIds: string[], event: string, payload: unknown): void {
  const io = getIo();
  if (!io) return;
  let target = io.to(roomChannel(roomId));
  for (const socketId of exceptSocketIds) target = target.except(socketId);
  target.emit(event, payload);
}

export function emitUser(userId: string, event: string, payload: unknown): void {
  const io = getIo();
  if (!io) return;
  io.to(userChannel(userId)).emit(event, payload);
}

export function emitTeam(teamId: string, event: string, payload: unknown): void {
  const io = getIo();
  if (!io) return;
  io.to(teamChannel(teamId)).emit(event, payload);
}

/** Immediately evict a user's sockets from a family/team chat room on leave, kick, or disband. */
export function removeUserSocketsFromTeam(userId: string, teamId: string): void {
  const io = getIo();
  if (!io) return;
  const ch = teamChannel(teamId);
  for (const socket of io.sockets.sockets.values()) {
    const data = socket.data as { user?: { id?: string } };
    if (data.user?.id !== userId) continue;
    void socket.leave(ch);
  }
}

/** Evict every connected socket from a deleted family/team room. */
export function clearTeamChannel(teamId: string): void {
  const io = getIo();
  if (!io) return;
  io.in(teamChannel(teamId)).socketsLeave(teamChannel(teamId));
}

/**
 * Immediately severs active Socket.IO connections for a user on logout, session
 * revocation, password change, or account ban so stolen live sockets cannot linger.
 */
export function disconnectUserSockets(
  userId: string,
  opts: { sessionId?: string | null; exceptSessionId?: string | null; reason?: string } = {},
): number {
  if (!opts.exceptSessionId) {
    clearHttpUserPresence(userId);
  }
  const io = getIo();
  if (!io) return 0;
  let disconnected = 0;
  for (const socket of io.sockets.sockets.values()) {
    const data = socket.data as { user?: { id?: string }; sessionId?: string | null };
    if (data.user?.id !== userId) continue;
    if (opts.sessionId && data.sessionId && data.sessionId !== opts.sessionId) continue;
    if (opts.exceptSessionId && data.sessionId === opts.exceptSessionId) continue;
    socket.emit('session:revoked', { reason: opts.reason ?? 'logout' });
    socket.disconnect(true);
    disconnected += 1;
  }
  return disconnected;
}

/**
 * Immediately severs every active Socket.IO connection originating from a banned IP
 * so an admin IP ban evicts violators from live rooms and DM realtime channels instantly.
 */
export function disconnectIpSockets(rawIp: string, reason = 'ip_banned'): number {
  const trimmed = String(rawIp || '').trim();
  const target = trimmed.startsWith('::ffff:') ? trimmed.slice(7) : trimmed;
  if (!target || target === 'unknown') return 0;
  const io = getIo();
  if (!io) return 0;
  let disconnected = 0;
  for (const socket of io.sockets.sockets.values()) {
    const data = socket.data as { clientIp?: string | null };
    const sockRaw = String(data.clientIp ?? '').trim();
    const sockIp = sockRaw.startsWith('::ffff:') ? sockRaw.slice(7) : sockRaw;
    if (sockIp !== target) continue;
    socket.emit('session:revoked', { reason });
    socket.disconnect(true);
    disconnected += 1;
  }
  return disconnected;
}

export function emitAdmins(event: string, payload: unknown): void {
  const io = getIo();
  if (!io) return;
  io.to(ADMINS_CHANNEL).emit(event, payload);
}

export function emitSocket(socket: { emit: (event: string, payload: unknown) => boolean }, event: string, payload: unknown): void {
  socket.emit(event, payload);
}

/** Throttled leaderboard update (max 1 emission/sec/room-less global channel). */
let lastLeaderboardEmit = 0;
let pendingLeaderboard: (() => unknown) | null = null;
let leaderboardTimer: NodeJS.Timeout | null = null;

export function scheduleLeaderboardUpdate(build: () => unknown): void {
  pendingLeaderboard = build;
  const now = Date.now();
  if (leaderboardTimer) return;
  const wait = Math.max(0, 1000 - (now - lastLeaderboardEmit));
  const timer = setTimeout(() => {
    leaderboardTimer = null;
    lastLeaderboardEmit = Date.now();
    const builder = pendingLeaderboard;
    pendingLeaderboard = null;
    if (!builder) return;
    try {
      emitBroadcast('leaderboard:update', builder());
    } catch {
      // best effort
    }
  }, wait);
  timer.unref?.();
  leaderboardTimer = timer;
}

/** Broadcast to every connected socket (`io.emit`). */
export function emitBroadcast(event: string, payload: unknown): void {
  const io = getIo();
  if (!io) return;
  io.emit(event, payload);
}

// ---------------------------------------------------------------------------
// v7.2: 250ms Server Micro-Batching (GEMINI.md §3)
//   - Priority Lane 0 (zero-drop): seat:*, dj:*, gift:*, moderation:*, tier:switch, soundboard:fx
//   - Priority Lane 1 (capped): max 20 chat lines per 250ms tick
//   - Priority Lane 2 (aggregated): hearts + reactions aggregated every 500ms
// Matches `MicroBatchRoomDecoder.ingestBatchFrame` & `LiveRoomController._onV6BatchFrame`.
// ---------------------------------------------------------------------------

export const BATCH_TICK_MS = 250;
export const BATCH_CHAT_MAX_PER_TICK = 20;
export const BATCH_LANE2_TICKS = 2; // 2 × 250ms = 500ms

export interface BatchPriorityItem {
  kind: string;
  payload: Record<string, unknown>;
}

export interface BatchChatLine {
  id: string;
  userId: string;
  displayName: string;
  kind: 'text' | 'image_webp' | 'voice';
  text: string;
  imageUrl: string | null;
  crownTier: number;
  vipTier?: number;
  teamBadge: string | null;
  isHostOrSpeaker: boolean;
  ts: number;
}

export interface RoomBatchFrame {
  t: 'room:batch';
  roomId: string;
  ts: number;
  listenerCount: number;
  priority: BatchPriorityItem[];
  chat: BatchChatLine[];
  chatDropped?: number;
  hearts?: { delta: number; total: number };
  reactions?: Record<string, number>;
}

interface RoomBatchState {
  priority: BatchPriorityItem[];
  chat: BatchChatLine[];
  chatDropped: number;
  heartDelta: number;
  heartTotal: number;
  reactions: Record<string, number>;
  tickCount: number;
  timer: NodeJS.Timeout | null;
}

const roomBatchers = new Map<string, RoomBatchState>();

function ensureRoomBatcher(roomId: string): RoomBatchState {
  let state = roomBatchers.get(roomId);
  if (!state) {
    state = {
      priority: [],
      chat: [],
      chatDropped: 0,
      heartDelta: 0,
      heartTotal: 0,
      reactions: Object.create(null) as Record<string, number>,
      tickCount: 0,
      timer: null,
    };
    roomBatchers.set(roomId, state);
  }
  if (!state.timer) {
    const timer = setInterval(() => flushRoomBatch(roomId), BATCH_TICK_MS);
    timer.unref?.();
    state.timer = timer;
  }
  return state;
}

function flushRoomBatch(roomId: string): void {
  const state = roomBatchers.get(roomId);
  if (!state) return;

  state.tickCount += 1;
  const flushLane2 = state.tickCount % BATCH_LANE2_TICKS === 0;

  // Lane 0: zero-drop
  const priority = state.priority.splice(0);
  // Lane 1: max 20 chat lines per 250ms tick
  const chat = state.chat.splice(0, BATCH_CHAT_MAX_PER_TICK);
  const dropped = state.chatDropped;
  state.chatDropped = 0;

  // Lane 2: aggregated hearts + reactions every 500ms
  let hearts: { delta: number; total: number } | undefined;
  let reactions: Record<string, number> | undefined;
  if (flushLane2) {
    if (state.heartDelta > 0) {
      hearts = { delta: state.heartDelta, total: state.heartTotal };
      state.heartDelta = 0;
    }
    if (Object.keys(state.reactions).length > 0) {
      reactions = { ...state.reactions };
      state.reactions = Object.create(null) as Record<string, number>;
    }
  }

  const hasContent =
    priority.length > 0 ||
    chat.length > 0 ||
    hearts !== undefined ||
    reactions !== undefined;

  if (hasContent) {
    const frame: RoomBatchFrame = {
      t: 'room:batch',
      roomId,
      ts: Date.now(),
      listenerCount: presence.count(roomId),
      priority,
      chat,
      ...(dropped > 0 ? { chatDropped: dropped } : {}),
      ...(hearts ? { hearts } : {}),
      ...(reactions ? { reactions } : {}),
    };
    emitRoom(roomId, 'room:batch', frame);
  }

  // Stop the timer when nothing remains queued (zero idle timers).
  const stillPending =
    state.priority.length > 0 ||
    state.chat.length > 0 ||
    state.heartDelta > 0 ||
    Object.keys(state.reactions).length > 0;
  if (!stillPending) {
    if (state.timer) clearInterval(state.timer);
    state.timer = null;
    roomBatchers.delete(roomId);
  }
}

/** Lane 0 (Zero-Drop): enqueue critical room state event (`seat:*`, `dj:*`, `gift:*`, `moderation:*`, `tier:switch`). */
export function enqueueRoomPriority(
  roomId: string,
  kind: string,
  payload: Record<string, unknown>,
): void {
  if (!getIo()) return;
  const state = ensureRoomBatcher(roomId);
  state.priority.push({ kind, payload });
}

/**
 * Lane 1 (Capped at 20 lines / 250ms tick): enqueue a chat message for the room batch.
 * Returns `{ accepted: false }` when the current 250ms window already holds 20 lines.
 */
export function enqueueRoomChat(roomId: string, line: BatchChatLine): { accepted: boolean } {
  if (!getIo()) return { accepted: true };
  const state = ensureRoomBatcher(roomId);
  if (state.chat.length >= BATCH_CHAT_MAX_PER_TICK) {
    state.chatDropped += 1;
    return { accepted: false };
  }
  state.chat.push(line);
  return { accepted: true };
}

/** Lane 2 (Aggregated every 500ms): accumulate heart deltas & latest total. */
export function enqueueRoomHearts(roomId: string, delta: number, total: number): void {
  if (!getIo()) return;
  const safeDelta = Math.max(0, Math.trunc(delta));
  if (safeDelta <= 0) return;
  const state = ensureRoomBatcher(roomId);
  state.heartDelta += safeDelta;
  state.heartTotal = Math.max(state.heartTotal, Math.trunc(total));
}

/** Lane 2 (Aggregated every 500ms): accumulate floating reaction counts by emoji. */
export function enqueueRoomReaction(roomId: string, emoji: string, count = 1): void {
  if (!getIo()) return;
  const safeCount = Math.max(1, Math.trunc(count));
  const state = ensureRoomBatcher(roomId);
  if (state.reactions[emoji] === undefined && Object.keys(state.reactions).length >= 64) return;
  state.reactions[emoji] = (state.reactions[emoji] ?? 0) + safeCount;
}

/** Lane 0 convenience helper for WebRTC ↔ LL-HLS hybrid tier transitions. */
export function emitTierSwitch(roomId: string, payload: Record<string, unknown>): void {
  emitRoom(roomId, 'tier:switch', { roomId, ...payload });
  enqueueRoomPriority(roomId, 'tier:switch', { roomId, ...payload });
}

/** Drops pending batch state and stops the timer for an ended/reaped room. */
export function clearRoomBatcher(roomId: string): void {
  const state = roomBatchers.get(roomId);
  if (!state) return;
  if (state.timer) clearInterval(state.timer);
  state.timer = null;
  roomBatchers.delete(roomId);
}

/** Diagnostics / test helper: returns whether a room currently has active batcher state. */
export function hasRoomBatcher(roomId: string): boolean {
  return roomBatchers.has(roomId);
}

/** Shutdown / test cleanup: clears every active room micro-batcher timer. */
export function clearAllRoomBatchers(): void {
  for (const state of roomBatchers.values()) {
    if (state.timer) clearInterval(state.timer);
    state.timer = null;
  }
  roomBatchers.clear();
}

export type { Server };
