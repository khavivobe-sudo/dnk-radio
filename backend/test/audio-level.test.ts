/**
 * `audio:level` relay tests.
 *
 * These exist because the relay decides what every listener sees as "who is
 * speaking". Three properties matter and each is easy to get wrong:
 *
 *  1. **Non-members cannot publish.** Otherwise any authenticated socket could light
 *     up a seat in a room it never joined.
 *  2. **The sender is excluded from the echo.** The publisher already knows its own
 *     level; echoing it back doubles traffic for zero information.
 *  3. **A hostile client cannot flood.** Without the token bucket, one client at 500
 *     frames/s would be multiplied by the room size.
 */
import assert from 'node:assert/strict';
import test from 'node:test';

import { startTestServer, expectOk, uniqueEmail } from './helpers.ts';

const server = await startTestServer();
test.after(async () => {
  await server.close();
});

/** Opens an authenticated socket and waits for `session:ready`. */
async function openSocket(token: string): Promise<any> {
  const { io } = await import('socket.io-client');
  const socket = io(server.baseUrl, {
    path: '/rt',
    auth: { token },
    transports: ['websocket'],
    reconnection: false,
    timeout: 10_000,
  });
  await new Promise<void>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('session:ready timeout')), 10_000);
    socket.on('session:ready', () => {
      clearTimeout(timer);
      resolve();
    });
    socket.on('connect_error', (err: Error) => {
      clearTimeout(timer);
      reject(err);
    });
  });
  return socket;
}

/** Creates a live room owned by [djToken] and returns its id. */
async function makeRoom(djToken: string): Promise<string> {
  const res = await server.api('POST', '/api/v1/rooms', {
    token: djToken,
    body: { title: 'Audio Level Test', topic: 'test' },
  });
  const room = expectOk(res, 'create room') as { id: string };
  await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: djToken, body: {} });
  return room.id;
}

/** Waits for an event, resolving with its payload or rejecting on timeout. */
function once(socket: any, event: string, ms = 3000): Promise<any> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error(`timeout waiting for ${event}`)), ms);
    socket.once(event, (payload: any) => {
      clearTimeout(timer);
      resolve(payload);
    });
  });
}

test('a member level frame reaches the other member and not the sender', async () => {
  const dj = await server.devLogin(uniqueEmail('level-dj'));
  const listener = await server.devLogin(uniqueEmail('level-listener'));
  const roomId = await makeRoom(dj.accessToken);

  const djSocket = await openSocket(dj.accessToken);
  const listenerSocket = await openSocket(listener.accessToken);
  try {
    djSocket.emit('room:join', { roomId });
    listenerSocket.emit('room:join', { roomId });
    await new Promise((r) => setTimeout(r, 400));

    let senderEcho: any = null;
    djSocket.on('audio:level', (p: any) => {
      senderEcho = p;
    });

    const received = once(listenerSocket, 'audio:level');
    djSocket.emit('audio:level', { roomId, level: 0.42, speaking: true });
    const payload = await received;

    assert.equal(payload.roomId, roomId);
    assert.equal(payload.userId, dj.user.id);
    assert.equal(payload.level, 0.42);
    assert.equal(payload.speaking, true);
    assert.equal(senderEcho, null, 'the publisher must not receive its own level back');
  } finally {
    djSocket.disconnect();
    listenerSocket.disconnect();
  }
});

test('an out-of-range level is clamped, not rejected', async () => {
  const dj = await server.devLogin(uniqueEmail('clamp-dj'));
  const listener = await server.devLogin(uniqueEmail('clamp-listener'));
  const roomId = await makeRoom(dj.accessToken);

  const djSocket = await openSocket(dj.accessToken);
  const listenerSocket = await openSocket(listener.accessToken);
  try {
    djSocket.emit('room:join', { roomId });
    listenerSocket.emit('room:join', { roomId });
    await new Promise((r) => setTimeout(r, 400));

    const received = once(listenerSocket, 'audio:level');
    // A client with a buggy meter sending 900 must not paint a 900-wide bar; it
    // should light the seat at full and no more.
    djSocket.emit('audio:level', { roomId, level: 900, speaking: false });
    const payload = await received;
    assert.equal(payload.level, 1, 'level must clamp to 1');
    assert.equal(payload.speaking, true, 'a clamped-high level implies speaking');
  } finally {
    djSocket.disconnect();
    listenerSocket.disconnect();
  }
});

test('a non-member cannot publish a level into the room', async () => {
  const dj = await server.devLogin(uniqueEmail('nm-dj'));
  const outsider = await server.devLogin(uniqueEmail('nm-outsider'));
  const roomId = await makeRoom(dj.accessToken);

  const djSocket = await openSocket(dj.accessToken);
  const outsiderSocket = await openSocket(outsider.accessToken);
  try {
    djSocket.emit('room:join', { roomId });
    await new Promise((r) => setTimeout(r, 400));

    let leaked: any = null;
    djSocket.on('audio:level', (p: any) => {
      leaked = p;
    });

    // The outsider never joined the room, so this frame must be dropped.
    outsiderSocket.emit('audio:level', { roomId, level: 0.9, speaking: true });
    await new Promise((r) => setTimeout(r, 500));

    assert.equal(leaked, null, 'a socket that never joined must not be able to publish');
  } finally {
    djSocket.disconnect();
    outsiderSocket.disconnect();
  }
});

test('a muted publisher does not light the room', async () => {
  const dj = await server.devLogin(uniqueEmail('mute-dj'));
  const listener = await server.devLogin(uniqueEmail('mute-listener'));
  const roomId = await makeRoom(dj.accessToken);

  const djSocket = await openSocket(dj.accessToken);
  const listenerSocket = await openSocket(listener.accessToken);
  try {
    djSocket.emit('room:join', { roomId });
    listenerSocket.emit('room:join', { roomId });
    await new Promise((r) => setTimeout(r, 400));

    // `rtc:announce` with micOn false is how the engine reports a muted mic.
    djSocket.emit('rtc:announce', { roomId, micOn: false });
    await new Promise((r) => setTimeout(r, 300));

    let leaked: any = null;
    listenerSocket.on('audio:level', (p: any) => {
      leaked = p;
    });
    djSocket.emit('audio:level', { roomId, level: 0.8, speaking: true });
    await new Promise((r) => setTimeout(r, 500));

    assert.equal(leaked, null, 'a muted publisher must not broadcast a level');
  } finally {
    djSocket.disconnect();
    listenerSocket.disconnect();
  }
});

test('level frames are rate limited so one client cannot flood the room', async () => {
  const dj = await server.devLogin(uniqueEmail('flood-dj'));
  const listener = await server.devLogin(uniqueEmail('flood-listener'));
  const roomId = await makeRoom(dj.accessToken);

  const djSocket = await openSocket(dj.accessToken);
  const listenerSocket = await openSocket(listener.accessToken);
  try {
    djSocket.emit('room:join', { roomId });
    listenerSocket.emit('room:join', { roomId });
    await new Promise((r) => setTimeout(r, 400));

    let count = 0;
    listenerSocket.on('audio:level', () => {
      count += 1;
    });

    // Burst 100 frames in one tick. The bucket allows a small burst; the rest must
    // be dropped silently rather than amplified to every listener.
    for (let i = 0; i < 100; i++) {
      djSocket.emit('audio:level', { roomId, level: 0.5, speaking: true });
    }
    await new Promise((r) => setTimeout(r, 1200));

    assert.ok(count > 0, 'some frames must get through');
    assert.ok(count < 40, `expected the burst to be throttled, got ${count} of 100`);
  } finally {
    djSocket.disconnect();
    listenerSocket.disconnect();
  }
});
