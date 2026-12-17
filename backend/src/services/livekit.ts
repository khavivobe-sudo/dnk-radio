import { AccessToken, RoomServiceClient, TrackSource, WebhookReceiver } from 'livekit-server-sdk';
import { config } from '../config.ts';
import type { Db } from '../db/types.ts';
import { logger } from '../lib/logger.ts';
import { flag } from '../lib/shapes.ts';

export interface LiveKitTokenResult {
  url: string;
  token: string;
  roomId: string;
  identity: string;
  canPublish: boolean;
  expiresInSec: number;
}

export interface LiveKitClientLike {
  updateParticipant(
    room: string,
    identity: string,
    options?: {
      permission?: {
        canPublish?: boolean;
        canSubscribe?: boolean;
        canPublishData?: boolean;
        canPublishSources?: TrackSource[];
      };
    },
  ): Promise<unknown>;
  removeParticipant?(room: string, identity: string): Promise<unknown>;
  deleteRoom(room: string): Promise<unknown>;
}

const TOKEN_TTL_SEC = 15 * 60; // 15 minutes
const SYNC_TIMEOUT_MS = 1_500;
let _clientOverride: LiveKitClientLike | null = null;
let _cachedClientKey = '';
let _cachedClient: RoomServiceClient | null = null;

/** Test hook to mock RoomServiceClient without hitting LiveKit Cloud over the network. */
export function _setLiveKitRoomClientForTest(client: LiveKitClientLike | null): void {
  _clientOverride = client;
}

export function isLiveKitConfigured(): boolean {
  return Boolean(config.livekitUrl && config.livekitApiKey && config.livekitApiSecret);
}

export function toHttpLiveKitUrl(wsUrl: string): string {
  const trimmed = wsUrl.trim().replace(/\/+$/, '');
  if (trimmed.startsWith('wss://')) return `https://${trimmed.slice('wss://'.length)}`;
  if (trimmed.startsWith('ws://')) return `http://${trimmed.slice('ws://'.length)}`;
  return trimmed;
}

function getRoomClient(): LiveKitClientLike | null {
  if (_clientOverride) return _clientOverride;
  if (!isLiveKitConfigured()) return null;
  const key = `${config.livekitUrl}|${config.livekitApiKey}|${config.livekitApiSecret}`;
  if (!_cachedClient || _cachedClientKey !== key) {
    _cachedClient = new RoomServiceClient(
      toHttpLiveKitUrl(config.livekitUrl),
      config.livekitApiKey,
      config.livekitApiSecret,
    );
    _cachedClientKey = key;
  }
  return _cachedClient;
}

/**
 * Mints a short-lived, audio-only LiveKit room token (`canPublishSources: [MICROPHONE]`,
 * `canPublishData: false`) scoped to a single `roomId` and user `identity`.
 */
export async function createLiveKitRoomToken(params: {
  roomId: string;
  userId: string;
  displayName?: string | null;
  canPublish: boolean;
}): Promise<LiveKitTokenResult> {
  if (!isLiveKitConfigured()) {
    throw new Error('LiveKit is not configured on this server');
  }
  const identity = params.userId;
  const at = new AccessToken(config.livekitApiKey, config.livekitApiSecret, {
    identity,
    name: (params.displayName ?? '').trim() || identity,
    ttl: TOKEN_TTL_SEC,
  });
  at.addGrant({
    roomJoin: true,
    room: params.roomId,
    canPublish: params.canPublish,
    canSubscribe: true,
    canPublishData: false,
    canPublishSources: params.canPublish ? [TrackSource.MICROPHONE] : [],
  });
  const token = await at.toJwt();
  return {
    url: config.livekitUrl,
    token,
    roomId: params.roomId,
    identity,
    canPublish: params.canPublish,
    expiresInSec: TOKEN_TTL_SEC,
  };
}

function isLiveKitNotFoundError(err: unknown): boolean {
  if (err && typeof err === 'object') {
    const status = (err as { status?: unknown }).status;
    if (status === 404) return true;
    const code = (err as { code?: unknown }).code;
    if (typeof code === 'string' && code.toLowerCase() === 'not_found') return true;
  }
  const msg = err instanceof Error ? err.message : String(err);
  return /404|not[_ ]found|does not exist/i.test(msg);
}

async function withBoundedLiveKitSync<T>(promise: Promise<T>): Promise<T | undefined> {
  let timer: NodeJS.Timeout | undefined;
  let timedOut = false;
  // Prevent late rejections after the 1.5s sync timeout from turning into
  // unhandled rejections while still propagating in-window errors to callers.
  const guarded = promise.catch((err) => {
    if (timedOut) return undefined;
    throw err;
  });
  try {
    return await Promise.race([
      guarded,
      new Promise<undefined>((resolve) => {
        timer = setTimeout(() => {
          timedOut = true;
          resolve(undefined);
        }, SYNC_TIMEOUT_MS);
        timer.unref?.();
      }),
    ]);
  } finally {
    if (timer) clearTimeout(timer);
  }
}

/**
 * Authoritative DB check for whether `userId` may publish microphone audio in
 * `roomId`: only the room DJ or an occupied, non-host-muted guest seat holder.
 */
export async function resolveLiveKitCanPublish(db: Db, roomId: string, userId: string): Promise<boolean> {
  const room = await db.one<{ dj_id: string; status: string }>('SELECT dj_id, status FROM rooms WHERE id = ?', [roomId]);
  if (!room || room.status !== 'live') return false;
  const banned = await db.one('SELECT 1 AS x FROM role_bans WHERE room_id = ? AND user_id = ?', [roomId, userId]);
  if (banned) return false;
  if (room.dj_id === userId) return true;
  const seat = await db.one<{ host_muted: number | boolean | null }>(
    "SELECT host_muted FROM seats WHERE room_id = ? AND user_id = ? AND state = 'occupied'",
    [roomId, userId],
  );
  return Boolean(seat) && !flag(seat?.host_muted);
}

/**
 * Best-effort server-side permission sync when a user takes/leaves a mic seat
 * or is host-muted. Bounded to 1.5s and never throws so seat transactions never
 * fail or stall due to transient LiveKit HTTP latency.
 */
export async function updateLiveKitParticipantPermission(
  roomId: string,
  userId: string,
  canPublish: boolean,
): Promise<void> {
  const client = getRoomClient();
  if (!client) return;
  try {
    await withBoundedLiveKitSync(
      client.updateParticipant(roomId, userId, {
        permission: {
          canPublish,
          canSubscribe: true,
          canPublishData: false,
          canPublishSources: canPublish ? [TrackSource.MICROPHONE] : [],
        },
      }),
    );
  } catch (err) {
    if (!isLiveKitNotFoundError(err)) {
      const msg = err instanceof Error ? err.message : String(err);
      logger.warn('livekit.updateParticipant_failed', { roomId, userId, canPublish, err: msg });
    }
  }
}

/**
 * Best-effort eviction of a kicked, banned, or departed participant from the
 * LiveKit SFU room (falls back to revoking `canPublish` on minimal mocks).
 */
export async function removeLiveKitParticipant(roomId: string, userId: string): Promise<void> {
  const client = getRoomClient();
  if (!client) return;
  if (typeof client.removeParticipant !== 'function') {
    await updateLiveKitParticipantPermission(roomId, userId, false);
    return;
  }
  try {
    await withBoundedLiveKitSync(client.removeParticipant(roomId, userId));
  } catch (err) {
    if (!isLiveKitNotFoundError(err)) {
      const msg = err instanceof Error ? err.message : String(err);
      logger.warn('livekit.removeParticipant_failed', { roomId, userId, err: msg });
    }
  }
}

/** Best-effort teardown of the remote LiveKit SFU room when a DNK room ends. */
export async function deleteLiveKitRoom(roomId: string): Promise<void> {
  const client = getRoomClient();
  if (!client) return;
  try {
    await withBoundedLiveKitSync(client.deleteRoom(roomId));
  } catch (err) {
    if (!isLiveKitNotFoundError(err)) {
      const msg = err instanceof Error ? err.message : String(err);
      logger.warn('livekit.deleteRoom_failed', { roomId, err: msg });
    }
  }
}

/** Verifies an incoming LiveKit Cloud webhook signature against configured keys. */
export async function verifyLiveKitWebhook(rawBody: string, authHeader?: string) {
  if (!isLiveKitConfigured()) {
    throw new Error('LiveKit is not configured on this server');
  }
  const receiver = new WebhookReceiver(config.livekitApiKey, config.livekitApiSecret);
  return receiver.receive(rawBody, authHeader);
}
