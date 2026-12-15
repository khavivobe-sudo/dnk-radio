import assert from 'node:assert/strict';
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

const BASE = (process.env.BASE || 'http://localhost:8080').replace(/\/+$/, '');
const TEST_PASS = 'QaTest!870Strong';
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

async function api(method, path, { token, body } = {}) {
  const headers = { 'content-type': 'application/json' };
  if (token) headers.authorization = `Bearer ${token}`;
  const res = await fetch(`${BASE}${path}`, {
    method,
    headers,
    body: body !== undefined ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(15_000),
  });
  const text = await res.text();
  let data = null;
  try {
    data = text ? JSON.parse(text) : null;
  } catch {
    data = { raw: text };
  }
  return { status: res.status, data };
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

async function main() {
  console.log(`Running DNK Radio Multi-User LiveKit E2E against ${BASE} (runId=${runId})`);
  const users = [];
  let roomId = null;
  const lkRooms = [];
  const lkSources = [];
  const activeStreams = [];
  let stopAudioLoop = false;

  try {
    // 1. Register 10 users (1 host + 8 seat speakers + 1 listener)
    for (let i = 0; i < 10; i += 1) {
      const email = `qa_${runId}_${i}@example.com`;
      const displayName = i === 0 ? `QA Host ${i}` : i <= 8 ? `QA Mic ${i}` : 'QA Listener';
      const reg = expect2xx(
        await api('POST', '/api/v1/auth/register', {
          body: {
            email,
            password: TEST_PASS,
            displayName,
            deviceId: `qa-device-${runId}-${i}`,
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
    pass('1. Register 10 accounts', `${users.length} users created`);

    const host = users[0];
    const speakers = users.slice(1, 9);
    const listener = users[9];

    // 2. Host creates 8-seat live room, 9 guests join, 8 request + get accepted to seats 0..7
    const createdRoom = expect2xx(
      await api('POST', '/api/v1/rooms', {
        token: host.accessToken,
        body: {
          title: `QA 10-User Room ${runId}`,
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
      expect2xx(
        await api('POST', `/api/v1/rooms/${roomId}/seats/${sIdx}/request`, { token: sp.accessToken }),
        `seat ${sIdx} request`,
      );
      expect2xx(
        await api('POST', `/api/v1/rooms/${roomId}/seats/${sIdx}/accept`, {
          token: host.accessToken,
          body: { userId: sp.id },
        }),
        `seat ${sIdx} accept`,
      );
    }
    pass('2. Room + 8 seats populated', `roomId=${roomId}`);

    // 3. Mint LiveKit tokens for all 10 users & verify publish grants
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
    pass('3. LiveKit token grants', `9 publishers (canPublish=true), 1 listener (canPublish=false)`);

    // 4. Listener subscribes + 9 publishers stream distinct 48kHz mono sine waves for 15s
    const trackStats = new Map();
    const listenerRoom = new Room();
    lkRooms.push(listenerRoom);

    listenerRoom.on(RoomEvent.TrackSubscribed, (track, _pub, participant) => {
      if (track.kind !== TrackKind.KIND_AUDIO) return;
      const pid = participant.identity;
      const stat = trackStats.get(pid) ?? { frames: 0, maxRms: 0, sumRms: 0 };
      trackStats.set(pid, stat);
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
            if (stopAudioLoop) break;
          }
        } catch {
          // Stream cancelled during teardown.
        }
      })();
    });

    await listenerRoom.connect(lkTokens[9].url, lkTokens[9].token, {
      autoSubscribe: true,
      dynacast: true,
    });

    const publishLoops = [];
    for (let pIdx = 0; pIdx < 9; pIdx += 1) {
      const entry = lkTokens[pIdx];
      const pubRoom = new Room();
      lkRooms.push(pubRoom);
      await pubRoom.connect(entry.url, entry.token, {
        autoSubscribe: false,
        dynacast: true,
      });
      const source = new AudioSource(48000, 1);
      lkSources.push(source);
      const track = LocalAudioTrack.createAudioTrack(`mic-${pIdx}`, source);
      const opts = new TrackPublishOptions({ source: TrackSource.SOURCE_MICROPHONE });
      await pubRoom.localParticipant.publishTrack(track, opts);

      const freq = 320 + pIdx * 95;
      publishLoops.push(
        (async () => {
          let offset = 0;
          const startedAt = Date.now();
          while (!stopAudioLoop && Date.now() - startedAt < 15_500) {
            const frame = generateSineFrame(freq, offset, 48000, 480);
            offset += 480;
            await source.captureFrame(frame);
          }
        })(),
      );
    }

    // Stream for 15 seconds while listener measures audio RMS from all 9 tracks
    await new Promise((r) => setTimeout(r, 15_500));
    stopAudioLoop = true;
    await Promise.allSettled(publishLoops);

    const publisherIds = lkTokens.slice(0, 9).map((e) => e.user.id);
    const verified = [];
    const missingOrSilent = [];
    for (const pid of publisherIds) {
      const st = trackStats.get(pid);
      if (st && st.frames >= 20 && st.maxRms > 120) {
        verified.push(`${pid.slice(0, 6)}(frames=${st.frames},maxRms=${Math.round(st.maxRms)})`);
      } else {
        missingOrSilent.push(`${pid.slice(0, 6)}(frames=${st?.frames ?? 0},maxRms=${Math.round(st?.maxRms ?? 0)})`);
      }
    }
    assert.equal(
      missingOrSilent.length,
      0,
      `Missing or silent publisher tracks: ${missingOrSilent.join(', ')}`,
    );
    pass('4. 9-publisher 15s 48kHz audio fanout via LiveKit Cloud', verified.join('; '));

    // Close LiveKit rooms/streams cleanly before moving on
    for (const s of activeStreams) {
      await s.cancel().catch(() => {});
    }
    for (const src of lkSources) {
      await src.close().catch(() => {});
    }
    for (const r of lkRooms) {
      await r.disconnect().catch(() => {});
    }
    lkRooms.length = 0;
    lkSources.length = 0;
    activeStreams.length = 0;

    // 5. Single active session enforcement (socket kick + 401 SESSION_REPLACED)
    const oldToken = listener.accessToken;
    let revokedPayload = null;
    const oldSocket = io(BASE, {
      path: '/rt',
      transports: ['websocket'],
      auth: { token: oldToken },
      reconnection: false,
    });
    await new Promise((resolve, reject) => {
      const t = setTimeout(() => reject(new Error('old socket connect timeout')), 8000);
      oldSocket.on('connect', () => {
        clearTimeout(t);
        resolve();
      });
      oldSocket.on('connect_error', (err) => {
        clearTimeout(t);
        reject(err);
      });
    });
    const revokedPromise = new Promise((resolve, reject) => {
      const t = setTimeout(() => reject(new Error('session:revoked not received within 6s')), 6000);
      oldSocket.on('session:revoked', (payload) => {
        clearTimeout(t);
        revokedPayload = payload;
        resolve(payload);
      });
    });

    const relogin = expect2xx(
      await api('POST', '/api/v1/auth/login', {
        body: {
          identifier: listener.email,
          password: TEST_PASS,
          deviceId: `qa-device-new-${runId}`,
          platform: 'web',
        },
      }),
      're-login on 2nd device',
    );
    listener.accessToken = relogin.accessToken;

    await revokedPromise;
    assert.equal(revokedPayload?.reason, 'session_replaced', `unexpected reason: ${JSON.stringify(revokedPayload)}`);
    oldSocket.close();

    const staleMe = await api('GET', '/api/v1/auth/me', { token: oldToken });
    assert.equal(staleMe.status, 401, `expected 401 for stale token, got ${staleMe.status}`);
    assert.equal(staleMe.data?.error?.code, 'SESSION_REPLACED', `unexpected error code: ${JSON.stringify(staleMe.data)}`);
    const freshMe = expect2xx(await api('GET', '/api/v1/auth/me', { token: listener.accessToken }), 'fresh token /auth/me');
    assert.equal(freshMe.user?.id ?? freshMe.id, listener.id);
    pass('5. Single active session eviction', 'session:revoked=session_replaced & old JWT -> 401 SESSION_REPLACED');

    // 6. E2EE backup PUT / GET roundtrip
    const testEnvelope = JSON.stringify({
      v: 1,
      kdf: 'pbkdf2-sha256',
      it: 60000,
      salt: 'qa_salt_b64',
      nonce: 'qa_nonce_b64',
      ct: `qa_cipher_${runId}`,
    });
    expect2xx(
      await api('PUT', '/api/v1/e2ee/backup', {
        token: host.accessToken,
        body: { backup: testEnvelope },
      }),
      'PUT /e2ee/backup',
    );
    const fetchedBackup = expect2xx(
      await api('GET', '/api/v1/e2ee/backup', { token: host.accessToken }),
      'GET /e2ee/backup',
    );
    assert.equal(fetchedBackup.backup, testEnvelope, 'E2EE backup payload mismatch');
    const otherBackup = expect2xx(
      await api('GET', '/api/v1/e2ee/backup', { token: listener.accessToken }),
      'GET /e2ee/backup other user',
    );
    assert.equal(otherBackup.backup, null, 'Cross-user E2EE backup leak');
    pass('6. E2EE password backup PUT/GET roundtrip', 'exact envelope persisted, isolated per user');

    // End room cleanly before deleting accounts
    await api('POST', `/api/v1/rooms/${roomId}/end`, {
      token: host.accessToken,
      body: { reason: 'qa_done' },
    }).catch(() => {});
  } catch (err) {
    fail('E2E Suite Execution', err);
  } finally {
    stopAudioLoop = true;
    for (const s of activeStreams) await s.cancel().catch(() => {});
    for (const src of lkSources) await src.close().catch(() => {});
    for (const r of lkRooms) await r.disconnect().catch(() => {});

    // Cleanup all QA accounts
    let deletedCount = 0;
    for (const u of users) {
      try {
        const del = await api('DELETE', '/api/v1/me/delete', {
          token: u.accessToken,
          body: { password: TEST_PASS, confirmPhrase: 'XÓA TÀI KHOẢN' },
        });
        if (del.status >= 200 && del.status < 300) deletedCount += 1;
      } catch {
        // best-effort cleanup
      }
    }
    if (users.length > 0) {
      if (deletedCount === users.length) {
        pass('7. Cleanup QA accounts', `${deletedCount}/${users.length} accounts soft-deleted`);
      } else {
        fail('7. Cleanup QA accounts', `only deleted ${deletedCount}/${users.length}`);
      }
    }
    await dispose().catch(() => {});
  }

  const failed = results.filter((r) => !r.ok);
  console.log(`\nSUMMARY: ${results.length - failed.length}/${results.length} checks passed`);
  process.exit(failed.length === 0 ? 0 : 1);
}

main();
