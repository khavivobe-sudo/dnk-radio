/**
 * Room background music (v3.5.0, R2).
 *
 * ## Why this is not streamed over WebRTC
 *
 * The DJ picks an audio file from their phone, the app uploads it once
 * (`purpose:'music'`), and every listener then plays that URL locally. Streaming
 * the file as another WebRTC track would compete with the DJ's voice for
 * bandwidth and would degrade on a weak network — precisely the listeners the
 * room exists for. One upload + N local players scales with listeners instead
 * of with the DJ's uplink, and the mic is never touched.
 *
 * ## Synchronisation contract
 *
 * The server owns a single anchor per room and every client derives its
 * position from it:
 *
 *     positionMs = max(0, (serverNow - startedAtMs) + positionMs)
 *
 *  * `startedAtMs` — the server clock instant the current *run* began. On
 *    `set` it is "now + a small fan-out buffer" (same trick as gifts: give slow
 *    devices time to buffer before the first note), so a listener who joins at
 *    the same moment does not start half a second late.
 *  * `positionMs` — the offset at which that run began (0 for a fresh track, a
 *    non-zero value after a pause/resume/seek).
 *
 * Pausing freezes the pair (`positionMs` := current position, `startedAtMs` :=
 * now, `playing` := 0), so both a paused client and a client that walks in while
 * paused compute the same, static position. This is the only state a late
 * joiner needs, which is why it is persisted rather than kept in memory.
 */
import type { Db } from '../db/types.ts';
import { getConfig } from '../config.ts';
import { nowMs } from '../lib/clock.ts';
import { badRequest, forbidden, notFound } from '../lib/errors.ts';
import { isAdmin } from '../lib/roles.ts';
import { sanitizeText } from '../lib/sanitize.ts';
import { isSafeMediaUrlString } from '../lib/ssrf.ts';
import type { RoomRow, UserRow } from '../lib/shapes.ts';
import { emitRoom } from '../realtime/broadcast.ts';
import { assertRoomLive, getRoomRowOrThrow } from './rooms.ts';

/**
 * Fan-out buffer before a track's clock anchor (ms).
 *
 * Gifts use 600 ms so the video can preload; music needs a little more because
 * a phone has to open a network audio stream before it can seek into it. 900 ms
 * is short enough to feel instant in the UI (the DJ's own tap is acknowledged by
 * and it starts once) and long enough that the first second is not clipped.
 */
export const MUSIC_FANOUT_BUFFER_MS = 900;

/** Hard ceiling for a declared duration; a bad client must not poison the room. */
export const MUSIC_MAX_DURATION_MS = 4 * 60 * 60 * 1000;

/** Extensions a room-music URL may point at (the upload service enforces this too). */
const MUSIC_URL_EXTENSIONS = ['.mp3', '.m4a', '.aac', '.wav', '.ogg', '.webm'];

export type RoomMusicAction = 'play' | 'pause' | 'resume' | 'seek' | 'volume';

export interface RoomMusicState {
  roomId: string;
  url: string;
  title: string;
  durationMs: number;
  /** Server epoch ms the current run started at (see the contract above). */
  startedAtMs: number;
  /** Offset this run started from. */
  positionMs: number;
  playing: boolean;
  /** DJ-chosen reference volume (each device still applies its own slider). */
  volume: number;
  djId: string | null;
  /** Display name of the DJ who queued the track (may be empty on old rows). */
  djName: string;
  updatedAt: number;
}

interface RoomMusicRow {
  room_id: string;
  url: string;
  title: string;
  duration_ms: number | string | null;
  started_at: number | string | null;
  position_ms: number | string | null;
  playing: number | string | null;
  volume: number | string | null;
  dj_id: string | null;
  dj_name?: string | null;
  updated_at: number | string | null;
}

function num(value: unknown, fallback = 0): number {
  const parsed = typeof value === 'number' ? value : Number(value ?? NaN);
  return Number.isFinite(parsed) ? parsed : fallback;
}

function mapRow(row: RoomMusicRow | null | undefined): RoomMusicState | null {
  if (!row) return null;
  const url = typeof row.url === 'string' ? row.url : '';
  if (!url) return null;
  return {
    roomId: row.room_id,
    url,
    title: typeof row.title === 'string' && row.title.length > 0 ? row.title : 'Nhạc nền',
    durationMs: Math.max(0, Math.trunc(num(row.duration_ms))),
    startedAtMs: Math.trunc(num(row.started_at)),
    positionMs: Math.max(0, Math.trunc(num(row.position_ms))),
    playing: num(row.playing) === 1,
    volume: Math.min(1, Math.max(0, num(row.volume, 1))),
    djId: row.dj_id ?? null,
    djName: typeof row.dj_name === 'string' ? row.dj_name : '',
    updatedAt: Math.trunc(num(row.updated_at)),
  };
}

/**
 * Position (ms) a device should be at, given the current server time.
 *
 * Exported because it is the single formula both the server (for "is this track
 * over?" style checks) and the app's tests use; a client must never re-derive it
 * differently.
 */
export function musicPositionAt(state: RoomMusicState, serverNowMs: number): number {
  const elapsed = Math.max(0, serverNowMs - state.startedAtMs);
  const position = state.positionMs + elapsed;
  if (state.durationMs > 0) return Math.min(position, state.durationMs);
  return position;
}

/** Validates a client-supplied media URL: an audio file we could have stored (SSRF & traversal hardened). */
function normaliseMediaUrl(raw: unknown): string {
  const value = typeof raw === 'string' ? raw.trim() : '';
  if (value.length === 0) throw badRequest('Thiếu mediaUrl của tệp nhạc');
  if (value.length > 1000 || /[\u0000-\u001f\s"'<>`\\]/.test(value)) throw badRequest('mediaUrl không hợp lệ');
  if (value.startsWith('//') || value.includes('..') || /%2e%2e|%5c|%00/i.test(value)) {
    throw badRequest('mediaUrl không hợp lệ');
  }
  const ownOrigin = (() => {
    try {
      return getConfig().publicBaseUrl;
    } catch {
      return undefined;
    }
  })();
  const isSafe = isSafeMediaUrlString(value, { allowRelativeUploads: true, allowHttpInDev: true, ownOrigin });
  if (!isSafe) {
    throw badRequest('mediaUrl phải là URL http(s) công khai hợp lệ hoặc đường dẫn /uploads/…');
  }
  const lower = value.toLowerCase();
  // Strip a query string before checking the extension (CDN URLs often carry one).
  const withoutQuery = lower.split('?')[0].split('#')[0];
  if (!MUSIC_URL_EXTENSIONS.some((ext) => withoutQuery.endsWith(ext))) {
    throw badRequest('Tệp nhạc phải là mp3, m4a, aac, wav, ogg hoặc webm');
  }
  return value;
}

function normaliseTitle(raw: unknown, url: string): string {
  const rawTitle = typeof raw === 'string' ? sanitizeText(raw) : '';
  let fallback = 'Nhạc nền';
  try {
    fallback = sanitizeText(decodeURIComponent(url.split('?')[0].split('/').pop() ?? '')) || 'Nhạc nền';
  } catch {
    fallback = 'Nhạc nền';
  }
  const title = (rawTitle.length > 0 ? rawTitle : fallback).slice(0, 200);
  return title.length > 0 ? title : 'Nhạc nền';
}

/** DJ-of-the-room or an admin. Admins keep the force-majeure path. */
export function assertCanControlMusic(room: RoomRow, actor: UserRow): void {
  if (room.dj_id !== actor.id && !isAdmin(actor)) {
    throw forbidden('Chỉ DJ của phòng hoặc quản trị viên mới điều khiển được nhạc nền');
  }
}

/** Snapshot for `/room:music` in `room:snapshot` and for `GET /rooms/:id/music`. */
export async function currentRoomMusic(db: Db, roomId: string): Promise<RoomMusicState | null> {
  const row = await db.one<RoomMusicRow>('SELECT * FROM room_music WHERE room_id = ?', [roomId]);
  return mapRow(row);
}

function trackPayload(state: RoomMusicState): Record<string, unknown> {
  return {
    url: state.url,
    title: state.title,
    durationMs: state.durationMs,
    startedAtMs: state.startedAtMs,
    positionMs: state.positionMs,
    playing: state.playing,
    volume: state.volume,
    byUserId: state.djId,
    djName: state.djName,
  };
}

export interface SetRoomMusicInput {
  mediaUrl: string;
  title?: string | null;
  durationMs?: number | null;
}

/**
 * Replaces the room's background track and starts it for everyone.
 *
 * Returns the persisted state. Emits `room:music` with both the spec's `track`
 * shape and the full `music` state, so an older client can read either.
 */
export async function setRoomMusic(
  db: Db,
  roomId: string,
  user: UserRow,
  input: SetRoomMusicInput,
): Promise<RoomMusicState> {
  const room = await getRoomRowOrThrow(db, roomId);
  assertRoomLive(room);
  assertCanControlMusic(room, user);

  const url = normaliseMediaUrl(input.mediaUrl);
  const title = normaliseTitle(input.title, url);
  const rawDuration = num(input.durationMs, 0);
  const durationMs = Math.min(MUSIC_MAX_DURATION_MS, Math.max(0, Math.trunc(rawDuration)));
  const djName = (user.display_name ?? user.username ?? '').slice(0, 120);
  const now = nowMs();
  // Anchor slightly in the future so every device has time to buffer + seek
  // before the synchronized start (same reasoning as GIFT_FANOUT_BUFFER_MS).
  const startedAtMs = now + MUSIC_FANOUT_BUFFER_MS;

  await db.run(
    `INSERT INTO room_music (room_id, url, title, duration_ms, started_at, position_ms, playing, volume, dj_id, dj_name, updated_at)
     VALUES (?, ?, ?, ?, ?, 0, 1, 1, ?, ?, ?)
     ON CONFLICT (room_id) DO UPDATE SET
       url = excluded.url,
       title = excluded.title,
       duration_ms = excluded.duration_ms,
       started_at = excluded.started_at,
       position_ms = 0,
       playing = 1,
       volume = 1,
       dj_id = excluded.dj_id,
       dj_name = excluded.dj_name,
       updated_at = excluded.updated_at`,
    [roomId, url, title, durationMs, startedAtMs, user.id, djName, now],
  );

  const state: RoomMusicState = {
    roomId,
    url,
    title,
    durationMs,
    startedAtMs,
    positionMs: 0,
    playing: true,
    volume: 1,
    djId: user.id,
    djName,
    updatedAt: now,
  };
  emitRoom(roomId, 'room:music', {
    roomId,
    track: trackPayload(state),
    music: state,
    serverTimeMs: now,
  });
  return state;
}

export interface ControlRoomMusicInput {
  action: RoomMusicAction;
  positionMs?: number | null;
  volume?: number | null;
}

/**
 * DJ transport controls: play / pause / resume / seek / volume.
 *
 * Every branch rewrites the `(startedAtMs, positionMs)` pair so the single
 * formula above stays true — that is what makes a late joiner land in the right
 * spot without any extra state on the client.
 */
export async function controlRoomMusic(
  db: Db,
  roomId: string,
  user: UserRow,
  input: ControlRoomMusicInput,
): Promise<RoomMusicState | null> {
  const room = await getRoomRowOrThrow(db, roomId);
  assertRoomLive(room);
  assertCanControlMusic(room, user);

  const state = await currentRoomMusic(db, roomId);
  if (!state) throw notFound('Phòng chưa có nhạc nền');

  const now = nowMs();
  const positionNow = musicPositionAt(state, now);
  let playing = state.playing;
  let positionMs = positionNow;
  let startedAtMs = now;
  let volume = state.volume;

  switch (input.action) {
    case 'pause': {
      playing = false;
      // Freeze exactly where we are; a client that arrives later seeks here.
      positionMs = positionNow;
      break;
    }
    case 'play':
    case 'resume': {
      playing = true;
      // Resume from the frozen position (or from 0 when the track ran out).
      const atEnd = state.durationMs > 0 && positionNow >= state.durationMs - 50;
      positionMs = atEnd ? 0 : positionNow;
      break;
    }
    case 'seek': {
      const raw = num(input.positionMs, NaN);
      if (!Number.isFinite(raw)) throw badRequest('seek cần positionMs');
      const max = state.durationMs > 0 ? state.durationMs : MUSIC_MAX_DURATION_MS;
      positionMs = Math.min(max, Math.max(0, Math.trunc(raw)));
      break;
    }
    case 'volume': {
      const raw = num(input.volume, NaN);
      if (!Number.isFinite(raw)) throw badRequest('volume cần giá trị 0..1');
      volume = Math.min(1, Math.max(0, raw));
      // A volume change is not a transport change: keep the clock untouched so
      // nobody re-seeks (and re-buffers) because the DJ moved the slider.
      positionMs = state.positionMs;
      startedAtMs = state.startedAtMs;
      break;
    }
    default:
      throw badRequest('action phải là play, pause, resume, seek hoặc volume');
  }

  await db.run(
    `UPDATE room_music
        SET started_at = ?, position_ms = ?, playing = ?, volume = ?, dj_id = ?, dj_name = ?, updated_at = ?
      WHERE room_id = ?`,
    [
      startedAtMs,
      positionMs,
      playing ? 1 : 0,
      volume,
      user.id,
      (user.display_name ?? user.username ?? '').slice(0, 120),
      now,
      roomId,
    ],
  );

  const next: RoomMusicState = {
    ...state,
    startedAtMs,
    positionMs,
    playing,
    volume,
    djId: user.id,
    djName: (user.display_name ?? user.username ?? '').slice(0, 120),
    updatedAt: now,
  };
  emitRoom(roomId, 'room:music_control', {
    roomId,
    action: input.action,
    // Flat fields for a minimal client…
    playing,
    positionMs,
    startedAtMs,
    volume,
    serverTimeMs: now,
    // …and the full state for the app model.
    music: next,
  });
  return next;
}

export interface StopRoomMusicOptions {
  reason?: string;
  byUserId?: string | null;
}

/** Removes the room's track and tells everyone to stop. Idempotent. */
export async function stopRoomMusic(
  db: Db,
  roomId: string,
  user: UserRow,
  options: StopRoomMusicOptions = {},
): Promise<{ ok: true }> {
  const room = await getRoomRowOrThrow(db, roomId);
  assertCanControlMusic(room, user);
  const reason = options.reason ?? 'stopped';
  await db.run('DELETE FROM room_music WHERE room_id = ?', [roomId]);
  emitRoom(roomId, 'room:music_stop', {
    roomId,
    reason,
    byUserId: options.byUserId ?? user.id,
    serverTimeMs: nowMs(),
  });
  return { ok: true };
}

/**
 * Stops the music because its DJ is gone.
 *
 * **Called from two places in `realtime/handlers.ts`:**
 *  1. `socket.on('disconnect')` — only when [markUserOffline] reported the last
 *     socket closing, so a phone flipping between Wi-Fi and 4G does not kill the
 *     track mid-song;
 *  2. `socket.on('room:leave')` — the DJ walks out on purpose.
 *
 * Deliberately takes a user *id* (not a row): by disconnect time the socket user
 * is stale and the caller only has the id. It never throws — a disconnect must
 * not fail because of music cleanup.
 */
export async function clearRoomMusicOnDjGone(db: Db, roomId: string, userId: string): Promise<void> {
  try {
    const row = await db.one<{ dj_id: string | null }>('SELECT dj_id FROM room_music WHERE room_id = ?', [roomId]);
    if (!row || row.dj_id !== userId) return;
    await db.run('DELETE FROM room_music WHERE room_id = ?', [roomId]);
    emitRoom(roomId, 'room:music_stop', {
      roomId,
      reason: 'dj_gone',
      byUserId: userId,
      serverTimeMs: nowMs(),
    });
  } catch {
    // Music cleanup is best-effort: never break a disconnect path over it.
  }
}
