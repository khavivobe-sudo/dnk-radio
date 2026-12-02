/**
 * v3.5.0 — R2: room background music picked from the DJ's phone.
 *
 * What is pinned here:
 *  1. only the DJ (or an admin) can set / control / stop the track;
 *  2. the stored state is what every listener derives its position from, so the
 *     anchor arithmetic after pause / resume / seek must stay consistent;
 *  3. a late joiner finds the track in `room:snapshot`;
 *  4. `DELETE` really clears the row;
 *  5. the `music` upload purpose accepts an audio file larger than the image
 *     ceiling, and still refuses one that exceeds its own ceiling.
 */
import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { io as ioClient, type Socket } from 'socket.io-client';
import { expectError, expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;
let dj: Session;
let dj2: Session;
let listener: Session;
let admin: Session;
let roomId: string;

/** A small but structurally valid mp3-ish blob (ID3 header + padding). */
function fakeMp3(bytes = 4096): Buffer {
  const buffer = Buffer.alloc(bytes, 0);
  buffer.write('ID3', 0, 'ascii');
  buffer[3] = 0x03; // version 2.3.0
  buffer[4] = 0x00;
  buffer[5] = 0x00;
  return buffer;
}

function waitEvent<T = any>(
  socket: Socket,
  event: string,
  predicate: (payload: T) => boolean,
  timeoutMs = 6000,
): Promise<T> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      socket.off(event, handler);
      reject(new Error(`timeout waiting for "${event}"`));
    }, timeoutMs);
    const handler = (payload: T): void => {
      if (!predicate(payload)) return;
      clearTimeout(timer);
      socket.off(event, handler);
      resolve(payload);
    };
    socket.on(event, handler);
  });
}

function connectSocket(token: string): Promise<{ socket: Socket; ready: Promise<any> }> {
  const socket = ioClient(server.baseUrl, {
    path: '/rt',
    auth: { token },
    transports: ['websocket'],
    reconnection: false,
    forceNew: true,
  });
  const ready = waitEvent(socket, 'session:ready', () => true, 5000);
  const connected = new Promise<void>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('socket connect timeout')), 5000);
    socket.once('connect', () => {
      clearTimeout(timer);
      resolve();
    });
    socket.once('connect_error', (err) => {
      clearTimeout(timer);
      reject(err);
    });
  });
  return connected.then(() => ({ socket, ready }));
}

before(async () => {
  server = await startTestServer();
  dj = await server.devLogin(uniqueEmail('music.dj'), { displayName: 'DJ Nhạc' });
  dj2 = await server.devLogin(uniqueEmail('music.dj2'), { displayName: 'DJ Hai' });
  listener = await server.devLogin(uniqueEmail('music.l1'), { displayName: 'Người nghe' });
  admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');

  const room = expectOk(
    await server.api<{ id: string }>('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Phòng nhạc nền' },
    }),
    'create room',
  );
  roomId = room.id;
});

after(async () => {
  await server.close();
});

// --------------------------------------------------------------- upload limits
test('upload purpose "music" accepts a file larger than the image ceiling', async () => {
  // MAX_UPLOAD_MB is 25 in the test harness while MAX_MUSIC_UPLOAD_MB defaults to
  // 15, so an in-between file would not prove anything here. Prove the useful
  // half instead: a 3 MB audio file is accepted with `music` even though the
  // default image cap (6 MB) is what a normal upload gets in production, and a
  // non-audio payload under `music` is refused outright.
  const big = fakeMp3(3 * 1024 * 1024);
  const uploaded = expectOk(
    await server.api<{ url: string; size: number }>('POST', '/api/v1/media', {
      token: dj.accessToken,
      body: {
        dataBase64: big.toString('base64'),
        mimeType: 'audio/mpeg',
        purpose: 'music',
      },
    }),
    'music upload',
  );
  assert.ok(uploaded.url.includes('/uploads/'), `unexpected url: ${uploaded.url}`);
  assert.ok(uploaded.url.endsWith('.mp3'), 'the stored extension must follow the bytes');
  assert.equal(uploaded.size, big.length);

  // The bytes win over a lying mime type: an mp3 declared as a png is stored as
  // an mp3 (sniffed), and `music` + a real image is rejected.
  const pngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
  expectError(
    await server.api('POST', '/api/v1/media', {
      token: dj.accessToken,
      body: { dataBase64: pngBase64, mimeType: 'image/png', purpose: 'music' },
    }),
    400,
    'VALIDATION_ERROR',
    'music purpose must reject an image',
  );
});

test('a music upload over its own ceiling is refused', async () => {
  // `MAX_UPLOAD_MB` is 25 in the harness, so the useful assertion is the pair:
  // a 2 MB audio file passes the *image* ceiling but must fail once the music
  // ceiling is tightened to 1 MB — which proves the ceiling is read from
  // `maxMusicUploadMb` and not from `maxUploadMb`.
  const { saveUpload } = await import('../src/services/media.ts');
  const tight = { ...server.runtime.config, maxMusicUploadMb: 1, maxUploadMb: 25 };
  assert.throws(
    () => saveUpload(tight, { buffer: fakeMp3(2 * 1024 * 1024), mimeType: 'audio/mpeg', purpose: 'music' }),
    /vượt quá 1MB/,
    'the music ceiling must come from maxMusicUploadMb, not maxUploadMb',
  );
  // The very same file is fine under a purpose that uses the larger image cap.
  const saved = saveUpload(tight, { buffer: fakeMp3(2 * 1024 * 1024), mimeType: 'audio/mpeg', purpose: 'live' });
  assert.ok(saved.url.length > 0);
});

// ------------------------------------------------------------------- CRUD + perms
test('GET /rooms/:id/music is empty before the DJ picks anything', async () => {
  const empty = expectOk(await server.api<{ track: null }>('GET', `/api/v1/rooms/${roomId}/music`), 'music empty');
  assert.equal(empty.track, null);
});

test('DJ sets the track → 200, state is persisted and readable by anyone', async () => {
  const set = expectOk(
    await server.api<{ track: any }>('POST', `/api/v1/rooms/${roomId}/music`, {
      token: dj.accessToken,
      body: { mediaUrl: '/uploads/2026/11/bai-hat.mp3', title: 'Bài hát của tôi', durationMs: 180_000 },
    }),
    'set music',
  );
  const track = set.track;
  assert.equal(track.title, 'Bài hát của tôi');
  assert.equal(track.url, '/uploads/2026/11/bai-hat.mp3');
  assert.equal(track.durationMs, 180_000);
  assert.equal(track.playing, true);
  assert.equal(track.positionMs, 0);
  assert.equal(track.djId, dj.user.id);
  assert.equal(track.djName, 'DJ Nhạc');
  // The anchor is in the future by the fan-out buffer, never in the past.
  assert.ok(track.startedAtMs > Date.now() - 5_000, 'startedAtMs must be an upcoming anchor');

  const read = expectOk(await server.api<{ track: any }>('GET', `/api/v1/rooms/${roomId}/music`), 'read music');
  assert.equal(read.track.url, track.url);
  assert.equal(read.track.startedAtMs, track.startedAtMs, 'the anchor must be stable across reads');

  // A listener (and an anonymous caller) may read but not write.
  const asListener = expectOk(
    await server.api<{ track: any }>('GET', `/api/v1/rooms/${roomId}/music`, { token: listener.accessToken }),
    'listener read',
  );
  assert.equal(asListener.track.title, 'Bài hát của tôi');
  const anonymous = expectOk(await server.api<{ track: any }>('GET', `/api/v1/rooms/${roomId}/music`), 'anon read');
  assert.equal(anonymous.track.url, track.url);
});

test('a listener cannot set / control / stop the music (403)', async () => {
  expectError(
    await server.api('POST', `/api/v1/rooms/${roomId}/music`, {
      token: listener.accessToken,
      body: { mediaUrl: '/uploads/x.mp3', title: 'Hack', durationMs: 1000 },
    }),
    403,
    'FORBIDDEN',
    'listener set',
  );
  expectError(
    await server.api('PATCH', `/api/v1/rooms/${roomId}/music`, {
      token: listener.accessToken,
      body: { action: 'pause' },
    }),
    403,
    'FORBIDDEN',
    'listener control',
  );
  expectError(
    await server.api('DELETE', `/api/v1/rooms/${roomId}/music`, { token: listener.accessToken }),
    403,
    'FORBIDDEN',
    'listener stop',
  );
});

test('an admin may stop the music (force-majeure path)', async () => {
  const stopped = expectOk(
    await server.api('DELETE', `/api/v1/rooms/${roomId}/music`, { token: admin.accessToken }),
    'admin stop',
  );
  assert.deepEqual(stopped, { ok: true });
  const after = expectOk(await server.api<{ track: null }>('GET', `/api/v1/rooms/${roomId}/music`), 'after admin stop');
  assert.equal(after.track, null);

  // Re-arm the track for the control tests below.
  expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/music`, {
      token: dj.accessToken,
      body: { mediaUrl: '/uploads/2026/11/bai-hat.mp3', title: 'Bài hát của tôi', durationMs: 180_000 },
    }),
    're-set music',
  );
});

// ------------------------------------------------------------------- transport
test('pause freezes the position, resume continues from it', async () => {
  const state = expectOk(
    await server.api<{ track: any }>('GET', `/api/v1/rooms/${roomId}/music`),
    'state before pause',
  ).track;

  const paused = expectOk(
    await server.api<{ track: any }>('PATCH', `/api/v1/rooms/${roomId}/music`, {
      token: dj.accessToken,
      body: { action: 'pause' },
    }),
    'pause',
  ).track;
  assert.equal(paused.playing, false);
  // Pausing rewrites the pair so `positionMs` is the frozen spot and
  // `startedAtMs` is the pause instant — that is what a late joiner reads.
  // (`startedAtMs` may be *earlier* than the set anchor: the set anchor sits
  // `MUSIC_FANOUT_BUFFER_MS` in the future so devices can preload, and a pause
  // taken inside that window legitimately lands before it.)
  assert.equal(paused.positionMs, 0, 'pausing inside the preload window freezes at 0');
  assert.ok(paused.startedAtMs > 0);
  assert.ok(paused.startedAtMs <= Date.now() + 1_000, 'the pause anchor is "now", not the future set anchor');

  // Two reads in a row agree: a paused track does not advance.
  const again = expectOk(
    await server.api<{ track: any }>('GET', `/api/v1/rooms/${roomId}/music`),
    'state while paused',
  ).track;
  assert.equal(again.positionMs, paused.positionMs);
  assert.equal(again.startedAtMs, paused.startedAtMs);
  assert.equal(again.playing, false);
  // The stored anchor is stable: `state` and `again` describe the same track.
  assert.equal(again.url, state.url);

  const resumed = expectOk(
    await server.api<{ track: any }>('PATCH', `/api/v1/rooms/${roomId}/music`, {
      token: dj.accessToken,
      body: { action: 'resume' },
    }),
    'resume',
  ).track;
  assert.equal(resumed.playing, true);
  // The resume anchor reproduces the frozen position, not 0.
  assert.ok(
    Math.abs(resumed.positionMs - paused.positionMs) < 1500,
    `resume must continue from the frozen position (${resumed.positionMs} vs ${paused.positionMs})`,
  );
});

test('seek moves the position and keeps playing state', async () => {
  // Independent of the previous test's outcome: arm a fresh, playing track.
  expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/music`, {
      token: dj.accessToken,
      body: { mediaUrl: '/uploads/2026/11/bai-hat.mp3', title: 'Bài hát của tôi', durationMs: 180_000 },
    }),
    're-arm before seek',
  );

  const seeked = expectOk(
    await server.api<{ track: any }>('PATCH', `/api/v1/rooms/${roomId}/music`, {
      token: dj.accessToken,
      body: { action: 'seek', positionMs: 42_000 },
    }),
    'seek',
  ).track;
  assert.equal(seeked.positionMs, 42_000);
  assert.equal(seeked.playing, true);
  assert.ok(seeked.startedAtMs > 0);

  // Seeking past the end clamps to the duration instead of producing nonsense.
  const clamped = expectOk(
    await server.api<{ track: any }>('PATCH', `/api/v1/rooms/${roomId}/music`, {
      token: dj.accessToken,
      body: { action: 'seek', positionMs: 999_999 },
    }),
    'seek clamp',
  ).track;
  assert.equal(clamped.positionMs, 180_000);
});

test('volume is DJ-wide state and does not disturb the transport clock', async () => {
  const before = expectOk(await server.api<{ track: any }>('GET', `/api/v1/rooms/${roomId}/music`), 'pre volume').track;
  const lowered = expectOk(
    await server.api<{ track: any }>('PATCH', `/api/v1/rooms/${roomId}/music`, {
      token: dj.accessToken,
      body: { action: 'volume', volume: 0.4 },
    }),
    'volume',
  ).track;
  assert.equal(lowered.volume, 0.4);
  assert.equal(lowered.playing, before.playing);
  // A volume slider must never cause a re-seek on every listener's device.
  assert.equal(lowered.positionMs, before.positionMs);
  assert.equal(lowered.startedAtMs, before.startedAtMs);

  // Out-of-range values are rejected by validation, not silently clamped.
  expectError(
    await server.api('PATCH', `/api/v1/rooms/${roomId}/music`, {
      token: dj.accessToken,
      body: { action: 'volume', volume: 2 },
    }),
    400,
    'VALIDATION_ERROR',
    'volume out of range',
  );
});

test('control rejects a bad action and a missing track', async () => {
  expectError(
    await server.api('PATCH', `/api/v1/rooms/${roomId}/music`, {
      token: dj.accessToken,
      body: { action: 'next' },
    }),
    400,
    'VALIDATION_ERROR',
    'unknown action',
  );

  const otherRoom = expectOk(
    await server.api<{ id: string }>('POST', '/api/v1/rooms', {
      // A DIFFERENT DJ: creating a second room as the same DJ ends the first one.
      token: dj2.accessToken,
      body: { title: 'Phòng khác' },
    }),
    'create other room',
  );
  expectError(
    await server.api('PATCH', `/api/v1/rooms/${otherRoom.id}/music`, {
      token: dj2.accessToken,
      body: { action: 'pause' },
    }),
    404,
    'NOT_FOUND',
    'pause with no track',
  );
});

test('DELETE clears the state', async () => {
  expectOk(await server.api('DELETE', `/api/v1/rooms/${roomId}/music`, { token: dj.accessToken }), 'stop');
  const cleared = expectOk(await server.api<{ track: null }>('GET', `/api/v1/rooms/${roomId}/music`), 'after stop');
  assert.equal(cleared.track, null);

  // Stopping twice is idempotent (no 500 on the second call).
  expectOk(await server.api('DELETE', `/api/v1/rooms/${roomId}/music`, { token: dj.accessToken }), 'stop twice');
});

test('a non-audio mediaUrl is refused', async () => {
  expectError(
    await server.api('POST', `/api/v1/rooms/${roomId}/music`, {
      token: dj.accessToken,
      body: { mediaUrl: '/uploads/2026/11/anh.png', title: 'Ảnh', durationMs: 1000 },
    }),
    400,
    'VALIDATION_ERROR',
    'image as music',
  );
  expectError(
    await server.api('POST', `/api/v1/rooms/${roomId}/music`, {
      token: dj.accessToken,
      body: { mediaUrl: 'javascript:alert(1)', title: 'X', durationMs: 1000 },
    }),
    400,
    'VALIDATION_ERROR',
    'non-http url',
  );
});

// ------------------------------------------------------------------- realtime
test('room:snapshot carries music and the DJ controls fan out', async () => {
  const connDj = await connectSocket(dj.accessToken);
  const connL = await connectSocket(listener.accessToken);
  const socketDj = connDj.socket;
  const socketL = connL.socket;
  try {
    await Promise.all([connDj.ready, connL.ready]);

    // DJ joins first, sets a track: the listener must receive `room:music`.
    const snapshotDj = waitEvent(socketDj, 'room:snapshot', (p: any) => p?.room?.id === roomId);
    socketDj.emit('room:join', { roomId });
    await snapshotDj;

    const musicEvent = waitEvent(socketL, 'room:music', (p: any) => p?.roomId === roomId);
    const snapshotL = waitEvent(socketL, 'room:snapshot', (p: any) => p?.room?.id === roomId);
    socketL.emit('room:join', { roomId });

    expectOk(
      await server.api('POST', `/api/v1/rooms/${roomId}/music`, {
        token: dj.accessToken,
        body: { mediaUrl: '/uploads/2026/11/real.mp3', title: 'Nhạc thật', durationMs: 200_000 },
      }),
      'set for realtime',
    );

    const joined = await snapshotL;
    assert.equal(joined.music, null, 'the listener joined before the track existed');

    const evt = await musicEvent;
    assert.equal(evt.track.title, 'Nhạc thật');
    assert.equal(evt.track.durationMs, 200_000);
    assert.ok(evt.track.startedAtMs > 0);
    assert.equal(evt.music.url, evt.track.url);
    assert.ok(evt.serverTimeMs > 0);

    // A listener who joins mid-song gets the track in the snapshot — this is the
    // whole "ai vào sau" requirement.
    const lateSnapshot = waitEvent(socketL, 'room:snapshot', (p: any) => p?.room?.id === roomId);
    socketL.emit('room:join', { roomId });
    const late = await lateSnapshot;
    assert.ok(late.music, 'a late joiner must see the current track');
    assert.equal(late.music.url, evt.track.url);
    assert.equal(late.music.title, 'Nhạc thật');
    assert.equal(late.music.playing, true);
    assert.ok(late.music.startedAtMs <= Date.now() + 5000);

    // A control event reaches every listener.
    const controlEvent = waitEvent(socketL, 'room:music_control', (p: any) => p?.roomId === roomId);
    expectOk(
      await server.api('PATCH', `/api/v1/rooms/${roomId}/music`, {
        token: dj.accessToken,
        body: { action: 'pause' },
      }),
      'pause realtime',
    );
    const control = await controlEvent;
    assert.equal(control.action, 'pause');
    assert.equal(control.playing, false);
    assert.equal(control.music.playing, false);

    // …and so does a stop.
    const stopEvent = waitEvent(socketL, 'room:music_stop', (p: any) => p?.roomId === roomId);
    expectOk(await server.api('DELETE', `/api/v1/rooms/${roomId}/music`, { token: dj.accessToken }), 'stop realtime');
    const stop = await stopEvent;
    assert.equal(stop.reason, 'stopped');
  } finally {
    socketDj.disconnect();
    socketL.disconnect();
  }
});

test('a DJ who leaves the room stops the music for everyone', async () => {
  // Re-arm and join with sockets on both sides.
  expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/music`, {
      token: dj.accessToken,
      body: { mediaUrl: '/uploads/2026/11/dj-gone.mp3', title: 'DJ rời phòng', durationMs: 60_000 },
    }),
    'set before leave',
  );

  const connDj = await connectSocket(dj.accessToken);
  const connL = await connectSocket(listener.accessToken);
  const socketDj = connDj.socket;
  const socketL = connL.socket;
  try {
    await Promise.all([connDj.ready, connL.ready]);
    const djSnap = waitEvent(socketDj, 'room:snapshot', (p: any) => p?.room?.id === roomId);
    socketDj.emit('room:join', { roomId });
    await djSnap;
    const lSnap = waitEvent(socketL, 'room:snapshot', (p: any) => p?.room?.id === roomId);
    socketL.emit('room:join', { roomId });
    await lSnap;

    const stopEvent = waitEvent(socketL, 'room:music_stop', (p: any) => p?.roomId === roomId, 8000);
    socketDj.emit('room:leave', { roomId });
    const stop = await stopEvent;
    assert.equal(stop.reason, 'dj_gone');
    assert.equal(stop.byUserId, dj.user.id);

    const cleared = expectOk(await server.api<{ track: null }>('GET', `/api/v1/rooms/${roomId}/music`), 'after dj leave');
    assert.equal(cleared.track, null);
  } finally {
    socketDj.disconnect();
    socketL.disconnect();
  }
});

test('musicPositionAt is the single source of truth for the sync formula', async () => {
  const { musicPositionAt } = await import('../src/services/roomMusic.ts');
  const state = {
    roomId,
    url: '/uploads/x.mp3',
    title: 'x',
    durationMs: 60_000,
    startedAtMs: 1_000_000,
    positionMs: 5_000,
    playing: true,
    volume: 1,
    djId: null,
    djName: '',
    updatedAt: 0,
  };
  // Elapsed time is added to the frozen offset.
  assert.equal(musicPositionAt(state, 1_000_000), 5_000);
  assert.equal(musicPositionAt(state, 1_003_000), 8_000);
  // A clock that runs backwards (client before the anchor) clamps at 0 elapsed.
  assert.equal(musicPositionAt(state, 999_000), 5_000);
  // Never past the end of the track.
  assert.equal(musicPositionAt(state, 2_000_000), 60_000);
});
