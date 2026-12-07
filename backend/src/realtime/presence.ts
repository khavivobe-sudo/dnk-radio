/**
 * In-memory room presence (viewer counts / viewer lists).
 *
 * Presence is keyed by `(roomId, userId)` so a REST join and a Socket.IO
 * `room:join` for the same user never double count. Ghost admins are stored
 * with `ghost: true` and excluded from every public projection (count, viewer
 * list, join announcements) by the accessors below.
 *
 * Lifecycle:
 *  - first visible viewer → room entry
 *  - last viewer leaves → a 30s grace timer starts; if nobody rejoins the room
 *    entry is finalized (removed) and `onFinalize` listeners fire. This is the
 *    "write final state after 30s grace" requirement.
 *  - entries not touched for 15 minutes are swept (covers REST-only joins whose
 *    socket never connected and never explicitly left).
 */
import { logger } from '../lib/logger.ts';

export interface PresenceEntry {
  userId: string;
  ghost: boolean;
  /** hidden = present but never counted (the DJ in their own room) */
  hidden: boolean;
  joinedAt: number;
  lastSeenAt: number;
  /** Active Socket.IO socket IDs currently joined to this room for this user. */
  socketIds: Set<string>;
  /** Live hardware mic state last reported via `rtc:announce` (`null` = not announced yet). */
  liveMicOn: boolean | null;
  /** Monotonic sequence bumped when a speaker acquires/re-announces a live mic track. */
  micSeq: number;
}

export interface PresenceDelta {
  /** true when this is a new presence (not previously present) */
  added: boolean;
  /** true when a presence entry was actually removed */
  removed: boolean;
  /** visible (non-ghost) viewer count for the room after the operation */
  count: number;
  /** true when the affected entry was hidden (e.g. DJ in their own room) */
  hidden?: boolean;
}

const FINALIZE_GRACE_MS = 30_000;
const STALE_TTL_MS = 15 * 60_000;
export const DEFAULT_SEAT_DISCONNECT_GRACE_MS = 25_000;

/** Configurable Wi-Fi → 4G reconnect grace period before freeing a disconnected guest's seat. */
export function getSeatDisconnectGraceMs(): number {
  const raw = process.env.SEAT_DISCONNECT_GRACE_MS;
  if (raw !== undefined && raw.trim() !== '') {
    const parsed = Number(raw);
    if (Number.isFinite(parsed) && parsed >= 0) return Math.floor(parsed);
  }
  return DEFAULT_SEAT_DISCONNECT_GRACE_MS;
}

const seatDisconnectTimers = new Map<string, NodeJS.Timeout>();

function seatGraceKey(roomId: string, userId: string): string {
  return `${roomId}\u0000${userId}`;
}

/** Schedules seat cleanup after the disconnect grace period unless cancelled by a rejoin. */
export function scheduleSeatDisconnectGrace(
  roomId: string,
  userId: string,
  onExpire: () => Promise<void> | void,
  delayMs = getSeatDisconnectGraceMs(),
): void {
  const key = seatGraceKey(roomId, userId);
  const existing = seatDisconnectTimers.get(key);
  if (existing) clearTimeout(existing);
  const timer = setTimeout(() => {
    seatDisconnectTimers.delete(key);
    void Promise.resolve(onExpire()).catch((err) => {
      logger.warn('seat_disconnect_grace_expire_failed', {
        roomId,
        userId,
        error: err instanceof Error ? err.message : String(err),
      });
    });
  }, Math.max(0, delayMs));
  timer.unref?.();
  seatDisconnectTimers.set(key, timer);
}

/** Cancels a pending disconnect grace timer when a guest reconnects, leaves, or is removed. */
export function cancelSeatDisconnectGrace(roomId: string, userId: string): boolean {
  const key = seatGraceKey(roomId, userId);
  const timer = seatDisconnectTimers.get(key);
  if (!timer) return false;
  clearTimeout(timer);
  seatDisconnectTimers.delete(key);
  return true;
}

/** Cancels all pending seat disconnect grace timers for a room (room ended / reaped). */
export function clearRoomSeatDisconnectTimers(roomId: string): void {
  const prefix = `${roomId}\u0000`;
  for (const [key, timer] of seatDisconnectTimers) {
    if (key.startsWith(prefix)) {
      clearTimeout(timer);
      seatDisconnectTimers.delete(key);
    }
  }
}

/** Cancels all pending seat disconnect grace timers across every room (shutdown / tests). */
export function clearAllSeatDisconnectTimers(): void {
  for (const timer of seatDisconnectTimers.values()) clearTimeout(timer);
  seatDisconnectTimers.clear();
}

export class PresenceStore {
  private readonly rooms = new Map<string, Map<string, PresenceEntry>>();
  private readonly finalizeTimers = new Map<string, NodeJS.Timeout>();
  private readonly onFinalize = new Set<(roomId: string, lastCount: number) => void>();
  private sweeper: NodeJS.Timeout | null = null;

  constructor() {
    this.sweeper = setInterval(() => this.sweep(), 60_000);
    this.sweeper.unref?.();
  }

  add(
    roomId: string,
    userId: string,
    opts: { ghost?: boolean; hidden?: boolean; socketId?: string } = {},
  ): PresenceDelta {
    let room = this.rooms.get(roomId);
    if (!room) {
      room = new Map();
      this.rooms.set(roomId, room);
    }
    const existing = room.get(userId);
    const now = Date.now();
    const ghost = Boolean(opts.ghost);
    const hidden = Boolean(opts.hidden);
    let added = false;
    if (existing) {
      existing.lastSeenAt = now;
      // A user who toggles ghost mode is reflected on next join; keep the
      // explicit ghost flag authoritative for this presence.
      const visibilityChanged = existing.ghost !== ghost || existing.hidden !== hidden;
      existing.ghost = ghost;
      existing.hidden = hidden;
      if (opts.socketId) existing.socketIds.add(opts.socketId);
      added = visibilityChanged;
    } else {
      room.set(userId, {
        userId,
        ghost,
        hidden,
        joinedAt: now,
        lastSeenAt: now,
        socketIds: new Set(opts.socketId ? [opts.socketId] : []),
        liveMicOn: null,
        micSeq: 0,
      });
      added = true;
    }
    const timer = this.finalizeTimers.get(roomId);
    if (timer) {
      clearTimeout(timer);
      this.finalizeTimers.delete(roomId);
    }
    return { added, removed: false, count: this.count(roomId), hidden };
  }

  /**
   * Removes presence for `(roomId, userId)`.
   *
   * When `socketId` is provided (socket disconnect), only that socket is
   * detached — the user stays present until their LAST socket in the room
   * disconnects (Wi-Fi → 4G handover / multi-tab safe). Omit `socketId` for
   * explicit leaves or kicks that evict the user regardless of sockets.
   */
  remove(roomId: string, userId: string, socketId?: string): PresenceDelta {
    const room = this.rooms.get(roomId);
    if (!room) return { added: false, removed: false, count: 0 };
    const entry = room.get(userId);
    if (!entry) return { added: false, removed: false, count: this.count(roomId) };
    if (socketId !== undefined) {
      entry.socketIds.delete(socketId);
      if (entry.socketIds.size > 0) {
        return { added: false, removed: false, count: this.count(roomId) };
      }
    }
    const wasHidden = entry.hidden;
    const removed = room.delete(userId);
    const count = this.count(roomId);
    // Finalize only when EVERY occupant (including hidden DJ and ghost admins)
    // has left; otherwise the last listener leaving wipes the live DJ's
    // presence 30 s later and causes roomReaper to end an active broadcast.
    if (room.size === 0) this.scheduleFinalize(roomId);
    return { added: false, removed, count, hidden: wasHidden };
  }

  /** Number of active sockets tracked for `(roomId, userId)`. */
  userSocketCount(roomId: string, userId: string): number {
    return this.rooms.get(roomId)?.get(userId)?.socketIds.size ?? 0;
  }

  /** Total active sockets tracked across all entries in `roomId`. */
  activeSocketCount(roomId: string): number {
    const room = this.rooms.get(roomId);
    if (!room) return 0;
    let total = 0;
    for (const entry of room.values()) total += entry.socketIds.size;
    return total;
  }

  isPresent(roomId: string, userId: string): boolean {
    return this.rooms.get(roomId)?.has(userId) ?? false;
  }

  isGhost(roomId: string, userId: string): boolean {
    return this.rooms.get(roomId)?.get(userId)?.ghost ?? false;
  }

  /** Visible (non-ghost) viewer count. */
  count(roomId: string): number {
    const room = this.rooms.get(roomId);
    if (!room) return 0;
    let n = 0;
    for (const entry of room.values()) if (!entry.ghost && !entry.hidden) n++;
    return n;
  }

  /**
   * Ghost admins currently inside the room (count only, never identities).
   * Hidden insight: only the super-admin `/insights/rooms/:id` route reads it.
   */
  ghostCount(roomId: string): number {
    const room = this.rooms.get(roomId);
    if (!room) return 0;
    let n = 0;
    for (const entry of room.values()) if (entry.ghost) n++;
    return n;
  }

  counts(roomIds: string[]): Map<string, number> {
    const out = new Map<string, number>();
    for (const roomId of roomIds) out.set(roomId, this.count(roomId));
    return out;
  }

  /** Visible viewer ids (ghosts excluded), oldest first. */
  userIds(roomId: string): string[] {
    const room = this.rooms.get(roomId);
    if (!room) return [];
    return [...room.values()]
      .filter((entry) => !entry.ghost && !entry.hidden)
      .sort((a, b) => a.joinedAt - b.joinedAt)
      .map((entry) => entry.userId);
  }

  /** Visible entries with micOn hint used for the RTC mesh. */
  entries(roomId: string): PresenceEntry[] {
    const room = this.rooms.get(roomId);
    if (!room) return [];
    return [...room.values()].filter((e) => !e.ghost && !e.hidden).sort((a, b) => a.joinedAt - b.joinedAt);
  }

  totalListeners(): number {
    let total = 0;
    for (const roomId of this.rooms.keys()) total += this.count(roomId);
    return total;
  }

  touch(roomId: string, userId: string): void {
    const entry = this.rooms.get(roomId)?.get(userId);
    if (entry) entry.lastSeenAt = Date.now();
  }

  /** Records live hardware mic state from `rtc:announce` or server mute enforcement. */
  setLiveMic(
    roomId: string,
    userId: string,
    micOn: boolean,
    bumpSeq = false,
  ): { micOn: boolean; micSeq: number } | null {
    const entry = this.rooms.get(roomId)?.get(userId);
    if (!entry) return null;
    const changed = entry.liveMicOn !== micOn;
    entry.liveMicOn = micOn;
    entry.lastSeenAt = Date.now();
    if (bumpSeq || (micOn && changed)) {
      entry.micSeq += 1;
    }
    return { micOn: entry.liveMicOn, micSeq: entry.micSeq };
  }

  /** Reads live hardware mic state and sequence for a present peer. */
  getLiveMic(roomId: string, userId: string): { micOn: boolean | null; micSeq: number } {
    const entry = this.rooms.get(roomId)?.get(userId);
    if (!entry) return { micOn: null, micSeq: 0 };
    return { micOn: entry.liveMicOn, micSeq: entry.micSeq };
  }

  /** Clear presence for a room immediately (room ended / force stopped). */
  clear(roomId: string): string[] {
    clearRoomSeatDisconnectTimers(roomId);
    const room = this.rooms.get(roomId);
    if (!room) return [];
    const ids = [...room.keys()];
    this.rooms.delete(roomId);
    const timer = this.finalizeTimers.get(roomId);
    if (timer) {
      clearTimeout(timer);
      this.finalizeTimers.delete(roomId);
    }
    return ids;
  }

  onRoomFinalized(listener: (roomId: string, lastCount: number) => void): () => void {
    this.onFinalize.add(listener);
    return () => this.onFinalize.delete(listener);
  }

  private scheduleFinalize(roomId: string): void {
    if (this.finalizeTimers.has(roomId)) return;
    const timer = setTimeout(() => {
      this.finalizeTimers.delete(roomId);
      const room = this.rooms.get(roomId);
      if (room && room.size === 0) {
        this.rooms.delete(roomId);
        const lastCount = room.size;
        logger.debug('presence_room_finalized', { roomId, lastCount });
        for (const listener of this.onFinalize) {
          try {
            listener(roomId, lastCount);
          } catch (err) {
            logger.warn('presence_finalize_listener_error', { error: (err as Error).message });
          }
        }
      }
    }, FINALIZE_GRACE_MS);
    timer.unref?.();
    this.finalizeTimers.set(roomId, timer);
  }

  private sweep(): void {
    const cutoff = Date.now() - STALE_TTL_MS;
    for (const [roomId, room] of this.rooms) {
      for (const [userId, entry] of room) {
        // Connected sockets remain present until disconnect; only stale REST-only
        // entries with no active sockets are evicted by the 15-minute sweep.
        if (entry.lastSeenAt < cutoff && entry.socketIds.size === 0) room.delete(userId);
      }
      if (room.size === 0) this.rooms.delete(roomId);
    }
  }

  /** Test seam. */
  reset(): void {
    clearAllSeatDisconnectTimers();
    for (const timer of this.finalizeTimers.values()) clearTimeout(timer);
    this.finalizeTimers.clear();
    this.rooms.clear();
  }

  dispose(): void {
    if (this.sweeper) clearInterval(this.sweeper);
    this.sweeper = null;
    this.reset();
  }
}

/** Process-wide singleton. */
export const presence = new PresenceStore();
