/**
 * Shared Edge Backend Type Contracts — DNK Radio v6.0
 */

export type AudioTransportTier = 'webrtc' | 'll_hls';
export type AudioBroadcastMode = 'speech_mono' | 'dj_music_stereo';

export interface EdgeEnv {
  ENVIRONMENT: string;
  WEBRTC_LISTENER_CEILING?: string;
  R2_PUBLIC_CDN_URL: string;
  LL_HLS_CDN_BASE_URL: string;
  STORE_COMMISSION_BPS?: string;

  // Secrets (provisioned via `wrangler secret put`)
  JWT_MOBILE_SECRET: string;
  JWT_ADMIN_PORTAL_SECRET: string;
  SUPABASE_URL: string;
  SUPABASE_ANON_KEY: string;
  SUPABASE_DB_REST_SERVICE_KEY?: string;
  UPSTASH_REDIS_REST_URL: string;
  UPSTASH_REDIS_REST_TOKEN: string;
  CF_CALLS_APP_ID: string;
  CF_CALLS_APP_SECRET: string;
  CF_TURN_KEY_ID: string;
  CF_TURN_API_TOKEN: string;
  R2_ACCOUNT_ID: string;
  R2_ACCESS_KEY_ID: string;
  R2_SECRET_ACCESS_KEY: string;
  R2_BUCKET_NAME: string;
  CF_ACCESS_TEAM_DOMAIN: string;
  CF_ACCESS_AUD: string;
  APPLE_ISSUER_ID?: string;
  APPLE_BUNDLE_ID?: string;
  GOOGLE_PLAY_PACKAGE_NAME?: string;

  // Cloudflare Runtime Bindings
  LIVE_ROOM_ACTOR: DurableObjectNamespaceLike;
  MEDIA_BUCKET?: R2BucketLike;
  AI?: WorkersAiBindingLike;
}

export interface DurableObjectIdLike {
  toString(): string;
}

export interface DurableObjectSqlCursorLike<T = Record<string, unknown>> {
  toArray(): T[];
  one(): T;
}

export interface DurableObjectStateLike {
  blockConcurrencyWhile<T>(callback: () => Promise<T>): void;
  acceptWebSocket(ws: WebSocket, tags?: string[]): void;
  getWebSockets(tag?: string): WebSocket[];
  storage: {
    sql: {
      exec<T = Record<string, unknown>>(query: string, ...bindings: unknown[]): DurableObjectSqlCursorLike<T>;
    };
    setAlarm(scheduledTime: number | Date): Promise<void>;
    deleteAlarm(): Promise<void>;
  };
}

export interface ExecutionContextLike {
  waitUntil(promise: Promise<unknown>): void;
}

export interface LiveRoomActorRpcStub {
  fetch(input: Request | string, init?: RequestInit): Promise<Response>;
  initRoom(init: {
    roomId: string;
    hostDjId: string;
    title: string;
    category: string;
    guestSeatCount?: number;
    audioMode?: AudioBroadcastMode;
  }): Promise<{ ok: true; roomId: string; seatVersion: number; seats: RoomGuestSeat[] }>;
  requestSeat(params: {
    userId: string;
    displayName: string;
    avatarUrl: string | null;
    phoneVerified: boolean;
    isFollower: boolean;
    seatIndex?: number | null;
  }): Promise<{ queued: boolean; position: number }>;
  approveSeat(params: {
    actorUserId: string;
    targetUserId: string;
    seatIndex?: number;
    expectedSeatVersion?: number;
  }): Promise<{ seat: RoomGuestSeat; seatVersion: number }>;
  broadcastGift(giftPayload: Record<string, unknown>): Promise<{ ok: true }>;
  forceStopRoom(reason: string, clause: string): Promise<{ ok: true; ended: true }>;
  getSnapshot(): Promise<Record<string, unknown>>;
}

export interface DurableObjectNamespaceLike {
  idFromName(name: string): DurableObjectIdLike;
  get(id: DurableObjectIdLike): LiveRoomActorRpcStub;
  getByName(name: string): LiveRoomActorRpcStub;
}

export interface R2BucketLike {
  put(key: string, value: ReadableStream | ArrayBuffer | Uint8Array | string, options?: Record<string, unknown>): Promise<unknown>;
  delete(keys: string | string[]): Promise<void>;
}

export interface WorkersAiBindingLike {
  run(model: string, inputs: Record<string, unknown>): Promise<unknown>;
}

export interface MobileUserClaims {
  sub: string;
  aud: 'dnk-mobile-app';
  username: string;
  displayName: string;
  avatarUrl?: string | null;
  phoneVerified: boolean;
  verificationMethod: 'unverified' | 'vn_phone_otp' | 'citizen_id' | 'foreign_passport';
  isMinorUnder16: boolean;
  guardianVerified: boolean;
  teamId?: string | null;
  crownTier?: number;
  exp: number;
}

export interface AdminPortalClaims {
  sub: string;
  aud: 'dnk-admin-portal';
  username: 'thuyduy' | 'chubosua';
  mfaVerified: true;
  cfAccessEmail: string;
  exp: number;
}

export type GuestSeatStatus = 'empty' | 'occupied' | 'locked';

export interface RoomGuestSeat {
  index: number; // 0..7 (4 to 8 guest seats alongside 1 Host DJ)
  status: GuestSeatStatus;
  userId: string | null;
  displayName: string | null;
  avatarUrl: string | null;
  micMuted: boolean;
  hostMuted: boolean;
  audioMode: AudioBroadcastMode;
  lastHeartbeatMs: number;
}

export interface SeatQueueEntry {
  userId: string;
  displayName: string;
  avatarUrl: string | null;
  isFollower: boolean;
  requestedSeatIndex: number | null;
  requestedAtMs: number;
}

export interface WordChainGameState {
  active: boolean;
  currentPhrase: string;
  lastWinnerUserId: string | null;
  round: number;
  updatedAtMs: number;
}

export interface PriorityRoomEvent {
  kind:
    | 'seat:update'
    | 'seat:queue'
    | 'dj:control'
    | 'gift:play'
    | 'moderation:force_stop'
    | 'tier:switch'
    | 'soundboard:fx'
    | 'minigame:update';
  seq: number;
  ts: number;
  payload: Record<string, unknown>;
}

export interface RoomChatItem {
  id: string;
  userId: string;
  displayName: string;
  avatarUrl: string | null;
  crownTier: number;
  teamBadge: string | null;
  kind: 'text' | 'image_webp';
  text?: string;
  imageUrl?: string;
  isHostOrSpeaker: boolean;
  ts: number;
}

export interface MicroBatchFrame {
  t: 'room:batch';
  roomId: string;
  tickSeq: number;
  serverTs: number;
  seatVersion: number;
  listenerCount: number;
  recommendedListenerTier: AudioTransportTier;
  priority: PriorityRoomEvent[];
  chat: RoomChatItem[];
  droppedChatCount: number;
  hearts?: {
    delta: number;
    total: number;
    reactions: Record<string, number>;
    windowMs: number;
  };
}
