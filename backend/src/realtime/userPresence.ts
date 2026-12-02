/**
 * Per-user online presence for direct messages (v3).
 *
 * A user is "online" while at least one authenticated socket is connected. The
 * registry is intentionally in-memory: presence is soft state and must be cheap
 * on the hot path. `users.last_seen_at` remains the durable fallback.
 *
 * Watchers subscribe by joining `presence-watch:<userId>`; connect/disconnect
 * transitions are then pushed to that channel only, so the fan-out stays O(1)
 * instead of broadcasting every heartbeat to every client.
 */
const connections = new Map<string, Set<string>>();

export function presenceChannel(userId: string): string {
  return `presence-watch:${userId}`;
}

/** Register a socket. Returns true when this is the user's first connection. */
export function markUserOnline(userId: string, socketId: string): boolean {
  let set = connections.get(userId);
  if (!set) {
    set = new Set();
    connections.set(userId, set);
  }
  const first = set.size === 0;
  set.add(socketId);
  return first;
}

/** Remove a socket. Returns true when the user has no connections left. */
export function markUserOffline(userId: string, socketId: string): boolean {
  const set = connections.get(userId);
  if (!set) return false;
  set.delete(socketId);
  if (set.size > 0) return false;
  connections.delete(userId);
  return true;
}

export function isUserOnline(userId: string): boolean {
  return (connections.get(userId)?.size ?? 0) > 0;
}

export function onlineUserCount(): number {
  return connections.size;
}

export interface UserPresenceState {
  userId: string;
  online: boolean;
  lastSeenAt: number;
}

export function presenceStates(ids: string[], lastSeen: Map<string, number>): UserPresenceState[] {
  return ids.map((userId) => ({
    userId,
    online: isUserOnline(userId),
    lastSeenAt: lastSeen.get(userId) ?? 0,
  }));
}
