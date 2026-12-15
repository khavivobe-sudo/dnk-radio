import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';

import { verifyAuditHashChain } from '../../apps/admin-portal/src/portal-app.js';
import { loadConfig } from '../src/config.ts';
import { generateNodeTotp } from '../src/services/v6SuperApp.ts';
import { expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;

before(async () => {
  server = await startTestServer({
    env: {
      DECREE147_ENFORCE: 'true',
      ADMIN_PORTAL_TOTP_SECRET: 'JBSWY3DPEHPK3PXP',
      JWT_ADMIN_PORTAL_SECRET: 'test-admin-portal-isolated-jwt-secret-0123456789abcdef',
    },
  });
});

after(async () => {
  await server.close();
});

test('Production config refuses to boot with default or missing staff admin passwords', () => {
  assert.throws(
    () =>
      loadConfig({
        NODE_ENV: 'production',
        PUBLIC_BASE_URL: 'https://api.dnkradio.app',
        JWT_ACCESS_SECRET: 'prod-access-secret-0123456789abcdef0123456789abcdef',
        JWT_REFRESH_SECRET: 'prod-refresh-secret-0123456789abcdef0123456789abcdef',
        ENABLE_DEV_LOGIN: 'false',
      }),
    /ADMIN_THUYDUY_PASSWORD|JWT_ADMIN_PORTAL_SECRET/,
  );
});

test('Decree 147 Phone OTP + Mutual-Follow 24h Moments + Following Live Dot + Retention Suite', async () => {
  const dj = await server.devLogin(uniqueEmail('v6.dj'), { displayName: 'DJ Ánh Trăng' });
  const fan = await server.devLogin(uniqueEmail('v6.fan'), { displayName: 'Fan Đêm Khuya' });
  const stranger = await server.devLogin(uniqueEmail('v6.stranger'), { displayName: 'Người Lạ' });

  // 1. Unverified account is blocked from posting 24h Moment per Decree 147
  const blockedMoment = await server.api('POST', '/api/v1/v6/moments-24h', {
    token: dj.accessToken,
    body: { mediaUrl: 'https://cdn.dnkradio.app/moments-24h/m1.webp', caption: 'Đêm mưa Sài Gòn' },
  });
  assert.equal(blockedMoment.status, 403);

  // 2. Under-16 minor without guardian phone is rejected at OTP request
  const minorNoGuardian = await server.api('POST', '/api/v1/v6/auth/phone-otp/request', {
    token: stranger.accessToken,
    body: { phone: '0912345678', birthYear: 2014 },
  });
  assert.equal(minorNoGuardian.status, 400);

  // 3. Verify Vietnam Phone OTP (+84) for DJ & Fan
  async function verifyPhone(sess: Session, phone: string): Promise<void> {
    const reqRes = expectOk(
      await server.api('POST', '/api/v1/v6/auth/phone-otp/request', {
        token: sess.accessToken,
        body: { phone, birthYear: 2001 },
      }),
      'request otp',
    );
    assert.ok(reqRes.devCode);
    expectOk(
      await server.api('POST', '/api/v1/v6/auth/phone-otp/verify', {
        token: sess.accessToken,
        body: { challengeId: reqRes.challengeId, code: reqRes.devCode },
      }),
      'verify otp',
    );
  }

  await verifyPhone(dj, '0901112233');
  await verifyPhone(fan, '0904445566');

  // 4. DJ posts a 24h Moment; one-way follow from Fan -> DJ is NOT enough!
  expectOk(
    await server.api('POST', '/api/v1/v6/moments-24h', {
      token: dj.accessToken,
      body: { mediaUrl: 'https://cdn.dnkradio.app/moments-24h/m1.webp', caption: 'Chỉ bạn bè follow 2 chiều' },
    }),
    'create 24h moment',
  );

  expectOk(
    await server.api('POST', `/api/v1/users/${dj.user.id}/follow`, { token: fan.accessToken }),
    'one-way follow',
  );

  const oneWayFeed = expectOk(
    await server.api('GET', '/api/v1/v6/moments-24h/feed', { token: fan.accessToken }),
    'one-way moments feed',
  );
  assert.equal(oneWayFeed.items.length, 0, 'one-way follower must NOT see 24h Locket moment');

  // DJ follows Fan back -> Mutual Follow established -> Moment is now visible!
  expectOk(
    await server.api('POST', `/api/v1/users/${fan.user.id}/follow`, { token: dj.accessToken }),
    'mutual follow back',
  );
  const mutualFeed = expectOk(
    await server.api('GET', '/api/v1/v6/moments-24h/feed', { token: fan.accessToken }),
    'mutual moments feed',
  );
  assert.equal(mutualFeed.items.length, 1);
  assert.equal(mutualFeed.items[0].caption, 'Chỉ bạn bè follow 2 chiều');

  // 5. DJ opens a Live Room -> Fan's Following Bar immediately returns direct /live/room link
  const room = expectOk(
    await server.api('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Tâm sự đêm khuya 2h sáng', topic: 'Tâm sự đêm khuya' },
    }),
    'create room',
  );
  const liveDots = expectOk(
    await server.api('GET', '/api/v1/v6/presence/following-live', { token: fan.accessToken }),
    'following live bar',
  );
  assert.equal(liveDots.items.length, 1);
  assert.equal(liveDots.items[0].roomId, room.id);

  // 6. WebP room image comment: AI blocks high NSFW score, allows clean WebP
  const blockedImg = await server.api('POST', `/api/v1/v6/rooms/${room.id}/image-comment`, {
    token: fan.accessToken,
    body: {
      webpUrl: 'https://cdn.dnkradio.app/room-comments-webp/bad.webp',
      byteSize: 95_000,
      simulatedNsfwScore: 0.92,
    },
  });
  assert.equal(blockedImg.status, 422);

  const okImg = expectOk(
    await server.api('POST', `/api/v1/v6/rooms/${room.id}/image-comment`, {
      token: fan.accessToken,
      body: {
        webpUrl: 'https://cdn.dnkradio.app/room-comments-webp/chill.webp',
        byteSize: 92_000,
        caption: 'Góc bàn học đêm nay',
      },
    }),
    'clean webp comment',
  );
  assert.equal(okImg.verdict, 'allow');

  // 7. Voice Tag vote (14 tags), Fanboard, Poke DJ, Daily +30 EXP & Saved Cast
  const tags = expectOk(
    await server.api('POST', `/api/v1/v6/users/${dj.user.id}/voice-tags/vote`, {
      token: fan.accessToken,
      body: { voiceTag: 'tram_am' },
    }),
    'vote voice tag',
  );
  assert.equal(tags.tallies.tram_am, 1);

  expectOk(
    await server.api('POST', `/api/v1/v6/users/${dj.user.id}/fanboard`, {
      token: fan.accessToken,
      body: { content: 'Giọng DJ ấm quá, chúc ngủ ngon!' },
    }),
    'post fanboard',
  );
  const fb = expectOk(await server.api('GET', `/api/v1/v6/users/${dj.user.id}/fanboard`), 'list fanboard');
  assert.equal(fb.items.length, 1);

  const exp1 = expectOk(
    await server.api('POST', '/api/v1/v6/gamification/daily-room-checkin', { token: fan.accessToken }),
    'daily checkin 1',
  );
  assert.equal(exp1.awardedExp, 30);
  const exp2 = expectOk(
    await server.api('POST', '/api/v1/v6/gamification/daily-room-checkin', { token: fan.accessToken }),
    'daily checkin duplicate',
  );
  assert.equal(exp2.awardedExp, 0);

  expectOk(
    await server.api('POST', `/api/v1/v6/rooms/${room.id}/casts`, {
      token: dj.accessToken,
      body: {
        title: 'Tập 1: Chuyện người thức khuya',
        audioUrl: 'https://cdn.dnkradio.app/casts/ep1.m4a',
        durationMs: 180_000,
      },
    }),
    'save cast',
  );
});

test('Dual-Ledger IAP + Same-Team +5% Star Bonus + KYC 18+ Cashout + Zero-Trust TOTP Admin Audit Immutability', async () => {
  const sender = await server.devLogin(uniqueEmail('v6.whale'), { displayName: 'Người Ủng Hộ' });
  const dj = await server.devLogin(uniqueEmail('v6.star.dj'), { displayName: 'DJ Ngôi Sao' });

  for (const [sess, phone] of [
    [sender, '0987654321'],
    [dj, '0977665544'],
  ] as const) {
    const r = expectOk(
      await server.api('POST', '/api/v1/v6/auth/phone-otp/request', {
        token: sess.accessToken,
        body: { phone, birthYear: 1999 },
      }),
      'otp req',
    );
    expectOk(
      await server.api('POST', '/api/v1/v6/auth/phone-otp/verify', {
        token: sess.accessToken,
        body: { challengeId: r.challengeId, code: r.devCode },
      }),
      'otp verify',
    );
  }

  // 1. Both join the same Gia tộc (Team) -> +5% Star bonus activates!
  const team = expectOk(
    await server.api('POST', '/api/v1/v6/teams', {
      token: dj.accessToken,
      body: { code: 'DEMKHUYA', name: 'Hội Đêm Khuya', badgeLabel: 'ĐÊM' },
    }),
    'create team',
  );
  expectOk(
    await server.api('POST', `/api/v1/v6/teams/${team.id}/join`, { token: sender.accessToken }),
    'join team',
  );

  // 2. Top-up 2x 2,000,000 VND IAP packages (2 * 14,800 = 29,600 Diamonds) with idempotency protection
  for (const idx of [1, 2]) {
    const iapRes = expectOk(
      await server.api('POST', '/api/v1/v6/wallet/iap/verify', {
        token: sender.accessToken,
        body: {
          store: 'apple_app_store',
          productId: 'diamonds_14800',
          transactionId: `apple_tx_v6_${idx}`,
          idempotencyKey: `idem_iap_v6_${idx}`,
          attestationToken: 'app_attest_valid_hardware_token_v6',
          smallBusiness15Pct: true,
        },
      }),
      `iap ${idx}`,
    );
    assert.equal(iapRes.replayed, false);
    assert.equal(iapRes.storeFeeBps, 1500);
  }

  // Replay same idempotencyKey -> must NOT double-credit Diamonds!
  const replayIap = expectOk(
    await server.api('POST', '/api/v1/v6/wallet/iap/verify', {
      token: sender.accessToken,
      body: {
        store: 'apple_app_store',
        productId: 'diamonds_14800',
        transactionId: 'apple_tx_v6_1',
        idempotencyKey: 'idem_iap_v6_1',
        attestationToken: 'app_attest_valid_hardware_token_v6',
      },
    }),
    'iap replay',
  );
  assert.equal(replayIap.replayed, true);
  assert.equal(replayIap.diamondsBalance, 29_600);

  // 3. Send 4x Rồng Ánh Sáng (4 * 4999 = 19,996 Diamonds) -> +5% same-Team bonus gives 20,996 Stars!
  const giftRes = expectOk(
    await server.api('POST', '/api/v1/v6/gifts/vap-pag/send', {
      token: sender.accessToken,
      body: {
        roomId: 'room_live_1',
        receiverId: dj.user.id,
        giftCode: 'gift_campfire_meteor_vip',
        count: 20,
        idempotencyKey: 'idem_dragon_gift_001',
      },
    }),
    'send 4x dragon',
  );
  assert.equal(giftRes.diamondCost, 20_000);
  assert.equal(giftRes.teamBonusStars, Math.ceil(20_000 * 0.05));
  assert.equal(giftRes.receiverStarsAfter, 20_000 + Math.ceil(20_000 * 0.05)); // 21,000 Stars >= 20,000 threshold!

  // 4. Cashout blocked before 18+ KYC; succeeds after 18+ KYC (20,000 Stars * 50 VND = 1,000,000 VND)
  const noKycCo = await server.api('POST', '/api/v1/v6/wallet/stars/cashout', {
    token: dj.accessToken,
    body: {
      starsToCashout: 20_000,
      bankCode: 'VCB',
      bankAccountNumber: '0123456789',
      accountHolderName: 'NGUYEN VAN DJ',
      idempotencyKey: 'idem_co_001',
    },
  });
  assert.equal(noKycCo.status, 403);

  expectOk(
    await server.api('POST', '/api/v1/v6/wallet/kyc/submit', {
      token: dj.accessToken,
      body: { fullName: 'NGUYEN VAN DJ', birthYear: 1998, citizenIdNumber: '079098001234' },
    }),
    'submit kyc 18+',
  );

  const co = expectOk(
    await server.api('POST', '/api/v1/v6/wallet/stars/cashout', {
      token: dj.accessToken,
      body: {
        starsToCashout: 20_000,
        bankCode: 'VCB',
        bankAccountNumber: '0123456789',
        accountHolderName: 'NGUYEN VAN DJ',
        idempotencyKey: 'idem_co_001',
      },
    }),
    'request star cashout',
  );
  assert.equal(co.payoutVnd, 1_000_000);
  assert.equal(co.starsRemaining, 1_000);

  // 5. Mobile user token CANNOT access Zero-Trust Admin Portal endpoints (`aud` isolation)
  const mobileAttack = await server.api('GET', '/api/v1/admin-portal/overview', {
    token: sender.accessToken,
  });
  assert.ok(mobileAttack.status === 401 || mobileAttack.status === 403);

  // 6. Staff Admin logs into Admin Portal using TOTP MFA and approves Cashout
  const totp = generateNodeTotp('JBSWY3DPEHPK3PXP');
  const adminPortalSession = expectOk(
    await server.api('POST', '/api/v1/admin-portal/auth/login', {
      body: {
        username: 'thuyduy',
        password: process.env.ADMIN_THUYDUY_PASSWORD,
        totpCode: totp,
      },
    }),
    'admin portal totp login',
  );

  const overview = expectOk(
    await server.api('GET', '/api/v1/admin-portal/overview', {
      token: adminPortalSession.accessToken,
    }),
    'admin portal overview',
  );
  assert.equal(overview.ledgerBalanced, true);

  expectOk(
    await server.api('POST', `/api/v1/admin-portal/cashouts/${co.cashoutId}/review`, {
      token: adminPortalSession.accessToken,
      body: { decision: 'approved', reason: 'Đối soát sổ cái Sao & KYC CCCD hợp lệ' },
    }),
    'approve cashout',
  );

  const audits = expectOk(
    await server.api('GET', '/api/v1/admin-portal/audit-logs', {
      token: adminPortalSession.accessToken,
    }),
    'audit logs',
  );
  assert.ok(audits.items.length >= 2);
  const chainCheck = await verifyAuditHashChain(audits.items);
  assert.equal(chainCheck.valid, true);

  // 7. Prove DB-level trigger blocks UPDATE and DELETE on admin_audit_logs!
  await assert.rejects(
    () =>
      server.runtime.db.run("UPDATE admin_audit_logs SET reason = 'tampered' WHERE id = ?", [
        audits.items[0].id,
      ]),
    /IMMUTABLE_AUDIT_LEDGER/,
  );
  await assert.rejects(
    () => server.runtime.db.run('DELETE FROM admin_audit_logs WHERE id = ?', [audits.items[0].id]),
    /IMMUTABLE_AUDIT_LEDGER/,
  );
});


test('8-Seat DJ Stereo Room + Seat 7 Approval + Soundboard + Word-Chain + Compliance/Casts Reads', async () => {
  const dj = await server.devLogin(uniqueEmail('v6.stereo.dj'), { displayName: 'DJ Acoustic' });
  const guest = await server.devLogin(uniqueEmail('v6.guest7'), { displayName: 'Khách Ghế 8' });

  for (const [sess, phone] of [
    [dj, '0911223344'],
    [guest, '0922334455'],
  ] as const) {
    const r = expectOk(
      await server.api('POST', '/api/v1/v6/auth/phone-otp/request', {
        token: sess.accessToken,
        body: { phone, birthYear: 2001 },
      }),
      'otp req',
    );
    expectOk(
      await server.api('POST', '/api/v1/v6/auth/phone-otp/verify', {
        token: sess.accessToken,
        body: { challengeId: r.challengeId, code: r.devCode },
      }),
      'otp verify',
    );
  }

  const comp = expectOk(
    await server.api('GET', '/api/v1/v6/me/compliance', { token: dj.accessToken }),
    'compliance summary',
  );
  assert.equal(comp.phoneVerified, true);

  const room = expectOk(
    await server.api('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: {
        title: 'Đêm nhạc Acoustic 8 ghế Stereo',
        topic: 'Acoustic/Hát live',
        guestSeatCount: 8,
        audioMode: 'dj_music_stereo',
      },
    }),
    'create 8-seat room',
  );
  assert.equal(room.seats.length, 8);

  // Request & accept the 8th guest seat (index 7)
  expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/seats/7/request`, { token: guest.accessToken }),
    'request seat 7',
  );
  const accepted = expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/seats/7/accept`, {
      token: dj.accessToken,
      body: { userId: guest.user.id },
    }),
    'accept seat 7',
  );
  assert.equal(accepted.seats[7].state, 'occupied');
  assert.equal(accepted.seats[7].user.id, guest.user.id);

  // DJ locks seat 6 -> guest cannot request seat 6 (`403 SEAT_LOCKED`), then DJ unlocks seat 6
  const lockRes = expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/seats/6/lock`, {
      token: dj.accessToken,
      body: { locked: true },
    }),
    'lock seat 6',
  );
  assert.equal(lockRes.seats[6].locked, true);

  const blockedReq = await server.api('POST', `/api/v1/rooms/${room.id}/seats/6/request`, {
    token: guest.accessToken,
  });
  assert.equal(blockedReq.status, 403);

  expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/seats/6/lock`, {
      token: dj.accessToken,
      body: { locked: false },
    }),
    'unlock seat 6',
  );

  // DJ host-mutes occupied seat 7 -> guest cannot self-unmute until DJ lifts host-mute
  const hmRes = expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/seats/7/host-mute`, {
      token: dj.accessToken,
      body: { muted: true },
    }),
    'host mute seat 7',
  );
  assert.equal(hmRes.seats[7].hostMuted, true);

  const selfUnmuteBlocked = await server.api('POST', `/api/v1/rooms/${room.id}/seats/7/mic`, {
    token: guest.accessToken,
    body: { muted: false },
  });
  assert.equal(selfUnmuteBlocked.status, 403);

  expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/seats/7/heartbeat`, {
      token: guest.accessToken,
    }),
    'seat 7 heartbeat',
  );

  // Soundboard & Word-Chain mini-game
  expectOk(
    await server.api('POST', `/api/v1/v6/rooms/${room.id}/soundboard`, {
      token: dj.accessToken,
      body: { fxCode: 'lofi_rain' },
    }),
    'soundboard fx',
  );
  expectOk(
    await server.api('POST', `/api/v1/v6/rooms/${room.id}/minigame/word-chain`, {
      token: guest.accessToken,
      body: { phrase: 'đêm khuya' },
    }),
    'word chain valid',
  );
  const badPhrase = await server.api('POST', `/api/v1/v6/rooms/${room.id}/minigame/word-chain`, {
    token: guest.accessToken,
    body: { phrase: 'một' },
  });
  assert.equal(badPhrase.status, 400);

  // Save Cast + read Casts, Voice Tags & Teams
  expectOk(
    await server.api('POST', `/api/v1/v6/rooms/${room.id}/casts`, {
      token: dj.accessToken,
      body: {
        title: 'Acoustic đêm mưa',
        audioUrl: 'https://cdn.dnkradio.app/casts/acoustic.m4a',
        durationMs: 240_000,
      },
    }),
    'save cast',
  );
  const casts = expectOk(await server.api('GET', `/api/v1/v6/users/${dj.user.id}/casts`), 'list casts');
  assert.equal(casts.items.length, 1);

  expectOk(
    await server.api('POST', `/api/v1/v6/users/${dj.user.id}/voice-tags/vote`, {
      token: guest.accessToken,
      body: { voiceTag: 'truyen_cam' },
    }),
    'vote voice tag',
  );
  const tallies = expectOk(await server.api('GET', `/api/v1/v6/users/${dj.user.id}/voice-tags`), 'read voice tags');
  assert.equal(tallies.tallies.truyen_cam, 1);

  const teams = expectOk(await server.api('GET', '/api/v1/v6/teams', { token: dj.accessToken }), 'list teams');
  assert.ok(Array.isArray(teams.items));
});
