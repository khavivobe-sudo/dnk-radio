/**
 * Server-driven WebRTC ICE (TURN/STUN) + Cloudflare Realtime SFU signaling.
 *
 * Free-Tier First, Mega-Scale Ready:
 *  - Cloudflare Realtime TURN + SFU share 1,000 GB/month FREE egress
 *    (~2.4M mono 48 kbps speech listener-minutes/month, $0 ingress).
 *  - Credentials are never embedded in the mobile binary; clients request
 *    short-lived ICE servers from `/api/v1/rtc/ice` and (for mega-rooms)
 *    negotiate SFU sessions via `/api/v1/rtc/sfu/*`.
 */
import { Router, type Request } from 'express';
import { z } from 'zod';
import { badRequest, forbidden, rateLimited } from '../lib/errors.ts';
import { RateLimiter } from '../lib/rateLimit.ts';
import { currentUser } from '../lib/http.ts';
import { logger } from '../lib/logger.ts';
import { assertSafeOutboundUrl } from '../lib/ssrf.ts';
import { parse } from '../lib/validate.ts';
import { optionalAuth, requireAuth } from '../middleware/auth.ts';
import { assertRoomLive, assertRoomOnAir, getRoomRowOrThrow, isRoomManager } from '../services/rooms.ts';
import {
  createLiveKitRoomToken,
  isLiveKitConfigured,
  removeLiveKitParticipant,
  resolveLiveKitCanPublish,
  updateLiveKitParticipantPermission,
  verifyLiveKitWebhook,
} from '../services/livekit.ts';
import { bodyOf, h, type RouteDeps } from './helpers.ts';

function userIdOrAnonymous(req: Request): string {
  try {
    return currentUser(req)?.id ?? 'anon';
  } catch {
    return 'anon';
  }
}

export interface IceServer {
  urls: string | string[];
  username?: string;
  credential?: string;
}

interface CachedIce {
  servers: IceServer[];
  provider: string;
  expiresAt: number;
}

const CACHE_MS = 30 * 60 * 1000;
const MAX_ICE_CACHE_ENTRIES = 2_000;

const STUN_SERVERS: IceServer[] = [
  { urls: 'stun:stun.cloudflare.com:3478' },
  { urls: 'stun:stun.l.google.com:19302' },
];

/** Bounded multi-user LRU cache + in-flight request deduplication. */
const iceCache = new Map<string, CachedIce>();
const inFlightIce = new Map<string, Promise<CachedIce>>();
let lastGoodTurn: { fingerprint: string; turn: CachedIce } | null = null;

/** Exposed for unit tests to reset in-memory caches cleanly. */
export function resetRtcCachesForTest(): void {
  iceCache.clear();
  inFlightIce.clear();
  lastGoodTurn = null;
  roomSfuTracks.clear();
  sfuSessionOwners.clear();
}

function firstEnv(...names: string[]): string {
  for (const name of names) {
    const val = process.env[name]?.trim();
    if (val) return val;
  }
  return '';
}

function envList(...names: string[]): string[] {
  const raw = firstEnv(...names);
  if (!raw) return [];
  return raw
    .split(',')
    .map((item) => item.trim())
    .filter(Boolean);
}

function turnConfigFingerprint(): string {
  const cfKey = firstEnv('CLOUDFLARE_TURN_KEY_ID', 'CF_TURN_KEY_ID');
  const cfTok = firstEnv('CLOUDFLARE_TURN_API_TOKEN', 'CF_TURN_API_TOKEN');
  const metered = firstEnv('METERED_DOMAIN');
  const coturn = firstEnv('TURN_URLS', 'TURN_URL');
  return `${cfKey.slice(0, 8)}|${cfTok.slice(0, 6)}|${metered}|${coturn}`;
}

export function isSfuConfigured(): boolean {
  const appId = firstEnv('CLOUDFLARE_CALLS_APP_ID', 'CF_CALLS_APP_ID');
  const secret = firstEnv('CLOUDFLARE_CALLS_APP_SECRET', 'CF_CALLS_APP_SECRET');
  return appId.length > 0 && secret.length > 0;
}

function getSfuCredentials(): { appId: string; appSecret: string } | null {
  const appId = firstEnv('CLOUDFLARE_CALLS_APP_ID', 'CF_CALLS_APP_ID');
  const appSecret = firstEnv('CLOUDFLARE_CALLS_APP_SECRET', 'CF_CALLS_APP_SECRET');
  if (!appId || !appSecret) return null;
  return { appId, appSecret };
}

function getCloudflareCallsApiBase(): string {
  const raw = (firstEnv('CLOUDFLARE_CALLS_API_BASE') || 'https://rtc.live.cloudflare.com/v1').replace(/\/+$/, '');
  assertSafeOutboundUrl(raw, {
    allowHttpInDev: true,
    allowLoopbackInTest: true,
    label: 'CLOUDFLARE_CALLS_API_BASE',
  });
  return raw;
}

async function cloudflareTurn(identity: string): Promise<CachedIce | null> {
  const keyId = firstEnv('CLOUDFLARE_TURN_KEY_ID', 'CF_TURN_KEY_ID');
  const token = firstEnv('CLOUDFLARE_TURN_API_TOKEN', 'CF_TURN_API_TOKEN');
  if (!keyId || !token) return null;
  const base = getCloudflareCallsApiBase();
  try {
    const res = await fetch(
      `${base}/turn/keys/${encodeURIComponent(keyId)}/credentials/generate-ice-servers`,
      {
        method: 'POST',
        headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
        body: JSON.stringify({ ttl: 86_400 }),
        signal: AbortSignal.timeout(6000),
      },
    );
    if (!res.ok) {
      logger.warn('rtc_cloudflare_turn_failed', { status: res.status, identity });
      return null;
    }
    const json = (await res.json()) as { iceServers?: IceServer | IceServer[] };
    const raw = json.iceServers;
    const list = Array.isArray(raw) ? raw : raw ? [raw] : [];
    const servers = list
      .map((item) => ({ urls: item.urls, username: item.username, credential: item.credential }))
      .filter((item) => item.urls && item.username && item.credential);
    if (servers.length === 0) return null;
    return { servers, provider: 'cloudflare', expiresAt: Date.now() + CACHE_MS };
  } catch (err) {
    logger.warn('rtc_cloudflare_turn_error', { identity, error: err instanceof Error ? err.message : 'unknown' });
    return null;
  }
}

async function meteredTurn(): Promise<CachedIce | null> {
  const domain = firstEnv('METERED_DOMAIN');
  const apiKey = firstEnv('METERED_API_KEY');
  if (!domain || !apiKey) return null;
  if (!/^[a-z0-9-]+$/i.test(domain)) {
    logger.warn('rtc_metered_invalid_domain');
    return null;
  }
  try {
    const res = await fetch(
      `https://${domain}.metered.live/api/v1/turn/credentials?apiKey=${encodeURIComponent(apiKey)}`,
      { signal: AbortSignal.timeout(6000) },
    );
    if (!res.ok) return null;
    const json = (await res.json()) as IceServer[];
    if (!Array.isArray(json) || json.length === 0) return null;
    return { servers: json, provider: 'metered', expiresAt: Date.now() + CACHE_MS };
  } catch {
    return null;
  }
}

function staticTurn(): CachedIce | null {
  const urls = envList('TURN_URLS', 'TURN_URL');
  const username = firstEnv('TURN_USERNAME');
  const credential = firstEnv('TURN_CREDENTIAL');
  if (urls.length === 0 || !username || !credential) return null;
  return {
    servers: urls.map((url) => ({ urls: url, username, credential })),
    provider: 'coturn',
    expiresAt: Date.now() + CACHE_MS,
  };
}

function setBoundedIceCache(key: string, value: CachedIce): void {
  if (iceCache.has(key)) iceCache.delete(key);
  iceCache.set(key, value);
  while (iceCache.size > MAX_ICE_CACHE_ENTRIES) {
    const oldestKey = iceCache.keys().next().value;
    if (oldestKey === undefined) break;
    iceCache.delete(oldestKey);
  }
}

async function resolveIce(identity: string): Promise<CachedIce> {
  const fp = turnConfigFingerprint();
  const cacheKey = `${fp}::${identity}`;
  const now = Date.now();
  const hit = iceCache.get(cacheKey);
  if (hit && hit.expiresAt > now) {
    return hit;
  }

  const pending = inFlightIce.get(cacheKey);
  if (pending) return pending;

  const task = (async (): Promise<CachedIce> => {
    let turn = (await cloudflareTurn(identity)) ?? (await meteredTurn()) ?? staticTurn();
    if (!turn && lastGoodTurn && lastGoodTurn.fingerprint === fp && lastGoodTurn.turn.expiresAt > Date.now()) {
      turn = lastGoodTurn.turn;
    }
    if (turn) {
      lastGoodTurn = { fingerprint: fp, turn };
    }
    const resolved: CachedIce = {
      servers: [...STUN_SERVERS, ...(turn?.servers ?? [])],
      provider: turn?.provider ?? 'stun-only',
      expiresAt: Date.now() + (turn ? CACHE_MS : 60_000),
    };
    setBoundedIceCache(cacheKey, resolved);
    return resolved;
  })();

  inFlightIce.set(cacheKey, task);
  try {
    return await task;
  } finally {
    inFlightIce.delete(cacheKey);
  }
}

// ------------------------------------------------ Cloudflare Realtime SFU ---

export type OpusBroadcastMode = 'speech_mono' | 'dj_music_stereo';

/** Enforces Dual-Mode Opus + In-Band FEC + DTX directly on SDP. */
export function tuneOpusSdp(sdp: string, mode: OpusBroadcastMode): string {
  const lines = sdp.split(/\r?\n/);
  let opusPt: string | null = null;
  for (const line of lines) {
    const m = line.match(/^a=rtpmap:(\d+)\s+opus\/48000\/2/i);
    if (m) {
      opusPt = m[1];
      break;
    }
  }
  if (!opusPt) return sdp;

  const fmtp =
    mode === 'dj_music_stereo'
      ? 'minptime=10;ptime=20;useinbandfec=1;usedtx=0;stereo=1;sprop-stereo=1;maxaveragebitrate=128000'
      : 'minptime=10;ptime=20;useinbandfec=1;usedtx=1;stereo=0;sprop-stereo=0;maxaveragebitrate=48000';

  let updated = false;
  const out = lines.map((line) => {
    if (line.startsWith(`a=fmtp:${opusPt} `)) {
      updated = true;
      return `a=fmtp:${opusPt} ${fmtp}`;
    }
    return line;
  });
  if (!updated) {
    const idx = out.findIndex((l) => l.startsWith(`a=rtpmap:${opusPt} `));
    if (idx >= 0) out.splice(idx + 1, 0, `a=fmtp:${opusPt} ${fmtp}`);
  }
  return out.join('\r\n');
}

interface PublishedSfuTrack {
  userId: string;
  sessionId: string;
  trackName: string;
  mid?: string;
  mode: OpusBroadcastMode;
  updatedAt: number;
}

/** Active published speaker SFU tracks per live room (`roomId -> userId -> track`). */
const roomSfuTracks = new Map<string, Map<string, PublishedSfuTrack>>();
const MAX_SFU_ROOMS = 5_000;

/** Ownership map preventing cross-user SFU session hijacking (`sessionId -> owner`). */
const sfuSessionOwners = new Map<string, { userId: string; createdAt: number }>();
const MAX_SFU_SESSIONS = 10_000;
const SFU_SESSION_TTL_MS = 6 * 60 * 60 * 1000;

function registerSfuSessionOwner(sessionId: string, userId: string): void {
  const now = Date.now();
  sfuSessionOwners.set(sessionId, { userId, createdAt: now });
  if (sfuSessionOwners.size > MAX_SFU_SESSIONS) {
    for (const [k, v] of sfuSessionOwners) {
      if (now - v.createdAt > SFU_SESSION_TTL_MS) sfuSessionOwners.delete(k);
    }
    while (sfuSessionOwners.size > MAX_SFU_SESSIONS) {
      const oldest = sfuSessionOwners.keys().next().value;
      if (oldest === undefined) break;
      sfuSessionOwners.delete(oldest);
    }
  }
}

function assertOwnsSfuSession(sessionId: string, userId: string): void {
  const owner = sfuSessionOwners.get(sessionId);
  if (!owner || owner.userId !== userId || Date.now() - owner.createdAt > SFU_SESSION_TTL_MS) {
    throw forbidden('Bạn không có quyền thao tác trên phiên SFU này');
  }
}

async function callCloudflareSfu(pathSuffix: string, method: 'POST' | 'PUT', body?: unknown): Promise<Record<string, unknown>> {
  const creds = getSfuCredentials();
  if (!creds) {
    throw badRequest('Máy chủ chưa cấu hình Cloudflare Realtime SFU');
  }
  const base = getCloudflareCallsApiBase();
  const url = `${base}/apps/${encodeURIComponent(creds.appId)}${pathSuffix}`;
  const res = await fetch(url, {
    method,
    headers: {
      authorization: `Bearer ${creds.appSecret}`,
      ...(body !== undefined ? { 'content-type': 'application/json' } : {}),
    },
    body: body !== undefined ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(8_000),
  });
  const text = await res.text();
  let json: Record<string, unknown> = {};
  try {
    json = text ? (JSON.parse(text) as Record<string, unknown>) : {};
  } catch {
    json = { raw: text };
  }
  if (!res.ok) {
    logger.warn('rtc_cloudflare_sfu_error', { status: res.status, pathSuffix });
    throw badRequest(`Lỗi kết nối Cloudflare SFU (${res.status})`);
  }
  return json;
}

const sfuPublishSchema = z.object({
  roomId: z.string().min(1).max(120),
  sessionId: z.string().min(1).max(200),
  sdp: z.string().min(10).max(200_000),
  trackName: z.string().min(1).max(120).default('mic'),
  mid: z.string().min(1).max(32).optional(),
  mode: z.enum(['speech_mono', 'dj_music_stereo']).default('speech_mono'),
});

const sfuSubscribeSchema = z.object({
  sessionId: z.string().min(1).max(200),
  tracks: z
    .array(
      z.object({
        publisherSessionId: z.string().min(1).max(200),
        trackName: z.string().min(1).max(120),
      }),
    )
    .min(1)
    .max(16),
});

const sfuRenegotiateSchema = z.object({
  sessionId: z.string().min(1).max(200),
  sdp: z.string().min(10).max(200_000),
  type: z.enum(['answer', 'offer']).default('answer'),
});

const livekitTokenSchema = z.object({
  roomId: z.string().min(1).max(120),
});

export function createRtcRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);
  const iceLimiter = new RateLimiter(20, 60_000);
  const sfuLimiter = new RateLimiter(30, 60_000);

  const checkSfuLimit = (req: Request, res: import('express').Response): string => {
    const uid = userIdOrAnonymous(req);
    const verdict = sfuLimiter.check(uid);
    res.setHeader('X-RateLimit-Limit', '30');
    res.setHeader('X-RateLimit-Remaining', String(verdict.remaining));
    if (!verdict.allowed) {
      res.setHeader('Retry-After', String(verdict.retryAfterSec));
      throw rateLimited(verdict.retryAfterSec);
    }
    return uid;
  };

  router.get(
    '/rtc/ice',
    auth,
    h(async (req, res) => {
      const uid = userIdOrAnonymous(req);
      const verdict = iceLimiter.check(uid);
      if (!verdict.allowed) {
        res.setHeader('Retry-After', String(verdict.retryAfterSec));
        throw rateLimited(verdict.retryAfterSec);
      }
      const ice = await resolveIce(uid);
      res.set('cache-control', 'private, max-age=300');
      res.json({
        iceServers: ice.servers,
        provider: ice.provider,
        sfuAvailable: isSfuConfigured(),
        ttlMs: Math.max(0, ice.expiresAt - Date.now()),
        serverTimeMs: Date.now(),
      });
    }),
  );

  router.get(
    '/rtc/sfu/status',
    optionalAuth(deps.db),
    h(async (_req, res) => {
      const livekit = isLiveKitConfigured();
      const cloudflare = isSfuConfigured();
      res.json({
        enabled: livekit || cloudflare,
        livekit,
        provider: livekit
          ? 'livekit-cloud-audio'
          : cloudflare
            ? 'cloudflare-realtime-sfu'
            : 'mesh-turn',
      });
    }),
  );

  router.post(
    '/rtc/livekit/token',
    auth,
    h(async (req, res) => {
      checkSfuLimit(req, res);
      if (!isLiveKitConfigured()) {
        res.status(503).json({
          error: { code: 'LIVEKIT_UNAVAILABLE', message: 'LiveKit SFU chưa được cấu hình' },
        });
        return;
      }
      const user = currentUser(req)!;
      const input = parse(livekitTokenSchema, bodyOf(req));
      const room = await getRoomRowOrThrow(deps.db, input.roomId);
      assertRoomOnAir(room, user.id);
      const banned = await deps.db.one('SELECT 1 AS x FROM role_bans WHERE room_id = ? AND user_id = ?', [
        input.roomId,
        user.id,
      ]);
      if (banned) throw forbidden('Bạn đã bị chặn khỏi phòng này');

      const canPublish = await resolveLiveKitCanPublish(deps.db, room.id, user.id);
      const result = await createLiveKitRoomToken({
        roomId: input.roomId,
        userId: user.id,
        displayName: user.display_name ?? user.username,
        canPublish,
      });
      res.json(result);
    }),
  );

  router.post(
    '/rtc/livekit/webhook',
    h(async (req, res) => {
      if (!isLiveKitConfigured()) {
        res.status(503).json({ error: { code: 'LIVEKIT_UNAVAILABLE', message: 'LiveKit chưa được cấu hình' } });
        return;
      }
      const rawBody = typeof req.body === 'string' ? req.body : JSON.stringify(req.body ?? {});
      const authHeader = req.header('authorization') ?? req.header('authorize') ?? undefined;
      try {
        const evt = await verifyLiveKitWebhook(rawBody, authHeader);
        logger.info('livekit.webhook', {
          event: evt.event,
          room: evt.room?.name,
          participant: evt.participant?.identity,
        });
        // Reconcile seat/ban permissions when a participant finishes joining LiveKit
        // so concurrent acceptSeat/removeSeat/hostMute/kick calls never leave desynced grants.
        if (evt.event === 'participant_joined' && evt.room?.name && evt.participant?.identity) {
          const roomId = evt.room.name;
          const identity = evt.participant.identity;
          const banned = await deps.db.one('SELECT 1 AS x FROM role_bans WHERE room_id = ? AND user_id = ?', [
            roomId,
            identity,
          ]);
          if (banned) {
            void removeLiveKitParticipant(roomId, identity);
          } else {
            const shouldPublish = await resolveLiveKitCanPublish(deps.db, roomId, identity);
            const currentCanPublish = evt.participant.permission?.canPublish;
            if (
              (typeof currentCanPublish === 'boolean' && currentCanPublish !== shouldPublish) ||
              (currentCanPublish === undefined && shouldPublish)
            ) {
              void updateLiveKitParticipantPermission(roomId, identity, shouldPublish);
            }
          }
        }
        res.json({ ok: true });
      } catch (err) {
        logger.warn('livekit.webhook_invalid', { err: err instanceof Error ? err.message : String(err) });
        res.status(401).json({ error: { code: 'INVALID_WEBHOOK_SIGNATURE', message: 'Chữ ký LiveKit webhook không hợp lệ' } });
      }
    }),
  );

  router.post(
    '/rtc/sfu/session',
    auth,
    h(async (req, res) => {
      checkSfuLimit(req, res);
      const user = currentUser(req)!;
      const [sfu, ice] = await Promise.all([
        callCloudflareSfu('/sessions/new', 'POST'),
        resolveIce(user.id),
      ]);
      if (typeof sfu.sessionId === 'string' && sfu.sessionId.length > 0) {
        registerSfuSessionOwner(sfu.sessionId, user.id);
      }
      res.status(201).json({
        sessionId: sfu.sessionId,
        iceServers: ice.servers,
        provider: 'cloudflare-realtime-sfu',
      });
    }),
  );

  router.post(
    '/rtc/sfu/tracks/publish',
    auth,
    h(async (req, res) => {
      checkSfuLimit(req, res);
      const user = currentUser(req)!;
      const input = parse(sfuPublishSchema, bodyOf(req));
      assertOwnsSfuSession(input.sessionId, user.id);

      // Verify caller is authorized to broadcast audio in this live room (DJ, manager, or occupied seat).
      const room = await getRoomRowOrThrow(deps.db, input.roomId);
      assertRoomLive(room);
      const banned = await deps.db.one('SELECT 1 AS x FROM role_bans WHERE room_id = ? AND user_id = ?', [
        input.roomId,
        user.id,
      ]);
      if (banned) throw forbidden('Bạn đã bị chặn khỏi phòng này');
      const isHost = room.dj_id === user.id;
      const isMgr = isHost ? false : await isRoomManager(deps.db, input.roomId, user.id);
      const isSeated =
        isHost || isMgr
          ? false
          : Boolean(
              await deps.db.one(
                "SELECT 1 AS x FROM seats WHERE room_id = ? AND user_id = ? AND state = 'occupied'",
                [input.roomId, user.id],
              ),
            );
      if (!isHost && !isMgr && !isSeated) {
        throw forbidden('Chỉ DJ hoặc khách đang ngồi ghế mới có quyền phát âm thanh SFU trong phòng này');
      }

      const tunedSdp = tuneOpusSdp(input.sdp, input.mode);
      const out = await callCloudflareSfu(`/sessions/${encodeURIComponent(input.sessionId)}/tracks/new`, 'POST', {
        sessionDescription: { type: 'offer', sdp: tunedSdp },
        tracks: [
          {
            location: 'local',
            trackName: input.trackName,
            ...(input.mid ? { mid: input.mid } : {}),
          },
        ],
      });

      let roomMap = roomSfuTracks.get(input.roomId);
      if (!roomMap) {
        if (roomSfuTracks.size >= MAX_SFU_ROOMS) {
          const oldestRoom = roomSfuTracks.keys().next().value;
          if (oldestRoom !== undefined) roomSfuTracks.delete(oldestRoom);
        }
        roomMap = new Map();
        roomSfuTracks.set(input.roomId, roomMap);
      }
      roomMap.set(user.id, {
        userId: user.id,
        sessionId: input.sessionId,
        trackName: input.trackName,
        mid: input.mid,
        mode: input.mode,
        updatedAt: Date.now(),
      });

      res.json({
        ...out,
        opusMode: input.mode,
      });
    }),
  );

  router.get(
    '/rtc/sfu/rooms/:roomId/tracks',
    auth,
    h(async (req, res) => {
      const user = currentUser(req)!;
      const roomId = String(req.params.roomId ?? '').trim();
      await getRoomRowOrThrow(deps.db, roomId);
      const banned = await deps.db.one('SELECT 1 AS x FROM role_bans WHERE room_id = ? AND user_id = ?', [
        roomId,
        user.id,
      ]);
      if (banned) throw forbidden('Bạn đã bị chặn khỏi phòng này');
      const map = roomSfuTracks.get(roomId);
      const tracks = map ? Array.from(map.values()) : [];
      res.json({ roomId, tracks });
    }),
  );

  router.post(
    '/rtc/sfu/tracks/subscribe',
    auth,
    h(async (req, res) => {
      checkSfuLimit(req, res);
      const user = currentUser(req)!;
      const input = parse(sfuSubscribeSchema, bodyOf(req));
      assertOwnsSfuSession(input.sessionId, user.id);
      const out = await callCloudflareSfu(`/sessions/${encodeURIComponent(input.sessionId)}/tracks/new`, 'POST', {
        tracks: input.tracks.map((t) => ({
          location: 'remote',
          sessionId: t.publisherSessionId,
          trackName: t.trackName,
        })),
      });
      res.json(out);
    }),
  );

  router.post(
    '/rtc/sfu/renegotiate',
    auth,
    h(async (req, res) => {
      checkSfuLimit(req, res);
      const user = currentUser(req)!;
      const input = parse(sfuRenegotiateSchema, bodyOf(req));
      assertOwnsSfuSession(input.sessionId, user.id);
      const out = await callCloudflareSfu(`/sessions/${encodeURIComponent(input.sessionId)}/renegotiate`, 'PUT', {
        sessionDescription: { type: input.type, sdp: input.sdp },
      });
      res.json(out);
    }),
  );

  return router;
}
