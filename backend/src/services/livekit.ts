import { AccessToken, RoomServiceClient, TrackSource, WebhookReceiver } from 'livekit-server-sdk';
import { config } from '../config.ts';
import { logger } from '../lib/logger.ts';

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
  deleteRoom(room: string): Promise<unknown>;
}

const TOKEN_TTL_SEC = 15 * 60; // 15 minutes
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

/**
 * Best-effort server-side permission sync when a user takes/leaves a mic seat.
 * Never throws so seat transactions never fail due to transient LiveKit HTTP latency.
 */
export async function updateLiveKitParticipantPermission(
  roomId: string,
  userId: string,
  canPublish: boolean,
): Promise<void> {
  const client = getRoomClient();
  if (!client) return;
  try {
    await client.updateParticipant(roomId, userId, {
      permission: {
        canPublish,
        canSubscribe: true,
        canPublishData: false,
        canPublishSources: canPublish ? [TrackSource.MICROPHONE] : [],
      },
    });
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    if (!/404|not found/i.test(msg)) {
      logger.warn('livekit.updateParticipant_failed', { roomId, userId, canPublish, err: msg });
    }
  }
}

/** Best-effort teardown of the remote LiveKit SFU room when a DNK room ends. */
export async function deleteLiveKitRoom(roomId: string): Promise<void> {
  const client = getRoomClient();
  if (!client) return;
  try {
    await client.deleteRoom(roomId);
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    if (!/404|not found/i.test(msg)) {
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
