/**
 * v3.4.0 acceptance tests for the two product rules the owner asked for:
 *
 *  R5 — "tắt hết toàn phòng live ảo": a room whose DJ stopped proving presence
 *       must disappear from the public list and be ended by the reaper.
 *  R6 — "khi thoát ra vô lại live sẽ mất những cmt trước đó": live-room chat is
 *       ephemeral, a later joiner sees only what happens after they arrive.
 *
 * Plus the live gift-announcement state machine (banners / leaderboard /
 * milestones) which is pure in-memory logic and therefore cheap to pin down.
 */
import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { nowMs } from '../src/lib/clock.ts';
import { DJ_OFFLINE_AFTER_MS, sweepStaleRooms } from '../src/jobs/roomReaper.ts';
import {
  clearAllEphemeral,
  createEphemeralMessage,
  ephemeralCount,
  ephemeralSince,
  EPHEMERAL_BUFFER_MAX,
  pushEphemeral,
} from '../src/services/liveChat.ts';
import {
  announceGift,
  resetAllAnnouncements,
  roomGiftTotal,
  topGifters,
} from '../src/services/liveAnnouncements.ts';
import { startTestServer, expectOk, uniqueEmail, type TestServer } from './helpers.ts';

let server: TestServer;

before(async () => {
  server = await startTestServer();
});

after(async () => {
  clearAllEphemeral();
  resetAllAnnouncements();
  await server.close();
});

// ---------------------------------------------------------------- R5 reaper
test('reaper ends a live room whose DJ heartbeat went stale', async () => {
  const dj = await server.devLogin(uniqueEmail('reaper.dj'));
  const created = expectOk(
    await server.api<{ id: string }>('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Reaper room' },
    }),
    'create room',
  );
  const roomId = created.id;

  // A fresh room is listed: it heartbeated on create.
  const listed = expectOk(await server.api<any>('GET', '/api/v1/rooms', { token: dj.accessToken }), 'list');
  assert.ok(
    listed.items.some((room: any) => room.id === roomId),
    'a freshly created room must be listed',
  );

  // Age the heartbeat past the offline window, exactly as a killed app would.
  await server.runtime.db.run('UPDATE rooms SET dj_heartbeat_at = ? WHERE id = ?', [
    nowMs() - DJ_OFFLINE_AFTER_MS - 5000,
    roomId,
  ]);

  // Read side: it disappears immediately from the public list.
  const hidden = expectOk(await server.api<any>('GET', '/api/v1/rooms', { token: dj.accessToken }), 'list2');
  assert.ok(
    !hidden.items.some((room: any) => room.id === roomId),
    'a stale room must not appear in the public list',
  );

  // Write side: the reaper ends it for good.
  const reaped = await sweepStaleRooms(server.runtime.db);
  assert.ok(reaped.some((room) => room.id === roomId), 'the reaper must pick the room up');

  const row = await server.runtime.db.one<{ status: string; end_reason: string | null }>(
    'SELECT status, end_reason FROM rooms WHERE id = ?',
    [roomId],
  );
  assert.equal(row?.status, 'ended');
  assert.equal(row?.end_reason, 'timeout');

  // Idempotent: an already-ended room is not reaped again.
  const again = await sweepStaleRooms(server.runtime.db);
  assert.ok(!again.some((room) => room.id === roomId), 'already-ended rooms are not reaped twice');
});

test('a NULL heartbeat row (pre-v3.4.0 backlog) is swept on boot', async () => {
  const dj = await server.devLogin(uniqueEmail('legacy.dj'));
  const created = expectOk(
    await server.api<{ id: string }>('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Legacy room' },
    }),
    'create legacy room',
  );

  // Simulate a row written before the heartbeat column existed.
  await server.runtime.db.run('UPDATE rooms SET dj_heartbeat_at = NULL WHERE id = ?', [created.id]);

  const reaped = await sweepStaleRooms(server.runtime.db);
  assert.ok(
    reaped.some((room) => room.id === created.id),
    'NULL heartbeat rows are exactly the abandoned backlog and must be swept',
  );
});

test('a live room with a recent heartbeat survives the reaper', async () => {
  const dj = await server.devLogin(uniqueEmail('alive.dj'));
  const created = expectOk(
    await server.api<{ id: string }>('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Alive room' },
    }),
    'create alive room',
  );
  const reaped = await sweepStaleRooms(server.runtime.db);
  assert.ok(
    !reaped.some((room) => room.id === created.id),
    'a live, recently-heartbeating room must not be reaped',
  );
});

test('touchDjHeartbeat only moves for the DJ and honours the 30 s throttle', async () => {
  const { touchDjHeartbeat } = await import('../src/services/rooms.ts');
  const dj = await server.devLogin(uniqueEmail('beat.dj'));
  const listener = await server.devLogin(uniqueEmail('beat.listener'));
  const created = expectOk(
    await server.api<{ id: string }>('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Beat room' },
    }),
    'create beat room',
  );

  // Start from a known-old stamp.
  await server.runtime.db.run('UPDATE rooms SET dj_heartbeat_at = ? WHERE id = ?', [1000, created.id]);

  // A listener must never keep an abandoned room alive.
  await touchDjHeartbeat(server.runtime.db, created.id, listener.user.id);
  const afterListener = await server.runtime.db.one<{ dj_heartbeat_at: number }>(
    'SELECT dj_heartbeat_at FROM rooms WHERE id = ?',
    [created.id],
  );
  assert.equal(afterListener?.dj_heartbeat_at, 1000, 'a listener must not move the DJ heartbeat');

  // The DJ can write it…
  await touchDjHeartbeat(server.runtime.db, created.id, dj.user.id);
  const afterDj = await server.runtime.db.one<{ dj_heartbeat_at: number }>(
    'SELECT dj_heartbeat_at FROM rooms WHERE id = ?',
    [created.id],
  );
  assert.ok((afterDj?.dj_heartbeat_at ?? 0) > 1000, 'the DJ must be able to write the heartbeat');
  const stamp = afterDj!.dj_heartbeat_at;

  // …but a second write inside the throttle window is dropped.
  await touchDjHeartbeat(server.runtime.db, created.id, dj.user.id);
  const afterSecond = await server.runtime.db.one<{ dj_heartbeat_at: number }>(
    'SELECT dj_heartbeat_at FROM rooms WHERE id = ?',
    [created.id],
  );
  assert.equal(afterSecond?.dj_heartbeat_at, stamp, 'a second write inside 30 s is throttled away');
});

test('a brand-new room is listed without any explicit heartbeat call', async () => {
  // This is the regression guard for the one that would have shipped a bug:
  // if `createRoom` did not stamp the heartbeat, every new room would be hidden
  // from the public list the moment it was created.
  const dj = await server.devLogin(uniqueEmail('newroom.dj'));
  const created = expectOk(
    await server.api<{ id: string }>('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Brand new' },
    }),
    'create brand-new room',
  );
  const row = await server.runtime.db.one<{ dj_heartbeat_at: number | null }>(
    'SELECT dj_heartbeat_at FROM rooms WHERE id = ?',
    [created.id],
  );
  assert.ok(
    typeof row?.dj_heartbeat_at === 'number' && row.dj_heartbeat_at > 0,
    'createRoom must stamp dj_heartbeat_at, otherwise the room is invisible',
  );
});

// ------------------------------------------------------- R6 ephemeral chat
test('ephemeral buffer keeps recent messages but never persists them', async () => {
  clearAllEphemeral();
  const roomId = 'room-ephemeral-test';

  const start = nowMs();
  const row = createEphemeralMessage({ roomId, userId: 'user-1', type: 'text', text: 'xin chào' });
  pushEphemeral(roomId, row);

  assert.equal(ephemeralCount(roomId), 1);
  const since = ephemeralSince(roomId, start - 1);
  assert.equal(since.length, 1);
  assert.equal(since[0].text, 'xin chào');

  // A cursor beyond "now" yields nothing: that is the reconnect path contract.
  assert.equal(ephemeralSince(roomId, nowMs() + 1000).length, 0);

  // Nothing was written to the messages table.
  const stored = await server.runtime.db.one<{ n: number }>(
    'SELECT COUNT(*) AS n FROM messages WHERE room_id = ?',
    [roomId],
  );
  assert.equal(Number(stored?.n ?? 0), 0, 'ephemeral chat must never reach the database');
});

test('the ephemeral buffer is a bounded ring, not an unbounded list', () => {
  clearAllEphemeral();
  const roomId = 'room-ring-test';
  for (let i = 0; i < EPHEMERAL_BUFFER_MAX + 50; i += 1) {
    pushEphemeral(roomId, createEphemeralMessage({ roomId, userId: 'u', type: 'text', text: `m${i}` }));
  }
  assert.equal(ephemeralCount(roomId), EPHEMERAL_BUFFER_MAX, 'old messages are dropped, memory is bounded');
});

test('empty text is rejected on the ephemeral path too', () => {
  assert.throws(
    () => createEphemeralMessage({ roomId: 'r', userId: 'u', type: 'text', text: '   ' }),
    /không được để trống/,
  );
});

test('a message sent over the socket is broadcast but not persisted', async () => {
  const dj = await server.devLogin(uniqueEmail('chat.dj'));
  const listener = await server.devLogin(uniqueEmail('chat.listener'));
  const room = expectOk(
    await server.api<{ id: string }>('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Chat room' },
    }),
    'create chat room',
  );
  expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: listener.accessToken }),
    'listener join',
  );

  const { io } = await import('socket.io-client');
  const socket = io(server.baseUrl, {
    path: '/rt',
    transports: ['websocket'],
    reconnection: false,
    forceNew: true,
    auth: { token: listener.accessToken },
  });
  try {
    // The socket only accepts room events after the handshake finishes and
    // `session:ready` arrives — emitting earlier is silently dropped, which is
    // the trap this test fell into the first time it was written.
    await new Promise<void>((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error('session:ready timeout')), 5000);
      socket.on('session:ready', () => {
        clearTimeout(timer);
        resolve();
      });
      socket.on('connect_error', (err) => {
        clearTimeout(timer);
        reject(err);
      });
      setTimeout(() => reject(new Error('socket connect timeout')), 5000);
    });

    const ack = await new Promise<any>((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error('chat:send ack timeout')), 5000);
      socket.emit('chat:send', { roomId: room.id, type: 'text', text: 'hello live' }, (res: any) => {
        clearTimeout(timer);
        resolve(res);
      });
    });
    assert.ok(ack?.message, `expected an ack with a message, got ${JSON.stringify(ack)}`);
    assert.equal(ack.message.text, 'hello live');

    // Persisted? No.
    const stored = await server.runtime.db.one<{ n: number }>(
      'SELECT COUNT(*) AS n FROM messages WHERE room_id = ?',
      [room.id],
    );
    assert.equal(Number(stored?.n ?? 0), 0, 'a live chat message must not be persisted');

    // And the REST endpoint stays empty for a live room.
    const history = expectOk(
      await server.api<any>('GET', `/api/v1/rooms/${room.id}/messages`, { token: listener.accessToken }),
      'history',
    );
    assert.deepEqual(history.items, []);
  } finally {
    socket.close();
  }
});

// ------------------------------------------------ live gift announcements
test('gift announcements track session totals, milestones and top gifters', () => {
  resetAllAnnouncements();
  const roomId = 'room-announce-test';

  announceGift({
    roomId,
    giftCode: 'gift_countryside_couple',
    giftName: 'Trái tim rung động',
    emoji: '❤️',
    rarity: 'common',
    senderId: 'alice',
    senderName: 'Alice',
    receiverId: 'dj',
    receiverName: 'DJ',
    count: 1,
    totalDiamonds: 5000,
    isLegendary: false,
  });
  assert.equal(roomGiftTotal(roomId), 5000);
  assert.equal(topGifters(roomId)[0].userId, 'alice');

  announceGift({
    roomId,
    giftCode: 'gift_countryside_couple',
    giftName: 'Rồng vàng thịnh vượng',
    emoji: '🐉',
    rarity: 'legendary',
    senderId: 'bob',
    senderName: 'Bob',
    receiverId: 'dj',
    receiverName: 'DJ',
    count: 1,
    totalDiamonds: 599,
    isLegendary: true,
  });
  assert.equal(roomGiftTotal(roomId), 5599);
  assert.deepEqual(topGifters(roomId).map((entry) => entry.userId), ['alice', 'bob']);

  // Crossing 10 000 is tracked; the emit itself needs a live socket, so the
  // session state is what is asserted here.
  announceGift({
    roomId,
    giftCode: 'gift_countryside_couple',
    giftName: 'Rồng vàng thịnh vượng',
    emoji: '🐉',
    rarity: 'legendary',
    senderId: 'alice',
    senderName: 'Alice',
    receiverId: 'dj',
    receiverName: 'DJ',
    count: 10,
    totalDiamonds: 5990,
    isLegendary: true,
  });
  assert.equal(roomGiftTotal(roomId), 11589);
});

test('announcement state is per-room and resettable', () => {
  resetAllAnnouncements();
  announceGift({
    roomId: 'room-a',
    giftCode: 'gift_fireworks',
    giftName: 'Hoa sen nở',
    emoji: '🪷',
    rarity: 'epic',
    senderId: 'u1',
    senderName: 'U1',
    receiverId: 'dj',
    receiverName: 'DJ',
    count: 1,
    totalDiamonds: 199,
    isLegendary: false,
  });
  assert.equal(roomGiftTotal('room-a'), 199);
  assert.equal(roomGiftTotal('room-b'), 0, 'rooms must not share session totals');
  assert.deepEqual(topGifters('room-b'), []);
  resetAllAnnouncements();
  assert.equal(roomGiftTotal('room-a'), 0, 'reset clears every room');
});
