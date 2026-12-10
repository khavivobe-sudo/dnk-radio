/**
 * Per-user online presence for direct messages (v3) & Admin Portal live
 * platform connection telemetry (v8.4 — Web App vs Mobile App).
 *
 * A user is "online" while at least one authenticated socket is connected OR
 * (for Admin Portal active-login visibility) has an authenticated HTTP request
 * within the last `HTTP_ACTIVE_WINDOW_MS` (120 s) without logging out.
 *
 * All maps are strictly in-memory soft state and bounded to avoid leaks.
 */
export type ClientPlatform = 'web' | 'android' | 'ios' | 'desktop' | 'unknown';

export interface SocketPresenceMeta {
  platform: ClientPlatform;
  connectedAt: number;
  lastActivityAt: number;
  isGhost: boolean;
  ip: string | null;
}

interface HttpPresenceEntry {
  platform: ClientPlatform;
  lastActivityAt: number;
  isGhost: boolean;
  ip: string | null;
}

function cleanPresenceIp(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  if (!trimmed || trimmed === 'unknown') return null;
  return trimmed.startsWith('::ffff:') ? trimmed.slice(7) : trimmed;
}

const HTTP_ACTIVE_WINDOW_MS = 120_000;
const LAST_SEEN_DB_FLUSH_INTERVAL_MS = 30_000;
const MAX_HTTP_ENTRIES = 50_000;

const connections = new Map<string, Map<string, SocketPresenceMeta>>();
const httpPresence = new Map<string, HttpPresenceEntry>();
const lastSeenDbFlush = new Map<string, number>();

export function presenceChannel(userId: string): string {
  return `presence-watch:${userId}`;
}

export function normalizeClientPlatform(raw: unknown): ClientPlatform | null {
  if (typeof raw !== 'string') return null;
  const v = raw.trim().toLowerCase();
  if (v === 'web' || v === 'browser' || v === 'webapp') return 'web';
  if (v === 'android') return 'android';
  if (v === 'ios' || v === 'iphone' || v === 'ipad') return 'ios';
  if (v === 'desktop' || v === 'windows' || v === 'macos' || v === 'linux') return 'desktop';
  return null;
}

export function detectClientPlatform(input: {
  explicitPlatform?: unknown;
  headerPlatform?: unknown;
  userAgent?: unknown;
  origin?: unknown;
}): ClientPlatform {
  const explicit = normalizeClientPlatform(input.explicitPlatform) ?? normalizeClientPlatform(input.headerPlatform);
  if (explicit) return explicit;

  const ua = typeof input.userAgent === 'string' ? input.userAgent.toLowerCase() : '';
  const origin = typeof input.origin === 'string' ? input.origin.trim() : '';

  // Flutter native clients (Dart/3.x) send no browser Origin header.
  if (ua.includes('dart/') || ua.includes('okhttp') || ua.includes('cfnetwork')) {
    if (ua.includes('iphone') || ua.includes('ipad') || ua.includes('darwin') || ua.includes('ios') || ua.includes('cfnetwork')) {
      return 'ios';
    }
    return 'android';
  }
  if (origin.startsWith('http://') || origin.startsWith('https://')) {
    return 'web';
  }
  if (ua.includes('mozilla/') || ua.includes('chrome/') || ua.includes('safari/') || ua.includes('firefox/') || ua.includes('edg/')) {
    return 'web';
  }
  if (ua.includes('android')) return 'android';
  if (ua.includes('iphone') || ua.includes('ipad') || ua.includes('ios')) return 'ios';
  return 'unknown';
}

/** Register a socket. Returns true when this is the user's first connection. */
export function markUserOnline(
  userId: string,
  socketId: string,
  opts: { platform?: ClientPlatform; isGhost?: boolean; ip?: string | null } = {},
): boolean {
  let map = connections.get(userId);
  if (!map) {
    map = new Map();
    connections.set(userId, map);
  }
  const first = map.size === 0;
  const now = Date.now();
  map.set(socketId, {
    platform: opts.platform ?? 'unknown',
    connectedAt: now,
    lastActivityAt: now,
    isGhost: Boolean(opts.isGhost),
    ip: cleanPresenceIp(opts.ip),
  });
  return first;
}

/** Bump socket activity timestamp (e.g. on `app:ping` or chat). */
export function touchSocketActivity(userId: string, socketId: string): void {
  const meta = connections.get(userId)?.get(socketId);
  if (meta) meta.lastActivityAt = Date.now();
}

/** Remove a socket. Returns true when the user has no connections left. */
export function markUserOffline(userId: string, socketId: string): boolean {
  const map = connections.get(userId);
  if (!map) return false;
  map.delete(socketId);
  if (map.size > 0) return false;
  connections.delete(userId);
  return true;
}

/** Record an authenticated HTTP request so Web/App sessions stay visible even between socket reconnects. */
export function touchHttpUserPresence(
  userId: string,
  opts: { platform?: ClientPlatform; isGhost?: boolean; ip?: string | null } = {},
): void {
  const now = Date.now();
  if (httpPresence.size >= MAX_HTTP_ENTRIES && !httpPresence.has(userId)) {
    pruneExpiredHttpPresence(now);
  }
  const prev = httpPresence.get(userId);
  const nextPlatform =
    opts.platform && opts.platform !== 'unknown'
      ? opts.platform
      : (prev?.platform ?? 'unknown');
  const nextIp = cleanPresenceIp(opts.ip) ?? prev?.ip ?? null;
  httpPresence.set(userId, {
    platform: nextPlatform,
    lastActivityAt: now,
    isGhost: Boolean(opts.isGhost),
    ip: nextIp,
  });
}

/** Clear HTTP presence immediately on logout/ban/session revocation. */
export function clearHttpUserPresence(userId: string): void {
  httpPresence.delete(userId);
  lastSeenDbFlush.delete(userId);
}

/**
 * Throttles DB `users.last_seen_at` updates to at most once every 30 s per user
 * during active HTTP/socket traffic so timestamps stay accurate without write storms.
 */
export function shouldFlushLastSeenDb(userId: string, now = Date.now()): boolean {
  const prev = lastSeenDbFlush.get(userId);
  if (prev !== undefined && now - prev < LAST_SEEN_DB_FLUSH_INTERVAL_MS) {
    return false;
  }
  if (lastSeenDbFlush.size >= MAX_HTTP_ENTRIES && !lastSeenDbFlush.has(userId)) {
    const cutoff = now - LAST_SEEN_DB_FLUSH_INTERVAL_MS * 2;
    for (const [uid, ts] of lastSeenDbFlush) {
      if (ts < cutoff) lastSeenDbFlush.delete(uid);
    }
  }
  lastSeenDbFlush.set(userId, now);
  return true;
}

/** Record an explicit DB `last_seen_at` write (login/logout/disconnect) to reset throttle. */
export function noteLastSeenDbWritten(userId: string, at = Date.now()): void {
  lastSeenDbFlush.set(userId, at);
}

function pruneExpiredHttpPresence(now = Date.now()): void {
  const cutoff = now - HTTP_ACTIVE_WINDOW_MS;
  for (const [uid, entry] of httpPresence) {
    if (entry.lastActivityAt < cutoff) httpPresence.delete(uid);
  }
}

export function hasSocketConnection(userId: string): boolean {
  return (connections.get(userId)?.size ?? 0) > 0;
}

export function isUserOnline(userId: string, now = Date.now()): boolean {
  if ((connections.get(userId)?.size ?? 0) > 0) return true;
  const httpEntry = httpPresence.get(userId);
  if (!httpEntry) return false;
  if (now - httpEntry.lastActivityAt > HTTP_ACTIVE_WINDOW_MS) {
    httpPresence.delete(userId);
    return false;
  }
  return true;
}

export interface UserLivePresenceMeta {
  isOnline: boolean;
  viaSocket: boolean;
  socketCount: number;
  platforms: ClientPlatform[];
  lastActivityAt: number | null;
  ip: string | null;
}

/** Per-user live presence snapshot (used by Admin Portal Member Inspector & tables). */
export function getUserLivePresenceMeta(userId: string, now = Date.now()): UserLivePresenceMeta {
  const sockMap = connections.get(userId);
  const platforms = new Set<ClientPlatform>();
  let socketCount = 0;
  let lastActivityAt: number | null = null;
  let latestIp: string | null = null;
  let latestIpAt = -1;

  if (sockMap && sockMap.size > 0) {
    for (const meta of sockMap.values()) {
      socketCount += 1;
      platforms.add(meta.platform);
      lastActivityAt = lastActivityAt === null ? meta.lastActivityAt : Math.max(lastActivityAt, meta.lastActivityAt);
      if (meta.ip && meta.lastActivityAt >= latestIpAt) {
        latestIp = meta.ip;
        latestIpAt = meta.lastActivityAt;
      }
    }
  }

  const httpEntry = httpPresence.get(userId);
  const httpActive = Boolean(httpEntry && now - httpEntry.lastActivityAt <= HTTP_ACTIVE_WINDOW_MS);
  if (httpEntry && !httpActive) {
    httpPresence.delete(userId);
  } else if (httpEntry && httpActive) {
    if (httpEntry.platform !== 'unknown' || platforms.size === 0) {
      platforms.add(httpEntry.platform);
    }
    lastActivityAt = lastActivityAt === null ? httpEntry.lastActivityAt : Math.max(lastActivityAt, httpEntry.lastActivityAt);
    if (httpEntry.ip && httpEntry.lastActivityAt >= latestIpAt) {
      latestIp = httpEntry.ip;
      latestIpAt = httpEntry.lastActivityAt;
    }
  }

  if (platforms.size > 1 && platforms.has('unknown')) {
    platforms.delete('unknown');
  }

  return {
    isOnline: socketCount > 0 || httpActive,
    viaSocket: socketCount > 0,
    socketCount,
    platforms: Array.from(platforms),
    lastActivityAt,
    ip: latestIp,
  };
}

export function onlineUserCount(): number {
  return connections.size;
}

export interface OnlineUserSnapshotItem {
  userId: string;
  platforms: ClientPlatform[];
  primaryPlatform: ClientPlatform;
  socketCount: number;
  connectedAt: number;
  lastActivityAt: number;
  viaSocket: boolean;
  ip: string | null;
}

export interface OnlinePlatformBreakdown {
  onlineUsersTotal: number;
  onlineWebUsers: number;
  onlineMobileUsers: number;
  onlineAndroidUsers: number;
  onlineIosUsers: number;
  onlineOtherUsers: number;
  activeSocketsTotal: number;
  activeSocketsWeb: number;
  activeSocketsMobile: number;
  users: OnlineUserSnapshotItem[];
}

/**
 * Computes real-time connected/logged-in user counts split by Web App vs Mobile App.
 * Deduplicates users who hold both WebSocket and recent HTTP activity.
 */
export function getOnlinePlatformBreakdown(now = Date.now()): OnlinePlatformBreakdown {
  pruneExpiredHttpPresence(now);

  let activeSocketsTotal = 0;
  let activeSocketsWeb = 0;
  let activeSocketsMobile = 0;

  const merged = new Map<
    string,
    {
      platforms: Set<ClientPlatform>;
      socketCount: number;
      connectedAt: number;
      lastActivityAt: number;
      viaSocket: boolean;
      ip: string | null;
      ipAt: number;
    }
  >();

  for (const [userId, sockMap] of connections) {
    let anyVisible = false;
    for (const meta of sockMap.values()) {
      if (meta.isGhost) continue;
      anyVisible = true;
      activeSocketsTotal += 1;
      if (meta.platform === 'web') activeSocketsWeb += 1;
      else if (meta.platform === 'android' || meta.platform === 'ios') activeSocketsMobile += 1;

      let entry = merged.get(userId);
      if (!entry) {
        entry = {
          platforms: new Set<ClientPlatform>(),
          socketCount: 0,
          connectedAt: meta.connectedAt,
          lastActivityAt: meta.lastActivityAt,
          viaSocket: true,
          ip: meta.ip,
          ipAt: meta.ip ? meta.lastActivityAt : -1,
        };
        merged.set(userId, entry);
      }
      entry.platforms.add(meta.platform);
      entry.socketCount += 1;
      entry.connectedAt = Math.min(entry.connectedAt, meta.connectedAt);
      entry.lastActivityAt = Math.max(entry.lastActivityAt, meta.lastActivityAt);
      if (meta.ip && meta.lastActivityAt >= entry.ipAt) {
        entry.ip = meta.ip;
        entry.ipAt = meta.lastActivityAt;
      }
    }
    if (!anyVisible) continue;
  }

  for (const [userId, httpEntry] of httpPresence) {
    if (httpEntry.isGhost) continue;
    const existing = merged.get(userId);
    if (existing) {
      if (httpEntry.platform !== 'unknown') existing.platforms.add(httpEntry.platform);
      existing.lastActivityAt = Math.max(existing.lastActivityAt, httpEntry.lastActivityAt);
      if (httpEntry.ip && httpEntry.lastActivityAt >= existing.ipAt) {
        existing.ip = httpEntry.ip;
        existing.ipAt = httpEntry.lastActivityAt;
      }
    } else {
      merged.set(userId, {
        platforms: new Set<ClientPlatform>([httpEntry.platform]),
        socketCount: 0,
        connectedAt: httpEntry.lastActivityAt,
        lastActivityAt: httpEntry.lastActivityAt,
        viaSocket: false,
        ip: httpEntry.ip,
        ipAt: httpEntry.ip ? httpEntry.lastActivityAt : -1,
      });
    }
  }

  let onlineWebUsers = 0;
  let onlineAndroidUsers = 0;
  let onlineIosUsers = 0;
  let onlineMobileUsers = 0;
  let onlineOtherUsers = 0;

  const users: OnlineUserSnapshotItem[] = [];

  for (const [userId, info] of merged) {
    // Strip 'unknown' when a concrete platform is already known for this user.
    if (info.platforms.size > 1 && info.platforms.has('unknown')) {
      info.platforms.delete('unknown');
    }
    const platforms = Array.from(info.platforms);
    const hasWeb = info.platforms.has('web');
    const hasAndroid = info.platforms.has('android');
    const hasIos = info.platforms.has('ios');
    const hasMobile = hasAndroid || hasIos;

    if (hasWeb) onlineWebUsers += 1;
    if (hasAndroid) onlineAndroidUsers += 1;
    if (hasIos) onlineIosUsers += 1;
    if (hasMobile) onlineMobileUsers += 1;
    if (!hasWeb && !hasMobile) onlineOtherUsers += 1;

    const primaryPlatform: ClientPlatform = hasAndroid
      ? 'android'
      : hasIos
        ? 'ios'
        : hasWeb
          ? 'web'
          : (platforms[0] ?? 'unknown');

    users.push({
      userId,
      platforms,
      primaryPlatform,
      socketCount: info.socketCount,
      connectedAt: info.connectedAt,
      lastActivityAt: info.lastActivityAt,
      viaSocket: info.viaSocket,
      ip: info.ip,
    });
  }

  users.sort((a, b) => b.lastActivityAt - a.lastActivityAt);

  return {
    onlineUsersTotal: merged.size,
    onlineWebUsers,
    onlineMobileUsers,
    onlineAndroidUsers,
    onlineIosUsers,
    onlineOtherUsers,
    activeSocketsTotal,
    activeSocketsWeb,
    activeSocketsMobile,
    users,
  };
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

/** Test helper: clears soft in-memory presence tables cleanly between isolated runs. */
export function resetAllUserPresence(): void {
  connections.clear();
  httpPresence.clear();
  lastSeenDbFlush.clear();
}
