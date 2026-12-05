/** REAL presence summary + courtyard activity ticker.
 *
 * Proves: empty DB → all-zero summary and `[]` ticker; one real room + one
 * listener → exact counts; DJ is hidden from listener counts; ghost admins are
 * never counted; `presence:update` is pushed immediately on connect and on the
 * configured interval (~300 ms here, 10 s in production).
 */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { io as ioClient, type Socket } from 'socket.io-client';
import { expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

// Must be set before the runtime/config is imported (startTestServer does that).
process.env.PRESENCE_UPDATE_INTERVAL_MS = '300';

let server: TestServer;
let dj: Session;
let listener: Session;
let ghostAdmin: Session;
let roomId: string;
const sockets: Socket[] = [];

function connectSocket(token: string): Promise<{ socket: Socket; ready: Promise<any> }> {
  const socket = ioClient(server.baseUrl, {
    path: '/rt',
    auth: { token },
    transports: ['websocket'],
    reconnection: false,
    forceNew: true,
  });
  sockets.push(socket);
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

function waitEvent<T = any>(socket: Socket, event: string, predicate: (payload: T) => boolean, timeoutMs = 5000): Promise<T> {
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

function assertIso(value: unknown, label: string): void {
  assert.equal(typeof value, 'string', `${label} must be an ISO string`);
  assert.ok(!Number.isNaN(Date.parse(value as string)), `${label} must parse as a date`);
}

before(async () => {
  server = await startTestServer();
  dj = await server.devLogin(uniqueEmail('presence.dj'), { displayName: 'Presence DJ' });
  listener = await server.devLogin(uniqueEmail('presence.listener'), { displayName: 'Presence Listener' });
  ghostAdmin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
});

after(async () => {
  for (const socket of sockets) socket.disconnect();
  await server.close();
});

test('empty database → zeros, empty rooms, empty courtyard ticker', async () => {
  const presence = expectOk(await server.api('GET', '/api/v1/presence'), 'presence');
  assert.equal(presence.inRooms, 0);
  assert.equal(presence.listeners, 0);
  assert.equal(presence.djs, 0);
  assert.equal(presence.totalOnline, 0);
  assert.deepEqual(presence.rooms, []);
  assertIso(presence.sampledAt, 'sampledAt');

  const now = expectOk(await server.api('GET', '/api/v1/rooms/now'), 'rooms now');
  assert.deepEqual(now.items, []);
  assertIso(now.sampledAt, 'sampledAt');
});

test('one live room → djs=1, DJ hidden from listeners, room_start in ticker', async () => {
  const room = expectOk(
    await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Sân Trăng test' } }),
    'create room',
  );
  roomId = room.id;

  let presence = expectOk(await server.api('GET', '/api/v1/presence'), 'presence after room');
  assert.equal(presence.djs, 1);
  assert.equal(presence.listeners, 0);
  assert.equal(presence.inRooms, 1);
  assert.equal(presence.totalOnline, 1);
  assert.equal(presence.rooms.length, 1);
  assert.deepEqual(presence.rooms[0], { roomId, listeners: 0, djs: 1 });

  const now = expectOk(await server.api('GET', '/api/v1/rooms/now'), 'rooms now after room');
  assert.ok(now.items.length >= 1);
  assert.equal(now.items[0].type, 'room_start');
  assert.equal(now.items[0].roomId, roomId);
  assert.equal(now.items[0].roomTitle, 'Sân Trăng test');
  assert.equal(now.items[0].actor.id, dj.user.id);
  assert.equal(now.items[0].actor.displayName, 'Presence DJ');
  assert.ok(now.items[0].text.includes('Presence DJ'));
  assertIso(now.items[0].at, 'room_start.at');

  // DJ joining their own room is hidden, not a listener.
  expectOk(await server.api('POST', `/api/v1/rooms/${roomId}/join`, { token: dj.accessToken }), 'dj join');
  presence = expectOk(await server.api('GET', '/api/v1/presence'), 'presence after dj join');
  assert.equal(presence.listeners, 0, 'DJ must not be counted as a listener');
  assert.equal(presence.inRooms, 1);
  const afterDjJoin = expectOk(await server.api('GET', '/api/v1/rooms/now'), 'now after dj join');
  assert.ok(
    !afterDjJoin.items.some((item: any) => item.type === 'join' && item.actor?.id === dj.user.id),
    'hidden DJ join must not create a courtyard join event',
  );

  // A real listener → exact counts.
  expectOk(await server.api('POST', `/api/v1/rooms/${roomId}/join`, { token: listener.accessToken }), 'listener join');
  presence = expectOk(await server.api('GET', '/api/v1/presence'), 'presence after listener');
  assert.equal(presence.listeners, 1);
  assert.equal(presence.djs, 1);
  assert.equal(presence.inRooms, 2);
  assert.equal(presence.totalOnline, 2);
  assert.deepEqual(presence.rooms[0], { roomId, listeners: 1, djs: 1 });

  const nowAfterJoin = expectOk(await server.api('GET', '/api/v1/rooms/now'), 'now after listener');
  assert.equal(nowAfterJoin.items[0].type, 'join');
  assert.equal(nowAfterJoin.items[0].actor.id, listener.user.id);
  assert.equal(nowAfterJoin.items[0].roomId, roomId);
});

test('ghost admin is never counted and never appears in the ticker', async () => {
  const before = expectOk(await server.api('GET', '/api/v1/presence'), 'presence before ghost');
  expectOk(await server.api('POST', `/api/v1/rooms/${roomId}/join`, { token: ghostAdmin.accessToken }), 'ghost join');
  const after = expectOk(await server.api('GET', '/api/v1/presence'), 'presence after ghost');
  assert.equal(after.listeners, before.listeners, 'ghost must not increment listeners');
  assert.equal(after.inRooms, before.inRooms);
  assert.equal(after.totalOnline, before.totalOnline);
  assert.deepEqual(after.rooms, before.rooms);

  const now = expectOk(await server.api('GET', '/api/v1/rooms/now'), 'now after ghost');
  assert.ok(
    !now.items.some((item: any) => item.type === 'join' && item.actor?.id === ghostAdmin.user.id),
    'ghost join must never create a ticker row',
  );
});

test('presence:update is pushed immediately and on the interval with the same shape', async () => {
  const { socket, ready } = await connectSocket(listener.accessToken);
  await ready;

  const first = await waitEvent(socket, 'presence:update', (payload: any) => typeof payload?.sampledAt === 'string');
  assert.equal(first.listeners, 1);
  assert.equal(first.djs, 1);
  assert.equal(first.inRooms, 2);
  assert.deepEqual(first.rooms, [{ roomId, listeners: 1, djs: 1 }]);
  assertIso(first.sampledAt, 'presence:update.sampledAt');

  // Tick every 300 ms in this test process → a second event must arrive.
  const second = await waitEvent(socket, 'presence:update', (payload: any) => payload?.sampledAt !== first.sampledAt, 3000);
  assert.equal(second.listeners, 1);
  assert.equal(typeof second.totalOnline, 'number');
});

test('a real gift appears in the courtyard ticker and does not change presence', async () => {
  expectOk(
    await server.api('POST', `/api/v1/admin/users/${listener.user.id}/diamonds`, {
      token: ghostAdmin.accessToken,
      body: { amount: 20000, note: 'presence test' },
    }),
    'grant diamonds',
  );
  const gift = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/gifts`, {
      token: listener.accessToken,
      body: { giftCode: 'gift_countryside_couple', receiverId: dj.user.id },
    }),
    'send gift',
  );

  const presence = expectOk(await server.api('GET', '/api/v1/presence'), 'presence after gift');
  assert.equal(presence.listeners, 1);
  assert.equal(presence.djs, 1);

  const now = expectOk(await server.api('GET', '/api/v1/rooms/now'), 'now after gift');
  const item = now.items[0];
  assert.equal(item.type, 'gift');
  assert.equal(item.actor.id, listener.user.id);
  assert.equal(item.roomId, roomId);
  // Read the expected name from the catalogue: hard-coding it went stale when the
  // gift was renamed by the catalogue rewrite.
  const cat = expectOk(await server.api('GET', '/api/v1/gifts/catalog'), 'catalog');
  const aurora = (cat.items as any[]).find((g) => g.code === 'gift_countryside_couple');
  assert.ok(aurora, 'aurora must be in the catalogue');
  assert.equal(item.gift.code, 'gift_countryside_couple');
  assert.equal(item.gift.name, aurora.name);
  assert.equal(item.id, gift.event.eventId);
  assert.ok(item.text.includes(aurora.name), item.text);
});

test('ending the room drops it from presence (ticker keeps real history)', async () => {
  expectOk(await server.api('POST', `/api/v1/rooms/${roomId}/end`, { token: dj.accessToken }), 'end room');
  const presence = expectOk(await server.api('GET', '/api/v1/presence'), 'presence after end');
  assert.equal(presence.djs, 0);
  assert.equal(presence.listeners, 0);
  assert.equal(presence.inRooms, 0);
  assert.equal(presence.totalOnline, 0);
  assert.deepEqual(presence.rooms, []);

  const now = expectOk(await server.api('GET', '/api/v1/rooms/now'), 'now after end');
  assert.ok(now.items.length >= 1, 'historical real events stay visible');
  assert.ok(now.items.some((item: any) => item.type === 'room_start' && item.roomId === roomId));
});
