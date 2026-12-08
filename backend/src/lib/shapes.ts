/**
 * DB row → API DTO mappers (contract §1). All batch loaders avoid N+1 queries.
 * Timestamps are stored as epoch-ms integers and serialized as ISO-8601 UTC.
 */
import type { Db, SqlParam, SqlParams } from '../db/types.ts';
import { ROOM_MAX_DURATION_MS, DJ_OFFLINE_AFTER_MS } from '../jobs/roomReaper.ts';
import { iso, nowMs } from './clock.ts';
import { isAdminRole, isGhostUser } from './roles.ts';
import { presence } from '../realtime/presence.ts';
import { isRoomKnownEnded } from '../realtime/liveLifecycle.ts';
import { isUserOnline } from '../realtime/userPresence.ts';

// ---------------------------------------------------------------------------
// helpers
// ---------------------------------------------------------------------------

export function inClause(values: Array<string | number>): { sql: string; params: SqlParams } {
  return { sql: values.map(() => '?').join(','), params: values as SqlParam[] };
}

function parseJson<T>(raw: string | null | undefined, fallback: T): T {
  if (raw === null || raw === undefined || raw === '') return fallback;
  try {
    return JSON.parse(raw) as T;
  } catch {
    return fallback;
  }
}

export function flag(value: number | boolean | null | undefined): boolean {
  return value === 1 || value === true;
}

export function uniqueStrings(values: Array<string | null | undefined>): string[] {
  const out: string[] = [];
  for (const v of values) if (v && !out.includes(v)) out.push(v);
  return out;
}

// ---------------------------------------------------------------------------
// Users
// ---------------------------------------------------------------------------

export interface UserRow {
  id: string;
  username: string;
  email: string | null;
  display_name: string;
  bio: string;
  avatar_url: string | null;
  cover_url: string | null;
  role: string;
  provider: string;
  password_hash: string | null;
  diamonds: number;
  coins: number;
  is_unlimited_diamonds: number;
  is_vfx_test_account?: number;
  ghost_mode: number;
  is_banned: number;
  ban_reason: string | null;
  ban_expires_at: number | null;
  level: number;
  xp: number;
  /** v3 VIP economy (nullable for fixtures / pre-migration rows). */
  vip_points?: number | null;
  vip_recharged_diamonds?: number | null;
  vip_tier?: number | null;
  vip_lifetime_spent?: number | null;
  vip_since?: number | null;
  created_at: number;
  last_seen_at: number;
  last_logout_at?: number | null;
  updated_at: number;
}

export interface UserStats {
  followerCount: number;
  followingCount: number;
  isFollowing: boolean;
  liveRoomId: string | null;
}

export interface UserPublicDto {
  id: string;
  username: string;
  displayName: string;
  bio: string;
  avatarUrl: string | null;
  coverUrl: string | null;
  role: string;
  isBanned: boolean;
  level: number;
  xp: number;
  vipTier: number;
  vipPoints: number;
  followerCount: number;
  followingCount: number;
  isFollowing: boolean;
  createdAt: string;
  lastSeenAt: string | null;
  lastLogoutAt?: string | null;
  isOnline: boolean;
  isLive: boolean;
  liveRoomId: string | null;
}

export interface UserPrivateDto {
  id: string;
  username: string;
  displayName: string;
  bio: string;
  avatarUrl: string | null;
  coverUrl: string | null;
  role: string;
  provider: string;
  diamonds: number;
  isUnlimitedDiamonds: boolean;
  isVfxTestAccount?: boolean;
  canGlobalBroadcast?: boolean;
  coins: number;
  ghostMode: boolean;
  isBanned: boolean;
  banReason: string | null;
  level: number;
  xp: number;
  vipTier: number;
  vipPoints: number;
  vipRechargedDiamonds?: number;
  followerCount: number;
  followingCount: number;
  isFollowing: boolean;
  createdAt: string;
  lastSeenAt: string;
  lastLogoutAt?: string | null;
}

export function emptyStats(): UserStats {
  return { followerCount: 0, followingCount: 0, isFollowing: false, liveRoomId: null };
}

/** Batch-compute follower/following/live-room stats for a set of users. */
export async function userStats(db: Db, ids: string[], viewerId?: string | null): Promise<Map<string, UserStats>> {
  const out = new Map<string, UserStats>();
  const unique = uniqueStrings(ids);
  for (const id of unique) out.set(id, emptyStats());
  if (unique.length === 0) return out;

  const inIds = inClause(unique);
  const [followers, following, followed, live] = await Promise.all([
    db.all<{ id: string; c: number }>(
      `SELECT following_id AS id, COUNT(*) AS c FROM follows WHERE following_id IN (${inIds.sql}) GROUP BY following_id`,
      inIds.params,
    ),
    db.all<{ id: string; c: number }>(
      `SELECT follower_id AS id, COUNT(*) AS c FROM follows WHERE follower_id IN (${inIds.sql}) GROUP BY follower_id`,
      inIds.params,
    ),
    viewerId
      ? db.all<{ following_id: string }>(
          `SELECT following_id FROM follows WHERE follower_id = ? AND following_id IN (${inIds.sql})`,
          [viewerId, ...inIds.params],
        )
      : Promise.resolve([] as Array<{ following_id: string }>),
    db.all<{ dj_id: string; id: string }>(
      `SELECT dj_id, id FROM rooms
        WHERE status = 'live' AND dj_id IN (${inIds.sql})
          AND dj_heartbeat_at IS NOT NULL AND dj_heartbeat_at >= ?`,
      [...inIds.params, nowMs() - DJ_OFFLINE_AFTER_MS],
    ),
  ]);
  for (const row of followers) {
    const stats = out.get(row.id);
    if (stats) stats.followerCount = Number(row.c);
  }
  for (const row of following) {
    const stats = out.get(row.id);
    if (stats) stats.followingCount = Number(row.c);
  }
  for (const row of followed) {
    const stats = out.get(row.following_id);
    if (stats) stats.isFollowing = true;
  }
  for (const row of live) {
    // Trust the authoritative SQL above, EXCEPT for a room this process has just
    // announced as ended. Between the `UPDATE rooms SET status='ended'` and this
    // read, a row can still be observed as `live`; without this guard a profile
    // DTO could keep rendering the red LIVE badge for one request right after the
    // DJ tapped "Kết thúc" — the exact flicker the owner reported.
    if (isRoomKnownEnded(row.id)) continue;
    const stats = out.get(row.dj_id);
    if (stats) stats.liveRoomId = row.id;
  }
  return out;
}

export function mapUserPublic(
  row: UserRow,
  stats: UserStats = emptyStats(),
  opts: { hideOnline?: boolean } = {},
): UserPublicDto {
  const hide = Boolean(opts.hideOnline);
  return {
    id: row.id,
    username: row.username,
    displayName: row.display_name,
    bio: row.bio ?? '',
    avatarUrl: row.avatar_url ?? null,
    coverUrl: row.cover_url ?? null,
    role: row.role,
    isBanned: flag(row.is_banned),
    level: Number(row.level ?? 1),
    xp: Number(row.xp ?? 0),
    vipTier: Number(row.vip_tier ?? 0),
    vipPoints: Number(row.vip_points ?? 0),
    followerCount: stats.followerCount,
    followingCount: stats.followingCount,
    isFollowing: stats.isFollowing,
    createdAt: iso(row.created_at) as string,
    lastSeenAt: hide ? null : (iso(row.last_seen_at) as string),
    lastLogoutAt: hide ? null : iso(row.last_logout_at ?? null),
    isOnline: hide ? false : isUserOnline(row.id),
    isLive: Boolean(stats.liveRoomId),
    liveRoomId: stats.liveRoomId,
  };
}

export function mapUserPrivate(row: UserRow, stats: UserStats = emptyStats()): UserPrivateDto {
  return {
    id: row.id,
    username: row.username,
    displayName: row.display_name,
    bio: row.bio ?? '',
    avatarUrl: row.avatar_url ?? null,
    coverUrl: row.cover_url ?? null,
    role: row.role,
    provider: row.provider,
    diamonds: Number(row.diamonds ?? 0),
    isUnlimitedDiamonds: flag(row.is_unlimited_diamonds) || flag(row.is_vfx_test_account),
    isVfxTestAccount: flag(row.is_vfx_test_account),
    canGlobalBroadcast: isAdminRole(row.role),
    coins: Number(row.coins ?? 0),
    ghostMode: flag(row.ghost_mode),
    isBanned: flag(row.is_banned),
    banReason: row.ban_reason ?? null,
    level: Number(row.level ?? 1),
    xp: Number(row.xp ?? 0),
    vipTier: Number(row.vip_tier ?? 0),
    vipPoints: Number(row.vip_points ?? 0),
    vipRechargedDiamonds: Number(row.vip_recharged_diamonds ?? row.vip_points ?? 0),
    followerCount: stats.followerCount,
    followingCount: stats.followingCount,
    isFollowing: stats.isFollowing,
    createdAt: iso(row.created_at) as string,
    lastSeenAt: iso(row.last_seen_at) as string,
    lastLogoutAt: iso(row.last_logout_at ?? null),
  };
}

export async function loadUserRows(db: Db, ids: string[]): Promise<Map<string, UserRow>> {
  const out = new Map<string, UserRow>();
  const unique = uniqueStrings(ids);
  if (unique.length === 0) return out;
  const inIds = inClause(unique);
  const rows = await db.all<UserRow>(`SELECT * FROM users WHERE id IN (${inIds.sql})`, inIds.params);
  for (const row of rows) out.set(row.id, row);
  return out;
}

export async function loadUserPublics(
  db: Db,
  ids: string[],
  viewerId?: string | null,
  viewerRole?: string | null,
): Promise<Map<string, UserPublicDto>> {
  const rows = await loadUserRows(db, ids);
  const keys = [...rows.keys()];
  const [stats, privacyRows] = await Promise.all([
    userStats(db, keys, viewerId),
    keys.length > 0
      ? (() => {
          const inIds = inClause(keys);
          return db
            .all<{ user_id: string; hide_online_status: number }>(
              `SELECT user_id, hide_online_status FROM privacy_settings WHERE user_id IN (${inIds.sql})`,
              inIds.params,
            )
            .catch(() => [] as Array<{ user_id: string; hide_online_status: number }>);
        })()
      : Promise.resolve([] as Array<{ user_id: string; hide_online_status: number }>),
  ]);
  const hiddenSet = new Set<string>();
  for (const p of privacyRows) {
    if (flag(p.hide_online_status)) hiddenSet.add(p.user_id);
  }
  const viewerIsAdmin = isAdminRole(viewerRole);
  const out = new Map<string, UserPublicDto>();
  for (const [id, row] of rows) {
    const isSelf = Boolean(viewerId && viewerId === id);
    const hideOnline = !isSelf && !viewerIsAdmin && (hiddenSet.has(id) || isGhostUser(row));
    out.set(id, mapUserPublic(row, stats.get(id), { hideOnline }));
  }
  return out;
}

export async function loadUserPublic(
  db: Db,
  id: string,
  viewerId?: string | null,
  viewerRole?: string | null,
): Promise<UserPublicDto | null> {
  return (await loadUserPublics(db, [id], viewerId, viewerRole)).get(id) ?? null;
}

export async function loadUserPrivate(db: Db, id: string, viewerId?: string | null): Promise<UserPrivateDto | null> {
  const row = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [id]);
  if (!row) return null;
  const stats = await userStats(db, [id], viewerId ?? null);
  return mapUserPrivate(row, stats.get(id));
}

// ---------------------------------------------------------------------------
// Rooms & seats
// ---------------------------------------------------------------------------

export interface RoomRow {
  id: string;
  dj_id: string;
  title: string;
  topic: string;
  cover_url: string | null;
  cover_scale?: number | null;
  status: string;
  max_listeners: number;
  like_total: number;
  gift_diamond_total: number;
  score: number;
  tags: string;
  started_at: number;
  ended_at: number | null;
  end_reason: string | null;
  created_at: number;
  announce_join?: number | null;
  /**
   * Last proof the DJ's app was alive in this room (v3.4.0).
   *
   * Optional because rows written before the column existed have no value, and
   * because a partial `SELECT` may omit it. `undefined` must be treated as "the
   * caller did not load it", not as "abandoned" — the freshness check lives in
   * `isRoomLive` where the clock is available.
   */
  dj_heartbeat_at?: number | null;
}

export interface SeatRow {
  room_id: string;
  seat_index: number;
  state: string;
  user_id: string | null;
  mic_muted: number;
  host_muted?: number;
  seat_locked?: number;
  last_heartbeat_at?: number | null;
  updated_at: number;
}

export interface RoomDjDto {
  id: string;
  username: string;
  displayName: string;
  avatarUrl: string | null;
  coverUrl: string | null;
}

export interface SeatDto {
  index: number;
  state: string;
  user: UserPublicDto | null;
  micMuted: boolean;
  hostMuted?: boolean;
  locked?: boolean;
}

export interface RoomDto {
  id: string;
  title: string;
  topic: string;
  coverUrl: string | null;
  /** Optional DJ display scale for the exact 2:3 live cover frame (0.65..1.0, default 1.0). */
  coverScale?: number;
  dj: RoomDjDto;
  status: string;
  maxListeners: number;
  listenerCount: number;
  likeTotal: number;
  giftDiamondTotal: number;
  score: number;
  seats: SeatDto[];
  startedAt: string | null;
  endedAt: string | null;
  tags: string[];
  announceJoin: boolean;
  /**
   * Unix-ms at which the 5-hour cap force-ends this room (v3.5.1).
   * Null for a room that already ended. Additive: old clients ignore it.
   */
  expiresAtMs?: number | null;
  /**
   * True while the DJ holds a live socket right now (v7.0.0).
   *
   * `status === 'live'` alone is not enough to draw a room: an abandoned room
   * keeps that status until the heartbeat cutoff or the reaper catches up. This
   * flag comes from the in-memory presence registry, so the lobby can hide a
   * dead card instantly instead of waiting for the sweep. Additive — a client
   * that ignores it behaves exactly as before.
   */
  djOnline?: boolean;
  /** v7.2: user IDs of room managers appointed by the DJ (max 3). */
  managerIds: string[];
}

export function mapSeat(row: SeatRow, user: UserPublicDto | null): SeatDto {
  return {
    index: Number(row.seat_index),
    state: flag(row.seat_locked) && row.state === 'empty' ? 'locked' : row.state,
    user: row.state === 'occupied' ? user : null,
    micMuted: flag(row.mic_muted) || flag(row.host_muted),
    hostMuted: flag(row.host_muted),
    locked: flag(row.seat_locked),
  };
}

export function mapRoom(
  row: RoomRow,
  dj: RoomDjDto,
  seats: SeatDto[],
  listenerCount: number,
  managerIds: string[] = [],
): RoomDto {
  const rawScale = Number(row.cover_scale);
  const coverScale = Number.isFinite(rawScale) ? Math.min(1, Math.max(0.65, rawScale)) : 1;
  return {
    id: row.id,
    title: row.title,
    topic: row.topic ?? '',
    coverUrl: row.cover_url ?? null,
    coverScale,
    dj,
    status: row.status,
    maxListeners: Number(row.max_listeners),
    listenerCount,
    likeTotal: Number(row.like_total),
    giftDiamondTotal: Number(row.gift_diamond_total),
    score: Number(row.score),
    seats,
    startedAt: iso(row.started_at),
    endedAt: iso(row.ended_at),
    tags: parseJson<string[]>(row.tags, []),
    announceJoin: flag(row.announce_join ?? 1),
    // Computed here (not read from a column) so the cap has exactly one
    // definition — ROOM_MAX_DURATION_MS in jobs/roomReaper.ts.
    expiresAtMs: row.status === 'live' && row.started_at
      ? Number(row.started_at) + ROOM_MAX_DURATION_MS
      : null,
    // Presence is in-memory and therefore only meaningful in the process that
    // owns the socket. When the registry has never heard of the room (a fresh
    // process, a test that seeded rows directly) we fall back to `true` rather
    // than falsely reporting an abandoned room.
    djOnline: row.status === 'live' ? presence.count(row.id) > 0 || presence.isPresent(row.id, row.dj_id) : false,
    managerIds,
  };
}

function mapDj(row: UserRow): RoomDjDto {
  return {
    id: row.id,
    username: row.username,
    displayName: row.display_name,
    avatarUrl: row.avatar_url ?? null,
    coverUrl: row.cover_url ?? null,
  };
}

export async function loadSeatsForRooms(db: Db, roomIds: string[]): Promise<Map<string, SeatRow[]>> {
  const out = new Map<string, SeatRow[]>();
  const unique = uniqueStrings(roomIds);
  for (const id of unique) out.set(id, []);
  if (unique.length === 0) return out;
  const inIds = inClause(unique);
  const rows = await db.all<SeatRow>(
    `SELECT * FROM seats WHERE room_id IN (${inIds.sql}) ORDER BY room_id, seat_index`,
    inIds.params,
  );
  for (const row of rows) {
    const list = out.get(row.room_id);
    if (list) list.push(row);
    else out.set(row.room_id, [row]);
  }
  return out;
}

export async function loadManagersForRooms(db: Db, roomIds: string[]): Promise<Map<string, string[]>> {
  const out = new Map<string, string[]>();
  const unique = uniqueStrings(roomIds);
  for (const id of unique) out.set(id, []);
  if (unique.length === 0) return out;
  const inIds = inClause(unique);
  try {
    const rows = await db.all<{ room_id: string; user_id: string }>(
      `SELECT room_id, user_id FROM room_managers WHERE room_id IN (${inIds.sql}) ORDER BY created_at ASC`,
      inIds.params,
    );
    for (const row of rows) {
      const list = out.get(row.room_id);
      if (list) list.push(row.user_id);
      else out.set(row.room_id, [row.user_id]);
    }
  } catch {
    // Table absent on partial schema fixture — treat as empty.
  }
  return out;
}

/** Batch-load complete Room DTOs (DJ summary, seats, live listener counts). */
export async function loadRoomDtos(
  db: Db,
  rows: RoomRow[],
  viewerId?: string | null,
): Promise<RoomDto[]> {
  if (rows.length === 0) return [];
  const roomIds = rows.map((r) => r.id);
  const [djRows, seatsByRoom, managersByRoom] = await Promise.all([
    loadUserRows(db, rows.map((r) => r.dj_id)),
    loadSeatsForRooms(db, roomIds),
    loadManagersForRooms(db, roomIds),
  ]);
  const counts = presence.counts(roomIds);

  // Occupant public users for every seat across all rooms (single batch).
  const occupantIds = [...seatsByRoom.values()].flatMap((list) =>
    list.filter((s) => s.state === 'occupied' && s.user_id).map((s) => s.user_id as string),
  );
  const occupants = await loadUserPublics(db, occupantIds, viewerId);

  const out: RoomDto[] = [];
  for (const row of rows) {
    const djRow = djRows.get(row.dj_id);
    const dj: RoomDjDto = djRow
      ? mapDj(djRow)
      : { id: row.dj_id, username: 'unknown', displayName: 'Unknown', avatarUrl: null, coverUrl: null };
    const seatRows = seatsByRoom.get(row.id) ?? [];
    const byIndex = new Map<number, SeatRow>();
    let maxIdx = 2;
    for (const seat of seatRows) {
      const idx = Number(seat.seat_index);
      byIndex.set(idx, seat);
      if (idx > maxIdx) maxIdx = idx;
    }
    const seats: SeatDto[] = [];
    for (let i = 0; i <= maxIdx; i += 1) {
      const seat = byIndex.get(i);
      if (seat) {
        const user = seat.user_id ? occupants.get(seat.user_id) ?? null : null;
        seats.push(mapSeat(seat, user));
      } else {
        seats.push({ index: i, state: 'empty', user: null, micMuted: false });
      }
    }
    out.push(
      mapRoom(
        row,
        dj,
        seats,
        row.status === 'live' ? (counts.get(row.id) ?? 0) : 0,
        managersByRoom.get(row.id) ?? [],
      ),
    );
  }
  return out;
}

export async function loadSeatDtos(db: Db, roomId: string, viewerId?: string | null): Promise<SeatDto[]> {
  const map = await loadSeatsForRooms(db, [roomId]);
  const rows = map.get(roomId) ?? [];
  const occupants = await loadUserPublics(
    db,
    rows.filter((s) => s.state === 'occupied' && s.user_id).map((s) => s.user_id as string),
    viewerId,
  );
  const byIndex = new Map<number, SeatRow>();
  let maxIdx = 2;
  for (const row of rows) {
    const idx = Number(row.seat_index);
    byIndex.set(idx, row);
    if (idx > maxIdx) maxIdx = idx;
  }
  const seats: SeatDto[] = [];
  for (let i = 0; i <= maxIdx; i += 1) {
    const seat = byIndex.get(i);
    seats.push(
      seat
        ? mapSeat(seat, seat.user_id ? occupants.get(seat.user_id) ?? null : null)
        : { index: i, state: 'empty', user: null, micMuted: false },
    );
  }
  return seats;
}

export async function loadRoomDto(db: Db, row: RoomRow, viewerId?: string | null): Promise<RoomDto> {
  const [dto] = await loadRoomDtos(db, [row], viewerId);
  return dto;
}

export async function findRoom(db: Db, roomId: string): Promise<RoomRow | null> {
  return db.one<RoomRow>('SELECT * FROM rooms WHERE id = ?', [roomId]);
}

// ---------------------------------------------------------------------------
// Gifts
// ---------------------------------------------------------------------------

export interface GiftRow {
  code: string;
  name: string;
  description: string;
  diamonds: number;
  emoji: string;
  effect: string;
  sound_url: string | null;
  rarity: string;
  enabled: number;
  duration_ms: number;
  sort_order: number;
  created_at: number;
  render_type?: string | null;
  priority?: number | null;
  audio_volume?: number | null;
}

export interface GiftDefDto {
  code: string;
  name: string;
  description: string;
  diamonds: number;
  emoji: string;
  effect: string;
  soundUrl: string | null;
  rarity: string;
  enabled: boolean;
  // ---- v7.3 five-gift contract fields ----
  /** Same as `code`. */
  id?: string;
  /** Same as `diamonds` (1 diamond == 1 xu). */
  price?: number;
  renderType?: string;
  priority?: number;
  audioVolume?: number;

  // ---- additive: server-driven render assets (contract PROMPT §3.4) --------
  // Only the CATALOG response fills these in (see services/gifts.ts). They are
  // intentionally absent from `gift:event` payloads: the app resolves render
  // assets from its cached catalog by `gift.code` (that is what allows preload
  // before the gift is sent). Every field is optional so old clients ignore it.
  /** Gift animation length in ms (catalog-level; also present on GiftEventDto). */
  durationMs?: number;
  /** Which renderer the best available tier uses. `puppet` = legacy fallback. */
  renderer?: GiftRenderer;
  /** Quality tiers keyed by device class; `{}` when only the puppet exists. */
  assetTiers?: GiftAssetTierMap;
  /** Minimum app build that understands `renderer`; null when not applicable. */
  minAppVersion?: string | null;
  /**
   * v3.4.0: the gift is rendered by a code-painted scene in the app (tier 4).
   * Additive: old clients ignore the field and fall back to their puppet path.
   */
  painted?: boolean;
}

/** `video` = full-screen MP4; `puppet` = the in-app CustomPainter character. */
export type GiftRenderer = 'video' | 'puppet';

/** Static URL prefix for gift render assets (served by app.ts). */
export const GIFT_ASSETS_URL_PREFIX = '/gift-assets';

/**
 * Smallest app build that understands `renderer`/`assetTiers`.
 * Bump together with the Flutter build that first ships `GiftVideoEffect`.
 */
export const GIFT_ASSETS_MIN_APP_VERSION = '1.1.0';

export type GiftAssetTierName = 'high' | 'mid' | 'low';

/** Stable tier order used by the API (JSON object key order). */
export const GIFT_ASSET_TIER_NAMES: GiftAssetTierName[] = ['high', 'mid', 'low'];

export interface GiftAssetTierDto {
  renderer: GiftRenderer;
  videoUrl: string | null;
  audioUrl: string | null;
  bytes: number | null;
  width: number | null;
  height: number | null;
  fps: number | null;
}

/** `{ high?, mid?, low? }` — empty object when the gift only has a puppet. */
export type GiftAssetTierMap = Partial<Record<GiftAssetTierName, GiftAssetTierDto>>;

export interface GiftAssetTierRow {
  gift_code: string;
  tier: string;
  renderer: string;
  video_url: string | null;
  audio_url: string | null;
  bytes: number | null;
  width: number | null;
  height: number | null;
  fps: number | null;
  updated_at: number | null;
}

function mapGiftAssetTier(row: GiftAssetTierRow): GiftAssetTierDto {
  return {
    renderer: row.renderer === 'video' ? 'video' : 'puppet',
    videoUrl: row.video_url ?? null,
    audioUrl: row.audio_url ?? null,
    bytes: row.bytes === null || row.bytes === undefined ? null : Number(row.bytes),
    width: row.width === null || row.width === undefined ? null : Number(row.width),
    height: row.height === null || row.height === undefined ? null : Number(row.height),
    fps: row.fps === null || row.fps === undefined ? null : Number(row.fps),
  };
}

/**
 * Batch-load `gift_asset_tiers` for a set of gift codes (single query, no N+1).
 * Codes without rows are simply absent from the map → callers fall back to
 * `renderer: 'puppet'`, `assetTiers: {}`.
 */
export async function loadGiftAssetTiers(
  db: Db,
  codes: string[],
): Promise<Map<string, GiftAssetTierMap>> {
  const out = new Map<string, GiftAssetTierMap>();
  const unique = uniqueStrings(codes);
  if (unique.length === 0) return out;
  const inCodes = inClause(unique);
  const rows = await db.all<GiftAssetTierRow>(
    `SELECT * FROM gift_asset_tiers WHERE gift_code IN (${inCodes.sql})`,
    inCodes.params,
  );
  for (const row of rows) {
    const current = out.get(row.gift_code) ?? {};
    if (!GIFT_ASSET_TIER_NAMES.includes(row.tier as GiftAssetTierName)) continue;
    current[row.tier as GiftAssetTierName] = mapGiftAssetTier(row);
    out.set(row.gift_code, current);
  }
  // Normalise key order (high → mid → low) so responses are deterministic.
  for (const [code, tiers] of out) {
    const ordered: GiftAssetTierMap = {};
    for (const name of GIFT_ASSET_TIER_NAMES) {
      const tier = tiers[name];
      if (tier) ordered[name] = tier;
    }
    out.set(code, ordered);
  }
  return out;
}


export interface GiftEventDto {
  eventId: string;
  roomId: string;
  gift: GiftDefDto;
  count: number;
  sender: UserPublicDto;
  receiver: UserPublicDto;
  startsAtMs: number;
  durationMs: number;
  likeBoost: number;
  /** v3: combo / VIP discount / lucky-bonus metadata (additive, optional for old events). */
  comboId?: string | null;
  comboSeq?: number | null;
  paidDiamonds?: number;
  discountPct?: number;
  bonusMultiplier?: number;
  luckyBonusDiamonds?: number;
  /**
   * How many gifts the sender has chained in this combo window.
   *
   * Resolved *after* the money transaction commits — the counter is not part of
   * the charge — so a replay reads the value that was announced, from the outbox
   * payload, rather than the live counter.
   */
  comboCount?: number;
  /** v7.3: `roomId:senderId:receiverId:giftId`. */
  comboKey?: string;
  serverTimeMs?: number;
}

export function mapGiftDef(row: GiftRow): GiftDefDto {
  return {
    code: row.code,
    name: row.name,
    description: row.description ?? '',
    diamonds: Number(row.diamonds),
    emoji: row.emoji ?? '',
    effect: row.effect ?? 'none',
    soundUrl: row.sound_url ?? null,
    rarity: row.rarity ?? 'common',
    enabled: flag(row.enabled),
    id: row.code,
    price: Number(row.diamonds),
    renderType: row.render_type ?? 'COMBO_TOAST',
    durationMs: Number(row.duration_ms ?? 0),
    priority: Number(row.priority ?? 1),
    audioVolume: Number(row.audio_volume ?? 0.5),
  };
}

export async function loadGiftDefs(db: Db, codes: string[]): Promise<Map<string, GiftRow>> {
  const out = new Map<string, GiftRow>();
  const unique = uniqueStrings(codes);
  if (unique.length === 0) return out;
  const inCodes = inClause(unique);
  const rows = await db.all<GiftRow>(`SELECT * FROM gifts WHERE code IN (${inCodes.sql})`, inCodes.params);
  for (const row of rows) out.set(row.code, row);
  return out;
}

// ---------------------------------------------------------------------------
// Chat messages
// ---------------------------------------------------------------------------

export interface MessageRow {
  id: string;
  room_id: string;
  user_id: string | null;
  type: string;
  text: string | null;
  image_url: string | null;
  media_url?: string | null;
  duration_ms?: number | null;
  gift_code: string | null;
  gift_count: number | null;
  gift_receiver_id: string | null;
  client_msg_id: string | null;
  created_at: number;
}

export interface ChatGiftDto {
  code: string;
  name: string;
  count: number;
  receiver: UserPublicDto | null;
}

export interface ChatMessageDto {
  id: string;
  roomId: string;
  type: string;
  text: string | null;
  imageUrl: string | null;
  mediaUrl: string | null;
  durationMs: number;
  user: UserPublicDto | null;
  gift: ChatGiftDto | null;
  createdAt: string;
}

export async function loadChatMessageDtos(db: Db, rows: MessageRow[]): Promise<ChatMessageDto[]> {
  if (rows.length === 0) return [];
  const userIds = rows.flatMap((r) => [r.user_id, r.gift_receiver_id].filter((v): v is string => Boolean(v)));
  const [users, gifts] = await Promise.all([
    loadUserPublics(db, userIds),
    loadGiftDefs(db, rows.map((r) => r.gift_code).filter((v): v is string => Boolean(v))),
  ]);
  return rows.map((row) => {
    const giftRow = row.gift_code ? gifts.get(row.gift_code) : null;
    return {
      id: row.id,
      roomId: row.room_id,
      type: row.type,
      text: row.text ?? null,
      imageUrl: row.image_url ?? null,
      mediaUrl: row.media_url ?? row.image_url ?? null,
      durationMs: Number(row.duration_ms ?? 0),
      user: row.user_id ? users.get(row.user_id) ?? null : null,
      gift:
        giftRow && row.gift_receiver_id
          ? {
              code: giftRow.code,
              name: giftRow.name,
              count: Number(row.gift_count ?? 1),
              receiver: users.get(row.gift_receiver_id) ?? null,
            }
          : null,
      createdAt: iso(row.created_at) as string,
    };
  });
}

// ---------------------------------------------------------------------------
// Notifications
// ---------------------------------------------------------------------------

export interface NotificationRow {
  id: string;
  user_id: string;
  type: string;
  title: string;
  body: string;
  data: string;
  read: number;
  created_at: number;
}

export interface NotificationActorDto {
  id: string;
  displayName: string;
  avatarUrl: string | null;
}

export interface NotificationDto {
  id: string;
  type: string;
  title: string;
  body: string;
  data: Record<string, unknown>;
  read: boolean;
  createdAt: string;
  /** Who triggered the notification (null for system). */
  actor: NotificationActorDto | null;
}

function toActor(value: unknown): NotificationActorDto | null {
  if (!value || typeof value !== 'object') return null;
  const candidate = value as Partial<NotificationActorDto>;
  if (typeof candidate.id !== 'string' || typeof candidate.displayName !== 'string') return null;
  return {
    id: candidate.id,
    displayName: candidate.displayName,
    avatarUrl: typeof candidate.avatarUrl === 'string' ? candidate.avatarUrl : null,
  };
}

export function mapNotification(row: NotificationRow): NotificationDto {
  const raw = parseJson<Record<string, unknown>>(row.data, {});
  const actor = toActor(raw.actor);
  const data = { ...raw };
  delete data.actor;
  return {
    id: row.id,
    type: row.type,
    title: row.title,
    body: row.body ?? '',
    data,
    read: flag(row.read),
    createdAt: iso(row.created_at) as string,
    actor,
  };
}

// ---------------------------------------------------------------------------
// Reports
// ---------------------------------------------------------------------------

export interface ReportRow {
  id: string;
  reporter_id: string;
  target_type: string;
  target_id: string;
  target_label: string;
  reason: string;
  description: string | null;
  screenshot_url: string | null;
  status: string;
  resolution_action: string | null;
  admin_note: string | null;
  resolved_by: string | null;
  created_at: number;
  resolved_at: number | null;
}

export interface ReportDto {
  id: string;
  reporter: UserPublicDto | null;
  targetType: string;
  targetId: string;
  targetLabel: string;
  reason: string;
  description: string | null;
  screenshotUrl: string | null;
  status: string;
  resolutionAction: string | null;
  adminNote: string | null;
  createdAt: string;
  resolvedAt: string | null;
  resolvedBy: string | null;
}

export async function loadReportDtos(db: Db, rows: ReportRow[]): Promise<ReportDto[]> {
  if (rows.length === 0) return [];
  const users = await loadUserPublics(db, rows.map((r) => r.reporter_id));
  return rows.map((row) => ({
    id: row.id,
    reporter: users.get(row.reporter_id) ?? null,
    targetType: row.target_type,
    targetId: row.target_id,
    targetLabel: row.target_label,
    reason: row.reason,
    description: row.description ?? null,
    screenshotUrl: row.screenshot_url ?? null,
    status: row.status,
    resolutionAction: row.resolution_action ?? null,
    adminNote: row.admin_note ?? null,
    createdAt: iso(row.created_at) as string,
    resolvedAt: iso(row.resolved_at),
    resolvedBy: row.resolved_by ?? null,
  }));
}

export async function loadReportDto(db: Db, row: ReportRow): Promise<ReportDto> {
  const [dto] = await loadReportDtos(db, [row]);
  return dto;
}

// ---------------------------------------------------------------------------
// Transactions
// ---------------------------------------------------------------------------

export interface TransactionRow {
  id: string;
  user_id: string;
  type: string;
  amount: number;
  balance_after: number;
  currency: string;
  description: string;
  room_id: string | null;
  counterparty_id: string | null;
  gift_event_id: string | null;
  created_at: number;
}

export interface TransactionDto {
  id: string;
  type: string;
  amount: number;
  balanceAfter: number;
  currency: string;
  description: string;
  roomId: string | null;
  counterparty: UserPublicDto | null;
  createdAt: string;
}

export async function loadTransactionDtos(db: Db, rows: TransactionRow[]): Promise<TransactionDto[]> {
  if (rows.length === 0) return [];
  const users = await loadUserPublics(
    db,
    rows.map((r) => r.counterparty_id).filter((v): v is string => Boolean(v)),
  );
  return rows.map((row) => ({
    id: row.id,
    type: row.type,
    amount: Number(row.amount),
    balanceAfter: Number(row.balance_after),
    currency: row.currency ?? 'diamond',
    description: row.description ?? '',
    roomId: row.room_id ?? null,
    counterparty: row.counterparty_id ? users.get(row.counterparty_id) ?? null : null,
    createdAt: iso(row.created_at) as string,
  }));
}

// ---------------------------------------------------------------------------
// Posts & comments
// ---------------------------------------------------------------------------

/** Post visibility. `followers` hides the body from non-followers. */
export const POST_VISIBILITIES = ['public', 'followers'] as const;
export type PostVisibility = (typeof POST_VISIBILITIES)[number];

export interface PostRow {
  id: string;
  author_id: string;
  content: string;
  mood: string;
  image_urls: string;
  like_count: number;
  comment_count: number;
  deleted: number;
  archived_at?: number | null;
  /** v3.9.0 — optional community id; private communities restrict visibility to members. */
  community_id?: string | null;
  /** Cheap share counter, kept in sync by `socialDiscovery.sharePost`. */
  share_count?: number | null;
  /** v5.1.0 — `public` | `followers`; absent on rows read before the column existed. */
  visibility?: string | null;
  /** v7.2 — unix-ms when the author last edited the caption. */
  edited_at?: number | null;
  created_at: number;
}

export interface PostDto {
  id: string;
  author: UserPublicDto | null;
  content: string;
  mood: string;
  imageUrls: string[];
  likeCount: number;
  commentCount: number;
  likedByMe: boolean;
  savedByMe: boolean;
  createdAt: string;
  /** v7.2 — ISO timestamp when caption was edited, null otherwise. */
  editedAt: string | null;
  /** v5.1.0 — always present so a client can render the author-facing badge. */
  visibility: PostVisibility;
  /**
   * v5.1.0 — true when this post is `followers`-only and the viewer does not
   * follow its author. The body (caption + media) is then withheld server-side,
   * so this flag is the *only* thing a locked card can render.
   */
  isLocked: boolean;
  /** v8.0.0 — 1 💎 non-refundable bouquet appreciation tips sent in post comments. */
  bouquetCount: number;
  viewerSentBouquet: boolean;
}

export async function loadPostDtos(db: Db, rows: PostRow[], viewerId?: string | null): Promise<PostDto[]> {
  if (rows.length === 0) return [];
  const authors = await loadUserPublics(
    db,
    rows.map((r) => r.author_id),
    viewerId,
  );
  let liked = new Set<string>();
  let saved = new Set<string>();
  const bouquetCounts = new Map<string, number>();
  let bouquetSent = new Set<string>();
  if (rows.length > 0) {
    const ids = inClause(rows.map((r) => r.id));
    const bRows = await db.all<{ post_id: string; c: number }>(
      `SELECT post_id, COUNT(*) AS c FROM post_bouquet_tips WHERE post_id IN (${ids.sql}) GROUP BY post_id`,
      ids.params,
    );
    for (const r of bRows) bouquetCounts.set(r.post_id, Number(r.c));
    if (viewerId) {
      const likedRows = await db.all<{ post_id: string }>(
        `SELECT post_id FROM post_likes WHERE user_id = ? AND post_id IN (${ids.sql})`,
        [viewerId, ...ids.params],
      );
      liked = new Set(likedRows.map((r) => r.post_id));
      const savedRows = await db.all<{ post_id: string }>(
        `SELECT post_id FROM post_saves WHERE user_id = ? AND post_id IN (${ids.sql})`,
        [viewerId, ...ids.params],
      );
      saved = new Set(savedRows.map((r) => r.post_id));
      const myBouquets = await db.all<{ post_id: string }>(
        `SELECT post_id FROM post_bouquet_tips WHERE sender_id = ? AND post_id IN (${ids.sql})`,
        [viewerId, ...ids.params],
      );
      bouquetSent = new Set(myBouquets.map((r) => r.post_id));
    }
  }

  // One query for "which of these authors does the viewer follow", so a page of
  // followers-only posts costs one extra read rather than one per row.
  const lockedAuthorIds = new Set(
    rows.filter((r) => r.visibility === 'followers').map((r) => r.author_id),
  );
  const followed = new Set<string>();
  if (viewerId && lockedAuthorIds.size > 0) {
    const authors_ = [...lockedAuthorIds];
    const ids = inClause(authors_);
    const followRows = await db.all<{ following_id: string }>(
      `SELECT following_id FROM follows WHERE follower_id = ? AND following_id IN (${ids.sql})`,
      [viewerId, ...ids.params],
    );
    for (const row of followRows) followed.add(row.following_id);
  }

  // Defense-in-depth: batch-check private communities (`is_public = 0`) so a
  // private group post can NEVER leak its caption or media to a non-member.
  const communityIds = uniqueStrings(rows.map((r) => r.community_id));
  const lockedCommunities = new Set<string>();
  if (communityIds.length > 0) {
    const cIn = inClause(communityIds);
    const privComms = await db.all<{ id: string; owner_id: string }>(
      `SELECT id, owner_id FROM communities WHERE is_public = 0 AND id IN (${cIn.sql})`,
      cIn.params,
    );
    if (privComms.length > 0) {
      const privIds = privComms.map((c) => c.id);
      const memberSet = new Set<string>();
      if (viewerId) {
        const pIn = inClause(privIds);
        const memRows = await db.all<{ community_id: string }>(
          `SELECT community_id FROM community_members WHERE user_id = ? AND community_id IN (${pIn.sql})`,
          [viewerId, ...pIn.params],
        );
        for (const m of memRows) memberSet.add(m.community_id);
      }
      for (const c of privComms) {
        if (!viewerId || (c.owner_id !== viewerId && !memberSet.has(c.id))) {
          lockedCommunities.add(c.id);
        }
      }
    }
  }

  return rows.map((row) => {
    const visibility: PostVisibility = row.visibility === 'followers' ? 'followers' : 'public';
    // The author always sees their own post; a follower sees it too. Everyone
    // else gets a locked shell with no caption and no media.
    const isLocked =
      visibility === 'followers' &&
      viewerId !== null &&
      viewerId !== undefined &&
      row.author_id !== viewerId &&
      !followed.has(row.author_id);
    // Anonymous visitors are treated like non-followers: a `followers` post is
    // published to a follow graph they are not part of, so it must stay shut.
    const lockedForVisitor = visibility === 'followers' && (viewerId === null || viewerId === undefined);
    const lockedForCommunity = Boolean(row.community_id && lockedCommunities.has(row.community_id));
    const locked = isLocked || lockedForVisitor || lockedForCommunity;
    return {
      id: row.id,
      author: authors.get(row.author_id) ?? null,
      content: locked ? '' : row.content,
      mood: locked ? 'neutral' : (row.mood ?? 'neutral'),
      imageUrls: locked ? [] : parseJson<string[]>(row.image_urls, []),
      likeCount: Number(row.like_count),
      commentCount: Number(row.comment_count),
      likedByMe: liked.has(row.id),
      savedByMe: saved.has(row.id),
      createdAt: iso(row.created_at) as string,
      editedAt: locked ? null : iso(row.edited_at ?? null),
      visibility,
      isLocked: locked,
      bouquetCount: locked ? 0 : (bouquetCounts.get(row.id) ?? 0),
      viewerSentBouquet: locked ? false : bouquetSent.has(row.id),
    };
  });
}

export interface CommentRow {
  id: string;
  post_id: string;
  author_id: string;
  content: string;
  parent_id?: string | null;
  like_count?: number | null;
  deleted: number;
  created_at: number;
}

export interface CommentDto {
  id: string;
  postId: string;
  parentId: string | null;
  author: UserPublicDto | null;
  content: string;
  likeCount: number;
  likedByMe: boolean;
  replies: CommentDto[];
  createdAt: string;
}

export async function loadCommentDtos(
  db: Db,
  rows: CommentRow[],
  viewerId?: string | null,
): Promise<CommentDto[]> {
  if (rows.length === 0) return [];
  const authors = await loadUserPublics(db, rows.map((r) => r.author_id));
  let liked = new Set<string>();
  if (viewerId && rows.length > 0) {
    const ids = inClause(rows.map((r) => r.id));
    const likedRows = await db.all<{ comment_id: string }>(
      `SELECT comment_id FROM comment_likes WHERE user_id = ? AND comment_id IN (${ids.sql})`,
      [viewerId, ...ids.params],
    );
    liked = new Set(likedRows.map((r) => r.comment_id));
  }
  return rows.map((row) => ({
    id: row.id,
    postId: row.post_id,
    parentId: row.parent_id ?? null,
    author: authors.get(row.author_id) ?? null,
    content: row.content,
    likeCount: Number(row.like_count ?? 0),
    likedByMe: liked.has(row.id),
    replies: [],
    createdAt: iso(row.created_at) as string,
  }));
}

// ---------------------------------------------------------------------------
// Wallet orders
// ---------------------------------------------------------------------------

export interface WalletOrderRow {
  id: string;
  user_id: string;
  package_id: string;
  diamonds: number;
  amount_vnd: number;
  method: string;
  status: string;
  idempotency_key: string;
  payment_url: string | null;
  transfer_code?: string | null;
  expires_at?: number | null;
  bank_txn_id?: string | null;
  received_vnd?: number | null;
  credited_diamonds?: number | null;
  created_at: number;
  completed_at: number | null;
}

export interface WalletOrderDto {
  id: string;
  status: string;
  diamonds: number;
  amountVnd: number;
  paymentUrl?: string;
  method: string;
  packageId: string;
  transferCode?: string | null;
  expiresAt?: string | null;
  bankTxnId?: string | null;
  receivedVnd?: number | null;
  creditedDiamonds?: number | null;
  createdAt: string;
  completedAt: string | null;
}

export function mapWalletOrder(row: WalletOrderRow): WalletOrderDto {
  const dto: WalletOrderDto = {
    id: row.id,
    status: row.status,
    diamonds: Number(row.diamonds),
    amountVnd: Number(row.amount_vnd),
    method: row.method,
    packageId: row.package_id,
    transferCode: row.transfer_code ?? null,
    expiresAt: row.expires_at !== null && row.expires_at !== undefined ? iso(row.expires_at) : null,
    bankTxnId: row.bank_txn_id ?? null,
    receivedVnd: row.received_vnd !== null && row.received_vnd !== undefined ? Number(row.received_vnd) : null,
    creditedDiamonds: row.credited_diamonds !== null && row.credited_diamonds !== undefined ? Number(row.credited_diamonds) : null,
    createdAt: iso(row.created_at) as string,
    completedAt: iso(row.completed_at),
  };
  if (row.payment_url) dto.paymentUrl = row.payment_url;
  return dto;
}
