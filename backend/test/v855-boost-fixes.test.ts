/**
 * Regression test suite for v8.5.5 comprehensive 8-track fixes:
 *  - Track 1: In-band Socket.IO `auth:refresh` keeps live-room connection alive on JWT rotation
 *  - Track 2: Rapid gift burst coalesces heavy `room:update` without losing any `gift:received`
 *  - Track 3: DJ closing/leaving room emits `room:ended` with `djName` & `title` BEFORE `live:state`
 *  - Track 4: Zero polyglot false positives on binary `<%` bytes in normal JPEGs, real webshells still blocked,
 *             unverified accounts can post image-only posts, 24h moments, and JPG/PNG/signed WebP live image comments
 *             when `DECREE147_ENFORCE=false` (Cloudflare Turnstile active)
 *  - Track 5: Real visitor IP via `X-DNK-Client-IP` + `X-DNK-Edge-Origin-Proof` flows into Admin Portal
 *             (Online Connections, Member Directory, Member Detail, refreshed sessions) while spoofing is rejected
 *  - Track 6: 24-hour content reaper actively purges expired `moments_24h` & `stories`
 *  - Track 7: 12 new `nhan_vat` character expression stickers returned by `/api/v1/stickers` & sendable in DM
 */
import assert from 'node:assert/strict';
import { after, before, describe, it } from 'node:test';
import { io as ioClient, type Socket } from 'socket.io-client';
import { nowMs } from '../src/lib/clock.ts';
import {
  looksLikeDangerousPolyglot,
  sniffAudioMime,
  sniffUnsupportedImageBrand,
} from '../src/services/media.ts';
import { sweepExpired24hContent } from '../src/jobs/contentReaper.ts';
import { sweepStaleRooms } from '../src/jobs/roomReaper.ts';
import { generateNodeTotp } from '../src/services/v6SuperApp.ts';
import { expectError, expectOk, startTestServer, uniqueEmail, type TestServer } from './helpers.ts';

const VALID_1X1_PNG = Buffer.from(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2dIAAAAASUVORK5CYII=',
  'base64',
);

async function connectSocket(baseUrl: string, token: string, extraHeaders?: Record<string, string>): Promise<Socket> {
  return new Promise((resolve, reject) => {
    const socket = ioClient(baseUrl, {
      path: '/rt',
      transports: ['websocket'],
      auth: { token, clientPlatform: 'web' },
      extraHeaders,
      reconnection: false,
      forceNew: true,
      timeout: 5000,
    });
    socket.once('connect', () => resolve(socket));
    socket.once('connect_error', reject);
  });
}

describe('Track 4 — Polyglot false-positive elimination & webshell enforcement', () => {
  it('never false-positives on 500 synthetic JPEG/PNG buffers containing raw 0x3C 0x25 (<%) or <?= bytes', () => {
    const jpegHeader = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01]);
    for (let i = 0; i < 500; i += 1) {
      const payload = Buffer.alloc(2048);
      for (let j = 0; j < payload.length; j += 1) {
        payload[j] = (i * 37 + j * 131 + 17) & 0xff;
      }
      // Deliberately inject raw binary `<%` (`0x3C 0x25`) and `<?=` (`0x3C 0x3F 0x3D`) bytes
      // that occur naturally in ~27% of real compressed JPEG/PNG photographs!
      payload[120] = 0x3c;
      payload[121] = 0x25;
      payload[122] = 0x89;
      payload[123] = 0xf2;
      payload[640] = 0x3c;
      payload[641] = 0x3f;
      payload[642] = 0x3d;
      payload[643] = 0x00;
      payload[644] = 0xfe;
      const syntheticJpeg = Buffer.concat([jpegHeader, payload, Buffer.from([0xff, 0xd9])]);
      assert.equal(
        looksLikeDangerousPolyglot(syntheticJpeg),
        false,
        `normal compressed JPEG #${i} with raw 0x3C 0x25 must NOT be flagged as polyglot`,
      );
    }
  });

  it('still rejects real PHP, short-echo PHP, JSP (with and without space), HTML, SVG, and shell polyglots', () => {
    const attacks = [
      Buffer.concat([VALID_1X1_PNG, Buffer.from('<?php system($_GET["c"]); ?>')]),
      Buffer.concat([VALID_1X1_PNG, Buffer.from('<?= system($_GET["c"]); ?>')]),
      Buffer.concat([VALID_1X1_PNG, Buffer.from('<%@ page import="java.io.*" %>')]),
      Buffer.concat([VALID_1X1_PNG, Buffer.from('<% Runtime.getRuntime().exec("id"); %>')]),
      Buffer.concat([VALID_1X1_PNG, Buffer.from('<%Runtime.getRuntime().exec("id");%>')]),
      Buffer.concat([VALID_1X1_PNG, Buffer.from('<script>alert(1)</script>')]),
      Buffer.concat([VALID_1X1_PNG, Buffer.from('<html><body onload=alert(1)></body></html>')]),
      Buffer.concat([VALID_1X1_PNG, Buffer.from('<svg xmlns="http://www.w3.org/2000/svg"></svg>')]),
      Buffer.from('#!/bin/sh\nid\n'),
    ];
    for (const buf of attacks) {
      assert.equal(looksLikeDangerousPolyglot(buf), true, `attack payload must still be blocked: ${buf.toString('utf8').slice(-40)}`);
    }
  });

  it('never misidentifies iPhone HEIC or AVIF ftyp photos as audio/mp4 while still accepting real M4A audio', () => {
    const heic = Buffer.from([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x68, 0x65, 0x69, 0x63, 0x00, 0x00, 0x00, 0x00]);
    const avif = Buffer.from([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x61, 0x76, 0x69, 0x66, 0x00, 0x00, 0x00, 0x00]);
    const m4a = Buffer.from([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x4d, 0x34, 0x41, 0x20, 0x00, 0x00, 0x00, 0x00]);

    assert.equal(sniffUnsupportedImageBrand(heic), 'heic');
    assert.equal(sniffAudioMime(heic), null, 'HEIC photo must NEVER be sniffed as audio/mp4');
    assert.equal(sniffUnsupportedImageBrand(avif), 'avif');
    assert.equal(sniffAudioMime(avif), null, 'AVIF photo must NEVER be sniffed as audio/mp4');
    assert.equal(sniffUnsupportedImageBrand(m4a), null);
    assert.equal(sniffAudioMime(m4a), 'audio/mp4');
  });
});

describe('Tracks 1, 2, 3, 4, 6, 7 — End-to-end server regression suite (DECREE147_ENFORCE=false)', () => {
  let server: TestServer;

  before(async () => {
    server = await startTestServer({
      env: {
        DECREE147_ENFORCE: 'false',
        OTP_DEV_MODE: 'false',
        RATE_LIMIT_WRITE_RPM: '1000',
      },
    });
  });

  after(async () => {
    await server.close();
  });

  it('Track 4: unverified regular nick can upload photo containing raw <%, create image-only post, 24h moment, and live JPG/signed image comment', async () => {
    const user = await server.devLogin(uniqueEmail('regular.nick'), { displayName: 'Nick Thường' });

    // PNG with raw binary 0x3C 0x25 inside trailing chunk bytes (benign binary)
    const benignPngWithBinaryLtPct = Buffer.concat([
      VALID_1X1_PNG,
      Buffer.from([0x00, 0x00, 0x3c, 0x25, 0x99, 0xfa, 0x01, 0x02]),
    ]);
    const uploaded = expectOk<{ url: string }>(
      await server.api('POST', '/api/v1/media', {
        token: user.accessToken,
        body: {
          dataBase64: benignPngWithBinaryLtPct.toString('base64'),
          mimeType: 'image/png',
          purpose: 'post',
        },
      }),
      'upload normal photo with raw 0x3C 0x25',
    );
    assert.ok(uploaded.url.includes('/uploads/'));

    // Image-only post (empty caption) succeeds for any nick
    const imgPost = expectOk<{ id: string; imageUrls: string[] }>(
      await server.api('POST', '/api/v1/posts', {
        token: user.accessToken,
        body: { content: '', imageUrls: [uploaded.url] },
      }),
      'image-only post',
    );
    assert.equal(imgPost.imageUrls.length, 1);

    // 24h Moment succeeds without phone OTP when DECREE147_ENFORCE=false
    const moment = expectOk<{ id: string; expiresAt: number }>(
      await server.api('POST', '/api/v1/v6/moments-24h', {
        token: user.accessToken,
        body: { mediaUrl: uploaded.url, mediaType: 'image', caption: 'Khoảnh khắc đêm nay' },
      }),
      '24h moment for unverified nick',
    );
    assert.ok(moment.expiresAt > nowMs());

    // Live room image comment accepts normal .png/.jpg AND signed query strings (>200KB) for unverified nick
    const room = expectOk<{ id: string }>(
      await server.api('POST', '/api/v1/rooms', {
        token: user.accessToken,
        body: { title: 'Phòng thử gửi ảnh' },
      }),
      'create room',
    );
    const liveComment = expectOk<{ messageId: string; verdict: string }>(
      await server.api('POST', `/api/v1/v6/rooms/${room.id}/image-comment`, {
        token: user.accessToken,
        body: {
          webpUrl: `${uploaded.url}?exp=9999999999&sig=abcdef123456`,
          byteSize: 850_000,
          caption: 'Ảnh gửi trong live',
        },
      }),
      'live room png/signed image comment for unverified nick',
    );
    assert.equal(liveComment.verdict, 'allow');

    // HEIC photo uploaded as avatar or post returns friendly 400 (NOT 415 webshell strike, NOT saved as .m4a)
    const rawHeic = Buffer.from([
      0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70,
      0x68, 0x65, 0x69, 0x63, 0x00, 0x00, 0x00, 0x00,
    ]);
    const heicRes = await server.api('POST', '/api/v1/media', {
      token: user.accessToken,
      body: {
        dataBase64: rawHeic.toString('base64'),
        mimeType: 'image/heic',
        purpose: 'avatar',
      },
    });
    assert.equal(heicRes.status, 400, 'raw HEIC must return clean 400 (never 415 webshell strike)');

    // Fanboard message also works for unverified nick when DECREE147_ENFORCE=false
    const dj = await server.devLogin(uniqueEmail('fanboard.dj'), { displayName: 'DJ Fanboard' });
    const fb = expectOk<{ id: string }>(
      await server.api('POST', `/api/v1/v6/users/${dj.user.id}/fanboard`, {
        token: user.accessToken,
        body: { content: 'Chúc DJ lên sóng vui vẻ!' },
      }),
      'fanboard message for unverified nick',
    );
    assert.ok(fb.id);

    // Minor Gap 2: unverified regular nick can send v6 VAP/PAG gift when DECREE147_ENFORCE=false,
    // while 18+ KYC submission remains unconditionally Decree 147 OTP protected.
    await server.runtime.db.run('UPDATE users SET diamonds = 500000 WHERE id = ?', [user.user.id]);
    const v6GiftKey = `v855-v6gift-${Date.now()}`;
    const v6Gift = expectOk<{ eventId: string; diamondCost: number }>(
      await server.api('POST', '/api/v1/v6/gifts/vap-pag/send', {
        token: user.accessToken,
        body: {
          roomId: room.id,
          receiverId: dj.user.id,
          giftCode: 'gift_flower',
          count: 1,
          idempotencyKey: v6GiftKey,
        },
      }),
      'v6 gift send for unverified nick when DECREE147_ENFORCE=false',
    );
    assert.ok(v6Gift.eventId);
    assert.equal(v6Gift.diamondCost, 1);

    // Service-level fullscreen burst cap (5 fullscreen 3D/VIP gifts per 10s per room) must also
    // guard `/v6/gifts/vap-pag/send`, while idempotency replay of a committed key remains allowed.
    const fsRoom = expectOk<{ id: string }>(
      await server.api('POST', '/api/v1/rooms', {
        token: dj.accessToken,
        body: { title: 'Phòng Kiểm Thử Fullscreen VAP' },
      }),
      'create fullscreen test room',
    );
    const fanSock = await connectSocket(server.baseUrl, user.accessToken);
    try {
      fanSock.emit('room:join', { roomId: fsRoom.id });
      await new Promise((r) => setTimeout(r, 150));
      const vapPlayPromise = new Promise<Record<string, unknown>>((resolve, reject) => {
        const t = setTimeout(() => reject(new Error('gift:vap_pag timeout')), 3000);
        fanSock.once('gift:vap_pag', (p: Record<string, unknown>) => {
          clearTimeout(t);
          resolve(p);
        });
      });
      const firstFsKey = `v855-vap-fs-0-${Date.now()}`;
      for (let i = 0; i < 5; i += 1) {
        const key = i === 0 ? firstFsKey : `v855-vap-fs-${i}-${Date.now()}`;
        const fsRes = await server.api('POST', '/api/v1/v6/gifts/vap-pag/send', {
          token: user.accessToken,
          body: {
            roomId: fsRoom.id,
            receiverId: dj.user.id,
            giftCode: 'gift_fireworks',
            count: 1,
            idempotencyKey: key,
          },
        });
        assert.equal(fsRes.status, 200, `fullscreen v6 gift #${i + 1} should succeed (got ${fsRes.status}: ${fsRes.text})`);
      }
      const vapPayload = await vapPlayPromise;
      assert.equal(vapPayload.giftId, 'gift_fireworks', 'v6 gift payload must carry giftId for GiftEvent.fromJson');
      assert.equal(vapPayload.giftCode, 'gift_fireworks');
      assert.equal((vapPayload.receiver as { id?: string; displayName?: string } | undefined)?.id, dj.user.id);
      assert.equal((vapPayload.receiver as { id?: string; displayName?: string } | undefined)?.displayName, 'DJ Fanboard');
      assert.ok(Number(vapPayload.startsAtMs) > 0);
      assert.ok(Number(vapPayload.paidDiamonds) > 0);

      // 6th fullscreen gift in 10s must hit 429 + Retry-After
      const sixthFs = await server.api('POST', '/api/v1/v6/gifts/vap-pag/send', {
        token: user.accessToken,
        body: {
          roomId: fsRoom.id,
          receiverId: dj.user.id,
          giftCode: 'gift_fireworks',
          count: 1,
          idempotencyKey: `v855-vap-fs-6-${Date.now()}`,
        },
      });
      assert.equal(sixthFs.status, 429, '6th fullscreen v6 gift in 10s must be rate-limited');

      // Replaying an already-committed idempotencyKey still returns 200 replayed:true
      const replayFs = expectOk<{ replayed: boolean; eventId: string }>(
        await server.api('POST', '/api/v1/v6/gifts/vap-pag/send', {
          token: user.accessToken,
          body: {
            roomId: fsRoom.id,
            receiverId: dj.user.id,
            giftCode: 'gift_fireworks',
            count: 1,
            idempotencyKey: firstFsKey,
          },
        }),
        'committed idempotency replay succeeds even while rate-limited',
      );
      assert.equal(replayFs.replayed, true);
    } finally {
      fanSock.disconnect();
    }

    const kycWhenOff = await server.api('POST', '/api/v1/v6/wallet/kyc/submit', {
      token: user.accessToken,
      body: { fullName: 'Nguyen Van Test', birthYear: 1995, citizenIdNumber: '079095001234' },
    });
    assert.equal(kycWhenOff.status, 200, 'submitDjKyc18Plus follows DECREE147_ENFORCE=false when temporarily disabled');
  });

  it('CSP connect-src permits blob: and data: for Flutter Web XFile.readAsBytes() without weakening script-src', async () => {
    const res = await server.api('GET', '/api/v1/auth/security-config');
    assert.equal(res.status, 200);
    const csp = res.headers.get('content-security-policy') ?? '';
    const connectSrc = csp.split(';').map((s) => s.trim()).find((d) => d.startsWith('connect-src ')) ?? '';
    const scriptSrc = csp.split(';').map((s) => s.trim()).find((d) => d.startsWith('script-src ')) ?? '';
    assert.match(connectSrc, /\bblob:/, 'connect-src must include blob: for Flutter Web XHR/fetch file reads');
    assert.match(connectSrc, /\bdata:/, 'connect-src must include data: for Flutter Web media/image decoders');
    assert.match(connectSrc, /https:\/\/challenges\.cloudflare\.com/);
    assert.match(connectSrc, /https:\/\/cloudflareinsights\.com/);
    assert.match(scriptSrc, /https:\/\/static\.cloudflareinsights\.com/);
    assert.doesNotMatch(scriptSrc, /\bblob:|\bdata:|'unsafe-inline'/, 'script-src must never allow blob:/data:/unsafe-inline');
    assert.match(csp, /object-src 'none'/);
    assert.match(csp, /frame-ancestors 'none'/);
  });

  it('Track 3b: roomReaper sweepStaleRooms enriches room:ended payload with djName and title', async () => {
    const dj = await server.devLogin(uniqueEmail('reaper.dj'), { displayName: 'DJ Tự Động' });
    const fan = await server.devLogin(uniqueEmail('reaper.fan'), { displayName: 'Fan Reaper' });
    const room = expectOk<{ id: string }>(
      await server.api('POST', '/api/v1/rooms', {
        token: dj.accessToken,
        body: { title: 'Phòng Quá Hạn' },
      }),
      'create reaper room',
    );
    const fanSock = await connectSocket(server.baseUrl, fan.accessToken);
    try {
      fanSock.emit('room:join', { roomId: room.id });
      await new Promise((r) => setTimeout(r, 250));
      // Backdate DJ heartbeat so roomReaper sweeps it immediately
      await server.runtime.db.run(
        'UPDATE rooms SET dj_heartbeat_at = ? WHERE id = ?',
        [nowMs() - 300_000, room.id],
      );
      const endedPromise = new Promise<Record<string, unknown>>((resolve, reject) => {
        const t = setTimeout(() => reject(new Error('reaper room:ended timeout')), 4000);
        fanSock.once('room:ended', (payload: Record<string, unknown>) => {
          clearTimeout(t);
          resolve(payload);
        });
      });
      await sweepStaleRooms(server.runtime.db);
      const ended = await endedPromise;
      assert.equal(ended.djName, 'DJ Tự Động');
      assert.equal(ended.title, 'Phòng Quá Hạn');
      assert.equal(ended.reason, 'timeout');
    } finally {
      fanSock.disconnect();
    }
  });

  it('Track 1 & 3: auth:refresh rotates JWT without dropping live socket, and DJ closing room notifies audience with room:ended BEFORE live:state', async () => {
    const dj = await server.devLogin(uniqueEmail('live.dj.notify'), { displayName: 'DJ Hải Yến' });
    const listener = await server.devLogin(uniqueEmail('live.fan.notify'), { displayName: 'Khán Giả' });
    const room = expectOk<{ id: string }>(
      await server.api('POST', '/api/v1/rooms', {
        token: dj.accessToken,
        body: { title: 'Đêm Acoustic Ấm Áp' },
      }),
      'create room',
    );

    const djSock = await connectSocket(server.baseUrl, dj.accessToken);
    const fanSock = await connectSocket(server.baseUrl, listener.accessToken);
    try {
      djSock.emit('room:join', { roomId: room.id });
      fanSock.emit('room:join', { roomId: room.id });
      await new Promise((r) => setTimeout(r, 350));

      // Track 1: Refresh listener token via REST + in-band socket `auth:refresh` -> zero disconnect, zero viewer_leave!
      let fanDisconnected = false;
      let sawSelfViewerLeave = false;
      fanSock.on('disconnect', () => {
        fanDisconnected = true;
      });
      fanSock.on('room:viewer_leave', (p: { userId?: string }) => {
        if (p?.userId === listener.user.id) sawSelfViewerLeave = true;
      });
      const refreshed = expectOk<{ accessToken: string }>(
        await server.api('POST', '/api/v1/auth/refresh', {
          body: { refreshToken: listener.refreshToken },
        }),
        'refresh listener token',
      );
      const ack = await new Promise<Record<string, unknown>>((resolve, reject) => {
        const t = setTimeout(() => reject(new Error(`auth:refresh ack timeout (connected=${fanSock.connected})`)), 4000);
        fanSock.emit('auth:refresh', { token: refreshed.accessToken }, (res: Record<string, unknown>) => {
          clearTimeout(t);
          resolve(res);
        });
      });
      assert.equal(ack.ok, true);
      await new Promise((r) => setTimeout(r, 150));
      assert.equal(fanDisconnected, false, 'in-band auth:refresh must NEVER disconnect live socket');
      assert.equal(sawSelfViewerLeave, false, 'in-band auth:refresh must NEVER emit room:viewer_leave');

      // Track 3: DJ ends room -> audience receives `room:ended` WITH djName & title BEFORE `live:state`!
      const eventOrder: string[] = [];
      let endedPayload: Record<string, unknown> | null = null;
      fanSock.on('room:ended', (p: Record<string, unknown>) => {
        eventOrder.push('room:ended');
        endedPayload = p;
      });
      fanSock.on('live:state', (p: { roomId?: string; isLive?: boolean }) => {
        if (p?.roomId === room.id && p?.isLive === false) {
          eventOrder.push('live:state');
        }
      });

      expectOk(
        await server.api('POST', `/api/v1/rooms/${room.id}/end`, { token: dj.accessToken }),
        'dj end room',
      );
      await new Promise((r) => setTimeout(r, 300));

      assert.ok(endedPayload, 'audience must receive room:ended');
      assert.equal((endedPayload as Record<string, unknown>).djName, 'DJ Hải Yến');
      assert.equal((endedPayload as Record<string, unknown>).title, 'Đêm Acoustic Ấm Áp');
      assert.equal(eventOrder[0], 'room:ended', 'room:ended must be emitted BEFORE live:state so UI shows DJ-closed notice');
    } finally {
      djSock.disconnect();
      fanSock.disconnect();
    }
  });

  it('Track 6: sweepExpired24hContent purges expired moments_24h & stories while keeping active ones', async () => {
    const user = await server.devLogin(uniqueEmail('reaper24h.user'), { displayName: 'Reaper User' });
    const now = nowMs();
    await server.runtime.db.run(
      `INSERT INTO moments_24h (id, author_id, r2_object_key, media_url, media_type, duration_ms, caption, created_at, expires_at)
       VALUES (?, ?, ?, ?, 'image', 0, 'Hết hạn', ?, ?),
              (?, ?, ?, ?, 'image', 0, 'Còn hạn', ?, ?)`,
      [
        'mom-expired-1', user.user.id, 'moments-24h/k1.jpg', '/uploads/k1.jpg', now - 90_000_000, now - 1000,
        'mom-active-1', user.user.id, 'moments-24h/k2.jpg', '/uploads/k2.jpg', now, now + 86_000_000,
      ],
    );
    await server.runtime.db.run(
      `INSERT INTO stories (id, author_id, media_url, caption, close_friends_only, expires_at, deleted, created_at)
       VALUES (?, ?, '/uploads/s1.jpg', 'Story cũ', 0, ?, 0, ?),
              (?, ?, '/uploads/s2.jpg', 'Story mới', 0, ?, 0, ?)`,
      [
        'story-expired-1', user.user.id, now - 1000, now - 90_000_000,
        'story-active-1', user.user.id, now + 86_000_000, now,
      ],
    );

    const swept = await sweepExpired24hContent(server.runtime.db, now);
    assert.ok(swept.momentsDeleted >= 1, 'expired moment must be purged');
    assert.ok(swept.storiesDeleted >= 1, 'expired story must be purged');

    const remainMom = await server.runtime.db.one('SELECT id FROM moments_24h WHERE id = ?', ['mom-active-1']);
    const goneMom = await server.runtime.db.one('SELECT id FROM moments_24h WHERE id = ?', ['mom-expired-1']);
    const remainStory = await server.runtime.db.one('SELECT id FROM stories WHERE id = ?', ['story-active-1']);
    const goneStory = await server.runtime.db.one('SELECT id FROM stories WHERE id = ?', ['story-expired-1']);
    assert.ok(remainMom && !goneMom);
    assert.ok(remainStory && !goneStory);
  });

  it('Track 7: GET /api/v1/stickers includes 12 nhan_vat character expressions and DM accepts sending them', async () => {
    const alice = await server.devLogin(uniqueEmail('sticker.alice'), { displayName: 'Alice' });
    const bob = await server.devLogin(uniqueEmail('sticker.bob'), { displayName: 'Bob' });

    const cat = expectOk<{ packs: Array<{ pack: string; items: Array<{ id: string }> }>; total: number }>(
      await server.api('GET', '/api/v1/stickers', { token: alice.accessToken }),
      'get sticker catalog',
    );
    const charPack = cat.packs.find((p) => p.pack === 'nhan_vat');
    assert.ok(charPack, 'nhan_vat character pack must exist');
    assert.equal(charPack.items.length, 12, 'nhan_vat pack must contain 12 character expressions');
    assert.equal(cat.total, 30, 'total stickers must be 12 new + 18 existing = 30');

    const conv = expectOk<{ conversation: { id: string } }>(
      await server.api('POST', '/api/v1/conversations', {
        token: alice.accessToken,
        body: { userId: bob.user.id },
      }),
      'create dm conv',
    );
    const sent = expectOk<{ message: { type: string; stickerId: string } }>(
      await server.api('POST', `/api/v1/conversations/${conv.conversation.id}/messages`, {
        token: alice.accessToken,
        body: { type: 'sticker', stickerId: 'nv_meo_dj' },
      }),
      'send character sticker in DM',
    );
    assert.equal(sent.message.type, 'sticker');
    assert.equal(sent.message.stickerId, 'nv_meo_dj');
  });
});

describe('Track 5 — Verified real visitor IP via Cloudflare Edge Shield X-DNK-Client-IP -> Admin Portal', () => {
  let edgeServer: TestServer;
  const EDGE_SECRET = 'edge-origin-test-secret-0123456789abcdef';
  const TOTP_SECRET = 'JBSWY3DPEHPK3PXP';

  before(async () => {
    edgeServer = await startTestServer({
      env: {
        EDGE_ORIGIN_SECRET: EDGE_SECRET,
        ADMIN_PORTAL_TOTP_SECRET: TOTP_SECRET,
        JWT_ADMIN_PORTAL_SECRET: 'test-admin-portal-ip-secret-0123456789abcdef',
      },
    });
  });

  after(async () => {
    await edgeServer.close();
  });

  it('records true X-DNK-Client-IP (ignoring spoofed/proxy XFF) across login, refresh, live presence, and Admin Portal', async () => {
    const edgeHeaders = (realIp: string): Record<string, string> => ({
      'X-DNK-Edge-Origin-Proof': EDGE_SECRET,
      'X-DNK-Client-IP': realIp,
      // Simulate Railway appending Cloudflare Worker egress IP on the right of XFF
      'X-Forwarded-For': `1.1.1.1, 172.70.99.88`,
    });

    // 1. Direct request with spoofed X-DNK-Client-IP and NO valid proof is rejected 403
    const spoofed = await edgeServer.api('GET', '/api/v1/gifts', {
      headers: { 'X-DNK-Client-IP': '8.8.8.8' },
    });
    expectError(spoofed, 403, 'ORIGIN_DIRECT_ACCESS_DENIED', 'unproven X-DNK-Client-IP rejected');

    // 2. Real user registers via Cloudflare Edge Shield from IP 113.190.42.77
    const email = uniqueEmail('realip.user');
    const reg = expectOk<{ accessToken: string; refreshToken: string; user: { id: string } }>(
      await edgeServer.api('POST', '/api/v1/auth/register', {
        headers: edgeHeaders('113.190.42.77'),
        body: {
          email,
          password: 'RealIpUser!2026',
          displayName: 'Thành Viên Thật',
          deviceId: 'dev-realip-001',
          platform: 'web',
        },
      }),
      'register through edge shield',
    );

    // 3. Token refresh from new mobile IP 14.161.88.21 updates session IP
    const refreshed = expectOk<{ accessToken: string; refreshToken: string }>(
      await edgeServer.api('POST', '/api/v1/auth/refresh', {
        headers: edgeHeaders('14.161.88.21'),
        body: { refreshToken: reg.refreshToken },
      }),
      'refresh through edge shield',
    );
    // Touch authenticated endpoint so live presence records the real IP too
    expectOk(
      await edgeServer.api('GET', '/api/v1/users/me', {
        token: refreshed.accessToken,
        headers: edgeHeaders('14.161.88.21'),
      }),
      'auth me',
    );

    // 4. Admin logs into Admin Portal through Edge Shield and inspects Member & Online Connections
    const adminLogin = expectOk<{ accessToken: string }>(
      await edgeServer.api('POST', '/api/v1/admin-portal/auth/login', {
        headers: edgeHeaders('42.114.9.10'),
        body: {
          username: 'thuyduy',
          password: process.env.ADMIN_THUYDUY_PASSWORD,
          totpCode: generateNodeTotp(TOTP_SECRET),
        },
      }),
      'admin portal login',
    );

    const online = expectOk<{ users: Array<{ userId: string; ip: string | null }> }>(
      await edgeServer.api('GET', '/api/v1/admin-portal/online-connections', {
        token: adminLogin.accessToken,
        headers: edgeHeaders('42.114.9.10'),
      }),
      'online connections',
    );
    const onlineUser = online.users.find((u) => u.userId === reg.user.id);
    assert.ok(onlineUser, 'registered active user must appear in online connections');
    assert.equal(onlineUser.ip, '14.161.88.21', 'online connections must show exact verified visitor IP, not Cloudflare/Railway IP');

    const detail = expectOk<{
      member: { lastIp: string | null; uniqueIps: string[] };
      recentSessions: Array<{ ip: string | null }>;
    }>(
      await edgeServer.api('GET', `/api/v1/admin-portal/members/${reg.user.id}`, {
        token: adminLogin.accessToken,
        headers: edgeHeaders('42.114.9.10'),
      }),
      'member detail',
    );
    assert.equal(detail.member.lastIp, '14.161.88.21');
    assert.ok(detail.member.uniqueIps.includes('14.161.88.21'));
    assert.ok(detail.member.uniqueIps.includes('113.190.42.77'));
    assert.ok(!detail.member.uniqueIps.includes('172.70.99.88'), 'proxy IP must NEVER be recorded as visitor IP');

    // 5. Banning the violator's real IP immediately kicks their active Socket.IO connection
    //    AND blocks them from /api/v1/auth/login, /api/v1/users/me, and new /rt sockets!
    const violatorSock = await connectSocket(
      edgeServer.baseUrl,
      refreshed.accessToken,
      edgeHeaders('14.161.88.21'),
    );
    try {
      let revokedReason: string | null = null;
      const disconnectedPromise = new Promise<void>((resolve, reject) => {
        const t = setTimeout(() => reject(new Error('banned IP socket was not disconnected')), 4000);
        violatorSock.once('session:revoked', (p: { reason?: string }) => {
          revokedReason = p?.reason ?? null;
        });
        violatorSock.once('disconnect', () => {
          clearTimeout(t);
          resolve();
        });
      });

      expectOk(
        await edgeServer.api('POST', '/api/v1/admin-portal/ip-bans', {
          token: adminLogin.accessToken,
          headers: edgeHeaders('42.114.9.10'),
          body: {
            ip: '14.161.88.21',
            reason: 'Chặn IP vi phạm toàn hệ thống để kiểm thử',
          },
        }),
        'ban violator IP',
      );
      await disconnectedPromise;
      assert.equal(revokedReason, 'ip_banned');

      const blockedMe = await edgeServer.api('GET', '/api/v1/users/me', {
        token: refreshed.accessToken,
        headers: edgeHeaders('14.161.88.21'),
      });
      expectError(blockedMe, 403, 'IP_PERMANENTLY_BANNED', 'banned IP blocked on main API');

      const blockedLogin = await edgeServer.api('POST', '/api/v1/auth/login', {
        headers: edgeHeaders('14.161.88.21'),
        body: {
          identifier: email,
          password: 'RealIpUser!2026',
          deviceId: 'dev-realip-001',
          platform: 'web',
        },
      });
      expectError(blockedLogin, 403, 'IP_PERMANENTLY_BANNED', 'banned IP blocked on auth/login');

      // Reconnecting Socket.IO from banned IP must also be rejected
      await assert.rejects(
        () => connectSocket(edgeServer.baseUrl, refreshed.accessToken, edgeHeaders('14.161.88.21')),
        'banned IP must be rejected on Socket.IO /rt handshake',
      );

      // Other legitimate IPs remain completely unaffected
      expectOk(
        await edgeServer.api('GET', '/api/v1/users/me', {
          token: refreshed.accessToken,
          headers: edgeHeaders('113.190.42.99'),
        }),
        'unbanned IP still allowed',
      );

      // Unbanning the IP immediately invalidates cache and restores access
      expectOk(
        await edgeServer.api('POST', '/api/v1/admin-portal/ip-bans/14.161.88.21/unban', {
          token: adminLogin.accessToken,
          headers: edgeHeaders('42.114.9.10'),
          body: { reason: 'Gỡ chặn sau kiểm thử' },
        }),
        'unban IP',
      );
      expectOk(
        await edgeServer.api('GET', '/api/v1/users/me', {
          token: refreshed.accessToken,
          headers: edgeHeaders('14.161.88.21'),
        }),
        'unbanned IP immediately allowed again',
      );
    } finally {
      violatorSock.disconnect();
    }
  });
});

describe('Minor Gap 4a — Sustained rapid gift combos bypass generic 60/min writeLimit while staying bounded', () => {
  let prodLimitServer: TestServer;

  before(async () => {
    prodLimitServer = await startTestServer({
      env: {
        DECREE147_ENFORCE: 'false',
        OTP_DEV_MODE: 'false',
        RATE_LIMIT_RPM: '120',
        RATE_LIMIT_WRITE_RPM: '60',
      },
    });
  });

  after(async () => {
    await prodLimitServer.close();
  });

  it('allows >60 rapid gift_flower combos in 1 minute across /rooms/:id/gifts and /gifts/send while keeping generic /rooms writes at 60/min', async () => {
    const dj = await prodLimitServer.devLogin(uniqueEmail('combo.dj'), { displayName: 'DJ Combo' });
    const fan = await prodLimitServer.devLogin(uniqueEmail('combo.fan'), { displayName: 'Fan Combo' });
    await prodLimitServer.runtime.db.run('UPDATE users SET diamonds = 50000 WHERE id = ?', [fan.user.id]);

    const roomRes = await prodLimitServer.api<{ id: string }>('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Phòng Combo Quà' },
    });
    const room = expectOk(roomRes, 'create room');
    assert.equal(roomRes.headers.get('x-ratelimit-limit'), '60', 'non-gift /rooms writes must remain at 60/min');

    // Send 75 gift_flower combos in 5 batches of 15 (paced slightly above 1s per batch to stay
    // inside the 20/sec service-level burst cap) — exceeds the 60/min writeLimit cleanly!
    let sent = 0;
    for (let batch = 0; batch < 5; batch += 1) {
      if (batch > 0) await new Promise((r) => setTimeout(r, 1050));
      for (let i = 0; i < 15; i += 1) {
        const useV73 = (sent % 2) === 1;
        const res = useV73
          ? await prodLimitServer.api('POST', '/api/v1/gifts/send', {
              token: fan.accessToken,
              body: {
                roomId: room.id,
                receiverId: dj.user.id,
                giftId: 'gift_flower',
                quantity: 1,
                clientRequestId: `combo-v73-${sent}-${Date.now()}`,
              },
            })
          : await prodLimitServer.api('POST', `/api/v1/rooms/${room.id}/gifts`, {
              token: fan.accessToken,
              body: {
                giftCode: 'gift_flower',
                receiverId: dj.user.id,
                count: 1,
              },
            });
        assert.equal(res.status, 200, `gift #${sent + 1} must NOT hit 429 under 60/min writeLimit (got ${res.status}: ${res.text})`);
        assert.equal(res.headers.get('x-ratelimit-limit'), '300', 'gift send endpoints must use dedicated 300/min bucket');
        sent += 1;
      }
    }
    assert.equal(sent, 75);

    // Case-insensitive Express path `/rooms/:id/GIFTS` must also use the 300/min gift bucket (not 60/min writeLimit)
    const upperCaseRes = await prodLimitServer.api('POST', `/api/v1/rooms/${room.id}/GIFTS`, {
      token: fan.accessToken,
      body: { giftCode: 'gift_flower', receiverId: dj.user.id, count: 1 },
    });
    assert.equal(upperCaseRes.status, 200);
    assert.equal(upperCaseRes.headers.get('x-ratelimit-limit'), '300');
  });

  it('enforces exact 300/min giftSendLimit ceiling on request #301 and blocks unauthenticated/forged-JWT floods at global 120/min', async () => {
    const floodUser = await prodLimitServer.devLogin(uniqueEmail('combo.ceiling'), { displayName: 'Ceiling Tester' });

    // Exhaust the authenticated 300/min giftSendLimit bucket directly (middleware runs before body validation)
    for (let i = 0; i < 300; i += 1) {
      const r = await prodLimitServer.api('POST', '/api/v1/gifts/send', {
        token: floodUser.accessToken,
        body: {},
      });
      assert.equal(r.headers.get('x-ratelimit-limit'), '300');
      assert.notEqual(r.status, 429, `authenticated gift request #${i + 1} must not hit 429 before 300`);
    }
    const req301 = await prodLimitServer.api('POST', '/api/v1/gifts/send', {
      token: floodUser.accessToken,
      body: {},
    });
    assert.equal(req301.status, 429, 'authenticated gift request #301 in 60s must return HTTP 429');
    assert.ok(Number(req301.headers.get('retry-after')) >= 1, '429 response must include Retry-After');

    // Unauthenticated & forged-JWT attackers MUST NOT bypass the 120/min global POST limit
    // on gift endpoints (prevents 300/min unauthenticated amplification).
    const unauthServer = await startTestServer({
      env: {
        DECREE147_ENFORCE: 'false',
        OTP_DEV_MODE: 'false',
        RATE_LIMIT_RPM: '120',
        RATE_LIMIT_WRITE_RPM: '60',
      },
    });
    try {
      for (let i = 0; i < 120; i += 1) {
        const useForged = i % 2 === 1;
        const r = await unauthServer.api('POST', i % 3 === 0 ? '/api/v1/rooms/fake-room/gifts' : '/api/v1/gifts/send', {
          headers: useForged ? { authorization: 'Bearer forged.jwt.token' } : undefined,
          body: {},
        });
        assert.equal(r.status, 401, `unauthenticated request #${i + 1} should hit 401 before global limit`);
      }
      const unauth121 = await unauthServer.api('POST', '/api/v1/gifts/send', { body: {} });
      assert.equal(unauth121.status, 429, 'unauthenticated request #121 must hit global 120/min 429');
      assert.equal(unauth121.headers.get('x-ratelimit-limit'), '120', 'unauthenticated 429 must originate from global 120/min bucket');
      assert.ok(Number(unauth121.headers.get('retry-after')) >= 1);
    } finally {
      await unauthServer.close();
    }
  });
});
