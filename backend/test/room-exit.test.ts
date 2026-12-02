/**
 * Room exit contract — regression tests for the owner's report:
 * "khi tôi live xong tắt live không được — ấn dấu X thì mất trạng thái đang live
 * nhưng danh sách phòng chờ vẫn hiện".
 *
 * Three host exits exist and each must leave the lobby in a defined state:
 *
 *   1. collapse (chevron on the room screen): the route pops and the session
 *      moves to the mini-player. The room MUST stay live — the host is still
 *      broadcasting and listeners are still hearing it.
 *   2. "Kết thúc phòng Live": an explicit end. The row becomes `ended`.
 *   3. "Rời phòng" / the X in the picture-in-picture window: a real leave. The
 *      host is no longer broadcasting, so the room must stop being on air at
 *      once instead of lingering in the waiting list.
 *   4. the host's app dies: no graceful call at all, so the socket disconnect is
 *      the only signal the server gets.
 *
 * Case 3 was the reported bug. `leaveRoom()` cleared the socket's room set and
 * presence, but nothing ever told the `rooms` table. The row kept its freshly
 * stamped heartbeat, so `GET /rooms` kept serving it for the whole
 * two-minute heartbeat window — and every lobby, Discover rail and leaderboard
 * kept drawing a room whose host had walked out.
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { io as ioClient, type Socket } from 'socket.io-client';
import { startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

interface Ctx {
  server: TestServer;
  dj: Session;
  listener: Session;
  roomId: string;
  sockets: Socket[];
  lobbyIds: () => Promise<string[]>;
}

async function connect(baseUrl: string, token: string): Promise<Socket> {
  return new Promise((resolve, reject) => {
    const socket = ioClient(baseUrl, {
      path: '/rt',
      transports: ['websocket'],
      auth: { token },
      reconnection: false,
      forceNew: true,
      timeout: 5000,
    });
    socket.once('connect', () => resolve(socket));
    socket.once('connect_error', reject);
  });
}

function waitFor<T = any>(socket: Socket, event: string, ms = 4000): Promise<T | null> {
  return new Promise((resolve) => {
    const timer = setTimeout(() => {
      socket.off(event, onEvent);
      resolve(null);
    }, ms);
    function onEvent(payload: T) {
      clearTimeout(timer);
      socket.off(event, onEvent);
      resolve(payload);
    }
    socket.on(event, onEvent);
  });
}

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

async function setup(): Promise<Ctx> {
  const server = await startTestServer();
  const dj = await server.devLogin(uniqueEmail('dj'));
  const listener = await server.devLogin(uniqueEmail('listener'));
  const created = await server.api('POST', '/api/v1/rooms', {
    token: dj.accessToken,
    body: { title: 'Phòng thử kết thúc' },
  });
  assert.equal(created.status, 200, created.text);
  const roomId: string = created.body.id;
  const sockets: Socket[] = [];
  const lobbyIds = async () => {
    const res = await server.api('GET', '/api/v1/rooms?limit=50', { token: listener.accessToken });
    assert.equal(res.status, 200);
    return (res.body.items as Array<{ id: string }>).map((r) => r.id);
  };
  return { server, dj, listener, roomId, sockets, lobbyIds };
}

async function teardown(ctx: Ctx): Promise<void> {
  for (const s of ctx.sockets) s.disconnect();
  await ctx.server.close();
}

/** Both clients join the room and the server is given a moment to settle. */
async function joinBoth(ctx: Ctx): Promise<Socket> {
  const djSocket = await connect(ctx.server.baseUrl, ctx.dj.accessToken);
  ctx.sockets.push(djSocket);
  const listenerSocket = await connect(ctx.server.baseUrl, ctx.listener.accessToken);
  ctx.sockets.push(listenerSocket);
  djSocket.emit('room:join', { roomId: ctx.roomId });
  listenerSocket.emit('room:join', { roomId: ctx.roomId });
  await sleep(500);
  assert.ok((await ctx.lobbyIds()).includes(ctx.roomId), 'room should start out listed');
  return listenerSocket;
}

test('1. collapsing the host screen keeps the room on air', async () => {
  const ctx = await setup();
  try {
    const listenerSocket = await joinBoth(ctx);
    // The chevron only pops the route and parks the session in the mini-player;
    // it never asks the server to end anything.
    await sleep(300);
    assert.ok(
      (await ctx.lobbyIds()).includes(ctx.roomId),
      'a collapsed host is still broadcasting: the room must stay listed',
    );
    assert.ok(listenerSocket.connected);
  } finally {
    await teardown(ctx);
  }
});

test('2. an explicit end takes the room out of the lobby', async () => {
  const ctx = await setup();
  try {
    const listenerSocket = await joinBoth(ctx);
    const announcement = waitFor(listenerSocket, 'live:state');
    const ended = await ctx.server.api('POST', `/api/v1/rooms/${ctx.roomId}/end`, {
      token: ctx.dj.accessToken,
    });
    assert.equal(ended.status, 200, ended.text);
    const state = await announcement;
    assert.ok(state, 'ending a room must announce live:state');
    assert.equal(state.isLive, false);
    assert.ok(!(await ctx.lobbyIds()).includes(ctx.roomId), 'an ended room must not be listed');
  } finally {
    await teardown(ctx);
  }
});

test('3. a host who leaves must not linger in the waiting list', async () => {
  const ctx = await setup();
  try {
    const listenerSocket = await joinBoth(ctx);
    const announcement = waitFor(listenerSocket, 'live:state');

    // "Rời phòng" and the picture-in-picture X both do this: a REST leave plus
    // the socket event. The host is gone; the show is over.
    await ctx.server.api('POST', `/api/v1/rooms/${ctx.roomId}/leave`, {
      token: ctx.dj.accessToken,
    });
    ctx.sockets[0].emit('room:leave', { roomId: ctx.roomId });
    await sleep(800);

    const state = await announcement;
    assert.ok(state, 'a host leaving must announce live:state');
    assert.equal(state.isLive, false, 'the announcement must say the room is off air');
    assert.ok(
      !(await ctx.lobbyIds()).includes(ctx.roomId),
      'a host who left is not broadcasting: the room must not stay in the waiting list',
    );
  } finally {
    await teardown(ctx);
  }
});

test('4. a killed host app leaves the lobby without waiting two minutes', async () => {
  const ctx = await setup();
  try {
    const listenerSocket = await joinBoth(ctx);
    const announcement = waitFor(listenerSocket, 'live:state');
    ctx.sockets[0].disconnect(); // process death: no graceful leave at all
    const state = await announcement;
    assert.ok(state, 'a dead host must still announce live:state');
    assert.equal(state.isLive, false);
    assert.ok(
      !(await ctx.lobbyIds()).includes(ctx.roomId),
      'a dead host must not leave the room in the lobby',
    );
  } finally {
    await teardown(ctx);
  }
});

test('5. a listener leaving does not end the room', async () => {
  const ctx = await setup();
  try {
    await joinBoth(ctx);
    await ctx.server.api('POST', `/api/v1/rooms/${ctx.roomId}/leave`, {
      token: ctx.listener.accessToken,
    });
    await sleep(500);
    assert.ok(
      (await ctx.lobbyIds()).includes(ctx.roomId),
      'a listener walking out must never take the show off air',
    );
  } finally {
    await teardown(ctx);
  }
});
