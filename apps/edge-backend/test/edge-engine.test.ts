import assert from 'node:assert/strict';
import test from 'node:test';

import worker from '../src/index.ts';
import {
  BATCH_INTERVAL_MS,
  LiveRoomEngine,
  MAX_NORMAL_CHAT_PER_TICK,
  SEAT_HEARTBEAT_TTL_MS,
} from '../src/durable-objects/LiveRoomActor.ts';
import {
  enforceDecree147Gate,
  normalizeVietnamPhoneE164,
  signHs256Jwt,
} from '../src/middleware/decree147Gate.ts';
import {
  buildHashChainedAuditEntry,
  enforceZeroTrustAdmin,
  generateTotpCode,
  verifyTotpCode,
} from '../src/middleware/zeroTrustAdmin.ts';
import { tuneOpusSdpForBroadcastMode } from '../src/services/cloudflareRealtimeSfu.ts';
import { computePackageEconomics, verifyStoreReceiptPayload } from '../src/services/iapVerifier.ts';
import { createR2PresignedPutUrl } from '../src/services/r2Storage.ts';
import { EdgePresenceAndRateLimiter, InMemoryRedisAdapter } from '../src/services/upstashRedis.ts';
import { moderateImageBytesAtEdge, moderateVietnameseText } from '../src/services/workersAiModeration.ts';
import type { MicroBatchFrame } from '../src/types.ts';

test('LiveRoomEngine: 250ms micro-batching collapses 1,000 events with zero dropped gifts/seat events', async () => {
  const room = new LiveRoomEngine({
    roomId: 'room_mega_1',
    hostDjId: 'dj_main',
    title: 'Đêm Sài Gòn Không Ngủ',
    category: 'Tâm sự đêm khuya',
    guestSeatCount: 8,
    webrtcListenerCeiling: 350,
  });

  const receivedFrames: MicroBatchFrame[] = [];
  room.joinSession({
    id: 'sock_1',
    userId: 'listener_1',
    displayName: 'Minh Anh',
    avatarUrl: null,
    crownTier: 2,
    teamBadge: 'LUA',
    phoneVerified: true,
    isFollower: true,
    send: (raw) => receivedFrames.push(JSON.parse(raw) as MicroBatchFrame),
    close: () => {},
  });

  // Flood 250 normal viewer chat messages + 750 heart taps + 1 DJ chat + 1 Super Gift
  for (let i = 0; i < 250; i++) {
    room.enqueueChat({
      id: `m_${i}`,
      userId: `viewer_${i}`,
      displayName: `Viewer ${i}`,
      avatarUrl: null,
      crownTier: 0,
      teamBadge: null,
      kind: 'text',
      text: `Hello ${i}`,
      isHostOrSpeaker: false,
      ts: 1000 + i,
    });
  }
  room.enqueueChat({
    id: 'm_dj',
    userId: 'dj_main',
    displayName: 'DJ Main',
    avatarUrl: null,
    crownTier: 5,
    teamBadge: 'HOST',
    kind: 'text',
    text: 'Chào cả nhà nhé!',
    isHostOrSpeaker: true,
    ts: 2000,
  });

  for (let i = 0; i < 750; i++) {
    room.recordHeartOrReaction(1, '❤️');
  }

  room.enqueueGiftEffect(
    {
      giftCode: 'rong_anh_sang',
      senderId: 'vip_1',
      receiverId: 'dj_main',
      totalDiamonds: 4999,
    },
    2005,
  );

  // Tick 1 (250ms): flushes priority gift + DJ chat + max 20 viewer chat lines; hearts wait for 500ms tick 2
  const tick1 = room.flushMicroBatch(1250);
  assert.ok(tick1);
  assert.equal(tick1.priority.length, 1);
  assert.equal(tick1.priority[0].kind, 'gift:play');
  assert.equal(tick1.chat.length, 1 + MAX_NORMAL_CHAT_PER_TICK);
  assert.equal(tick1.droppedChatCount, 250 - MAX_NORMAL_CHAT_PER_TICK);
  assert.equal(tick1.hearts, undefined);

  // Tick 2 (500ms): flushes aggregated 750 hearts in one single JSON frame
  const tick2 = room.flushMicroBatch(1250 + BATCH_INTERVAL_MS);
  assert.ok(tick2);
  assert.equal(tick2.hearts?.delta, 750);
  assert.equal(tick2.hearts?.total, 750);
  assert.equal(receivedFrames.length, 2);
});

test('LiveRoomEngine: atomic seatVersion mutex prevents simultaneous double-claim & reclaims after 15s heartbeat', async () => {
  const room = new LiveRoomEngine(
    {
      roomId: 'room_seats',
      hostDjId: 'dj_host',
      title: 'Acoustic Đêm',
      category: 'Acoustic/Hát live',
      guestSeatCount: 8,
    },
    10_000,
  );

  await room.requestSeat(
    { userId: 'guest_a', displayName: 'Guest A', avatarUrl: null, phoneVerified: true, isFollower: true },
    0,
    10_010,
  );
  await room.requestSeat(
    { userId: 'guest_b', displayName: 'Guest B', avatarUrl: null, phoneVerified: true, isFollower: true },
    0,
    10_010,
  );

  // Fire two concurrent approvals targeting the exact same seat index 0 with the same expectedSeatVersion
  const initialVersion = room.seatVersion;
  const results = await Promise.allSettled([
    room.approveSeat('dj_host', 'guest_a', 0, initialVersion, 10_050),
    room.approveSeat('dj_host', 'guest_b', 0, initialVersion, 10_050),
  ]);

  const fulfilled = results.filter((r) => r.status === 'fulfilled');
  const rejected = results.filter((r) => r.status === 'rejected');
  assert.equal(fulfilled.length, 1);
  assert.equal(rejected.length, 1);
  assert.equal(room.seats[0].userId, 'guest_a');

  // Advance past 15s heartbeat TTL -> seat 0 is automatically reclaimed
  const reclaimed = await room.sweepExpiredSeats(10_050 + SEAT_HEARTBEAT_TTL_MS + 100);
  assert.deepEqual(reclaimed, [0]);
  assert.equal(room.seats[0].status, 'empty');
  assert.equal(room.seats[0].userId, null);
});

test('LiveRoomEngine: automatic WebRTC -> LL-HLS fallback at ceiling & WebRTC promotion upon seat approval', async () => {
  const room = new LiveRoomEngine({
    roomId: 'room_hybrid',
    hostDjId: 'dj_host',
    title: 'Mega Room',
    category: 'Kể chuyện ma',
    webrtcListenerCeiling: 3,
  });

  const makeSess = (id: string) => ({
    id: `s_${id}`,
    userId: id,
    displayName: id,
    avatarUrl: null,
    crownTier: 0,
    teamBadge: null,
    phoneVerified: true,
    isFollower: true,
    send: () => {},
    close: () => {},
  });

  const j1 = room.joinSession(makeSess('u1'));
  const j2 = room.joinSession(makeSess('u2'));
  assert.equal(j1.assignedTier, 'webrtc');
  assert.equal(j2.assignedTier, 'webrtc');

  // 3rd join crosses ceiling=3 -> passive listeners move to LL-HLS CDN
  const j3 = room.joinSession(makeSess('u3'));
  assert.equal(j3.assignedTier, 'll_hls');
  assert.ok(j3.llHlsPlaylistUrl?.endsWith('/live/room_hybrid/index.m3u8'));

  // Host approves u3 onto a guest seat -> u3 is immediately promoted to low-latency WebRTC!
  await room.approveSeat('dj_host', 'u3', 1);
  assert.equal(room.sessions.get('s_u3')?.transportTier, 'webrtc');
});

test('Opus Dual Mode SDP tuning: Speech Mono (48kbps + DTX + FEC) vs DJ Music Stereo (128kbps + FEC, no DTX)', () => {
  const rawSdp = [
    'v=0',
    'm=audio 9 UDP/TLS/RTP/SAVPF 111 63',
    'a=rtpmap:111 opus/48000/2',
    'a=rtpmap:63 red/48000/2',
    'a=fmtp:111 minptime=10;useinbandfec=1',
  ].join('\r\n');

  const speechSdp = tuneOpusSdpForBroadcastMode(rawSdp, 'speech_mono');
  assert.match(speechSdp, /usedtx=1/);
  assert.match(speechSdp, /stereo=0/);
  assert.match(speechSdp, /maxaveragebitrate=48000/);

  const musicSdp = tuneOpusSdpForBroadcastMode(rawSdp, 'dj_music_stereo');
  assert.match(musicSdp, /usedtx=0/);
  assert.match(musicSdp, /stereo=1;sprop-stereo=1/);
  assert.match(musicSdp, /maxaveragebitrate=128000/);
});

test('Decree 147 Gate: blocks unverified phone or unconsented under-16 minor, allows verified +84 user', async () => {
  assert.equal(normalizeVietnamPhoneE164('0912345678'), '+84912345678');

  const secret = '0123456789abcdef0123456789abcdef_mobile_secret';
  const limiter = new EdgePresenceAndRateLimiter(new InMemoryRedisAdapter());
  const exp = Math.floor(Date.now() / 1000) + 600;

  const unverifiedJwt = await signHs256Jwt(
    {
      sub: 'u_unverified',
      aud: 'dnk-mobile-app',
      username: 'minh',
      displayName: 'Minh',
      phoneVerified: false,
      verificationMethod: 'unverified',
      isMinorUnder16: false,
      guardianVerified: false,
      exp,
    },
    secret,
  );

  await assert.rejects(
    () =>
      enforceDecree147Gate(
        new Request('https://edge.dnk/go-live', {
          headers: { Authorization: `Bearer ${unverifiedJwt}` },
        }),
        secret,
        limiter,
        { scope: 'go_live', rateLimitMax: 5, rateLimitWindowMs: 60_000 },
      ),
    /DECREE147_PHONE_OTP_REQUIRED/,
  );

  const minorNoGuardianJwt = await signHs256Jwt(
    {
      sub: 'u_minor',
      aud: 'dnk-mobile-app',
      username: 'be_na',
      displayName: 'Bé Na',
      phoneVerified: true,
      verificationMethod: 'vn_phone_otp',
      isMinorUnder16: true,
      guardianVerified: false,
      exp,
    },
    secret,
  );

  await assert.rejects(
    () =>
      enforceDecree147Gate(
        new Request('https://edge.dnk/post', {
          headers: { Authorization: `Bearer ${minorNoGuardianJwt}` },
        }),
        secret,
        limiter,
        { scope: 'community_post', rateLimitMax: 5, rateLimitWindowMs: 60_000 },
      ),
    /DECREE147_GUARDIAN_CONSENT_REQUIRED/,
  );

  const validJwt = await signHs256Jwt(
    {
      sub: 'u_valid',
      aud: 'dnk-mobile-app',
      username: 'lan_anh',
      displayName: 'Lan Anh',
      phoneVerified: true,
      verificationMethod: 'vn_phone_otp',
      isMinorUnder16: false,
      guardianVerified: false,
      exp,
    },
    secret,
  );

  const claims = await enforceDecree147Gate(
    new Request('https://edge.dnk/go-live', {
      headers: { Authorization: `Bearer ${validJwt}` },
    }),
    secret,
    limiter,
    { scope: 'go_live', rateLimitMax: 5, rateLimitWindowMs: 60_000 },
  );
  assert.equal(claims.sub, 'u_valid');
});

test('R2 Presigned URL + Workers AI Image Moderation + 15% Small Business Economics + Zero-Trust TOTP Audit', async () => {
  // 1. R2 Presigned URL enforces WebP <= 200KB on live room image comments
  const presigned = await createR2PresignedPutUrl(
    {
      R2_ACCOUNT_ID: 'acc123',
      R2_ACCESS_KEY_ID: 'AKIA_TEST',
      R2_SECRET_ACCESS_KEY: 'SECRET_TEST_KEY',
      R2_BUCKET_NAME: 'dnk-radio-media',
      R2_PUBLIC_CDN_URL: 'https://cdn.dnkradio.app',
    },
    {
      userId: 'u_valid',
      purpose: 'room_image_comment',
      contentType: 'image/webp',
      byteLength: 98 * 1024,
    },
  );
  assert.match(presigned.uploadUrl, /X-Amz-Signature=/);
  assert.match(presigned.objectKey, /^room-comments-webp\//);

  await assert.rejects(
    () =>
      createR2PresignedPutUrl(
        {
          R2_ACCOUNT_ID: 'acc123',
          R2_ACCESS_KEY_ID: 'AKIA_TEST',
          R2_SECRET_ACCESS_KEY: 'SECRET_TEST_KEY',
          R2_BUCKET_NAME: 'dnk-radio-media',
          R2_PUBLIC_CDN_URL: 'https://cdn.dnkradio.app',
        },
        {
          userId: 'u_valid',
          purpose: 'room_image_comment',
          contentType: 'image/png',
          byteLength: 98 * 1024,
        },
      ),
    /INVALID_CONTENT_TYPE/,
  );

  // 2. Workers AI blocks NSFW images and scam text
  const nsfwCheck = await moderateImageBytesAtEdge(
    {
      run: async () => [{ label: 'explicit_nudity', score: 0.91 }],
    },
    new Uint8Array(32),
  );
  assert.equal(nsfwCheck.verdict, 'block');
  assert.equal(moderateVietnameseText('trang cá độ nạp lậu kim cương').verdict, 'block');

  // 3. Unit Economics: 100k VND -> 700 Diamonds -> 58.8% net margin at 15% Small Business Tier
  const econ15 = computePackageEconomics(100_000, 700, true);
  assert.equal(econ15.netAfterStoreVnd, 85_000);
  assert.equal(econ15.maxDjPayoutVnd, 35_000);
  assert.equal(econ15.platformRetainedVnd, 50_000);
  assert.equal(econ15.platformNetMarginPct, 58.8);

  const jwsPayload = Buffer.from(
    JSON.stringify({
      transactionId: 'apple_tx_9001',
      bundleId: 'app.dnkradio.dnkRadio',
      productId: 'app.dnkradio.diamonds.700',
    }),
  ).toString('base64url');
  // Unsigned / unverified Apple JWS MUST be rejected (prevents free diamond forgery!)
  await assert.rejects(
    () =>
      verifyStoreReceiptPayload({
        store: 'apple_app_store',
        productId: 'app.dnkradio.diamonds.700',
        signedTransactionJws: `eyJhbGciOiJFUzI1NiJ9.${jwsPayload}.forged_sig`,
        expectedAppleBundleId: 'app.dnkradio.dnkRadio',
        expectedGooglePackageName: 'app.dnkradio.dnk_radio',
        deviceAttestationToken: 'play_integrity_or_app_attest_valid_token_12345',
      }),
    /APPLE_JWS_VERIFIER_UNCONFIGURED/,
  );

  // Invalid Apple JWS signature MUST be rejected
  await assert.rejects(
    () =>
      verifyStoreReceiptPayload({
        store: 'apple_app_store',
        productId: 'app.dnkradio.diamonds.700',
        signedTransactionJws: `eyJhbGciOiJFUzI1NiJ9.${jwsPayload}.bad_sig`,
        expectedAppleBundleId: 'app.dnkradio.dnkRadio',
        expectedGooglePackageName: 'app.dnkradio.dnk_radio',
        deviceAttestationToken: 'play_integrity_or_app_attest_valid_token_12345',
        appleVerifySignature: async () => false,
      }),
    /APPLE_JWS_INVALID_SIGNATURE/,
  );

  const iap = await verifyStoreReceiptPayload({
    store: 'apple_app_store',
    productId: 'app.dnkradio.diamonds.700',
    signedTransactionJws: `eyJhbGciOiJFUzI1NiJ9.${jwsPayload}.sig`,
    expectedAppleBundleId: 'app.dnkradio.dnkRadio',
    expectedGooglePackageName: 'app.dnkradio.dnk_radio',
    deviceAttestationToken: 'play_integrity_or_app_attest_valid_token_12345',
    appleVerifySignature: async () => true,
  });
  assert.equal(iap.packageSpec.diamonds, 700);

  // 4. Zero-Trust Cloudflare Access + TOTP MFA + Hash-Chained Audit Log
  const totpSecret = 'JBSWY3DPEHPK3PXP';
  const code = await generateTotpCode(totpSecret, 1_700_000_000_000);
  assert.equal(await verifyTotpCode(totpSecret, code, 1_700_000_000_000), true);

  const exp = Math.floor(Date.now() / 1000) + 600;
  const cfAssertion = `hdr.${Buffer.from(
    JSON.stringify({
      aud: ['cf_aud_dnk_admin'],
      email: 'thuyduy@admin.dnkradio.internal',
      exp,
    }),
  ).toString('base64url')}.sig`;

  const adminPortalSecret = 'admin_portal_isolated_secret_0123456789abcdef';
  const adminJwt = await signHs256Jwt(
    {
      sub: 'staff_admin_thuyduy',
      aud: 'dnk-admin-portal',
      username: 'thuyduy',
      mfaVerified: true,
      cfAccessEmail: 'thuyduy@admin.dnkradio.internal',
      exp,
    },
    adminPortalSecret,
  );

  const adminClaims = await enforceZeroTrustAdmin(
    new Request('https://admin.dnkradio.internal/edge/v1/admin/rooms/force-stop', {
      headers: {
        'cf-access-jwt-assertion': cfAssertion,
        Authorization: `Bearer ${adminJwt}`,
      },
    }),
    {
      CF_ACCESS_AUD: 'cf_aud_dnk_admin',
      CF_ACCESS_TEAM_DOMAIN: 'dnkradio.cloudflareaccess.com',
      JWT_ADMIN_PORTAL_SECRET: adminPortalSecret,
    },
    async () => true,
  );
  assert.equal(adminClaims.username, 'thuyduy');

  const log1 = await buildHashChainedAuditEntry({
    prevHash: 'GENESIS',
    adminId: adminClaims.sub,
    adminUsername: adminClaims.username,
    action: 'approve_cashout',
    targetType: 'cashout_request',
    targetId: 'co_123',
    reason: 'KYC 18+ verified & Star ledger balanced',
    ipAddress: '10.0.0.5',
    nowMs: 5000,
  });
  const log2 = await buildHashChainedAuditEntry({
    prevHash: log1.entryHash,
    adminId: adminClaims.sub,
    adminUsername: adminClaims.username,
    action: 'room_force_stop',
    targetType: 'room',
    targetId: 'room_bad',
    reason: 'Vi phạm Nghị định 147 Điều 24',
    ipAddress: '10.0.0.5',
    nowMs: 6000,
  });
  assert.equal(log2.prevHash, log1.entryHash);
  assert.equal(log2.entryHash.length, 64);
});

test('Edge Worker /edge/v1/r2/presign blocks mobile upload to admin-only gift_vap_asset prefix (403)', async () => {
  const mobileSecret = '0123456789abcdef0123456789abcdef_mobile_secret';
  const exp = Math.floor(Date.now() / 1000) + 600;
  const validMobileJwt = await signHs256Jwt(
    {
      sub: 'u_mobile_verified',
      aud: 'dnk-mobile-app',
      username: 'verified_fan',
      displayName: 'Verified Fan',
      phoneVerified: true,
      verificationMethod: 'vn_phone_otp',
      isMinorUnder16: false,
      guardianVerified: false,
      exp,
    },
    mobileSecret,
  );

  const env = {
    JWT_MOBILE_SECRET: mobileSecret,
    R2_ACCOUNT_ID: 'acc123',
    R2_ACCESS_KEY_ID: 'AKIA_TEST',
    R2_SECRET_ACCESS_KEY: 'SECRET_TEST_KEY',
    R2_BUCKET_NAME: 'dnk-radio-media',
    R2_PUBLIC_CDN_URL: 'https://cdn.dnkradio.app',
  } as any;

  // 1. Mobile user attempting to presign admin-only `gift_vap_asset` MUST receive 403
  const blockedRes = await worker.fetch(
    new Request('https://edge.dnkradio.app/edge/v1/r2/presign', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${validMobileJwt}`,
        'content-type': 'application/json',
      },
      body: JSON.stringify({
        purpose: 'gift_vap_asset',
        contentType: 'video/mp4',
        byteLength: 512_000,
      }),
    }),
    env,
  );
  assert.equal(blockedRes.status, 403);
  const blockedJson = (await blockedRes.json()) as { error?: { code?: string } };
  assert.equal(blockedJson.error?.code, 'FORBIDDEN_UPLOAD_PURPOSE');

  // 2. Valid mobile purpose (`room_image_comment`) succeeds with 200
  const okRes = await worker.fetch(
    new Request('https://edge.dnkradio.app/edge/v1/r2/presign', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${validMobileJwt}`,
        'content-type': 'application/json',
      },
      body: JSON.stringify({
        purpose: 'room_image_comment',
        contentType: 'image/webp',
        byteLength: 64 * 1024,
      }),
    }),
    env,
  );
  assert.equal(okRes.status, 200);
  const okJson = (await okRes.json()) as { objectKey?: string };
  assert.match(okJson.objectKey ?? '', /^room-comments-webp\//);
});

test('Edge Worker sanitizes unexpected runtime errors to 500 INTERNAL_ERROR with zero internal leak', async () => {
  const secret = 'test-edge-secret-32-bytes-minimum-1234';
  const validMobileJwt = await signHs256Jwt(
    {
      sub: 'u_err_test',
      aud: 'dnk-mobile-app',
      username: 'err_tester',
      displayName: 'Err Tester',
      phoneVerified: true,
      verificationMethod: 'vn_phone_otp',
      isMinorUnder16: false,
      guardianVerified: false,
      exp: Math.floor(Date.now() / 1000) + 300,
    },
    secret,
  );
  // Broken DO binding throws a raw internal TypeError with sensitive path/SQL text
  const brokenEnv = {
    JWT_MOBILE_SECRET: secret,
    LIVE_ROOM_ACTOR: {
      getByName() {
        throw new Error('SQLITE_CORRUPT: /srv/internal/secret_table failed at line 42');
      },
    },
  } as any;

  const res = await worker.fetch(
    new Request('https://edge.dnkradio.app/edge/v1/rooms/create', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${validMobileJwt}`,
        'content-type': 'application/json',
      },
      body: JSON.stringify({ roomId: 'room_safe_1', title: 'Test Room', category: 'music' }),
    }),
    brokenEnv,
  );
  assert.equal(res.status, 500);
  const text = await res.text();
  assert.ok(!text.includes('SQLITE_CORRUPT') && !text.includes('/srv/internal'), 'Raw internal error must NEVER leak');
  assert.deepEqual(JSON.parse(text), { error: { code: 'INTERNAL_ERROR' } });
});

test('Edge Worker returns 400 (not 500) on malformed URI roomId or malformed JSON body', async () => {
  const secret = 'test-edge-secret-32-bytes-minimum-1234';
  const validMobileJwt = await signHs256Jwt(
    {
      sub: 'u_bad_input',
      aud: 'dnk-mobile-app',
      username: 'bad_input',
      displayName: 'Bad Input',
      phoneVerified: true,
      verificationMethod: 'vn_phone_otp',
      isMinorUnder16: false,
      guardianVerified: false,
      exp: Math.floor(Date.now() / 1000) + 300,
    },
    secret,
  );
  const env = { JWT_MOBILE_SECRET: secret } as any;

  const badUriRes = await worker.fetch(
    new Request('https://edge.dnkradio.app/edge/v1/rooms/ws/%E0%A4%A', {
      headers: { Authorization: `Bearer ${validMobileJwt}` },
    }),
    env,
  );
  assert.equal(badUriRes.status, 400);
  assert.deepEqual(await badUriRes.json(), { error: { code: 'INVALID_ROOM_ID' } });

  const badJsonRes = await worker.fetch(
    new Request('https://edge.dnkradio.app/edge/v1/presence/following-live', {
      method: 'POST',
      headers: { Authorization: `Bearer ${validMobileJwt}`, 'content-type': 'application/json' },
      body: '{"followedUserIds":[',
    }),
    env,
  );
  assert.equal(badJsonRes.status, 400);
  assert.deepEqual(await badJsonRes.json(), { error: { code: 'INVALID_JSON_BODY' } });
});
