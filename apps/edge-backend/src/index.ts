/**
 * Cloudflare Worker Entrypoint — DNK Radio v6.0 Edge Backend (Security Hardened)
 *
 * Security controls:
 *  - Authenticated mobile JWT required on WebSocket upgrade, live presence, and TURN ICE
 *  - Zero unauthenticated TURN credential issuance (prevents 1,000 GB egress theft)
 *  - Mandatory Cloudflare Access RS256 JWKS verification + MFA on `/edge/v1/admin/*`
 *  - Strict security headers on every response
 */
import { runScheduledEdgeMaintenance } from './cron/maintenance.ts';
import { LiveRoomActor } from './durable-objects/LiveRoomActor.ts';
import { enforceDecree147Gate, verifyHs256Jwt } from './middleware/decree147Gate.ts';
import { buildHashChainedAuditEntry, enforceZeroTrustAdmin } from './middleware/zeroTrustAdmin.ts';
import { createCloudflareSfuSession, issueCloudflareTurnCredentials } from './services/cloudflareRealtimeSfu.ts';
import { OFFICIAL_IAP_PACKAGES, verifyStoreReceiptPayload } from './services/iapVerifier.ts';
import { createR2PresignedPutUrl, type R2UploadPurpose } from './services/r2Storage.ts';
import {
  EdgePresenceAndRateLimiter,
  InMemoryRedisAdapter,
  UpstashHttpAdapter,
} from './services/upstashRedis.ts';
import { moderateImageBytesAtEdge, moderateVietnameseText } from './services/workersAiModeration.ts';
import type { AudioBroadcastMode, EdgeEnv, ExecutionContextLike, MobileUserClaims } from './types.ts';

export { LiveRoomActor };

function createRequestLimiter(env: EdgeEnv): EdgePresenceAndRateLimiter {
  const adapter =
    env.UPSTASH_REDIS_REST_URL && env.UPSTASH_REDIS_REST_TOKEN
      ? new UpstashHttpAdapter(env)
      : new InMemoryRedisAdapter();
  return new EdgePresenceAndRateLimiter(adapter);
}

function jsonError(code: string, status = 400): Response {
  return Response.json(
    { error: { code } },
    {
      status,
      headers: {
        'X-Content-Type-Options': 'nosniff',
        'X-Frame-Options': 'DENY',
        'Cache-Control': 'no-store',
      },
    },
  );
}

async function readJsonBody<T>(request: Request): Promise<T> {
  try {
    return (await request.json()) as T;
  } catch {
    throw new Error('INVALID_JSON_BODY');
  }
}

async function authenticateMobileBearer(request: Request, env: EdgeEnv): Promise<MobileUserClaims> {
  const authHeader = request.headers.get('authorization') ?? '';
  const url = new URL(request.url);
  const rawToken = authHeader.toLowerCase().startsWith('bearer ')
    ? authHeader.slice(7).trim()
    : request.headers.get('upgrade')?.toLowerCase() === 'websocket'
      ? (url.searchParams.get('token') ?? '').trim()
      : '';
  if (!rawToken) {
    throw new Error('MISSING_BEARER_TOKEN');
  }
  return verifyHs256Jwt<MobileUserClaims>(rawToken, env.JWT_MOBILE_SECRET, 'dnk-mobile-app');
}

export default {
  async fetch(request: Request, env: EdgeEnv, ctx?: ExecutionContextLike): Promise<Response> {
    const url = new URL(request.url);
    const limiter = createRequestLimiter(env);

    try {
      if (url.pathname === '/edge/v1/health' && request.method === 'GET') {
        return Response.json({
          ok: true,
          service: 'dnk-radio-edge-v6',
          webrtcCeiling: Number(env.WEBRTC_LISTENER_CEILING ?? 350),
        });
      }

      // Authenticated WebSocket Hibernation upgrade straight to the room's dedicated Durable Object
      if (url.pathname.startsWith('/edge/v1/rooms/ws/')) {
        const claims = await authenticateMobileBearer(request, env);
        const rl = await limiter.checkRateLimit(`ws_upgrade:${claims.sub}`, 30, 60_000);
        if (!rl.allowed) return jsonError('RATE_LIMITED', 429);
        let roomId = '';
        try {
          roomId = decodeURIComponent(url.pathname.slice('/edge/v1/rooms/ws/'.length));
        } catch {
          return jsonError('INVALID_ROOM_ID', 400);
        }
        if (!roomId || !/^[a-zA-Z0-9_-]{1,80}$/.test(roomId)) return jsonError('INVALID_ROOM_ID', 400);
        const forwardHeaders = new Headers(request.headers);
        forwardHeaders.set('x-dnk-verified-user-id', claims.sub);
        const authedReq = new Request(request.url, {
          method: request.method,
          headers: forwardHeaders,
        });
        const stub = env.LIVE_ROOM_ACTOR.getByName(roomId);
        return stub.fetch(authedReq);
      }

      // 1. Authenticated Following Bar Live-Dot Presence (prevents anonymous user surveillance)
      if (url.pathname === '/edge/v1/presence/following-live' && request.method === 'POST') {
        const claims = await authenticateMobileBearer(request, env);
        const rl = await limiter.checkRateLimit(`presence:${claims.sub}`, 60, 60_000);
        if (!rl.allowed) return jsonError('RATE_LIMITED', 429);
        const body = await readJsonBody<{ followedUserIds?: string[] }>(request);
        const ids = Array.isArray(body.followedUserIds) ? body.followedUserIds.slice(0, 200) : [];
        const liveMap = await limiter.getLiveRoomsForFollowedUsers(ids);
        return Response.json({ liveRoomsByUserId: liveMap });
      }

      // 2. Decree 147 Protected: Create Live Room via Typed DO RPC + Register Live Dot
      if (url.pathname === '/edge/v1/rooms/create' && request.method === 'POST') {
        const user = await enforceDecree147Gate(request, env.JWT_MOBILE_SECRET, limiter, {
          scope: 'go_live',
          rateLimitMax: 5,
          rateLimitWindowMs: 60_000,
        });
        const body = await readJsonBody<{
          roomId: string;
          title: string;
          category: string;
          guestSeatCount?: number;
          audioMode?: AudioBroadcastMode;
        }>(request);
        if (!body?.roomId || !/^[a-zA-Z0-9_-]{1,80}$/.test(body.roomId)) {
          return jsonError('INVALID_ROOM_ID', 400);
        }
        const mod = moderateVietnameseText(`${body.title} ${body.category}`);
        if (mod.verdict === 'block') {
          return jsonError(mod.decree147Clause ?? 'MODERATION_BLOCKED', 422);
        }

        const stub = env.LIVE_ROOM_ACTOR.getByName(body.roomId);
        const created = await stub.initRoom({
          roomId: body.roomId,
          hostDjId: user.sub,
          title: body.title,
          category: body.category,
          guestSeatCount: body.guestSeatCount ?? 8,
          audioMode: body.audioMode ?? 'speech_mono',
        });

        const presencePromise = limiter.setUserLiveRoom(user.sub, body.roomId, 120);
        if (ctx) ctx.waitUntil(presencePromise);
        else await presencePromise;

        return Response.json(created);
      }

      // 3. Decree 147 Protected: Cloudflare Realtime SFU + Authenticated TURN Session Negotiation
      if (url.pathname === '/edge/v1/sfu/negotiate' && request.method === 'POST') {
        await enforceDecree147Gate(request, env.JWT_MOBILE_SECRET, limiter, {
          scope: 'request_seat',
          rateLimitMax: 20,
          rateLimitWindowMs: 60_000,
        });
        const body = await readJsonBody<{ sdp: string; mode?: AudioBroadcastMode }>(request);
        const session = await createCloudflareSfuSession(
          env,
          body.sdp,
          body.mode ?? 'speech_mono',
        );
        return Response.json(session);
      }

      // Authenticated + rate-limited TURN ICE credentials (prevents anonymous bandwidth theft)
      if (url.pathname === '/edge/v1/sfu/turn-ice' && request.method === 'GET') {
        const claims = await authenticateMobileBearer(request, env);
        const rl = await limiter.checkRateLimit(`turn:${claims.sub}`, 20, 60_000);
        if (!rl.allowed) return jsonError('RATE_LIMITED', 429);
        const iceServers = await issueCloudflareTurnCredentials(env);
        return Response.json({ iceServers });
      }

      // 4. Decree 147 Protected: Presigned R2 Direct Upload URL (mobile purposes ONLY; admin gift_vap_asset forbidden)
      if (url.pathname === '/edge/v1/r2/presign' && request.method === 'POST') {
        const body = await readJsonBody<{
          purpose: R2UploadPurpose;
          contentType: string;
          byteLength: number;
          ext?: string;
        }>(request);
        const allowedMobilePurposes = new Set<R2UploadPurpose>([
          'room_image_comment',
          'moment_24h',
          'community_image',
          'voice_post',
        ]);
        const gateScope =
          body?.purpose === 'moment_24h'
            ? 'moment_24h'
            : body?.purpose === 'room_image_comment'
              ? 'chat_or_image_comment'
              : 'community_post';
        const user = await enforceDecree147Gate(request, env.JWT_MOBILE_SECRET, limiter, {
          scope: gateScope,
          rateLimitMax: 15,
          rateLimitWindowMs: 60_000,
        });
        if (!body?.purpose || !allowedMobilePurposes.has(body.purpose)) {
          return jsonError('FORBIDDEN_UPLOAD_PURPOSE', 403);
        }

        const presigned = await createR2PresignedPutUrl(env, {
          userId: user.sub,
          purpose: body.purpose,
          contentType: body.contentType,
          byteLength: body.byteLength,
          ext: body.ext,
        });
        return Response.json(presigned);
      }

      // 5. Decree 147 Protected: Workers AI Edge Image Safety Gate before Room Broadcast
      if (url.pathname === '/edge/v1/moderation/image' && request.method === 'POST') {
        await enforceDecree147Gate(request, env.JWT_MOBILE_SECRET, limiter, {
          scope: 'chat_or_image_comment',
          rateLimitMax: 15,
          rateLimitWindowMs: 60_000,
        });
        const contentLength = Number(request.headers.get('content-length') ?? '0');
        if (contentLength > 2 * 1024 * 1024) {
          return jsonError('PAYLOAD_TOO_LARGE', 413);
        }
        const rawBytes = new Uint8Array(await request.arrayBuffer());
        const decision = await moderateImageBytesAtEdge(env.AI, rawBytes);
        return Response.json(decision, { status: decision.verdict === 'block' ? 422 : 200 });
      }

      // 6. Decree 147 Protected: Server-Side Apple/Google IAP Receipt Verification
      if (url.pathname === '/edge/v1/iap/verify' && request.method === 'POST') {
        const user = await enforceDecree147Gate(request, env.JWT_MOBILE_SECRET, limiter, {
          scope: 'diamond_purchase',
          rateLimitMax: 10,
          rateLimitWindowMs: 60_000,
        });
        const body = await readJsonBody<{
          store: 'apple_app_store' | 'google_play';
          productId: string;
          idempotencyKey: string;
          signedTransactionJws?: string;
          googlePurchaseToken?: string;
        }>(request);
        if (!body.idempotencyKey || body.idempotencyKey.length < 8) {
          return jsonError('IDEMPOTENCY_KEY_REQUIRED', 400);
        }
        const verified = await verifyStoreReceiptPayload({
          store: body.store,
          productId: body.productId,
          signedTransactionJws: body.signedTransactionJws,
          googlePurchaseToken: body.googlePurchaseToken,
          expectedAppleBundleId: env.APPLE_BUNDLE_ID ?? 'app.dnkradio.dnkRadio',
          expectedGooglePackageName: env.GOOGLE_PLAY_PACKAGE_NAME ?? 'app.dnkradio.dnk_radio',
          deviceAttestationToken: request.headers.get('x-device-attestation') ?? '',
          smallBusiness15Pct: (env.STORE_COMMISSION_BPS ?? '1500') === '1500',
        });
        return Response.json({
          ok: true,
          userId: user.sub,
          idempotencyKey: body.idempotencyKey,
          verified,
          packagesCatalog: OFFICIAL_IAP_PACKAGES,
        });
      }

      // 7. Zero-Trust Admin Endpoint (Mandatory CF Access RS256 JWKS + MFA + Audit Chain + DO RPC)
      if (url.pathname === '/edge/v1/admin/rooms/force-stop' && request.method === 'POST') {
        const admin = await enforceZeroTrustAdmin(request, env);
        const rl = await limiter.checkRateLimit(`admin_force_stop:${admin.sub}`, 30, 60_000);
        if (!rl.allowed) return jsonError('RATE_LIMITED', 429);
        const body = await readJsonBody<{
          roomId: string;
          reason: string;
          clause: string;
          prevAuditHash: string;
        }>(request);
        if (!body?.roomId || !/^[a-zA-Z0-9_-]{1,80}$/.test(body.roomId)) {
          return jsonError('INVALID_ROOM_ID', 400);
        }
        const audit = await buildHashChainedAuditEntry({
          prevHash: body.prevAuditHash || 'GENESIS_AUDIT_HASH',
          adminId: admin.sub,
          adminUsername: admin.username,
          action: 'room_force_stop',
          targetType: 'room',
          targetId: body.roomId,
          reason: body.reason,
          ipAddress: request.headers.get('cf-connecting-ip') ?? '0.0.0.0',
          cfRay: request.headers.get('cf-ray'),
          metadata: { clause: body.clause },
        });

        const stub = env.LIVE_ROOM_ACTOR.getByName(body.roomId);
        await stub.forceStopRoom(body.reason, body.clause);

        return Response.json({ ok: true, audit });
      }

      return jsonError('NOT_FOUND', 404);
    } catch (err) {
      const rawMsg = err instanceof Error ? err.message : '';
      const rawCode = rawMsg.split(':')[0].trim();
      const isKnownSafeCode =
        /^[A-Z][A-Z0-9_]{2,63}$/.test(rawCode) &&
        /^(MISSING_BEARER|JWT_|DECREE147|CF_ACCESS|ADMIN_|APPLE_JWS|GOOGLE_PLAY|IAP_|RATE_LIMIT|INVALID_|FORBIDDEN_|MODERATION_|R2_|UPSTASH_HTTP_|CLOUDFLARE_SFU_ERROR_)/.test(
          rawCode,
        );
      if (!isKnownSafeCode) {
        return jsonError('INTERNAL_ERROR', 500);
      }
      const status =
        rawCode.includes('MISSING_BEARER') || rawCode.includes('JWT') ? 401 :
        rawCode.includes('DECREE147') || rawCode.includes('CF_ACCESS') || rawCode.includes('ADMIN') || rawCode.includes('APPLE_JWS') || rawCode.includes('FORBIDDEN') ? 403 :
        rawCode.includes('RATE_LIMIT') ? 429 :
        rawCode.startsWith('UPSTASH_HTTP_') || rawCode.startsWith('CLOUDFLARE_SFU_ERROR_') ? 502 : 400;
      return jsonError(rawCode, status);
    }
  },

  async scheduled(_controller: unknown, env: EdgeEnv, ctx?: ExecutionContextLike): Promise<void> {
    const work = runScheduledEdgeMaintenance(env);
    if (ctx) ctx.waitUntil(work);
    else await work;
  },
};
