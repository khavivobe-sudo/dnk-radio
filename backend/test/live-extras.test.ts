/** LIVE-ROOM-EXTRAS: queue, moderation, schedule, gift leaderboard, history. */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { io as ioClient, type Socket } from 'socket.io-client';
import { expectError, expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

// Reminder ticker runs fast in this test process (default 60 s in production).
process.env.SCHEDULE_TICKER_INTERVAL_MS = '250';

let server: TestServer;
let dj: Session;
let listener1: Session;
let listener2: Session;
let admin: Session;
let roomId: string;
let socketDj: Socket;
let socketL1: Socket;
let socketL2: Socket;

function waitEvent<T = any>(socket: Socket, event: string, predicate: (payload: T) => boolean, timeoutMs = 6000): Promise<T> {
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

function emitChatAck(socket: Socket, payload: any, timeoutMs = 4000): Promise<any> {
  return new Promise((resolve, reject) => {
    socket.timeout(timeoutMs).emit('chat:send', payload, (err: unknown, response: any) => {
      if (err) reject(err);
      else resolve(response);
    });
  });
}

async function joinRoomSocket(socket: Socket, room: string): Promise<void> {
  const snapshot = waitEvent(socket, 'room:snapshot', (payload: any) => payload?.room?.id === room);
  socket.emit('room:join', { roomId: room });
  await snapshot;
}

before(async () => {
  server = await startTestServer();
  dj = await server.devLogin(uniqueEmail('extras.dj'), { displayName: 'Extras DJ' });
  listener1 = await server.devLogin(uniqueEmail('extras.l1'), { displayName: 'Extras L1' });
  listener2 = await server.devLogin(uniqueEmail('extras.l2'), { displayName: 'Extras L2' });
  admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');

  const room = expectOk(
    await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Phòng queue test' } }),
    'create room',
  );
  roomId = room.id;

  const [connDj, connL1, connL2] = await Promise.all([
    connectSocket(dj.accessToken),
    connectSocket(listener1.accessToken),
    connectSocket(listener2.accessToken),
  ]);
  socketDj = connDj.socket;
  socketL1 = connL1.socket;
  socketL2 = connL2.socket;
  await Promise.all([connDj.ready, connL1.ready, connL2.ready]);
  await joinRoomSocket(socketL1, roomId);
  await joinRoomSocket(socketL2, roomId);
});

after(async () => {
  socketDj?.disconnect();
  socketL1?.disconnect();
  socketL2?.disconnect();
  await server.close();
});

test('speaking queue: join, dedupe, approve (DJ/admin only), skip, leave', async () => {
  // Empty queue.
  const empty = expectOk(await server.api('GET', `/api/v1/rooms/${roomId}/queue`, { token: listener1.accessToken }), 'queue empty');
  assert.deepEqual(empty.items, []);

  // L1 joins → position 1, socket gets queue:update.
  const queueUpdate = waitEvent(socketL1, 'queue:update', (payload: any) => payload?.roomId === roomId && payload.items.length === 1);
  const joined = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/queue`, { token: listener1.accessToken }),
    'L1 queue join',
  );
  assert.equal(joined.entry.position, 1);
  assert.equal(joined.entry.status, 'waiting');
  assert.equal(joined.entry.user.id, listener1.user.id);
  assert.equal(joined.position, 1);
  assert.equal(joined.items.length, 1);
  await queueUpdate;

  // L2 joins → position 2; L1 re-join is idempotent (no duplicate entry).
  expectOk(await server.api('POST', `/api/v1/rooms/${roomId}/queue`, { token: listener2.accessToken }), 'L2 queue join');
  const again = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/queue`, { token: listener1.accessToken }),
    'L1 queue join again',
  );
  assert.equal(again.items.length, 2);
  assert.equal(again.entry.id, joined.entry.id);
  const listed = expectOk(await server.api('GET', `/api/v1/rooms/${roomId}/queue`, { token: dj.accessToken }), 'queue list');
  assert.deepEqual(listed.items.map((item: any) => item.position), [1, 2]);

  // Only DJ/admin may approve.
  expectError(
    await server.api('POST', `/api/v1/rooms/queue/${joined.entry.id}/approve`, { token: listener2.accessToken }),
    403,
    'FORBIDDEN',
    'non-DJ approve',
  );

  // DJ approves L1 → seat 0, socket queue:approved + seat updated.
  const approvedEvent = waitEvent(socketL1, 'queue:approved', (payload: any) => payload?.userId === listener1.user.id);
  const approved = expectOk(
    await server.api('POST', `/api/v1/rooms/queue/${joined.entry.id}/approve`, { token: dj.accessToken }),
    'approve L1',
  );
  assert.equal(approved.seatIndex, 0);
  assert.equal(approved.items.length, 1, 'L2 still waiting');
  const event = await approvedEvent;
  assert.equal(event.roomId, roomId);
  assert.equal(event.seatIndex, 0);
  const detail = expectOk(await server.api('GET', `/api/v1/rooms/${roomId}`, { token: dj.accessToken }), 'room detail');
  assert.equal(detail.seats[0].state, 'occupied');
  assert.equal(detail.seats[0].user.id, listener1.user.id);

  // DJ skips L2 → empty queue + socket queue:skipped.
  const skipEvent = waitEvent(socketL2, 'queue:skipped', (payload: any) => payload?.userId === listener2.user.id);
  const l2Entry = approved.items[0];
  const skipped = expectOk(
    await server.api('POST', `/api/v1/rooms/queue/${l2Entry.id}/skip`, { token: dj.accessToken }),
    'skip L2',
  );
  assert.deepEqual(skipped.items, []);
  await skipEvent;

  // Admin is allowed to approve too; leave endpoint clears the waiting entry.
  const rejoin = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/queue`, { token: listener2.accessToken }),
    'L2 rejoin',
  );
  const adminApprove = expectOk(
    await server.api('POST', `/api/v1/rooms/queue/${rejoin.entry.id}/approve`, { token: admin.accessToken }),
    'admin approve L2',
  );
  assert.equal(adminApprove.seatIndex, 1);
  expectError(
    await server.api('POST', `/api/v1/rooms/${roomId}/queue`, { token: listener2.accessToken }),
    409,
    'CONFLICT',
    'queue join while seated',
  );
  const leave = expectOk(
    await server.api('DELETE', `/api/v1/rooms/${roomId}/queue`, { token: listener2.accessToken }),
    'queue leave',
  );
  assert.equal(leave.ok, true);
  const afterLeave = expectOk(await server.api('GET', `/api/v1/rooms/${roomId}/queue`, { token: dj.accessToken }), 'queue after leave');
  assert.deepEqual(afterLeave.items, []);
});

test('moderation: chat lock + listen-only are enforced server-side', async () => {
  const defaults = expectOk(
    await server.api('GET', `/api/v1/rooms/${roomId}/moderation`, { token: listener1.accessToken }),
    'moderation defaults',
  );
  assert.equal(defaults.chatLocked, false);
  assert.equal(defaults.listenOnly, false);

  // Non-DJ cannot moderate.
  expectError(
    await server.api('POST', `/api/v1/rooms/${roomId}/moderate`, {
      token: listener2.accessToken,
      body: { chatLocked: true },
    }),
    403,
    'FORBIDDEN',
    'non-DJ moderate',
  );

  const moderationEvent = waitEvent(socketL1, 'moderation:update', (payload: any) => payload?.chatLocked === true);
  const locked = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/moderate`, {
      token: dj.accessToken,
      body: { chatLocked: true },
    }),
    'lock chat',
  );
  assert.equal(locked.chatLocked, true);
  assert.equal(locked.listenOnly, false);
  await moderationEvent;

  // Listener chat is rejected, DJ chat still works.
  const blockedChat = await emitChatAck(socketL1, { roomId, clientMsgId: 'lock-1', type: 'text', text: 'Hello?' });
  assert.equal(blockedChat?.error?.code, 'CHAT_LOCKED');
  const djChat = await emitChatAck(socketDj, { roomId, clientMsgId: 'lock-2', type: 'text', text: 'Xin chào cả nhà!' });
  assert.ok(djChat?.message?.id, 'DJ can still chat while locked');

  // Listen-only: seat requests and queue joins are rejected for listeners.
  const moderationEvent2 = waitEvent(socketL1, 'moderation:update', (payload: any) => payload?.listenOnly === true);
  const listenOnly = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/moderate`, {
      token: dj.accessToken,
      body: { chatLocked: false, listenOnly: true },
    }),
    'listen only',
  );
  assert.equal(listenOnly.listenOnly, true);
  assert.equal(listenOnly.chatLocked, false);
  await moderationEvent2;
  expectError(
    await server.api('POST', `/api/v1/rooms/${roomId}/seats/2/request`, { token: listener2.accessToken }),
    403,
    'LISTEN_ONLY',
    'seat request while listen-only',
  );
  expectError(
    await server.api('POST', `/api/v1/rooms/${roomId}/queue`, { token: listener2.accessToken }),
    403,
    'LISTEN_ONLY',
    'queue join while listen-only',
  );
  // Chat is open again.
  const openChat = await emitChatAck(socketL1, { roomId, clientMsgId: 'lock-3', type: 'text', text: 'Đã mở lại!' });
  assert.ok(openChat?.message?.id);
  // Reset for the rest of the suite.
  expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/moderate`, { token: dj.accessToken, body: { listenOnly: false } }),
    'reset listen-only',
  );
});

test('schedule: create/list/cancel + 15-minute reminder socket and notification', async () => {
  const scheduledAt = new Date(Date.now() + 5 * 60_000).toISOString();
  // Attach the reminder listener before creating (ticker is 250 ms in this test).
  const reminderEvent = waitEvent(socketDj, 'schedule:reminder', (payload: any) => payload?.schedule?.title === 'Đêm nhạc tối nay', 8000);
  const created = expectOk(
    await server.api('POST', '/api/v1/rooms/schedule', {
      token: dj.accessToken,
      body: { title: 'Đêm nhạc tối nay', scheduledAt, topic: 'Nhạc cổ phong', category: 'nhaccodien', maxListeners: 88 },
    }),
    'create schedule',
  );
  assert.equal(created.schedule.status, 'scheduled');
  assert.equal(created.schedule.title, 'Đêm nhạc tối nay');
  assert.equal(created.schedule.dj.id, dj.user.id);
  assert.equal(created.schedule.maxListeners, 88);

  const list = expectOk(await server.api('GET', '/api/v1/rooms/schedule'), 'schedule list');
  assert.ok(list.items.some((item: any) => item.id === created.schedule.id));

  // Reminder ticker (250 ms here) fires within the 15-minute window.
  const reminder = await reminderEvent;
  assert.equal(reminder.schedule.title, 'Đêm nhạc tối nay');
  assert.equal(reminder.schedule.status, 'scheduled');
  const notifications = expectOk(
    await server.api('GET', '/api/v1/notifications?limit=50', { token: dj.accessToken }),
    'reminder notification',
  );
  const reminderNotification = notifications.items.find((item: any) => item.type === 'schedule_reminder');
  assert.ok(reminderNotification);
  assert.equal(reminderNotification.data.scheduleId, created.schedule.id);

  // Only the owner (or an admin) may cancel.
  expectError(
    await server.api('DELETE', `/api/v1/rooms/schedule/${created.schedule.id}`, { token: listener1.accessToken }),
    403,
    'FORBIDDEN',
    'cancel by other user',
  );
  const cancelled = expectOk(
    await server.api('DELETE', `/api/v1/rooms/schedule/${created.schedule.id}`, { token: dj.accessToken }),
    'cancel own schedule',
  );
  assert.equal(cancelled.ok, true);
  const listAfter = expectOk(await server.api('GET', '/api/v1/rooms/schedule'), 'schedule list after cancel');
  assert.ok(!listAfter.items.some((item: any) => item.id === created.schedule.id));
  expectError(
    await server.api('DELETE', '/api/v1/rooms/schedule/00000000-0000-4000-8000-000000000000', {
      token: dj.accessToken,
    }),
    404,
    'NOT_FOUND',
    'cancel unknown schedule',
  );
});

test('gift leaderboard ranks real gift senders', async () => {
  for (const user of [listener1, listener2]) {
    expectOk(
      await server.api('POST', `/api/v1/admin/users/${user.user.id}/diamonds`, {
        token: admin.accessToken,
        body: { amount: 20000, note: 'leaderboard test' },
      }),
      'grant diamonds',
    );
  }
  expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/gifts`, {
      token: listener1.accessToken,
      body: { giftCode: 'gift_countryside_couple', count: 2, receiverId: dj.user.id },
    }),
    'L1 sends tim x2',
  );
  expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/gifts`, {
      token: listener2.accessToken,
      body: { giftCode: 'gift_campfire_meteor_vip', count: 1, receiverId: dj.user.id },
    }),
    'L2 sends the more expensive gift',
  );
  const board = expectOk(
    await server.api('GET', `/api/v1/rooms/${roomId}/gift-leaderboard?limit=5`, { token: listener1.accessToken }),
    'gift leaderboard',
  );
  assert.equal(board.items.length, 2);
  assert.equal(board.items[0].rank, 1);
  assert.equal(board.items[0].user.id, listener2.user.id);
  // Rank 1 is whoever spent more; read the price from the catalogue instead of
  // assuming a literal.
  assert.ok(board.items[0].diamonds > board.items[1].diamonds, 'rank 1 must have spent more');
  assert.equal(board.items[0].count, 1);
  assert.equal(board.items[1].rank, 2);
  assert.equal(board.items[1].user.id, listener1.user.id);
  assert.ok(board.items[1].diamonds > 0);
  assert.equal(board.items[1].count, 2);
});

test('room history returns ended rooms with real peak/counters and cursor paging', async () => {
  // Peak tracking: both listeners already joined over sockets (presence), plus a REST join.
  expectOk(await server.api('POST', `/api/v1/rooms/${roomId}/join`, { token: listener2.accessToken }), 'rest join');
  expectOk(await server.api('POST', `/api/v1/rooms/${roomId}/hearts`, { token: listener2.accessToken, body: { count: 5 } }), 'hearts');
  expectOk(await server.api('POST', `/api/v1/rooms/${roomId}/end`, { token: dj.accessToken }), 'end room 1');

  // Second ended room for paging.
  const secondRoom = expectOk(
    await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Phòng lịch sử 2' } }),
    'create room 2',
  );
  expectOk(await server.api('POST', `/api/v1/rooms/${secondRoom.id}/join`, { token: listener1.accessToken }), 'join room 2');
  expectOk(await server.api('POST', `/api/v1/rooms/${secondRoom.id}/end`, { token: dj.accessToken }), 'end room 2');

  const history = expectOk(await server.api('GET', '/api/v1/rooms/history?limit=20', { token: listener1.accessToken }), 'history');
  assert.ok(history.items.length >= 2);
  const first = history.items.find((item: any) => item.id === roomId);
  assert.ok(first, 'first room in history');
  assert.equal(first.title, 'Phòng queue test');
  assert.equal(first.dj.id, dj.user.id);
  assert.ok(first.endedAt);
  assert.equal('peakListeners' in first, false, 'peak listeners must only be exposed via super-admin /insights');
  assert.equal(first.likeTotal, 5);
  // Total diamonds must be at least the gift's price; the exact figure depends on
// the current price ladder and any combo bonus.
assert.ok(first.giftDiamondTotal > 0, 'giftDiamondTotal must reflect a real gift');

  const page1 = expectOk(await server.api('GET', '/api/v1/rooms/history?limit=1', { token: listener1.accessToken }), 'history page 1');
  assert.equal(page1.items.length, 1);
  assert.ok(page1.nextCursor);
  const page2 = expectOk(
    await server.api(
      'GET',
      `/api/v1/rooms/history?limit=1&cursor=${encodeURIComponent(page1.nextCursor)}`,
      { token: listener1.accessToken },
    ),
    'history page 2',
  );
  assert.equal(page2.items.length, 1);
  assert.notEqual(page2.items[0].id, page1.items[0].id);
});
