import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import test from 'node:test';
import { io as ioClient, type Socket } from 'socket.io-client';
import { AccessToken, TokenVerifier } from 'livekit-server-sdk';
import { reloadConfig } from '../src/config.ts';
import { clearAllCaches } from '../src/middleware/cacheInvalidation.ts';
import { _setLiveKitRoomClientForTest, type LiveKitClientLike } from '../src/services/livekit.ts';
import { sweepStaleRooms, sweepStaleSeats } from '../src/jobs/roomReaper.ts';
import { startTestServer } from './helpers.ts';

function connectSocket(baseUrl: string, token: string): Promise<Socket> {
  const socket = ioClient(baseUrl, {
    path: '/rt',
    auth: { token },
    transports: ['websocket'],
    reconnection: false,
    forceNew: true,
  });
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('socket connect timeout')), 5_000);
    socket.once('connect', () => {
      clearTimeout(timer);
      resolve(socket);
    });
    socket.once('connect_error', (err) => {
      clearTimeout(timer);
      reject(err);
    });
  });
}

function waitForEvent<T>(socket: Socket, event: string, timeoutMs = 4_000): Promise<T> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error(`Timed out waiting for ${event}`)), timeoutMs);
    socket.once(event, (payload: T) => {
      clearTimeout(timer);
      resolve(payload);
    });
  });
}

const TEST_KEY = 'API_test_key_01';
const TEST_SECRET = 'secret_test_value_minimum_32_characters_ok';
const TEST_URL = 'wss://dnk-test-unit.livekit.cloud';

test('LiveKit disabled when LIVEKIT_* env vars are absent', async (t) => {
  clearAllCaches();
  const srv = await startTestServer({
    env: {
      LIVEKIT_URL: '',
      LIVEKIT_API_KEY: '',
      LIVEKIT_API_SECRET: '',
    },
  });
  t.after(() => srv.close());

  const dj = await srv.devLogin('lk_off_dj@dnkradio.test');
  const created = await srv.api<{ id: string }>('POST', '/api/v1/rooms', {
    token: dj.accessToken,
    body: { title: 'LiveKit Off Room', genre: 'chill' },
  });
  assert.equal(created.status, 200);
  const roomId = created.body.id;

  const cfgOff = await srv.api<{ features?: { livekit?: boolean } }>('GET', '/api/v1/config');
  assert.equal(cfgOff.status, 200);
  assert.equal(cfgOff.body.features?.livekit, false);

  const statusOff = await srv.api<{ livekit?: boolean }>('GET', '/api/v1/rtc/sfu/status');
  assert.equal(statusOff.status, 200);
  assert.equal(statusOff.body.livekit, false);

  const tokOff = await srv.api('POST', '/api/v1/rtc/livekit/token', {
    token: dj.accessToken,
    body: { roomId },
  });
  assert.equal(tokOff.status, 503);
});

test('LiveKit audio-only SFU: config toggle, 15m audio-only JWTs, seat permission sync, and room teardown', async (t) => {
  const permCalls: Array<{ room: string; identity: string; canPublish?: boolean }> = [];
  const deletedRooms: string[] = [];
  const mockClient: LiveKitClientLike = {
    async updateParticipant(room, identity, options) {
      permCalls.push({
        room,
        identity,
        canPublish: options?.permission?.canPublish,
      });
    },
    async deleteRoom(room) {
      deletedRooms.push(room);
    },
  };

  clearAllCaches();
  const srv = await startTestServer({
    env: {
      LIVEKIT_URL: TEST_URL,
      LIVEKIT_API_KEY: TEST_KEY,
      LIVEKIT_API_SECRET: TEST_SECRET,
    },
  });
  reloadConfig();
  _setLiveKitRoomClientForTest(mockClient);
  t.after(async () => {
    _setLiveKitRoomClientForTest(null);
    await srv.close();
  });

  const dj = await srv.devLogin('lk_on_dj@dnkradio.test');
  const guest = await srv.devLogin('lk_on_guest@dnkradio.test');
  const banned = await srv.devLogin('lk_on_banned@dnkradio.test');

  const created = await srv.api<{ id: string }>('POST', '/api/v1/rooms', {
    token: dj.accessToken,
    body: { title: 'LiveKit Test Room', genre: 'chill' },
  });
  assert.equal(created.status, 200);
  const roomId = created.body.id;

  const cfgOn = await srv.api<{ features?: { livekit?: boolean } }>('GET', '/api/v1/config');
  assert.equal(cfgOn.status, 200);
  assert.equal(cfgOn.body.features?.livekit, true);
  assert.ok(!JSON.stringify(cfgOn.body).includes(TEST_KEY));
  assert.ok(!JSON.stringify(cfgOn.body).includes(TEST_SECRET));
  const csp = cfgOn.headers.get('content-security-policy') ?? '';
  assert.ok(csp.includes('https://*.livekit.cloud'), `CSP should allow livekit.cloud, got: ${csp}`);

  const statusOn = await srv.api('GET', '/api/v1/rtc/sfu/status');
  assert.equal(statusOn.status, 200);
  assert.deepEqual(statusOn.body, {
    enabled: true,
    livekit: true,
    provider: 'livekit-cloud-audio',
  });

  const verifier = new TokenVerifier(TEST_KEY, TEST_SECRET);

  // Host gets audio-only microphone publisher grant
  const djTok = await srv.api<{ url: string; token: string; canPublish: boolean; expiresInSec: number }>(
    'POST',
    '/api/v1/rtc/livekit/token',
    { token: dj.accessToken, body: { roomId } },
  );
  assert.equal(djTok.status, 200);
  assert.equal(djTok.body.url, TEST_URL);
  assert.equal(djTok.body.canPublish, true);
  assert.equal(djTok.body.expiresInSec, 900);
  assert.ok(!JSON.stringify(djTok.body).includes(TEST_SECRET));
  const djClaims = await verifier.verify(djTok.body.token);
  assert.equal(djClaims.sub, dj.user.id);
  assert.equal(djClaims.video?.room, roomId);
  assert.equal(djClaims.video?.roomJoin, true);
  assert.equal(djClaims.video?.canPublish, true);
  assert.equal(djClaims.video?.canSubscribe, true);
  assert.equal(djClaims.video?.canPublishData, false);
  assert.deepEqual(djClaims.video?.canPublishSources, ['microphone']);

  // Listener starts listen-only
  const guestTokBefore = await srv.api<{ token: string; canPublish: boolean }>(
    'POST',
    '/api/v1/rtc/livekit/token',
    { token: guest.accessToken, body: { roomId } },
  );
  assert.equal(guestTokBefore.status, 200);
  assert.equal(guestTokBefore.body.canPublish, false);
  const guestClaimsBefore = await verifier.verify(guestTokBefore.body.token);
  assert.equal(guestClaimsBefore.video?.canPublish, false);
  assert.equal(guestClaimsBefore.video?.canPublishData, false);
  assert.deepEqual(guestClaimsBefore.video?.canPublishSources, []);

  // Seated guest gets mic publish permission synced & token upgrades
  const reqSeat = await srv.api('POST', `/api/v1/rooms/${roomId}/seats/0/request`, {
    token: guest.accessToken,
    body: {},
  });
  assert.equal(reqSeat.status, 200);
  const accSeat = await srv.api('POST', `/api/v1/rooms/${roomId}/seats/0/accept`, {
    token: dj.accessToken,
    body: { userId: guest.user.id },
  });
  assert.equal(accSeat.status, 200);
  assert.ok(
    permCalls.some((c) => c.room === roomId && c.identity === guest.user.id && c.canPublish === true),
    'acceptSeat should grant LiveKit mic publish permission',
  );

  const guestTokSeated = await srv.api<{ canPublish?: boolean }>('POST', '/api/v1/rtc/livekit/token', {
    token: guest.accessToken,
    body: { roomId },
  });
  assert.equal(guestTokSeated.body.canPublish, true);

  // Leaving seat revokes publish permission
  const leaveSeatRes = await srv.api('POST', `/api/v1/rooms/${roomId}/seats/0/leave`, {
    token: guest.accessToken,
    body: {},
  });
  assert.equal(leaveSeatRes.status, 200);
  assert.ok(
    permCalls.some((c) => c.room === roomId && c.identity === guest.user.id && c.canPublish === false),
    'leaveSeat should revoke LiveKit publish permission',
  );

  // Banned user is denied
  const banRes = await srv.api('POST', `/api/v1/rooms/${roomId}/kick`, {
    token: dj.accessToken,
    body: { userId: banned.user.id, ban: true },
  });
  assert.equal(banRes.status, 200);
  const bannedTok = await srv.api('POST', '/api/v1/rtc/livekit/token', {
    token: banned.accessToken,
    body: { roomId },
  });
  assert.equal(bannedTok.status, 403);

  // Ending room deletes LiveKit room & rejects new tokens
  const endRes = await srv.api('POST', `/api/v1/rooms/${roomId}/end`, {
    token: dj.accessToken,
    body: {},
  });
  assert.equal(endRes.status, 200);
  assert.ok(deletedRooms.includes(roomId), 'ending room should tear down LiveKit SFU room');

  const endedTok = await srv.api('POST', '/api/v1/rtc/livekit/token', {
    token: dj.accessToken,
    body: { roomId },
  });
  assert.equal(endedTok.status, 410);

  // 9) LiveKit webhook rejects missing/invalid signature with 401 and accepts valid signed payload
  const whPayload = JSON.stringify({ event: 'room_finished', room: { name: roomId } });
  const badWh = await srv.fetchRaw('/api/v1/rtc/livekit/webhook', {
    method: 'POST',
    headers: { 'content-type': 'application/webhook+json', authorization: 'Bearer invalid.jwt.sig' },
    body: whPayload,
  });
  assert.equal(badWh.status, 401);

  const whSha = createHash('sha256').update(whPayload).digest('base64');
  const whTok = new AccessToken(TEST_KEY, TEST_SECRET, { ttl: '5m' });
  whTok.sha256 = whSha;
  const signedJwt = await whTok.toJwt();
  const goodWh = await srv.fetchRaw('/api/v1/rtc/livekit/webhook', {
    method: 'POST',
    headers: { 'content-type': 'application/webhook+json', authorization: signedJwt },
    body: whPayload,
  });
  assert.equal(goodWh.status, 200);
  const goodBody = (await goodWh.json()) as { ok?: boolean };
  assert.equal(goodBody.ok, true);
});

test('LiveKit signaling syncs host-mute, unseated managers, kick/leave eviction, Twirp 404 resilience, webhook reconcile & reaper teardown', async (t) => {
  const permCalls: Array<{ room: string; identity: string; canPublish?: boolean }> = [];
  const removedParticipants: Array<{ room: string; identity: string }> = [];
  const deletedRooms: string[] = [];
  let simulateNotFound = false;

  const makeTwirp404 = (msg: string) =>
    Object.assign(new Error(msg), { status: 404, code: 'not_found' });

  const mockClient: LiveKitClientLike = {
    async updateParticipant(room, identity, options) {
      if (simulateNotFound) throw makeTwirp404('participant does not exist');
      permCalls.push({
        room,
        identity,
        canPublish: options?.permission?.canPublish,
      });
    },
    async removeParticipant(room, identity) {
      if (simulateNotFound) throw makeTwirp404('participant does not exist');
      removedParticipants.push({ room, identity });
    },
    async deleteRoom(room) {
      if (simulateNotFound) throw makeTwirp404('room does not exist');
      deletedRooms.push(room);
    },
  };

  clearAllCaches();
  const srv = await startTestServer({
    env: {
      LIVEKIT_URL: TEST_URL,
      LIVEKIT_API_KEY: TEST_KEY,
      LIVEKIT_API_SECRET: TEST_SECRET,
    },
  });
  reloadConfig();
  _setLiveKitRoomClientForTest(mockClient);
  t.after(async () => {
    _setLiveKitRoomClientForTest(null);
    await srv.close();
  });

  const dj = await srv.devLogin('lk_sync_dj@dnkradio.test');
  const mgr = await srv.devLogin('lk_sync_mgr@dnkradio.test');
  const guest = await srv.devLogin('lk_sync_guest@dnkradio.test');
  const leaver = await srv.devLogin('lk_sync_leaver@dnkradio.test');

  const created = await srv.api<{ id: string }>('POST', '/api/v1/rooms', {
    token: dj.accessToken,
    body: { title: 'LiveKit Sync Room', genre: 'chill' },
  });
  assert.equal(created.status, 200);
  const roomId = created.body.id;

  // 1) Unseated room manager must get canPublish=false (only DJ or occupied unmuted seats publish)
  const addMgr = await srv.api('POST', `/api/v1/rooms/${roomId}/managers/${mgr.user.id}`, {
    token: dj.accessToken,
  });
  assert.equal(addMgr.status, 200);
  const mgrTok = await srv.api<{ canPublish: boolean }>('POST', '/api/v1/rtc/livekit/token', {
    token: mgr.accessToken,
    body: { roomId },
  });
  assert.equal(mgrTok.status, 200);
  assert.equal(mgrTok.body.canPublish, false, 'unseated room manager must not get canPublish=true');

  // 2) Twirp 404/not_found ('participant does not exist') while seating must NOT throw or fail seat acceptance
  simulateNotFound = true;
  assert.equal(
    (await srv.api('POST', `/api/v1/rooms/${roomId}/seats/0/request`, { token: guest.accessToken, body: {} })).status,
    200,
  );
  assert.equal(
    (
      await srv.api('POST', `/api/v1/rooms/${roomId}/seats/0/accept`, {
        token: dj.accessToken,
        body: { userId: guest.user.id },
      })
    ).status,
    200,
  );
  simulateNotFound = false;

  // 3) Webhook participant_joined reconciles a stale listener token (canPublish:false) up to true when DB says seated!
  const whJoinBody = JSON.stringify({
    event: 'participant_joined',
    room: { name: roomId },
    participant: { identity: guest.user.id, permission: { canPublish: false } },
  });
  const whJoinTok = new AccessToken(TEST_KEY, TEST_SECRET, { ttl: '5m' });
  whJoinTok.sha256 = createHash('sha256').update(whJoinBody).digest('base64');
  const whJoinRes = await srv.fetchRaw('/api/v1/rtc/livekit/webhook', {
    method: 'POST',
    headers: { 'content-type': 'application/webhook+json', authorization: await whJoinTok.toJwt() },
    body: whJoinBody,
  });
  assert.equal(whJoinRes.status, 200);
  await new Promise((r) => setTimeout(r, 20));
  assert.ok(
    permCalls.some((c) => c.room === roomId && c.identity === guest.user.id && c.canPublish === true),
    'participant_joined webhook must reconcile stale canPublish:false up to true for seated guest',
  );

  // 4) Host mute revokes LiveKit canPublish & token minting, host unmute restores both
  permCalls.length = 0;
  const hostMuteRes = await srv.api('POST', `/api/v1/rooms/${roomId}/seats/0/host-mute`, {
    token: dj.accessToken,
    body: { muted: true },
  });
  assert.equal(hostMuteRes.status, 200);
  assert.ok(
    permCalls.some((c) => c.room === roomId && c.identity === guest.user.id && c.canPublish === false),
    'host-mute must revoke LiveKit canPublish=false',
  );
  const mutedTok = await srv.api<{ canPublish: boolean }>('POST', '/api/v1/rtc/livekit/token', {
    token: guest.accessToken,
    body: { roomId },
  });
  assert.equal(mutedTok.body.canPublish, false, 'host-muted guest token must have canPublish=false');

  permCalls.length = 0;
  const hostUnmuteRes = await srv.api('POST', `/api/v1/rooms/${roomId}/seats/0/host-mute`, {
    token: dj.accessToken,
    body: { muted: false },
  });
  assert.equal(hostUnmuteRes.status, 200);
  assert.ok(
    permCalls.some((c) => c.room === roomId && c.identity === guest.user.id && c.canPublish === true),
    'host-unmute must restore LiveKit canPublish=true',
  );

  // 5) Kick immediately evicts participant from LiveKit SFU
  removedParticipants.length = 0;
  const kickRes = await srv.api('POST', `/api/v1/rooms/${roomId}/kick`, {
    token: dj.accessToken,
    body: { userId: guest.user.id, ban: true },
  });
  assert.equal(kickRes.status, 200);
  assert.ok(
    removedParticipants.some((p) => p.room === roomId && p.identity === guest.user.id),
    'kickFromRoom must evict participant from LiveKit SFU',
  );

  // 6) Seated user calling leaveRoom is evicted from LiveKit SFU
  assert.equal(
    (await srv.api('POST', `/api/v1/rooms/${roomId}/seats/1/request`, { token: leaver.accessToken, body: {} })).status,
    200,
  );
  assert.equal(
    (
      await srv.api('POST', `/api/v1/rooms/${roomId}/seats/1/accept`, {
        token: dj.accessToken,
        body: { userId: leaver.user.id },
      })
    ).status,
    200,
  );
  removedParticipants.length = 0;
  assert.equal(
    (await srv.api('POST', `/api/v1/rooms/${roomId}/leave`, { token: leaver.accessToken, body: {} })).status,
    200,
  );
  assert.ok(
    removedParticipants.some((p) => p.room === roomId && p.identity === leaver.user.id),
    'leaveRoom must evict seated user from LiveKit SFU',
  );

  // 7) Stale seat reaper revokes LiveKit canPublish & stale room reaper deletes LiveKit room
  const staleSpeaker = await srv.devLogin('lk_sync_stale@dnkradio.test');
  assert.equal(
    (await srv.api('POST', `/api/v1/rooms/${roomId}/seats/2/request`, { token: staleSpeaker.accessToken, body: {} }))
      .status,
    200,
  );
  assert.equal(
    (
      await srv.api('POST', `/api/v1/rooms/${roomId}/seats/2/accept`, {
        token: dj.accessToken,
        body: { userId: staleSpeaker.user.id },
      })
    ).status,
    200,
  );
  await srv.runtime.db.run('UPDATE seats SET last_heartbeat_at = ? WHERE room_id = ? AND seat_index = 2', [
    Date.now() - 120_000,
    roomId,
  ]);
  permCalls.length = 0;
  const freed = await sweepStaleSeats(srv.runtime.db, 45_000);
  assert.equal(freed, 1);
  assert.ok(
    permCalls.some((c) => c.room === roomId && c.identity === staleSpeaker.user.id && c.canPublish === false),
    'sweepStaleSeats must revoke LiveKit canPublish=false',
  );

  await srv.runtime.db.run('UPDATE rooms SET dj_heartbeat_at = ? WHERE id = ?', [Date.now() - 300_000, roomId]);
  deletedRooms.length = 0;
  const reaped = await sweepStaleRooms(srv.runtime.db);
  assert.equal(reaped.length, 1);
  assert.ok(deletedRooms.includes(roomId), 'sweepStaleRooms must delete LiveKit room');
});

test('LiveKit supports 9+ simultaneous fullband speakers, syncs permission BEFORE seat:update, and guards late rejections', async (t) => {
  clearAllCaches();
  const eventsOrder: string[] = [];
  let delayThenReject = false;

  const mockClient: LiveKitClientLike = {
    async updateParticipant(_room, identity, options) {
      if (delayThenReject) {
        await new Promise((r) => setTimeout(r, 1_650));
        throw new Error('late network drop after 1.5s timeout');
      }
      await new Promise((r) => setTimeout(r, 30));
      eventsOrder.push(`lk:update:${identity}:${Boolean(options?.permission?.canPublish)}`);
      return {};
    },
    async deleteRoom() {
      return {};
    },
  };
  _setLiveKitRoomClientForTest(mockClient);
  t.after(() => _setLiveKitRoomClientForTest(null));

  const srv = await startTestServer({
    env: {
      LIVEKIT_URL: TEST_URL,
      LIVEKIT_API_KEY: TEST_KEY,
      LIVEKIT_API_SECRET: TEST_SECRET,
      DECREE147_ENFORCE: 'false',
    },
  });
  t.after(() => srv.close());

  const dj = await srv.devLogin('lk_9speakers_dj@dnkradio.test');
  const created = await srv.api<{ id: string }>('POST', '/api/v1/rooms', {
    token: dj.accessToken,
    body: { title: 'Studio 9 Speakers', guestSeatCount: 8 },
  });
  assert.equal(created.status, 200);
  const roomId = created.body.id;

  const djSocket = await connectSocket(srv.baseUrl, dj.accessToken);
  try {
    const snapshotReady = waitForEvent(djSocket, 'room:snapshot', 5_000);
    djSocket.emit('room:join', { roomId });
    await snapshotReady;

    djSocket.on('seat:update', (payload: { reason?: string; actorId?: string }) => {
      if (payload?.reason === 'accept' && payload.actorId) {
        eventsOrder.push(`socket:seat:update:${payload.actorId}`);
      }
    });

    const verifier = new TokenVerifier(TEST_KEY, TEST_SECRET);
    const speakers = [];
    for (let i = 0; i < 8; i++) {
      const speaker = await srv.devLogin(`lk_speaker_${i}@dnkradio.test`);
      speakers.push(speaker);
      assert.equal((await srv.api('POST', `/api/v1/rooms/${roomId}/join`, { token: speaker.accessToken, body: {} })).status, 200);
      assert.equal(
        (await srv.api('POST', `/api/v1/rooms/${roomId}/seats/${i}/request`, { token: speaker.accessToken, body: {} })).status,
        200,
      );
      const updatePromise = waitForEvent<{ reason?: string; actorId?: string }>(djSocket, 'seat:update', 3_000);
      const acceptRes = await srv.api('POST', `/api/v1/rooms/${roomId}/seats/${i}/accept`, {
        token: dj.accessToken,
        body: { userId: speaker.user.id },
      });
      assert.equal(acceptRes.status, 200);
      await updatePromise;

      const lkIdx = eventsOrder.indexOf(`lk:update:${speaker.user.id}:true`);
      const sockIdx = eventsOrder.indexOf(`socket:seat:update:${speaker.user.id}`);
      assert.ok(lkIdx >= 0 && sockIdx > lkIdx, `LiveKit permission must finish BEFORE seat:update (lk=${lkIdx}, sock=${sockIdx})`);
    }

    // Verify DJ + all 8 seated guests (9 total speakers) receive full microphone publish grants
    for (const user of [dj, ...speakers]) {
      const tokRes = await srv.api<{ token: string; canPublish: boolean }>('POST', '/api/v1/rtc/livekit/token', {
        token: user.accessToken,
        body: { roomId },
      });
      assert.equal(tokRes.status, 200);
      assert.equal(tokRes.body.canPublish, true);
      const claims = await verifier.verify(tokRes.body.token);
      assert.equal(claims.video?.canPublish, true);
      assert.equal(claims.video?.canSubscribe, true);
      assert.equal(claims.video?.canPublishData, false);
      assert.deepEqual(claims.video?.canPublishSources, ['microphone']);
    }

    // Listener #10 stays subscribe-only
    const listener = await srv.devLogin('lk_listener_10@dnkradio.test');
    assert.equal((await srv.api('POST', `/api/v1/rooms/${roomId}/join`, { token: listener.accessToken, body: {} })).status, 200);
    const listenerTok = await srv.api<{ token: string; canPublish: boolean }>('POST', '/api/v1/rtc/livekit/token', {
      token: listener.accessToken,
      body: { roomId },
    });
    assert.equal(listenerTok.status, 200);
    assert.equal(listenerTok.body.canPublish, false);

    // Late rejection after 1.5s sync timeout must never throw unhandledRejection or block leaveSeat
    delayThenReject = true;
    const leaveRes = await srv.api('POST', `/api/v1/rooms/${roomId}/seats/0/leave`, {
      token: speakers[0].accessToken,
      body: {},
    });
    assert.equal(leaveRes.status, 200);
    await new Promise((r) => setTimeout(r, 250));
  } finally {
    djSocket.disconnect();
  }
});
