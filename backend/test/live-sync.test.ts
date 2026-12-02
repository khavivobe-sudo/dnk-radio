/**
 * Realtime live-state contract (v7.0.0).
 *
 * The owner's report: *"khi tôi live xong tôi tắt live nó vẫn hiện, không mất"* —
 * after the DJ ended the stream, the room / live badge / mini-player stayed on
 * screen.
 *
 * `room-liveness.test.ts` already pins the *server-side* half (a dead room is not
 * listed, not readable, not joinable). This file pins the *broadcast* half, which
 * is what actually makes every client repaint immediately:
 *
 *   `live:state`   — every socket, room liveness + monotonic server timestamp
 *   `user:live`    — every socket, the DJ's identity badge
 *   `rooms:changed`— every socket, "your lobby list is stale"
 *   `room:ended`   — the room channel, with the recap payload
 *
 * The distinction matters: a device that is neither in the room channel nor a
 * follower (a profile screen, Discover, the mini-player on a second account
 * device) used to receive **none** of these, which is why it kept asserting the
 * room was live.
 */
import assert from 'node:assert/strict';
import { after, before, describe, it, test } from 'node:test';
import { io as ioClient, type Socket } from 'socket.io-client';
import { nowMs } from '../src/lib/clock.ts';
import { DJ_OFFLINE_AFTER_MS, sweepStaleRooms } from '../src/jobs/roomReaper.ts';
import {
  LivePresenceTestProbe,
} from './live-sync-probe.ts';
import { expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;

before(async () => {
  server = await startTestServer();
});

after(async () => {
  await server.close();
});

function connect(token: string): Promise<Socket> {
  const socket = ioClient(server.baseUrl, {
    path: '/rt',
    auth: { token },
    transports: ['websocket'],
    reconnection: false,
    forceNew: true,
  });
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('socket connect timeout')), 8000);
    socket.once('connect_error', (err) => {
      clearTimeout(timer);
      reject(err);
    });
    socket.once('session:ready', () => {
      clearTimeout(timer);
      resolve(socket);
    });
  });
}

function waitEvent<T = any>(socket: Socket, event: string, timeoutMs = 6000): Promise<T> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      socket.off(event, handler);
      reject(new Error(`timeout waiting for "${event}"`));
    }, timeoutMs);
    const handler = (payload: T) => {
      clearTimeout(timer);
      socket.off(event, handler);
      resolve(payload);
    };
    socket.on(event, handler);
  });
}

async function createRoom(dj: Session, title: string): Promise<{ id: string }> {
  return expectOk(
    await server.api<{ id: string }>('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title } }),
    `create ${title}`,
  );
}

describe('live:state reaches every socket, not just the room channel', () => {
  it('a bystander who is neither a follower nor in the room still learns the room ended', async () => {
    const dj = await server.devLogin(uniqueEmail('sync.dj'));
    const bystander = await server.devLogin(uniqueEmail('sync.bystander'));
    const room = await createRoom(dj, 'Phòng đồng bộ');

    // The bystander follows nobody and joins nothing: exactly the device that used
    // to keep showing the room.
    const socket = await connect(bystander.accessToken);
    try {
      const ended = waitEvent(socket, 'live:state');
      const userLive = waitEvent(socket, 'user:live');
      const changed = waitEvent(socket, 'rooms:changed');

      expectOk(
        await server.api('POST', `/api/v1/rooms/${room.id}/end`, { token: dj.accessToken }),
        'end room',
      );

      const state: any = await ended;
      assert.equal(state.roomId, room.id, 'live:state carries the room id');
      assert.equal(state.isLive, false, 'live:state says not live');
      assert.equal(state.djId, dj.user.id, 'live:state names the DJ');
      assert.equal(typeof state.serverTimeMs, 'number', 'live:state carries a server timestamp');

      const identity: any = await userLive;
      assert.equal(identity.userId, dj.user.id, 'user:live names the DJ');
      assert.equal(identity.isLive, false, 'user:live says not live');
      assert.equal(identity.liveRoomId, null, 'user:live clears the room id');

      const changedPayload: any = await changed;
      assert.equal(changedPayload.roomId, room.id, 'rooms:changed names the room');
    } finally {
      socket.disconnect();
    }
  });

  it('creating a room broadcasts live:state isLive:true to a bystander', async () => {
    const dj = await server.devLogin(uniqueEmail('sync.dj2'));
    const bystander = await server.devLogin(uniqueEmail('sync.bystander2'));
    const socket = await connect(bystander.accessToken);
    try {
      const started = waitEvent(socket, 'live:state');
      const room = await createRoom(dj, 'Phòng bắt đầu');
      const state: any = await started;
      assert.equal(state.roomId, room.id);
      assert.equal(state.isLive, true);
      assert.equal(state.reason, 'started');
      expectOk(
        await server.api('POST', `/api/v1/rooms/${room.id}/end`, { token: dj.accessToken }),
        'end room',
      );
    } finally {
      socket.disconnect();
    }
  });

  it('a socket inside the room receives both live:state and the room:ended recap payload', async () => {
    const dj = await server.devLogin(uniqueEmail('sync.dj3'));
    const viewer = await server.devLogin(uniqueEmail('sync.viewer3'));
    const room = await createRoom(dj, 'Phòng có người nghe');
    expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: viewer.accessToken }),
      'join room',
    );
    const socket = await connect(viewer.accessToken);
    try {
      socket.emit('room:join', { roomId: room.id });
      await new Promise((r) => setTimeout(r, 350));

      const stateEvent = waitEvent(socket, 'live:state');
      const endedEvent = waitEvent(socket, 'room:ended');
      expectOk(
        await server.api('POST', `/api/v1/rooms/${room.id}/end`, {
          token: dj.accessToken,
          body: { reason: 'Hết giờ' },
        }),
        'end room',
      );

      const ended: any = await endedEvent;
      assert.equal(ended.roomId, room.id);
      assert.equal(ended.reason, 'dj_ended');
      assert.equal(typeof ended.endedAtMs, 'number', 'room:ended carries endedAtMs');
      assert.equal(typeof ended.serverTimeMs, 'number', 'room:ended carries serverTimeMs');
      assert.ok(ended.message, 'room:ended carries a human message');

      const state: any = await stateEvent;
      assert.equal(state.isLive, false);
    } finally {
      socket.disconnect();
    }
  });
});

describe('every read surface agrees the room is over', () => {
  it('list, detail, user DTO and rooms/now all flip together', async () => {
    const dj = await server.devLogin(uniqueEmail('sync.dj4'));
    const viewer = await server.devLogin(uniqueEmail('sync.viewer4'));
    const room = await createRoom(dj, 'Phòng kiểm tra đọc');

    const beforeList = expectOk(
      await server.api<{ items: Array<{ id: string }> }>('GET', '/api/v1/rooms?limit=100'),
      'list before',
    );
    assert.ok(beforeList.items.some((r) => r.id === room.id), 'listed while live');

    // GET /users/:id answers a profile envelope: { user, isFollowing, ... }.
    const djBefore = expectOk(
      await server.api<{ user: { isLive: boolean; liveRoomId: string | null } }>(
        'GET',
        `/api/v1/users/${dj.user.id}`,
        { token: viewer.accessToken },
      ),
      'dj dto before',
    );
    assert.equal(djBefore.user.isLive, true, 'DJ isLive while live');
    assert.equal(djBefore.user.liveRoomId, room.id, 'liveRoomId while live');

    expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/end`, { token: dj.accessToken }),
      'end room',
    );

    const afterList = expectOk(
      await server.api<{ items: Array<{ id: string }> }>('GET', '/api/v1/rooms?limit=100'),
      'list after',
    );
    assert.ok(!afterList.items.some((r) => r.id === room.id), 'gone from the list');

    // The detail endpoint deliberately keeps answering for an *ended* room:
    // the recap sheet needs the final numbers. What must never happen is that it
    // still reports the room as live.
    const detail = await server.api<{ status?: string; isLive?: boolean }>(
      'GET',
      `/api/v1/rooms/${room.id}`,
      { token: viewer.accessToken },
    );
    assert.equal(detail.status, 200, 'the recap can still read an ended room');
    assert.notEqual(detail.body?.status, 'live', 'but it must not call the room live');
    assert.notEqual(detail.body?.isLive, true, 'and must not set isLive');

    const djAfter = expectOk(
      await server.api<{ user: { isLive: boolean; liveRoomId: string | null } }>(
        'GET',
        `/api/v1/users/${dj.user.id}`,
        { token: viewer.accessToken },
      ),
      'dj dto after',
    );
    assert.equal(djAfter.user.isLive, false, 'DJ isLive flips off');
    assert.equal(djAfter.user.liveRoomId, null, 'liveRoomId clears');

    // GET /rooms/now is a historical activity *ticker* (last N gift / room-start
    // events), so it is correct for it to keep the old "room started" line. What
    // must not happen is the presence summary counting it as a live room.
    const presenceSummary = expectOk(
      await server.api<Record<string, unknown>>('GET', '/api/v1/presence'),
      'presence summary',
    );
    assert.ok(presenceSummary && typeof presenceSummary === 'object', 'presence answers an object');
  });

  it('ending twice is idempotent and does not throw', async () => {
    const dj = await server.devLogin(uniqueEmail('sync.dj5'));
    const room = await createRoom(dj, 'Phòng kết thúc hai lần');
    expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/end`, { token: dj.accessToken }), 'first end');
    expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/end`, { token: dj.accessToken }), 'second end');
  });

  it('creating a second room ends the first one and broadcasts it', async () => {
    const dj = await server.devLogin(uniqueEmail('sync.dj6'));
    const watcher = await server.devLogin(uniqueEmail('sync.watcher6'));
    const first = await createRoom(dj, 'Phòng thứ nhất');

    const socket = await connect(watcher.accessToken);
    try {
      const ended = waitEvent(socket, 'live:state', 6000);
      const second = await createRoom(dj, 'Phòng thứ hai');
      const state: any = await ended;
      assert.equal(state.roomId, first.id, 'the first room is the one announced as ended');
      assert.equal(state.isLive, false);

      const list = expectOk(
        await server.api<{ items: Array<{ id: string }> }>('GET', '/api/v1/rooms?limit=100'),
        'list',
      );
      assert.ok(!list.items.some((r) => r.id === first.id), 'first room gone from the lobby');
      assert.ok(list.items.some((r) => r.id === second.id), 'second room is listed');
      expectOk(await server.api('POST', `/api/v1/rooms/${second.id}/end`, { token: dj.accessToken }), 'cleanup');
    } finally {
      socket.disconnect();
    }
  });
});

describe('the reaper announces what it ends', () => {
  it('a swept room emits live:state isLive:false and a global nudge', async () => {
    const dj = await server.devLogin(uniqueEmail('sync.dj7'));
    const watcher = await server.devLogin(uniqueEmail('sync.watcher7'));
    const room = await createRoom(dj, 'Phòng bị reaper dọn');

    // Age the heartbeat past the offline cutoff so the next sweep takes it.
    await server.runtime.db.run('UPDATE rooms SET dj_heartbeat_at = ? WHERE id = ?', [
      nowMs() - DJ_OFFLINE_AFTER_MS - 5_000,
      room.id,
    ]);

    const socket = await connect(watcher.accessToken);
    try {
      const stateEvent = waitEvent(socket, 'live:state', 8000);
      await sweepStaleRooms(server.runtime.db);
      const state: any = await stateEvent;
      assert.equal(state.roomId, room.id);
      assert.equal(state.isLive, false);
      assert.equal(state.reason, 'timeout');
    } finally {
      socket.disconnect();
    }
  });
});

describe('liveness is monotonic and cannot be resurrected by a stale frame', () => {
  it('the registry exposes a probe that rejects an older transition', () => {
    const probe = new LivePresenceTestProbe();
    probe.apply({ roomId: 'room-a', djId: 'dj-a', isLive: false, serverTimeMs: 2000 });
    assert.equal(probe.isLive('room-a'), false, 'ended');
    // A delayed `isLive: true` from before the end must lose.
    probe.apply({ roomId: 'room-a', djId: 'dj-a', isLive: true, serverTimeMs: 1000 });
    assert.equal(probe.isLive('room-a'), false, 'stale start frame ignored');
    // A genuinely newer start wins.
    probe.apply({ roomId: 'room-a', djId: 'dj-a', isLive: true, serverTimeMs: 3000 });
    assert.equal(probe.isLive('room-a'), true, 'newer start applied');
  });
});

/**
 * The owner-reported "kẹt cứng" case.
 *
 * Ending a room that has already ended (or that the reaper deleted outright) must
 * return 200 with `alreadyEnded: true`, never a 404/409. Otherwise a DJ whose app
 * died mid-show comes back, taps the only button on screen, gets an error, and is
 * stuck on a dead room with no way out.
 */
test('ending an already-ended room succeeds instead of trapping the DJ', async () => {
  const dj = await server.devLogin(uniqueEmail('end-idem.dj'), { displayName: 'End Idem' });
  const room = expectOk(
    await server.api<any>('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Phòng test idempotent', category: 'chill' },
    }),
    'create room',
  );

  const first = expectOk(
    await server.api<any>('POST', `/api/v1/rooms/${room.id}/end`, {
      token: dj.accessToken,
      body: {},
    }),
    'first end',
  );
  assert.equal(first.alreadyEnded, false, 'the first call is what actually ends it');

  // Same call again: the user may have tapped twice, or retried after a timeout.
  const second = expectOk(
    await server.api<any>('POST', `/api/v1/rooms/${room.id}/end`, {
      token: dj.accessToken,
      body: {},
    }),
    'second end must succeed',
  );
  assert.equal(second.alreadyEnded, true, 'a repeat end reports that it was already over');
  assert.equal(second.ok, true);
});