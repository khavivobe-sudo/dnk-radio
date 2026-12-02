/** Rooms / live / seats / presence integration tests. */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { expectError, expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;
let dj: Session;
let l1: Session;
let l2: Session;
let l3: Session;
let roomA: any;
let roomB: any;
let roomGhost: any;
let roomFull: any;
let roomEnd: any;

before(async () => {
  server = await startTestServer();
  dj = await server.devLogin(uniqueEmail('rooms.dj'), { displayName: 'DJ Test' });
  l1 = await server.devLogin(uniqueEmail('rooms.l1'));
  l2 = await server.devLogin(uniqueEmail('rooms.l2'));
  l3 = await server.devLogin(uniqueEmail('rooms.l3'));
});

after(async () => {
  await server.close();
});

test('create room auto-creates exactly 3 empty seats', async () => {
  const res = await server.api('POST', '/api/v1/rooms', {
    token: dj.accessToken,
    body: { title: 'Đêm nhạc Hằng Nga', topic: 'Nhạc cổ phong', tags: ['nhaccodien'] },
  });
  roomA = expectOk(res, 'create roomA');
  assert.equal(roomA.status, 'live');
  assert.equal(roomA.title, 'Đêm nhạc Hằng Nga');
  assert.equal(roomA.topic, 'Nhạc cổ phong');
  assert.equal(roomA.dj.id, dj.user.id);
  assert.equal(roomA.listenerCount, 0);
  assert.equal(roomA.likeTotal, 0);
  assert.equal(roomA.giftDiamondTotal, 0);
  assert.equal(roomA.score, 0);
  assert.equal(roomA.maxListeners, 100);
  assert.equal(roomA.seats.length, 3);
  assert.deepEqual(
    roomA.seats.map((seat: any) => seat.index),
    [0, 1, 2],
  );
  assert.ok(roomA.seats.every((seat: any) => seat.state === 'empty' && seat.user === null));
  assert.ok(typeof roomA.startedAt === 'string' && roomA.startedAt.endsWith('Z'));
  assert.deepEqual(roomA.tags, ['nhaccodien']);
});

test('live room appears in the public room list', async () => {
  const list = expectOk(await server.api('GET', '/api/v1/rooms?limit=20'), 'rooms list');
  assert.ok(Array.isArray(list.items));
  assert.ok(list.items.some((room: any) => room.id === roomA.id));
  const filtered = expectOk(await server.api('GET', '/api/v1/rooms?q=hằng'), 'rooms search');
  assert.ok(filtered.items.some((room: any) => room.id === roomA.id));
});

test('creating a second live room ends the previous one (one live room per DJ)', async () => {
  roomB = expectOk(
    await server.api('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Acoustic Sài Gòn', topic: 'Acoustic', maxListeners: 50 },
    }),
    'create roomB',
  );
  assert.notEqual(roomB.id, roomA.id);
  const old = expectOk(await server.api('GET', `/api/v1/rooms/${roomA.id}`, { token: dj.accessToken }), 'old room');
  assert.equal(old.status, 'ended');
  assert.ok(typeof old.endedAt === 'string');
  const list = expectOk(await server.api('GET', '/api/v1/rooms'), 'rooms list after replace');
  assert.ok(!list.items.some((room: any) => room.id === roomA.id));
});

test('join returns snapshot, join message, server time and live edge', async () => {
  const join = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomB.id}/join`, { token: l1.accessToken }),
    'join room',
  );
  assert.equal(join.room.id, roomB.id);
  assert.equal(join.room.listenerCount, 1);
  assert.equal(typeof join.serverTimeMs, 'number');
  assert.ok(join.liveEdge.startedAtMs > 0);
  assert.ok(Array.isArray(join.messages));
  const joinMessage = join.messages.find((message: any) => message.type === 'join');
  assert.ok(joinMessage, 'join announcement missing');
  assert.equal(joinMessage.user.id, l1.user.id);
});

test('viewer list excludes the DJ and shows the listener', async () => {
  const viewers = expectOk(
    await server.api('GET', `/api/v1/rooms/${roomB.id}/viewers`, { token: l2.accessToken }),
    'viewers',
  );
  assert.equal(viewers.count, 1);
  assert.equal(viewers.items.length, 1);
  assert.equal(viewers.items[0].id, l1.user.id);
  assert.ok(!viewers.items.some((user: any) => user.id === dj.user.id));
});

test('room detail includes viewerCount and isGhostViewer', async () => {
  const room = expectOk(await server.api('GET', `/api/v1/rooms/${roomB.id}`, { token: l2.accessToken }), 'room detail');
  assert.equal(room.listenerCount, 1);
  assert.equal(room.viewerCount, 1);
  assert.equal(room.isGhostViewer, false);
});

test('hearts increment likeTotal and score', async () => {
  const res = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomB.id}/hearts`, { token: l2.accessToken, body: { count: 5 } }),
    'hearts',
  );
  assert.equal(res.likeTotal, 5);
  assert.equal(res.score, 5);
  const room = expectOk(await server.api('GET', `/api/v1/rooms/${roomB.id}`, { token: l2.accessToken }), 'room after hearts');
  assert.equal(room.likeTotal, 5);
  assert.equal(room.score, 5);
  const invalid = await server.api('POST', `/api/v1/rooms/${roomB.id}/hearts`, {
    token: l2.accessToken,
    body: { count: 0 },
  });
  expectError(invalid, 400, 'VALIDATION_ERROR', 'hearts count 0');
});

test('seat request → DJ accept → mic → leave → remove', async () => {
  const request = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomB.id}/seats/0/request`, { token: l1.accessToken }),
    'seat request',
  );
  assert.equal(request.seat.state, 'requested');
  assert.equal(request.seat.index, 0);
  assert.equal(request.seat.user, null);

  const accepted = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomB.id}/seats/0/accept`, {
      token: dj.accessToken,
      body: { userId: l1.user.id },
    }),
    'seat accept by dj',
  );
  assert.equal(accepted.seats[0].state, 'occupied');
  assert.equal(accepted.seats[0].user.id, l1.user.id);

  const conflictRes = await server.api('POST', `/api/v1/rooms/${roomB.id}/seats/0/request`, {
    token: l2.accessToken,
  });
  expectError(conflictRes, 409, 'CONFLICT', 'request occupied seat');

  const mic = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomB.id}/seats/0/mic`, { token: l1.accessToken, body: { muted: true } }),
    'seat mic',
  );
  assert.equal(mic.seat.micMuted, true);

  const forbiddenRemove = await server.api('POST', `/api/v1/rooms/${roomB.id}/seats/0/remove`, {
    token: l2.accessToken,
  });
  expectError(forbiddenRemove, 403, 'FORBIDDEN', 'remove seat by non-dj');

  const left = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomB.id}/seats/0/leave`, { token: l1.accessToken }),
    'seat leave',
  );
  assert.equal(left.seats[0].state, 'empty');

  // invite flow: DJ invites l2 to seat 1, l2 accepts without userId
  expectOk(
    await server.api('POST', `/api/v1/rooms/${roomB.id}/seats/1/invite`, {
      token: dj.accessToken,
      body: { userId: l2.user.id },
    }),
    'seat invite',
  );
  const inviteAccept = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomB.id}/seats/1/accept`, { token: l2.accessToken, body: {} }),
    'accept invite',
  );
  assert.equal(inviteAccept.seats[1].state, 'occupied');
  assert.equal(inviteAccept.seats[1].user.id, l2.user.id);

  const removed = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomB.id}/seats/1/remove`, { token: dj.accessToken }),
    'remove seat by dj',
  );
  assert.equal(removed.seats[1].state, 'empty');
});

test('live-room chat is ephemeral: REST history is always empty', async () => {
  // Two more joins — these used to create persisted join messages and this test
  // paginated over them. Since v3.4.0 live chat is ephemeral by product rule:
  // leaving and re-entering loses the chat, and someone joining later only sees
  // what happens from then on. So the REST endpoint must return an empty page.
  expectOk(await server.api('POST', `/api/v1/rooms/${roomB.id}/join`, { token: l2.accessToken }), 'join l2');
  expectOk(await server.api('POST', `/api/v1/rooms/${roomB.id}/join`, { token: l3.accessToken }), 'join l3');
  const history = expectOk(
    await server.api('GET', `/api/v1/rooms/${roomB.id}/messages?limit=50`, { token: l2.accessToken }),
    'messages',
  );
  assert.ok(Array.isArray(history.items));
  assert.equal(history.items.length, 0,
    'a live room must not expose chat history (ephemeral by design)');
  assert.equal(history.nextCursor, null,
    'an empty page has no cursor to page through');
});

test('leave room clears presence count', async () => {
  expectOk(await server.api('POST', `/api/v1/rooms/${roomB.id}/leave`, { token: l1.accessToken }), 'leave room');
  const viewers = expectOk(
    await server.api('GET', `/api/v1/rooms/${roomB.id}/viewers`, { token: l2.accessToken }),
    'viewers after leave',
  );
  assert.ok(!viewers.items.some((user: any) => user.id === l1.user.id));
});

test('ghost admin is invisible: no count, no viewer list, no join message', async () => {
  const admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
  assert.equal(admin.user.ghostMode, true);
  roomGhost = expectOk(
    await server.api('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Ghost room', topic: 'test' },
    }),
    'create ghost room',
  );
  const join = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomGhost.id}/join`, { token: admin.accessToken }),
    'ghost join',
  );
  assert.equal(join.room.listenerCount, 0, 'ghost must not increment listener count');
  const detail = expectOk(
    await server.api('GET', `/api/v1/rooms/${roomGhost.id}`, { token: admin.accessToken }),
    'ghost room detail',
  );
  assert.equal(detail.isGhostViewer, true);
  const viewers = expectOk(
    await server.api('GET', `/api/v1/rooms/${roomGhost.id}/viewers`, { token: dj.accessToken }),
    'ghost viewers',
  );
  assert.equal(viewers.count, 0);
  assert.equal(viewers.items.length, 0);
  // Ghost mode must not announce a join. With ephemeral chat the REST history is
  // empty either way, so the meaningful assertions are the live counters above
  // (count 0, no viewers) plus the room still being readable.
  const history = expectOk(
    await server.api('GET', `/api/v1/rooms/${roomGhost.id}/messages`, { token: dj.accessToken }),
    'ghost messages',
  );
  assert.equal(history.items.length, 0,
    'live chat is ephemeral, so no join message can be read back');

  // Disable ghost mode: the same admin now shows up in the live counters.
  expectOk(
    await server.api('POST', '/api/v1/admin/ghost-mode', { token: admin.accessToken, body: { enabled: false } }),
    'disable ghost',
  );
  const visibleJoin = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomGhost.id}/join`, { token: admin.accessToken }),
    'non-ghost join',
  );
  assert.equal(visibleJoin.room.listenerCount, 1,
    'a non-ghost listener must be counted');
  expectOk(
    await server.api('POST', '/api/v1/admin/ghost-mode', { token: admin.accessToken, body: { enabled: true } }),
    'restore ghost',
  );
});

test('room capacity is enforced with ROOM_FULL', async () => {
  roomFull = expectOk(
    await server.api('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Phòng nhỏ', maxListeners: 2 },
    }),
    'create full room',
  );
  expectOk(await server.api('POST', `/api/v1/rooms/${roomFull.id}/join`, { token: l1.accessToken }), 'join 1');
  expectOk(await server.api('POST', `/api/v1/rooms/${roomFull.id}/join`, { token: l2.accessToken }), 'join 2');
  const third = await server.api('POST', `/api/v1/rooms/${roomFull.id}/join`, { token: l3.accessToken });
  expectError(third, 409, 'ROOM_FULL', 'third join');
});

test('non-DJ cannot end the room; DJ can; ended room rejects join', async () => {
  const forbiddenEnd = await server.api('POST', `/api/v1/rooms/${roomFull.id}/end`, { token: l1.accessToken });
  expectError(forbiddenEnd, 403, 'FORBIDDEN', 'non-dj end room');

  roomEnd = expectOk(
    await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Phòng kết thúc' } }),
    'create end room',
  );
  expectOk(await server.api('POST', `/api/v1/rooms/${roomEnd.id}/join`, { token: l1.accessToken }), 'join end room');
  const ended = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomEnd.id}/end`, { token: dj.accessToken, body: { reason: 'Hết giờ' } }),
    'end room',
  );
  assert.equal(ended.ok, true);
  const detail = expectOk(await server.api('GET', `/api/v1/rooms/${roomEnd.id}`, { token: dj.accessToken }), 'ended detail');
  assert.equal(detail.status, 'ended');
  const joinAfter = await server.api('POST', `/api/v1/rooms/${roomEnd.id}/join`, { token: l2.accessToken });
  expectError(joinAfter, 410, 'ROOM_ENDED', 'join ended room');
});

test('leaderboard ranks live rooms', async () => {
  const room = expectOk(
    await server.api('POST', '/api/v1/rooms', { token: l3.accessToken, body: { title: 'Bảng xếp hạng test' } }),
    'create leaderboard room',
  );
  expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/hearts`, { token: dj.accessToken, body: { count: 10 } }), 'hearts');
  const board = expectOk(await server.api('GET', '/api/v1/rooms/leaderboard?period=live&limit=10'), 'leaderboard');
  assert.ok(Array.isArray(board.items));
  assert.ok(board.items.length >= 1);
  assert.equal(board.items[0].rank, 1);
  for (const item of board.items) {
    assert.ok(item.room && typeof item.score === 'number');
    assert.equal(item.likeTotal, item.room.likeTotal);
  }
  const weekly = expectOk(await server.api('GET', '/api/v1/rooms/leaderboard?period=weekly&limit=5'), 'weekly leaderboard');
  assert.ok(Array.isArray(weekly.items));
});
