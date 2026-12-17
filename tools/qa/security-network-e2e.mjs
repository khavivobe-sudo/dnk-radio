import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { createHmac } from 'node:crypto';
import { existsSync, rmSync } from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { io } from 'socket.io-client';
import {
  AudioFrame,
  AudioSource,
  AudioStream,
  LocalAudioTrack,
  Room,
  RoomEvent,
  TrackKind,
  TrackPublishOptions,
  TrackSource,
  dispose,
} from '@livekit/rtc-node';

const BASE = (process.env.BASE || 'http://127.0.0.1:18770').replace(/\/+$/, '');
const SQLITE_PATH = process.env.SQLITE_PATH || '';
const TEST_PASS = 'QaSec!881Strong';
const runId = `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 6)}`;

const results = [];
function pass(name, detail = '') {
  results.push({ name, ok: true, detail });
  console.log(`[PASS] ${name}${detail ? ` — ${detail}` : ''}`);
}
function fail(name, err) {
  const msg = err instanceof Error ? err.message : String(err);
  results.push({ name, ok: false, detail: msg });
  console.error(`[FAIL] ${name} — ${msg}`);
}

async function api(method, reqPath, { token, body, rawBody, headers: extraHeaders, base = BASE } = {}) {
  const headers = { ...(extraHeaders ?? {}) };
  if (rawBody !== undefined || body !== undefined) {
    if (!headers['content-type'] && !headers['Content-Type']) {
      headers['content-type'] = 'application/json';
    }
  }
  if (token) headers.authorization = `Bearer ${token}`;
  const payload = rawBody !== undefined ? rawBody : body !== undefined ? JSON.stringify(body) : undefined;
  const res = await fetch(`${base}${reqPath}`, {
    method,
    headers,
    body: payload,
    signal: AbortSignal.timeout(20_000),
  });
  const text = await res.text();
  let data = null;
  try {
    data = text ? JSON.parse(text) : null;
  } catch {
    data = { raw: text };
  }
  return { status: res.status, headers: res.headers, data };
}

function expect2xx(res, label) {
  if (res.status < 200 || res.status >= 300) {
    throw new Error(`${label} HTTP ${res.status}: ${JSON.stringify(res.data)}`);
  }
  return res.data;
}

function generateSineFrame(freqHz, sampleIndexOffset, sampleRate = 48000, numSamples = 480) {
  const data = new Int16Array(numSamples);
  const amp = 0.28 * 32767;
  for (let i = 0; i < numSamples; i += 1) {
    const t = (sampleIndexOffset + i) / sampleRate;
    data[i] = Math.round(amp * Math.sin(2 * Math.PI * freqHz * t));
  }
  return new AudioFrame(data, sampleRate, 1, numSamples);
}

function buildValidTinyJpeg() {
  return Buffer.from([
    0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01,
    0x01, 0x01, 0x00, 0x48, 0x00, 0x48, 0x00, 0x00, 0xff, 0xc0, 0x00, 0x0b,
    0x08, 0x00, 0x01, 0x00, 0x01, 0x01, 0x01, 0x11, 0x00, 0xff, 0xd9,
  ]);
}

function generateTotp(base32Secret, nowMs = Date.now()) {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  const clean = base32Secret.toUpperCase().replace(/[^A-Z2-7]/g, '');
  let bits = 0;
  let value = 0;
  const bytes = [];
  for (const ch of clean) {
    const idx = alphabet.indexOf(ch);
    if (idx < 0) continue;
    value = (value << 5) | idx;
    bits += 5;
    if (bits >= 8) {
      bytes.push((value >>> (bits - 8)) & 0xff);
      bits -= 8;
    }
  }
  const key = Buffer.from(bytes);
  const counter = BigInt(Math.floor(nowMs / 30_000));
  const msg = Buffer.alloc(8);
  msg.writeBigUInt64BE(counter, 0);
  const hmac = createHmac('sha1', key).update(msg).digest();
  const offset = hmac[hmac.length - 1] & 0x0f;
  const code =
    (((hmac[offset] & 0x7f) << 24) |
      ((hmac[offset + 1] & 0xff) << 16) |
      ((hmac[offset + 2] & 0xff) << 8) |
      (hmac[offset + 3] & 0xff)) %
    1_000_000;
  return String(code).padStart(6, '0');
}

async function connectSocket(token) {
  const sock = io(BASE, {
    path: '/rt',
    transports: ['websocket'],
    auth: { token },
    reconnection: false,
  });
  await new Promise((resolve, reject) => {
    const t = setTimeout(() => reject(new Error('socket connect timeout')), 10_000);
    sock.on('connect', () => {
      clearTimeout(t);
      resolve();
    });
    sock.on('connect_error', (err) => {
      clearTimeout(t);
      reject(err);
    });
  });
  return sock;
}

function attachAudioCollector(room, trackStats, activeStreams, stopFlagRef) {
  room.on(RoomEvent.TrackSubscribed, (track, _pub, participant) => {
    if (track.kind !== TrackKind.KIND_AUDIO) return;
    const pid = participant.identity;
    let stat = trackStats.get(pid);
    if (!stat) {
      stat = { frames: 0, maxRms: 0, sumRms: 0, events: 0 };
      trackStats.set(pid, stat);
    }
    stat.events += 1;
    const stream = new AudioStream(track, 48000, 1);
    activeStreams.push(stream);
    (async () => {
      try {
        for await (const frame of stream) {
          let sumSq = 0;
          const d = frame.data;
          for (let k = 0; k < d.length; k += 1) {
            sumSq += d[k] * d[k];
          }
          const rms = d.length > 0 ? Math.sqrt(sumSq / d.length) : 0;
          stat.frames += 1;
          stat.sumRms += rms;
          if (rms > stat.maxRms) stat.maxRms = rms;
          if (stopFlagRef.stopped) break;
        }
      } catch {
        // Stream cancelled during teardown.
      }
    })();
  });
}

async function streamSineFor(room, freq, durationMs, stopFlagRef) {
  const source = new AudioSource(48000, 1);
  const track = LocalAudioTrack.createAudioTrack(`mic-${freq}`, source);
  const opts = new TrackPublishOptions({ source: TrackSource.SOURCE_MICROPHONE });
  await room.localParticipant.publishTrack(track, opts);
  let offset = 0;
  const startedAt = Date.now();
  while (!stopFlagRef.stopped && Date.now() - startedAt < durationMs) {
    const frame = generateSineFrame(freq, offset, 48000, 480);
    offset += 480;
    await source.captureFrame(frame);
  }
  await source.close().catch(() => {});
}

async function runEdgeOriginBypassTest() {
  const backendDir = path.resolve(import.meta.dirname, '..', '..', 'backend');
  const edgePort = 18771;
  const edgeDb = path.resolve(backendDir, 'data', `qa-edge-${runId}.db`);
  const edgeUploadDir = path.resolve(backendDir, 'data', `qa-edge-uploads-${runId}`);
  const edgeSecret = `qa-edge-secret-${runId}`;

  const child = spawn(process.execPath, ['src/main.ts'], {
    cwd: backendDir,
    env: {
      ...process.env,
      NODE_ENV: 'development',
      DB_DRIVER: 'sqlite',
      SQLITE_PATH: edgeDb,
      UPLOAD_DIR: edgeUploadDir,
      PORT: String(edgePort),
      PUBLIC_BASE_URL: `http://127.0.0.1:${edgePort}`,
      EDGE_ORIGIN_SECRET: edgeSecret,
      INTRUSION_QUARANTINE_THRESHOLD: '100',
      JOBS_ENABLED: '0',
      LOG_LEVEL: 'error',
    },
    stdio: ['ignore', 'pipe', 'pipe'],
  });

  const edgeBase = `http://127.0.0.1:${edgePort}`;
  try {
    // Wait for /api/v1/health
    let ready = false;
    const deadline = Date.now() + 20_000;
    while (Date.now() < deadline) {
      try {
        const res = await fetch(`${edgeBase}/api/v1/health`, { signal: AbortSignal.timeout(1500) });
        if (res.status === 200) {
          ready = true;
          break;
        }
      } catch {
        // retry
      }
      await new Promise((r) => setTimeout(r, 250));
    }
    assert.ok(ready, 'Ephemeral Edge-Origin backend did not become ready');

    // 1. Direct request without X-DNK-Edge-Origin-Proof -> 403 ORIGIN_DIRECT_ACCESS_DENIED
    const noProof = await api('GET', '/api/v1/config', { base: edgeBase });
    assert.equal(noProof.status, 403, `expected 403 without edge proof, got ${noProof.status}`);
    assert.equal(noProof.data?.error?.code, 'ORIGIN_DIRECT_ACCESS_DENIED');

    // 2. Wrong proof -> 403 ORIGIN_DIRECT_ACCESS_DENIED
    const badProof = await api('GET', '/api/v1/config', {
      base: edgeBase,
      headers: { 'x-dnk-edge-origin-proof': 'wrong-secret-value' },
    });
    assert.equal(badProof.status, 403, `expected 403 with wrong edge proof, got ${badProof.status}`);
    assert.equal(badProof.data?.error?.code, 'ORIGIN_DIRECT_ACCESS_DENIED');

    // 3. Health endpoints remain reachable without proof
    const healthRes = await api('GET', '/health/deep', { base: edgeBase });
    assert.equal(healthRes.status, 200, `expected 200 on /health/deep, got ${healthRes.status}`);

    // 4. Valid proof -> 200
    const goodProof = await api('GET', '/api/v1/config', {
      base: edgeBase,
      headers: {
        'x-dnk-edge-origin-proof': edgeSecret,
        'x-dnk-client-ip': '203.0.113.42',
      },
    });
    assert.equal(goodProof.status, 200, `expected 200 with valid edge proof, got ${goodProof.status}`);

    pass('15. Edge Origin bypass lock', 'no/wrong proof -> 403 ORIGIN_DIRECT_ACCESS_DENIED; valid proof -> 200; health -> 200');
  } finally {
    child.kill('SIGTERM');
    await new Promise((r) => {
      const t = setTimeout(r, 3000);
      child.once('exit', () => {
        clearTimeout(t);
        r();
      });
    });
    for (const suffix of ['', '-wal', '-shm']) {
      if (existsSync(`${edgeDb}${suffix}`)) rmSync(`${edgeDb}${suffix}`, { force: true });
    }
    if (existsSync(edgeUploadDir)) rmSync(edgeUploadDir, { recursive: true, force: true });
  }
}

async function main() {
  console.log(`Running DNK Security & Network E2E against ${BASE} (runId=${runId})`);
  const users = [];
  let roomId = null;
  const lkRooms = [];
  const lkSources = [];
  const activeStreams = [];
  const sockets = [];
  const stopFlag = { stopped: false };
  const collectorStopFlag = { stopped: false };

  try {
    // =========================================================================
    // PART A: AUDIO & CONNECTION SIMULATION
    // =========================================================================

    // 1. Register 10 users (1 DJ + 8 seated mic + 1 listener)
    for (let i = 0; i < 10; i += 1) {
      const email = `qasec_${runId}_${i}@example.com`;
      const displayName = i === 0 ? `QA DJ ${i}` : i <= 8 ? `QA Speaker ${i}` : 'QA Listener';
      const reg = expect2xx(
        await api('POST', '/api/v1/auth/register', {
          body: {
            email,
            password: TEST_PASS,
            displayName,
            deviceId: `qa-sec-dev-${runId}-${i}`,
            platform: 'web',
          },
        }),
        `register user ${i}`,
      );
      users.push({
        idx: i,
        email,
        displayName,
        id: reg.user.id,
        accessToken: reg.accessToken,
        refreshToken: reg.refreshToken,
      });
    }
    const host = users[0];
    const speakers = users.slice(1, 9);
    const listener = users[9];

    const createdRoom = expect2xx(
      await api('POST', '/api/v1/rooms', {
        token: host.accessToken,
        body: {
          title: `QA Security & Audio Room ${runId}`,
          topic: 'Tâm sự',
          guestSeatCount: 8,
          audioMode: 'speech_mono',
        },
      }),
      'create room',
    );
    roomId = createdRoom.room?.id ?? createdRoom.id;
    assert.ok(roomId, 'roomId missing');

    for (const u of [...speakers, listener]) {
      expect2xx(await api('POST', `/api/v1/rooms/${roomId}/join`, { token: u.accessToken }), `join ${u.idx}`);
    }
    for (let sIdx = 0; sIdx < speakers.length; sIdx += 1) {
      const sp = speakers[sIdx];
      expect2xx(await api('POST', `/api/v1/rooms/${roomId}/seats/${sIdx}/request`, { token: sp.accessToken }), `seat ${sIdx} request`);
      expect2xx(
        await api('POST', `/api/v1/rooms/${roomId}/seats/${sIdx}/accept`, {
          token: host.accessToken,
          body: { userId: sp.id },
        }),
        `seat ${sIdx} accept`,
      );
    }
    pass('1. Room + 10 users (1 DJ + 8 seated + 1 listener)', `roomId=${roomId}`);

    // 2. Mint LiveKit tokens & check grants
    const lkTokens = [];
    for (const u of users) {
      const tok = expect2xx(
        await api('POST', '/api/v1/rtc/livekit/token', {
          token: u.accessToken,
          body: { roomId },
        }),
        `livekit token user ${u.idx}`,
      );
      lkTokens.push({ user: u, ...tok });
    }
    for (const entry of lkTokens.slice(0, 9)) {
      assert.equal(entry.canPublish, true, `expected canPublish=true for publisher ${entry.user.idx}`);
    }
    assert.equal(lkTokens[9].canPublish, false, 'expected canPublish=false for listener');
    pass('2. LiveKit token grants', '9 publishers canPublish=true, 1 listener canPublish=false');

    // 3. Connect listener & verify unauthorized publish is rejected by LiveKit SFU
    const trackStats = new Map();
    const listenerRoom = new Room();
    lkRooms.push(listenerRoom);
    attachAudioCollector(listenerRoom, trackStats, activeStreams, collectorStopFlag);
    await listenerRoom.connect(lkTokens[9].url, lkTokens[9].token, {
      autoSubscribe: true,
      dynacast: true,
    });

    {
      const unauthSrc = new AudioSource(48000, 1);
      const unauthTrack = LocalAudioTrack.createAudioTrack('unauth-mic', unauthSrc);
      const unauthOpts = new TrackPublishOptions({ source: TrackSource.SOURCE_MICROPHONE });
      let publishBlocked = false;
      try {
        await listenerRoom.localParticipant.publishTrack(unauthTrack, unauthOpts);
      } catch {
        publishBlocked = true;
      } finally {
        await unauthSrc.close().catch(() => {});
      }
      assert.equal(publishBlocked, true, 'Listener with canPublish=false was allowed to publish LiveKit track!');
      pass('3. Listener unauthorized LiveKit publish blocked', 'SFU rejected publishTrack for canPublish=false');
    }

    // 4. 9 simultaneous 48kHz audio streams for 15s via real LiveKit Cloud SFU
    const pubRooms = new Map();
    const publishLoops = [];
    for (let pIdx = 0; pIdx < 9; pIdx += 1) {
      const entry = lkTokens[pIdx];
      const pubRoom = new Room();
      lkRooms.push(pubRoom);
      pubRooms.set(entry.user.id, pubRoom);
      await pubRoom.connect(entry.url, entry.token, {
        autoSubscribe: false,
        dynacast: true,
      });
      const source = new AudioSource(48000, 1);
      lkSources.push(source);
      const track = LocalAudioTrack.createAudioTrack(`mic-${pIdx}`, source);
      const opts = new TrackPublishOptions({ source: TrackSource.SOURCE_MICROPHONE });
      await pubRoom.localParticipant.publishTrack(track, opts);

      const freq = 330 + pIdx * 90;
      publishLoops.push(
        (async () => {
          let offset = 0;
          const startedAt = Date.now();
          while (!stopFlag.stopped && Date.now() - startedAt < 15_500) {
            const frame = generateSineFrame(freq, offset, 48000, 480);
            offset += 480;
            await source.captureFrame(frame);
          }
        })(),
      );
    }

    await new Promise((r) => setTimeout(r, 15_500));
    stopFlag.stopped = true;
    await Promise.allSettled(publishLoops);

    const verified9 = [];
    const failed9 = [];
    for (const entry of lkTokens.slice(0, 9)) {
      const st = trackStats.get(entry.user.id);
      if (st && st.frames >= 20 && st.maxRms > 120) {
        verified9.push(`${entry.user.idx}:f=${st.frames}/rms=${Math.round(st.maxRms)}`);
      } else {
        failed9.push(`${entry.user.idx}:f=${st?.frames ?? 0}/rms=${Math.round(st?.maxRms ?? 0)}`);
      }
    }
    assert.equal(failed9.length, 0, `Missing or silent tracks: ${failed9.join(', ')}`);
    pass('4. 9 simultaneous 48kHz LiveKit streams (15s)', verified9.join(' '));

    // 5. Mid-stream LiveKit reconnect recovery (disconnect speaker 0, re-fetch token, reconnect & publish)
    {
      const sp0 = speakers[0];
      const oldPubRoom = pubRooms.get(sp0.id);
      await oldPubRoom.disconnect().catch(() => {});
      const prevFrames = trackStats.get(sp0.id)?.frames ?? 0;

      const freshTok = expect2xx(
        await api('POST', '/api/v1/rtc/livekit/token', {
          token: sp0.accessToken,
          body: { roomId },
        }),
        'livekit reconnect token',
      );
      assert.equal(freshTok.canPublish, true);

      const reconnFlag = { stopped: false };
      const reconnRoom = new Room();
      lkRooms.push(reconnRoom);
      await reconnRoom.connect(freshTok.url, freshTok.token, { autoSubscribe: false, dynacast: true });
      await streamSineFor(reconnRoom, 770, 2500, reconnFlag);
      await reconnRoom.disconnect().catch(() => {});

      const afterFrames = trackStats.get(sp0.id)?.frames ?? 0;
      assert.ok(afterFrames > prevFrames + 15, `Reconnect frames did not advance: before=${prevFrames}, after=${afterFrames}`);
      pass('5. Mid-stream LiveKit reconnect recovery', `frames ${prevFrames} -> ${afterFrames}`);
    }

    // 6. Seat leave + re-seat permission revoke/re-grant (canPublish flips true -> false -> true + publish succeeds)
    {
      const sp0 = speakers[0];
      expect2xx(await api('POST', `/api/v1/rooms/${roomId}/seats/0/leave`, { token: sp0.accessToken }), 'seat 0 leave');
      const tokAfterLeave = expect2xx(
        await api('POST', '/api/v1/rtc/livekit/token', {
          token: sp0.accessToken,
          body: { roomId },
        }),
        'livekit token after seat leave',
      );
      assert.equal(tokAfterLeave.canPublish, false, 'expected canPublish=false after leaving seat');

      // Verify revoked token cannot publish to LiveKit SFU
      const revokedRoom = new Room();
      lkRooms.push(revokedRoom);
      await revokedRoom.connect(tokAfterLeave.url, tokAfterLeave.token, { autoSubscribe: false });
      const revSrc = new AudioSource(48000, 1);
      const revTrack = LocalAudioTrack.createAudioTrack('revoked-mic', revSrc);
      let rejectedAfterLeave = false;
      try {
        await revokedRoom.localParticipant.publishTrack(revTrack, new TrackPublishOptions({ source: TrackSource.SOURCE_MICROPHONE }));
      } catch {
        rejectedAfterLeave = true;
      } finally {
        await revSrc.close().catch(() => {});
        await revokedRoom.disconnect().catch(() => {});
      }
      assert.equal(rejectedAfterLeave, true, 'Expected SFU publish rejection after seat leave');

      // Re-seat speaker 0 -> canPublish flips back to true and publish succeeds
      expect2xx(await api('POST', `/api/v1/rooms/${roomId}/seats/0/request`, { token: sp0.accessToken }), 'seat 0 re-request');
      expect2xx(
        await api('POST', `/api/v1/rooms/${roomId}/seats/0/accept`, {
          token: host.accessToken,
          body: { userId: sp0.id },
        }),
        'seat 0 re-accept',
      );
      const tokAfterReseat = expect2xx(
        await api('POST', '/api/v1/rtc/livekit/token', {
          token: sp0.accessToken,
          body: { roomId },
        }),
        'livekit token after re-seat',
      );
      assert.equal(tokAfterReseat.canPublish, true, 'expected canPublish=true after re-seat');

      const prevFrames = trackStats.get(sp0.id)?.frames ?? 0;
      const reseatFlag = { stopped: false };
      const reseatRoom = new Room();
      lkRooms.push(reseatRoom);
      await reseatRoom.connect(tokAfterReseat.url, tokAfterReseat.token, { autoSubscribe: false, dynacast: true });
      await streamSineFor(reseatRoom, 880, 2500, reseatFlag);
      await reseatRoom.disconnect().catch(() => {});
      const afterFrames = trackStats.get(sp0.id)?.frames ?? 0;
      assert.ok(afterFrames > prevFrames + 15, `Re-seat audio frames did not arrive: before=${prevFrames}, after=${afterFrames}`);
      pass('6. Seat leave + re-seat permission flip & publish', `canPublish true->false->true; frames ${prevFrames}->${afterFrames}`);
    }

    // Close LiveKit streams/rooms from step 4 cleanly before Socket.IO/security checks
    collectorStopFlag.stopped = true;
    for (const s of activeStreams) await s.cancel().catch(() => {});
    for (const src of lkSources) await src.close().catch(() => {});
    for (const r of lkRooms) await r.disconnect().catch(() => {});
    lkRooms.length = 0;
    lkSources.length = 0;
    activeStreams.length = 0;

    // 7. Host-mute enforcement + Socket.IO seat:update broadcast
    {
      const sp1 = speakers[1];
      const sp1Socket = await connectSocket(sp1.accessToken);
      sockets.push(sp1Socket);
      await new Promise((resolve, reject) => {
        const t = setTimeout(() => reject(new Error('room:join snapshot timeout')), 6000);
        sp1Socket.once('room:snapshot', (snap) => {
          clearTimeout(t);
          resolve(snap);
        });
        sp1Socket.once('error', (err) => {
          clearTimeout(t);
          reject(new Error(JSON.stringify(err)));
        });
        sp1Socket.emit('room:join', { roomId });
      });

      const hostMuteEvent = new Promise((resolve, reject) => {
        const t = setTimeout(() => reject(new Error('seat:update host_mute not received')), 6000);
        sp1Socket.on('seat:update', (payload) => {
          const s1 = Array.isArray(payload?.seats) ? payload.seats.find((s) => s.index === 1) : null;
          if (s1?.hostMuted) {
            clearTimeout(t);
            resolve(s1);
          }
        });
      });

      expect2xx(
        await api('POST', `/api/v1/rooms/${roomId}/seats/1/host-mute`, {
          token: host.accessToken,
          body: { muted: true },
        }),
        'host-mute true',
      );
      const mutedSeat = await hostMuteEvent;
      assert.equal(mutedSeat.hostMuted, true);
      assert.equal(mutedSeat.micMuted, true);

      const unmuteAttempt = await api('POST', `/api/v1/rooms/${roomId}/seats/1/mic`, {
        token: sp1.accessToken,
        body: { muted: false },
      });
      assert.equal(unmuteAttempt.status, 403, `expected 403 HOST_MUTED, got ${unmuteAttempt.status}`);
      assert.equal(unmuteAttempt.data?.error?.code, 'HOST_MUTED');

      const lkTokHostMuted = expect2xx(
        await api('POST', '/api/v1/rtc/livekit/token', { token: sp1.accessToken, body: { roomId } }),
        'livekit token while host-muted',
      );
      assert.equal(lkTokHostMuted.canPublish, false, 'expected canPublish=false while host-muted');

      expect2xx(
        await api('POST', `/api/v1/rooms/${roomId}/seats/1/host-mute`, {
          token: host.accessToken,
          body: { muted: false },
        }),
        'host-mute false',
      );
      const lkTokHostUnmuted = expect2xx(
        await api('POST', '/api/v1/rtc/livekit/token', { token: sp1.accessToken, body: { roomId } }),
        'livekit token after host-unmute',
      );
      assert.equal(lkTokHostUnmuted.canPublish, true, 'expected canPublish=true after host-unmute');
      expect2xx(
        await api('POST', `/api/v1/rooms/${roomId}/seats/1/mic`, {
          token: sp1.accessToken,
          body: { muted: false },
        }),
        'speaker 1 unmute after host-unmute',
      );
      sp1Socket.close();
      pass('7. Host-mute enforcement & seat:update sync', 'host_mute -> 403 HOST_MUTED & canPublish=false -> host_unmute -> canPublish=true & unmute 200');
    }

    // 8. Socket.IO reconnect & refresh token rotation
    {
      const sp2 = speakers[2];
      const sock1 = await connectSocket(sp2.accessToken);
      sockets.push(sock1);
      sock1.close();

      const oldRefresh = sp2.refreshToken;
      const refreshed = expect2xx(
        await api('POST', '/api/v1/auth/refresh', {
          body: { refreshToken: oldRefresh },
        }),
        'auth refresh',
      );
      assert.ok(refreshed.accessToken && refreshed.refreshToken, 'missing rotated tokens');
      assert.notEqual(refreshed.refreshToken, oldRefresh, 'refreshToken did not rotate');
      sp2.accessToken = refreshed.accessToken;
      sp2.refreshToken = refreshed.refreshToken;

      const sock2 = await connectSocket(sp2.accessToken);
      sockets.push(sock2);
      const snap = await new Promise((resolve, reject) => {
        const t = setTimeout(() => reject(new Error('socket reconnect room:join snapshot timeout')), 6000);
        sock2.once('room:snapshot', (s) => {
          clearTimeout(t);
          resolve(s);
        });
        sock2.once('error', (err) => {
          clearTimeout(t);
          reject(new Error(JSON.stringify(err)));
        });
        sock2.emit('room:join', { roomId });
      });
      assert.equal(snap?.room?.id, roomId, `room:snapshot mismatch after reconnect: ${JSON.stringify(snap)}`);
      sock2.close();

      // Replay of rotated refresh token must return 401 and revoke the family
      const replayRefresh = await api('POST', '/api/v1/auth/refresh', {
        body: { refreshToken: oldRefresh },
      });
      assert.equal(replayRefresh.status, 401, `expected 401 on rotated refresh reuse, got ${replayRefresh.status}`);

      // Re-login sp2 cleanly after reuse-detection revocation so account cleanup succeeds
      const sp2Relogin = expect2xx(
        await api('POST', '/api/v1/auth/login', {
          body: {
            identifier: sp2.email,
            password: TEST_PASS,
            deviceId: `qa-sec-dev-${runId}-2`,
            platform: 'web',
          },
        }),
        'sp2 relogin after refresh-reuse test',
      );
      sp2.accessToken = sp2Relogin.accessToken;
      sp2.refreshToken = sp2Relogin.refreshToken;
      pass('8. Socket.IO reconnect & refresh token rotation', 'rotated refresh -> Socket.IO reconnected -> old refresh reuse 401');
    }

    // 9. Single active session eviction (401 SESSION_REPLACED + session:revoked)
    {
      const oldToken = listener.accessToken;
      const oldSocket = await connectSocket(oldToken);
      sockets.push(oldSocket);

      const revokedPromise = new Promise((resolve, reject) => {
        const t = setTimeout(() => reject(new Error('session:revoked not received within 6s')), 6000);
        oldSocket.on('session:revoked', (payload) => {
          clearTimeout(t);
          resolve(payload);
        });
      });

      const relogin = expect2xx(
        await api('POST', '/api/v1/auth/login', {
          body: {
            identifier: listener.email,
            password: TEST_PASS,
            deviceId: `qa-sec-dev-new-${runId}`,
            platform: 'web',
          },
        }),
        'listener re-login on 2nd device',
      );
      listener.accessToken = relogin.accessToken;
      listener.refreshToken = relogin.refreshToken;

      const revokedPayload = await revokedPromise;
      assert.equal(revokedPayload?.reason, 'session_replaced');
      oldSocket.close();

      const staleMe = await api('GET', '/api/v1/auth/me', { token: oldToken });
      assert.equal(staleMe.status, 401);
      assert.equal(staleMe.data?.error?.code, 'SESSION_REPLACED');

      const freshMe = expect2xx(await api('GET', '/api/v1/auth/me', { token: listener.accessToken }), 'fresh /auth/me');
      assert.equal(freshMe.user?.id ?? freshMe.id, listener.id);
      pass('9. Single active session eviction', 'session:revoked=session_replaced & old JWT -> 401 SESSION_REPLACED');
    }

    // =========================================================================
    // PART B: RED-TEAM SECURITY CHECKS
    // =========================================================================

    // 10. IDOR checks: DMs, E2EE backup, Room moderation, Admin & Admin-Portal
    {
      // DMs
      const convRes = expect2xx(
        await api('POST', '/api/v1/conversations', {
          token: host.accessToken,
          body: { userId: speakers[0].id },
        }),
        'create DM conversation',
      );
      const convId = convRes.conversation?.id ?? convRes.id;
      assert.ok(convId, 'convId missing');
      const msgRes = expect2xx(
        await api('POST', `/api/v1/conversations/${convId}/messages`, {
          token: host.accessToken,
          body: { type: 'text', text: `secret-dm-${runId}` },
        }),
        'send DM message',
      );
      const msgId = msgRes.message?.id ?? msgRes.id;

      const dmChecks = [
        await api('GET', `/api/v1/conversations/${convId}`, { token: listener.accessToken }),
        await api('GET', `/api/v1/conversations/${convId}/messages`, { token: listener.accessToken }),
        await api('POST', `/api/v1/conversations/${convId}/messages`, {
          token: listener.accessToken,
          body: { type: 'text', text: 'idor-inject' },
        }),
        await api('DELETE', `/api/v1/conversations/${convId}/messages/${msgId}`, { token: listener.accessToken }),
      ];
      for (const r of dmChecks) {
        assert.ok(r.status === 403 || r.status === 404, `DM IDOR returned ${r.status}: ${JSON.stringify(r.data)}`);
      }

      // E2EE backup isolation
      const envPayload = JSON.stringify({ v: 1, kdf: 'pbkdf2-sha256', it: 60000, salt: 's', nonce: 'n', ct: `c_${runId}` });
      expect2xx(await api('PUT', '/api/v1/e2ee/backup', { token: host.accessToken, body: { backup: envPayload } }), 'put e2ee backup');
      const hostBackup = expect2xx(await api('GET', '/api/v1/e2ee/backup', { token: host.accessToken }), 'get host backup');
      assert.equal(hostBackup.backup, envPayload);
      const attackerBackup = expect2xx(await api('GET', '/api/v1/e2ee/backup', { token: listener.accessToken }), 'get attacker backup');
      assert.equal(attackerBackup.backup, null);

      // Room moderation IDOR (listener cannot kick, mute, seat-accept, seat-remove, host-mute, end)
      const roomIdorChecks = [
        await api('POST', `/api/v1/rooms/${roomId}/kick`, { token: listener.accessToken, body: { userId: speakers[0].id } }),
        await api('POST', `/api/v1/rooms/${roomId}/mute-user`, { token: listener.accessToken, body: { userId: speakers[0].id, muted: true } }),
        await api('POST', `/api/v1/rooms/${roomId}/seats/0/accept`, { token: listener.accessToken, body: { userId: listener.id } }),
        await api('POST', `/api/v1/rooms/${roomId}/seats/0/remove`, { token: listener.accessToken }),
        await api('POST', `/api/v1/rooms/${roomId}/seats/0/host-mute`, { token: listener.accessToken, body: { muted: true } }),
        await api('POST', `/api/v1/rooms/${roomId}/end`, { token: listener.accessToken, body: { reason: 'idor' } }),
      ];
      for (const r of roomIdorChecks) {
        assert.equal(r.status, 403, `Room moderation IDOR returned ${r.status}: ${JSON.stringify(r.data)}`);
      }

      // Admin & Admin-Portal IDOR (consumer JWT + unauth)
      const adminChecks = [
        await api('GET', '/api/v1/admin/users', { token: listener.accessToken }),
        await api('GET', '/api/v1/admin/stats', { token: listener.accessToken }),
        await api('GET', '/api/v1/admin/ledger/audit', { token: listener.accessToken }),
        await api('GET', '/api/v1/admin-portal/overview', { token: listener.accessToken }),
        await api('GET', '/api/v1/admin-portal/members', { token: listener.accessToken }),
        await api('POST', `/api/v1/admin-portal/members/${listener.id}/diamonds`, {
          token: listener.accessToken,
          body: { delta: 10000, reason: 'idor' },
        }),
        await api('GET', '/api/v1/admin-portal/overview'),
      ];
      for (const r of adminChecks) {
        assert.ok(r.status === 401 || r.status === 403, `Admin IDOR returned ${r.status}: ${JSON.stringify(r.data)}`);
      }

      pass('10. IDOR protection (DM, E2EE backup, room mod, admin & portal)', 'all 17 unauthorized cross-user/privilege calls blocked');
    }

    // 11. Concurrent gift double-spend + idempotency replay + double-entry ledger integrity
    {
      const gifter = speakers[3];
      expect2xx(
        await api('POST', '/api/v1/wallet/topup', {
          token: gifter.accessToken,
          body: { packageId: 'p_50', method: 'demo', idempotencyKey: `topup1-${runId}` },
        }),
        'demo topup 50 #1',
      );

      // Race 10 concurrent 10-diamond gift sends against a 50-diamond wallet
      const raceResults = await Promise.all(
        Array.from({ length: 10 }, (_, k) =>
          api('POST', '/api/v1/gifts/send', {
            token: gifter.accessToken,
            body: {
              roomId,
              receiverId: host.id,
              giftId: 'gift_fireworks',
              quantity: 1,
              clientRequestId: `race-${runId}-${k}`,
            },
          }),
        ),
      );
      const raceOk = raceResults.filter((r) => r.status >= 200 && r.status < 300).length;
      const raceRejected = raceResults.filter((r) => r.status === 402 || r.status === 409).length;
      assert.equal(raceOk, 5, `expected exactly 5 gifts to succeed out of 50 diamonds, got ${raceOk}`);
      assert.equal(raceRejected, 5, `expected 5 gifts rejected (402/409), got ${raceRejected}`);

      const walletAfterRace = expect2xx(await api('GET', '/api/v1/wallet', { token: gifter.accessToken }), 'wallet after race');
      assert.equal(walletAfterRace.diamonds, 0, `expected 0 diamonds after 5x10 spend, got ${walletAfterRace.diamonds}`);

      // Topup 50 again & fire 5 concurrent identical idempotency keys
      expect2xx(
        await api('POST', '/api/v1/wallet/topup', {
          token: gifter.accessToken,
          body: { packageId: 'p_50', method: 'demo', idempotencyKey: `topup2-${runId}` },
        }),
        'demo topup 50 #2',
      );
      const idemKey = `idem-replay-${runId}`;
      const replayResults = await Promise.all(
        Array.from({ length: 5 }, () =>
          api('POST', '/api/v1/gifts/send', {
            token: gifter.accessToken,
            body: {
              roomId,
              receiverId: host.id,
              giftId: 'gift_fireworks',
              quantity: 1,
              clientRequestId: idemKey,
            },
          }),
        ),
      );
      const replay200s = replayResults.filter((r) => r.status >= 200 && r.status < 300);
      assert.ok(replay200s.length >= 1, 'expected at least 1 success for idempotent gift');
      for (const r of replayResults) {
        assert.ok(r.status === 200 || r.status === 409, `unexpected idempotency replay status ${r.status}`);
      }
      // Sequential replay with same key must also return 200 without charging again
      const seqReplay = expect2xx(
        await api('POST', '/api/v1/gifts/send', {
          token: gifter.accessToken,
          body: {
            roomId,
            receiverId: host.id,
            giftId: 'gift_fireworks',
            quantity: 1,
            clientRequestId: idemKey,
          },
        }),
        'sequential idempotency replay',
      );
      assert.ok(seqReplay.event?.id || seqReplay.giftEvent?.id || seqReplay.balance !== undefined);

      const walletAfterIdem = expect2xx(await api('GET', '/api/v1/wallet', { token: gifter.accessToken }), 'wallet after idempotency');
      assert.equal(walletAfterIdem.diamonds, 40, `expected 40 diamonds (charged once), got ${walletAfterIdem.diamonds}`);

      // Verify double-entry ledger integrity directly in SQLite DB if SQLITE_PATH provided
      let ledgerDetail = 'race=5/5 ok, idem=charged-once (bal=40)';
      if (SQLITE_PATH && existsSync(SQLITE_PATH)) {
        const db = new DatabaseSync(SQLITE_PATH, { readOnly: true });
        try {
          const unbalanced = db
            .prepare('SELECT txn_id, SUM(amount) AS s FROM ledger_entries GROUP BY txn_id HAVING s != 0')
            .all();
          assert.equal(unbalanced.length, 0, `Unbalanced ledger txns found: ${JSON.stringify(unbalanced)}`);
          const drift = db
            .prepare(
              `SELECT u.id, u.diamonds AS user_bal, COALESCE(SUM(l.amount), 0) AS ledger_bal
               FROM users u
               LEFT JOIN ledger_entries l ON l.user_id = u.id AND l.account = 'user_diamond'
               WHERE u.id IN (?, ?)
               GROUP BY u.id
               HAVING u.diamonds != COALESCE(SUM(l.amount), 0)`,
            )
            .all(gifter.id, host.id);
          assert.equal(drift.length, 0, `Ledger vs users.diamonds drift: ${JSON.stringify(drift)}`);
          ledgerDetail += ', SQLite ledger SUM(txn)=0 & user_diamond match';
        } finally {
          db.close();
        }
      }
      pass('11. Concurrent gift double-spend + idempotency + ledger', ledgerDetail);
    }

    // 12. Polyglot / XSS / oversized media upload (400 / 415)
    {
      const tinyJpeg = buildValidTinyJpeg();
      const polyglotBuf = Buffer.concat([tinyJpeg, Buffer.from('<script>alert(1)</script>', 'utf8')]);
      const polyRes = await api('POST', '/api/v1/media', {
        token: host.accessToken,
        body: { dataBase64: polyglotBuf.toString('base64'), mimeType: 'image/jpeg', purpose: 'post' },
      });
      assert.ok(polyRes.status === 400 || polyRes.status === 415, `Polyglot JPEG got ${polyRes.status}`);

      const svgXss = Buffer.from('<svg xmlns="http://www.w3.org/2000/svg" onload="alert(1)"><script>alert(1)</script></svg>', 'utf8');
      const svgRes = await api('POST', '/api/v1/media', {
        token: host.accessToken,
        body: { dataBase64: svgXss.toString('base64'), mimeType: 'image/svg+xml', filename: 'xss.svg', purpose: 'avatar' },
      });
      assert.ok(svgRes.status === 400 || svgRes.status === 415, `SVG XSS got ${svgRes.status}`);

      const dblExtRes = await api('POST', '/api/v1/media', {
        token: host.accessToken,
        body: { dataBase64: tinyJpeg.toString('base64'), mimeType: 'image/jpeg', filename: 'shell.php.jpg', purpose: 'post' },
      });
      assert.equal(dblExtRes.status, 415, `Double-extension shell.php.jpg got ${dblExtRes.status}`);

      const oversizedAvatar = Buffer.concat([tinyJpeg, Buffer.alloc(6.5 * 1024 * 1024, 0x20)]);
      const overRes = await api('POST', '/api/v1/media', {
        token: host.accessToken,
        body: { dataBase64: oversizedAvatar.toString('base64'), mimeType: 'image/jpeg', purpose: 'avatar' },
      });
      assert.equal(overRes.status, 400, `Oversized avatar got ${overRes.status}`);

      pass('12. Polyglot / XSS / double-ext / oversized upload', `poly=${polyRes.status}, svg=${svgRes.status}, dblExt=415, over=400`);
    }

    // 13. Path traversal / dotfile / .map / admin static isolation (404 / 403)
    {
      const must404 = [
        '/main.dart.js.map',
        '/.env',
        '/.git/config',
        '/package.json',
        '/admin-portal/package.json',
        '/admin-portal/.env',
        '/admin-portal/test/admin-portal.test.mjs',
      ];
      for (const p of must404) {
        const r = await api('GET', p);
        assert.equal(r.status, 404, `Expected 404 for ${p}, got ${r.status}`);
      }
      const traversalUploads = await api('GET', '/uploads/..%2f..%2fpackage.json');
      assert.ok(traversalUploads.status === 403 || traversalUploads.status === 404, `Traversal /uploads got ${traversalUploads.status}`);

      const traversalGift = await api('GET', '/gift-assets/..%2fpackage.json');
      assert.ok(traversalGift.status === 403 || traversalGift.status === 404, `Traversal /gift-assets got ${traversalGift.status}`);

      // Verify unhashed web assets serve Cache-Control: no-cache when web-dist/web is mounted
      for (const webAsset of ['/index.html', '/version.json', '/download.html', '/manifest.json', '/main.dart.js', '/flutter_bootstrap.js']) {
        const res = await api('GET', webAsset);
        if (res.status === 200) {
          assert.match(res.headers.get('cache-control') || '', /no-cache/i, `${webAsset} missing no-cache`);
        }
      }
      pass('13. Static isolation (traversal, dotfiles, .map, admin-portal)', 'all 7 sensitive paths -> 404, traversal -> 403/404');
    }

    // 14. Prototype-pollution / SQLi payloads
    {
      const protoBody1 = '{"identifier":"x@example.com","password":"Password123!","deviceId":"dev1","__proto__":{"polluted":true}}';
      const proto1 = await api('POST', '/api/v1/auth/login', { rawBody: protoBody1 });
      assert.equal(proto1.status, 400, `expected 400 for __proto__, got ${proto1.status}`);
      assert.equal(proto1.data?.error?.code, 'PROTOTYPE_POLLUTION_BLOCKED');

      const protoBody2 = '{"identifier":"x@example.com","password":"Password123!","deviceId":"dev1","constructor":{"prototype":{"admin":true}}}';
      const proto2 = await api('POST', '/api/v1/auth/login', { rawBody: protoBody2 });
      assert.equal(proto2.status, 400, `expected 400 for constructor.prototype, got ${proto2.status}`);
      assert.equal(proto2.data?.error?.code, 'PROTOTYPE_POLLUTION_BLOCKED');

      const urlSqli = await api('GET', "/api/v1/rooms?q=1'%20UNION%20SELECT%201,2,3--");
      assert.equal(urlSqli.status, 403, `expected 403 WAF_BLOCKED on URL SQLi, got ${urlSqli.status}`);

      const bodySqli = await api('POST', '/api/v1/auth/login', {
        body: { identifier: "' OR 1=1 --", password: "' OR '1'='1", deviceId: `sqli-${runId}`, platform: 'web' },
      });
      assert.equal(bodySqli.status, 401, `expected 401 on login SQLi payload, got ${bodySqli.status}`);

      pass('14. Prototype-pollution & SQLi firewall', '__proto__/constructor -> 400, URL UNION SELECT -> 403, body SQLi -> 401');
    }

    // 15. Edge Origin bypass test (403 when EDGE_ORIGIN_SECRET configured)
    await runEdgeOriginBypassTest();

    // End room cleanly before running dedicated v8.9.0 4-speaker + report-to-admin checks
    await api('POST', `/api/v1/rooms/${roomId}/end`, {
      token: host.accessToken,
      body: { reason: 'qa_sec_done' },
    }).catch(() => {});

    // 16. 4-speaker simultaneous LiveKit audio (1 DJ + 3 seated speakers, 10s, bidirectional subscribe, zero dropouts)
    {
      const room4Res = expect2xx(
        await api('POST', '/api/v1/rooms', {
          token: host.accessToken,
          body: { title: `QA 4-Speaker Studio ${runId}`, topic: 'Âm nhạc', guestSeatCount: 4, audioMode: 'speech_mono' },
        }),
        'create 4-speaker room',
      );
      const room4Id = room4Res.room?.id ?? room4Res.id;
      const fourSpeakers = [host, speakers[0], speakers[1], speakers[2]];
      for (const u of [speakers[0], speakers[1], speakers[2], listener]) {
        expect2xx(await api('POST', `/api/v1/rooms/${room4Id}/join`, { token: u.accessToken }), `room4 join ${u.idx}`);
      }
      for (let sIdx = 0; sIdx < 3; sIdx += 1) {
        const sp = speakers[sIdx];
        expect2xx(await api('POST', `/api/v1/rooms/${room4Id}/seats/${sIdx}/request`, { token: sp.accessToken }), `room4 seat ${sIdx} req`);
        expect2xx(
          await api('POST', `/api/v1/rooms/${room4Id}/seats/${sIdx}/accept`, { token: host.accessToken, body: { userId: sp.id } }),
          `room4 seat ${sIdx} accept`,
        );
      }

      const participants = [...fourSpeakers, listener];
      const tokens4 = [];
      for (const u of participants) {
        const tok = expect2xx(
          await api('POST', '/api/v1/rtc/livekit/token', { token: u.accessToken, body: { roomId: room4Id } }),
          `room4 livekit token ${u.idx}`,
        );
        tokens4.push({ user: u, ...tok });
      }

      const stop4 = { stopped: false };
      const rooms4 = [];
      const sources4 = [];
      const streams4 = [];
      // Map<receiverUserId, Map<publisherUserId, { firstHalfFrames, secondHalfFrames, maxRms }>>
      const matrix = new Map();
      let streamWindowStartMs = 0;
      const midpointMs = 5_000;

      try {
        for (const entry of tokens4) {
          const r = new Room();
          rooms4.push(r);
          const rxMap = new Map();
          matrix.set(entry.user.id, rxMap);

          r.on(RoomEvent.TrackSubscribed, (track, _pub, participant) => {
            if (track.kind !== TrackKind.KIND_AUDIO) return;
            const pid = participant.identity;
            let st = rxMap.get(pid);
            if (!st) {
              st = { firstHalfFrames: 0, secondHalfFrames: 0, maxRms: 0 };
              rxMap.set(pid, st);
            }
            const stream = new AudioStream(track, 48000, 1);
            streams4.push(stream);
            (async () => {
              try {
                for await (const frame of stream) {
                  let sumSq = 0;
                  const d = frame.data;
                  for (let k = 0; k < d.length; k += 1) sumSq += d[k] * d[k];
                  const rms = d.length > 0 ? Math.sqrt(sumSq / d.length) : 0;
                  const anchor = streamWindowStartMs || Date.now();
                  if (Date.now() - anchor < midpointMs) st.firstHalfFrames += 1;
                  else st.secondHalfFrames += 1;
                  if (rms > st.maxRms) st.maxRms = rms;
                  if (stop4.stopped) break;
                }
              } catch {
                // Stream closed during teardown.
              }
            })();
          });

          await r.connect(entry.url, entry.token, { autoSubscribe: true, dynacast: true });
          entry.room = r;
        }

        const pubLoops4 = [];
        for (let i = 0; i < 4; i += 1) {
          const entry = tokens4[i];
          const src = new AudioSource(48000, 1);
          sources4.push(src);
          const trk = LocalAudioTrack.createAudioTrack(`studio-mic-${i}`, src);
          await entry.room.localParticipant.publishTrack(trk, new TrackPublishOptions({ source: TrackSource.SOURCE_MICROPHONE }));
          const freq = 350 + i * 140;
          pubLoops4.push(
            (async () => {
              let offset = 0;
              const t0 = Date.now();
              while (!stop4.stopped && Date.now() - t0 < 10_500) {
                const frame = generateSineFrame(freq, offset, 48000, 480);
                offset += 480;
                await src.captureFrame(frame);
              }
            })(),
          );
        }
        streamWindowStartMs = Date.now();

        await new Promise((r) => setTimeout(r, 10_500));
        stop4.stopped = true;
        await Promise.allSettled(pubLoops4);

        const speakerIds = fourSpeakers.map((u) => u.id);
        let verifiedLinks = 0;
        const dropouts = [];
        for (const rx of participants) {
          const rxMap = matrix.get(rx.id);
          const expectedPublishers = speakerIds.filter((pid) => pid !== rx.id);
          for (const pid of expectedPublishers) {
            const st = rxMap?.get(pid);
            const total = (st?.firstHalfFrames ?? 0) + (st?.secondHalfFrames ?? 0);
            if (st && st.firstHalfFrames >= 40 && st.secondHalfFrames >= 40 && st.maxRms > 120) {
              verifiedLinks += 1;
            } else {
              dropouts.push(
                `${rx.idx}<-${pid.slice(0, 6)}(h1=${st?.firstHalfFrames ?? 0},h2=${st?.secondHalfFrames ?? 0},tot=${total},rms=${Math.round(st?.maxRms ?? 0)})`,
              );
            }
          }
        }
        assert.equal(dropouts.length, 0, `4-speaker dropouts/silent links: ${dropouts.join('; ')}`);
        assert.equal(verifiedLinks, 16, `expected 16 full-duplex+listener links (4*3 + 1*4), got ${verifiedLinks}`);
        pass('16. 4-speaker simultaneous LiveKit audio (10s)', `16/16 remote audio links continuous across both halves (0 dropouts)`);
      } finally {
        stop4.stopped = true;
        for (const s of streams4) await s.cancel().catch(() => {});
        for (const src of sources4) await src.close().catch(() => {});
        for (const r of rooms4) await r.disconnect().catch(() => {});
        await api('POST', `/api/v1/rooms/${room4Id}/end`, { token: host.accessToken, body: { reason: 'qa_4spk_done' } }).catch(() => {});
      }
    }

    // 17. Report Room + Report Post -> Admin Portal Resolution (delete_post & stop_room)
    {
      const repDj = speakers[4];
      const repAuthor = speakers[5];
      const repRoomRes = expect2xx(
        await api('POST', '/api/v1/rooms', {
          token: repDj.accessToken,
          body: { title: `QA Reported Room ${runId}`, topic: 'Tâm sự', guestSeatCount: 4 },
        }),
        'create reported room',
      );
      const repRoomId = repRoomRes.room?.id ?? repRoomRes.id;

      const repPostRes = expect2xx(
        await api('POST', '/api/v1/posts', {
          token: repAuthor.accessToken,
          body: { content: `QA Reported Spam Post ${runId}`, visibility: 'public' },
        }),
        'create reported post',
      );
      const repPostId = repPostRes.post?.id ?? repPostRes.id;

      const rRoom = expect2xx(
        await api('POST', '/api/v1/reports', {
          token: listener.accessToken,
          body: { targetType: 'room', targetId: repRoomId, reason: 'abuse', description: 'QA room abuse report' },
        }),
        'listener report room',
      );
      const rPost = expect2xx(
        await api('POST', '/api/v1/reports', {
          token: listener.accessToken,
          body: { targetType: 'post', targetId: repPostId, reason: 'spam', description: 'QA post spam report' },
        }),
        'listener report post',
      );

      const adminUa = 'dnk-qa-admin-portal/1.0';
      const adminSecret = process.env.ADMIN_PORTAL_TOTP_SECRET || 'JBSWY3DPEHPK3PXP';
      const adminPw = process.env.ADMIN_THUYDUY_PASSWORD || 'dev-only-admin-pw-not-for-prod-1';
      const portalSession = expect2xx(
        await api('POST', '/api/v1/admin-portal/auth/login', {
          headers: { 'user-agent': adminUa },
          body: { username: 'thuyduy', password: adminPw, totpCode: generateTotp(adminSecret) },
        }),
        'admin portal login',
      );

      const queue = expect2xx(
        await api('GET', '/api/v1/admin-portal/reports?status=pending', {
          token: portalSession.accessToken,
          headers: { 'user-agent': adminUa },
        }),
        'admin portal list pending reports',
      );
      assert.ok(queue.pendingCount >= 2, `expected pendingCount >= 2, got ${queue.pendingCount}`);
      const roomReportItem = queue.items.find((x) => x.id === rRoom.report.id);
      const postReportItem = queue.items.find((x) => x.id === rPost.report.id);
      assert.equal(roomReportItem?.targetPreview?.kind, 'room');
      assert.equal(roomReportItem?.targetPreview?.isLive, true);
      assert.equal(roomReportItem?.targetPreview?.title, `QA Reported Room ${runId}`);
      assert.equal(postReportItem?.targetPreview?.kind, 'post');
      assert.equal(postReportItem?.targetPreview?.deleted, false);
      assert.ok((postReportItem?.targetPreview?.excerpt ?? '').includes(`QA Reported Spam Post ${runId}`));

      // Admin 1-click delete_post + stop_room
      expect2xx(
        await api('POST', `/api/v1/admin-portal/reports/${rPost.report.id}/resolve`, {
          token: portalSession.accessToken,
          headers: { 'user-agent': adminUa },
          body: { status: 'resolved', action: 'delete_post', reason: 'QA 1-click delete post intervention' },
        }),
        'admin resolve delete_post',
      );
      expect2xx(
        await api('POST', `/api/v1/admin-portal/reports/${rRoom.report.id}/resolve`, {
          token: portalSession.accessToken,
          headers: { 'user-agent': adminUa },
          body: { status: 'resolved', action: 'stop_room', reason: 'QA 1-click stop room intervention' },
        }),
        'admin resolve stop_room',
      );

      // Verify post is deleted (404) and room is stopped (status === 'ended')
      const postAfter = await api('GET', `/api/v1/posts/${repPostId}`, { token: listener.accessToken });
      assert.equal(postAfter.status, 404, `expected 404 for deleted post, got ${postAfter.status}`);

      const roomAfter = expect2xx(await api('GET', `/api/v1/rooms/${repRoomId}`, { token: listener.accessToken }), 'get stopped room');
      assert.equal((roomAfter.room ?? roomAfter).status, 'ended', `expected room status='ended', got ${JSON.stringify(roomAfter)}`);

      pass('17. Report Room + Post -> Admin Portal 1-click resolution', `pendingCount=${queue.pendingCount}, delete_post->404, stop_room->ended`);
    }
  } catch (err) {
    fail('Security & Network E2E', err);
  } finally {
    stopFlag.stopped = true;
    collectorStopFlag.stopped = true;
    for (const sock of sockets) {
      try {
        sock.close();
      } catch {
        // ignore
      }
    }
    for (const s of activeStreams) await s.cancel().catch(() => {});
    for (const src of lkSources) await src.close().catch(() => {});
    for (const r of lkRooms) await r.disconnect().catch(() => {});

    let deletedCount = 0;
    for (const u of users) {
      try {
        const del = await api('DELETE', '/api/v1/me/delete', {
          token: u.accessToken,
          body: { password: TEST_PASS, confirmPhrase: 'XÓA TÀI KHOẢN' },
        });
        if (del.status >= 200 && del.status < 300) deletedCount += 1;
      } catch {
        // ignore
      }
    }
    if (users.length > 0) {
      if (deletedCount === users.length) {
        pass('18. Cleanup QA accounts', `${deletedCount}/${users.length} accounts soft-deleted`);
      } else {
        fail('18. Cleanup QA accounts', `only deleted ${deletedCount}/${users.length}`);
      }
    }
    await dispose().catch(() => {});
  }

  const failed = results.filter((r) => !r.ok);
  console.log(`\nSUMMARY: ${results.length - failed.length}/${results.length} checks passed`);
  process.exit(failed.length === 0 ? 0 : 1);
}

main();
