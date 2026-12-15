import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import test from 'node:test';
import { AccessToken, TokenVerifier } from 'livekit-server-sdk';
import { reloadConfig } from '../src/config.ts';
import { clearAllCaches } from '../src/middleware/cacheInvalidation.ts';
import { _setLiveKitRoomClientForTest, type LiveKitClientLike } from '../src/services/livekit.ts';
import { startTestServer } from './helpers.ts';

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
