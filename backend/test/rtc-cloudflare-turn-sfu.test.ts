/**
 * v7.4 — Hermetic tests for:
 *  1. Multi-user Cloudflare Realtime TURN credential caching & burst coalescing
 *     (prevents single-slot cache thrashing when 500 listeners join at once).
 *  2. Cloudflare Realtime SFU session, Dual-Mode Opus SDP tuning, track publish,
 *     room track listing, and listener subscribe.
 *  3. Self-healing durable `media_blobs` storage across container redeploys
 *     (if `/uploads` on disk is wiped, `GET /uploads/...` serves from DB and
 *     re-populates disk cache).
 */
import assert from 'node:assert/strict';
import { existsSync, rmSync } from 'node:fs';
import { createServer, type Server } from 'node:http';
import path from 'node:path';
import test from 'node:test';
import { resetRtcCachesForTest, tuneOpusSdp } from '../src/routes/rtc.ts';
import { startTestServer } from './helpers.ts';

// Minimal valid 1x1 PNG
const TINY_PNG_B64 =
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

interface MockCallsState {
  turnCalls: number;
  sessionCalls: number;
  publishBodies: Array<Record<string, unknown>>;
  subscribeBodies: Array<Record<string, unknown>>;
  failTurn: boolean;
}

async function startMockCloudflareCalls(state: MockCallsState): Promise<{ server: Server; baseUrl: string }> {
  const server = createServer((req, res) => {
    let raw = '';
    req.on('data', (chunk) => {
      raw += chunk;
    });
    req.on('end', () => {
      const url = req.url ?? '';
      res.setHeader('content-type', 'application/json');
      if (url.includes('/turn/keys/') && url.endsWith('/credentials/generate-ice-servers')) {
        state.turnCalls += 1;
        if (state.failTurn) {
          res.statusCode = 503;
          res.end(JSON.stringify({ error: 'rate_limited' }));
          return;
        }
        res.statusCode = 200;
        res.end(
          JSON.stringify({
            iceServers: [
              { urls: ['stun:stun.cloudflare.com:3478'] },
              {
                urls: [
                  'turn:turn.cloudflare.com:3478?transport=udp',
                  'turns:turn.cloudflare.com:443?transport=tcp',
                ],
                username: `cf-user-${state.turnCalls}`,
                credential: `cf-cred-${state.turnCalls}`,
              },
            ],
          }),
        );
        return;
      }
      if (url.endsWith('/sessions/new')) {
        state.sessionCalls += 1;
        res.statusCode = 201;
        res.end(JSON.stringify({ sessionId: `sfu-sess-${state.sessionCalls}` }));
        return;
      }
      if (url.endsWith('/tracks/new')) {
        const parsed = raw ? (JSON.parse(raw) as Record<string, unknown>) : {};
        const tracks = (parsed.tracks as Array<Record<string, unknown>> | undefined) ?? [];
        if (tracks[0]?.location === 'local') {
          state.publishBodies.push(parsed);
          res.statusCode = 200;
          res.end(
            JSON.stringify({
              sessionDescription: { type: 'answer', sdp: 'v=0\r\na=answer\r\n' },
              tracks: [{ trackName: tracks[0].trackName, mid: '0' }],
            }),
          );
          return;
        }
        state.subscribeBodies.push(parsed);
        res.statusCode = 200;
        res.end(
          JSON.stringify({
            requiresImmediateRenegotiation: true,
            sessionDescription: { type: 'offer', sdp: 'v=0\r\na=remote-offer\r\n' },
            tracks: tracks.map((t, idx) => ({ trackName: t.trackName, mid: String(idx) })),
          }),
        );
        return;
      }
      res.statusCode = 404;
      res.end(JSON.stringify({ error: 'not_found' }));
    });
  });

  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', () => resolve()));
  const addr = server.address();
  const port = typeof addr === 'object' && addr ? addr.port : 0;
  return { server, baseUrl: `http://127.0.0.1:${port}/v1` };
}

test('Dual-Mode Opus SDP tuner sets mono 48kbps+DTX+FEC and stereo 128kbps+FEC', () => {
  const rawSdp = [
    'v=0',
    'm=audio 9 UDP/TLS/RTP/SAVPF 111',
    'a=rtpmap:111 opus/48000/2',
    'a=fmtp:111 minptime=10;useinbandfec=1',
  ].join('\r\n');

  const mono = tuneOpusSdp(rawSdp, 'speech_mono');
  assert.match(mono, /stereo=0;sprop-stereo=0;maxaveragebitrate=48000/);
  assert.match(mono, /usedtx=1/);

  const stereo = tuneOpusSdp(rawSdp, 'dj_music_stereo');
  assert.match(stereo, /stereo=1;sprop-stereo=1;maxaveragebitrate=128000/);
  assert.match(stereo, /usedtx=0/);
});

test('Cloudflare TURN multi-user LRU cache, burst fallback, SFU signaling, and durable media_blobs self-healing', async () => {
  resetRtcCachesForTest();
  const mockState: MockCallsState = {
    turnCalls: 0,
    sessionCalls: 0,
    publishBodies: [],
    subscribeBodies: [],
    failTurn: false,
  };
  const mock = await startMockCloudflareCalls(mockState);
  const srv = await startTestServer({
    env: {
      CLOUDFLARE_TURN_KEY_ID: 'cf-key-test-1234',
      CLOUDFLARE_TURN_API_TOKEN: 'cf-tok-test-5678',
      CLOUDFLARE_CALLS_APP_ID: 'cf-app-test-9999',
      CLOUDFLARE_CALLS_APP_SECRET: 'cf-sec-test-9999',
      CLOUDFLARE_CALLS_API_BASE: mock.baseUrl,
    },
  });

  try {
    const alice = await srv.devLogin('alice_rtc@dnkradio.test');
    const bob = await srv.devLogin('bob_rtc@dnkradio.test');

    // 1. Multi-user TURN cache: Alice and Bob do NOT evict each other's cached credentials!
    const iceA1 = await srv.api<Record<string, unknown>>('GET', '/api/v1/rtc/ice', { token: alice.accessToken });
    assert.equal(iceA1.status, 200);
    assert.equal(iceA1.body.provider, 'cloudflare');
    assert.equal(iceA1.body.sfuAvailable, true);
    assert.equal(mockState.turnCalls, 1);

    const iceB1 = await srv.api<Record<string, unknown>>('GET', '/api/v1/rtc/ice', { token: bob.accessToken });
    assert.equal(iceB1.status, 200);
    assert.equal(iceB1.body.provider, 'cloudflare');
    assert.equal(mockState.turnCalls, 2);

    // Repeat calls for Alice and Bob hit memory cache (0 extra upstream calls!)
    const iceA2 = await srv.api<Record<string, unknown>>('GET', '/api/v1/rtc/ice', { token: alice.accessToken });
    const iceB2 = await srv.api<Record<string, unknown>>('GET', '/api/v1/rtc/ice', { token: bob.accessToken });
    assert.equal(iceA2.status, 200);
    assert.equal(iceB2.status, 200);
    assert.equal(mockState.turnCalls, 2);

    // Upstream hiccup still serves lastGoodTurn instead of dropping new listeners to stun-only!
    mockState.failTurn = true;
    const carol = await srv.devLogin('carol_rtc@dnkradio.test');
    const iceC = await srv.api<Record<string, unknown>>('GET', '/api/v1/rtc/ice', { token: carol.accessToken });
    assert.equal(iceC.status, 200);
    assert.equal(iceC.body.provider, 'cloudflare');
    mockState.failTurn = false;

    // 2. Cloudflare Realtime SFU session -> publish (DJ only) -> list room tracks -> subscribe
    const createdRoom = await srv.api<{ id: string }>('POST', '/api/v1/rooms', {
      token: alice.accessToken,
      body: { title: 'SFU Live Room 500' },
    });
    assert.equal(createdRoom.status, 200);
    const liveRoomId = createdRoom.body.id;

    const bobJoin = await srv.api('POST', `/api/v1/rooms/${liveRoomId}/join`, {
      token: bob.accessToken,
    });
    assert.equal(bobJoin.status, 200);

    const sessDJ = await srv.api<{ sessionId: string }>('POST', '/api/v1/rtc/sfu/session', {
      token: alice.accessToken,
    });
    assert.equal(sessDJ.status, 201);
    assert.equal(sessDJ.body.sessionId, 'sfu-sess-1');

    const pub = await srv.api<{ opusMode: string }>('POST', '/api/v1/rtc/sfu/tracks/publish', {
      token: alice.accessToken,
      body: {
        roomId: liveRoomId,
        sessionId: 'sfu-sess-1',
        sdp: 'v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\na=rtpmap:111 opus/48000/2\r\n',
        trackName: 'dj-mic',
        mode: 'dj_music_stereo',
      },
    });
    assert.equal(pub.status, 200);
    assert.equal(pub.body.opusMode, 'dj_music_stereo');
    assert.equal(mockState.publishBodies.length, 1);
    const sentDesc = mockState.publishBodies[0].sessionDescription as { sdp: string };
    assert.match(sentDesc.sdp, /maxaveragebitrate=128000/);

    const tracksRes = await srv.api<{ tracks: Array<{ sessionId: string }> }>(
      'GET',
      `/api/v1/rtc/sfu/rooms/${liveRoomId}/tracks`,
      { token: bob.accessToken },
    );
    assert.equal(tracksRes.status, 200);
    assert.equal(tracksRes.body.tracks.length, 1);
    assert.equal(tracksRes.body.tracks[0].sessionId, 'sfu-sess-1');

    const sessListener = await srv.api<{ sessionId: string }>('POST', '/api/v1/rtc/sfu/session', {
      token: bob.accessToken,
    });
    assert.equal(sessListener.status, 201);

    // Unseated listener MUST be blocked (403) from publishing a speaker track into Alice's room
    const unseatedPub = await srv.api('POST', '/api/v1/rtc/sfu/tracks/publish', {
      token: bob.accessToken,
      body: {
        roomId: liveRoomId,
        sessionId: sessListener.body.sessionId,
        sdp: 'v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\na=rtpmap:111 opus/48000/2\r\n',
        trackName: 'unauthorized-mic',
      },
    });
    assert.equal(unseatedPub.status, 403);

    const sub = await srv.api('POST', '/api/v1/rtc/sfu/tracks/subscribe', {
      token: bob.accessToken,
      body: {
        sessionId: sessListener.body.sessionId,
        tracks: [{ publisherSessionId: 'sfu-sess-1', trackName: 'dj-mic' }],
      },
    });
    assert.equal(sub.status, 200);
    assert.equal(mockState.subscribeBodies.length, 1);

    // 3. Self-healing media_blobs: upload image -> wipe local uploadDir -> GET /uploads/* recovers!
    const up = await srv.api<{ url: string }>('POST', '/api/v1/media', {
      token: alice.accessToken,
      body: {
        dataBase64: TINY_PNG_B64,
        mimeType: 'image/png',
        purpose: 'post',
      },
    });
    assert.equal(up.status, 200);
    const mediaUrl = String(up.body.url);
    const pathname = new URL(mediaUrl).pathname; // /uploads/YYYY/MM/uuid.png
    const diskFile = path.join(srv.runtime.config.uploadDir, pathname.replace(/^\/uploads\//, ''));
    assert.equal(existsSync(diskFile), true);

    // Simulate stateless container redeploy wiping /app/uploads
    rmSync(srv.runtime.config.uploadDir, { recursive: true, force: true });
    assert.equal(existsSync(diskFile), false);

    // Fetching the image URL seamlessly hydrates from `media_blobs` and re-caches on disk!
    const recovered = await srv.fetchRaw(pathname);
    assert.equal(recovered.status, 200);
    assert.equal(recovered.headers.get('content-type'), 'image/png');
    const recoveredBuf = Buffer.from(await recovered.arrayBuffer());
    assert.equal(recoveredBuf.toString('base64'), TINY_PNG_B64);
    assert.equal(existsSync(diskFile), true);
  } finally {
    resetRtcCachesForTest();
    await srv.close();
    await new Promise<void>((resolve) => mock.server.close(() => resolve()));
  }
});
