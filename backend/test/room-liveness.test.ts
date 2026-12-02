/**
 * The live-room bug the owner reported, pinned as tests.
 *
 * Symptom 1 — "tôi tắt sao ở máy khác vẫn thấy hiện và vào mặc dù" (I ended it,
 * yet another device still lists it and can still enter it). Two ways that
 * happened:
 *
 *   * `GET /rooms/:id` answered 200 for a room whose DJ's app was gone (row still
 *     `live`, heartbeat stale), so a cached card could still be opened;
 *   * `POST /rooms/:id/join` and the socket `room:join` only checked `status`,
 *     so the same stale room could be *entered* — the heartbeat filter existed
 *     on the list query and nowhere else.
 *
 * Symptom 2 — "tôi đã live cái thứ 2 nhưng vẫn hiện live đầu tiên" (I started a
 * second live but the first one still shows). The server did end the first room,
 * but nothing told devices that are neither in the room nor following the DJ:
 * `room:ended` goes to the room channel and to followers' user channels only.
 * `rooms:changed` is the global nudge that closes that gap, and it must fire on
 * start, on end and on reap.
 *
 * Symptom 3 — a live room that is merely quiet must NOT be treated as abandoned.
 * The reaper used to end every room 15 minutes after `started_at`, which is the
 * session start, not the last activity.
 */
import assert from 'node:assert/strict';
import { after, before, describe, it } from 'node:test';
import { nowMs } from '../src/lib/clock.ts';
import { DJ_OFFLINE_AFTER_MS, ROOM_MAX_DURATION_MS, sweepStaleRooms } from '../src/jobs/roomReaper.ts';
import { expectError, expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;

before(async () => {
  server = await startTestServer();
});

after(async () => {
  await server.close();
});

async function createRoom(dj: Session, title: string): Promise<{ id: string }> {
  return expectOk(
    await server.api<{ id: string }>('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title } }),
    `create ${title}`,
  );
}

/** Ages a room's heartbeat exactly as a killed app would leave it. */
async function staleHeartbeat(roomId: string): Promise<void> {
  await server.runtime.db.run('UPDATE rooms SET dj_heartbeat_at = ? WHERE id = ?', [
    nowMs() - DJ_OFFLINE_AFTER_MS - 5_000,
    roomId,
  ]);
}

describe('a room whose DJ is gone is neither visible nor enterable', () => {
  it('disappears from the list, is not readable, and cannot be joined', async () => {
    const dj = await server.devLogin(uniqueEmail('liveness.host'));
    const listener = await server.devLogin(uniqueEmail('liveness.listener'));
    const room = await createRoom(dj, 'Phòng sắp tắt');

    // While the DJ is alive everything works.
    expectOk(await server.api('GET', `/api/v1/rooms/${room.id}`, { token: listener.accessToken }), 'detail while live');
    const listed = expectOk<any>(await server.api('GET', '/api/v1/rooms?limit=50'), 'list while live');
    assert.ok(listed.items.some((item: any) => item.id === room.id), 'a live room must be listed');

    await staleHeartbeat(room.id);

    const hidden = expectOk<any>(await server.api('GET', '/api/v1/rooms?limit=50'), 'list after stale');
    assert.ok(
      !hidden.items.some((item: any) => item.id === room.id),
      'an abandoned room must not be listed',
    );

    // The two doors that used to stay open.
    expectError(
      await server.api('GET', `/api/v1/rooms/${room.id}`, { token: listener.accessToken }),
      410,
      'ROOM_ENDED',
      'detail of an abandoned room',
    );
    expectError(
      await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: listener.accessToken }),
      410,
      'ROOM_ENDED',
      'join an abandoned room',
    );
  });

  it('the DJ themselves can still read and re-enter their own room', async () => {
    // Their app coming back is what re-stamps the heartbeat; refusing them would
    // strand a room they could no longer end.
    const dj = await server.devLogin(uniqueEmail('liveness.owner'));
    const room = await createRoom(dj, 'Phòng của tôi');
    await staleHeartbeat(room.id);

    const detail = expectOk<any>(
      await server.api('GET', `/api/v1/rooms/${room.id}`, { token: dj.accessToken }),
      'owner detail',
    );
    assert.equal(detail.id, room.id);
    expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: dj.accessToken }), 'owner join');
  });

  it('an ended room keeps its detail readable for the recap', async () => {
    // `status: 'ended'` is the normal end state and the recap sheet reads it.
    // Only the *abandoned* live row is refused — do not over-tighten this.
    const dj = await server.devLogin(uniqueEmail('liveness.recap'));
    const room = await createRoom(dj, 'Phòng có hồi kết');
    expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/end`, { token: dj.accessToken }), 'end');

    const detail = expectOk<any>(
      await server.api('GET', `/api/v1/rooms/${room.id}`, { token: dj.accessToken }),
      'ended detail',
    );
    assert.equal(detail.status, 'ended');
  });
});

describe('starting a second live ends the first everywhere', () => {
  it('the first room is gone from the list and from detail for another device', async () => {
    // This is symptom 2 exactly: the second live must not leave the first one
    // visible to a device that is neither in the room nor following the DJ.
    const dj = await server.devLogin(uniqueEmail('replace.host'));
    const observer = await server.devLogin(uniqueEmail('replace.observer'));

    const first = await createRoom(dj, 'Live thứ nhất');
    const second = await createRoom(dj, 'Live thứ hai');
    assert.notEqual(first.id, second.id);

    const list = expectOk<any>(await server.api('GET', '/api/v1/rooms?limit=50'), 'list after replace');
    assert.ok(!list.items.some((item: any) => item.id === first.id), 'the replaced room must be gone from the list');
    assert.ok(list.items.some((item: any) => item.id === second.id), 'the new room must be listed');

    // The detail of a *properly* ended room stays readable — the recap sheet
    // needs its numbers. What must be impossible is getting into it.
    const detail = expectOk<any>(
      await server.api('GET', `/api/v1/rooms/${first.id}`, { token: observer.accessToken }),
      'detail of the replaced room',
    );
    assert.equal(detail.status, 'ended');
    expectError(
      await server.api('POST', `/api/v1/rooms/${first.id}/join`, { token: observer.accessToken }),
      410,
      'ROOM_ENDED',
      'join the replaced room',
    );
  });

  it('the replaced room is recorded as ended by the DJ, not silently dropped', async () => {
    const dj = await server.devLogin(uniqueEmail('replace.reason'));
    const first = await createRoom(dj, 'Phòng bị thay');
    await createRoom(dj, 'Phòng mới');

    const row = await server.runtime.db.one<{ status: string; end_reason: string | null }>(
      'SELECT status, end_reason FROM rooms WHERE id = ?',
      [first.id],
    );
    assert.equal(row?.status, 'ended');
    assert.equal(row?.end_reason, 'dj_ended');
  });
});

describe('the reaper only ends rooms nobody is keeping alive', () => {
  it('does not end a long quiet show just because it is old', async () => {
    // The old third predicate compared `started_at` to a 15-minute cutoff and
    // therefore ended every room a quarter of an hour in, alive or not.
    const dj = await server.devLogin(uniqueEmail('reaper.quiet'));
    const room = await createRoom(dj, 'Đêm nhạc dài');
    const startedAt = nowMs() - 60 * 60 * 1000; // an hour in
    await server.runtime.db.run('UPDATE rooms SET started_at = ?, dj_heartbeat_at = ? WHERE id = ?', [
      startedAt,
      nowMs(),
      room.id,
    ]);

    const reaped = await sweepStaleRooms(server.runtime.db);
    assert.ok(!reaped.some((item) => item.id === room.id), 'a heartbeating room must survive an hour in');

    const row = await server.runtime.db.one<{ status: string }>('SELECT status FROM rooms WHERE id = ?', [room.id]);
    assert.equal(row?.status, 'live');
  });

  it('still enforces the five-hour cap', async () => {
    const dj = await server.devLogin(uniqueEmail('reaper.cap'));
    const room = await createRoom(dj, 'Phòng quá dài');
    await server.runtime.db.run('UPDATE rooms SET started_at = ?, dj_heartbeat_at = ? WHERE id = ?', [
      nowMs() - ROOM_MAX_DURATION_MS - 60_000,
      nowMs(),
      room.id,
    ]);

    const reaped = await sweepStaleRooms(server.runtime.db);
    assert.ok(reaped.some((item) => item.id === room.id), 'the hard cap must still end a room');

    const row = await server.runtime.db.one<{ status: string; end_reason: string | null }>(
      'SELECT status, end_reason FROM rooms WHERE id = ?',
      [room.id],
    );
    assert.equal(row?.status, 'ended');
    assert.equal(row?.end_reason, 'timeout');
  });

  it('ends a room whose DJ stopped heartbeating', async () => {
    const dj = await server.devLogin(uniqueEmail('reaper.ghost'));
    const room = await createRoom(dj, 'Phòng ma');
    await staleHeartbeat(room.id);

    const reaped = await sweepStaleRooms(server.runtime.db);
    assert.ok(reaped.some((item) => item.id === room.id));
  });
});

describe('a present DJ keeps their room alive without doing anything', () => {
  it('refreshes the heartbeat of every live room whose DJ is still present', async () => {
    // The heartbeat used to be written only on join / renegotiation, so a calm
    // show silently crossed the two-minute window and was reaped mid-session.
    const { presence } = await import('../src/realtime/presence.ts');
    const { refreshPresentDjHeartbeats, touchDjHeartbeat } = await import('../src/services/rooms.ts');

    const dj = await server.devLogin(uniqueEmail('heartbeat.present'));
    const absentDj = await server.devLogin(uniqueEmail('heartbeat.absent'));
    const live = await createRoom(dj, 'Phòng đang phát');
    const idle = await createRoom(absentDj, 'Phòng không ai');

    // Both start from an old stamp inside the throttle window, so the refresh
    // has something meaningful to move.
    const old = nowMs() - 90_000;
    await server.runtime.db.run('UPDATE rooms SET dj_heartbeat_at = ? WHERE id = ?', [old, live.id]);
    await server.runtime.db.run('UPDATE rooms SET dj_heartbeat_at = ? WHERE id = ?', [old, idle.id]);

    presence.add(live.id, dj.user.id, { hidden: true });
    try {
      await refreshPresentDjHeartbeats(server.runtime.db);
    } finally {
      presence.remove(live.id, dj.user.id);
    }

    const liveRow = await server.runtime.db.one<{ dj_heartbeat_at: number }>(
      'SELECT dj_heartbeat_at FROM rooms WHERE id = ?',
      [live.id],
    );
    const idleRow = await server.runtime.db.one<{ dj_heartbeat_at: number }>(
      'SELECT dj_heartbeat_at FROM rooms WHERE id = ?',
      [idle.id],
    );
    assert.ok((liveRow?.dj_heartbeat_at ?? 0) > old, 'a present DJ must get a fresh heartbeat');
    assert.equal(idleRow?.dj_heartbeat_at, old, 'an absent DJ must not be kept alive');

    // And the throttle still holds: an immediate second refresh changes nothing.
    const stamp = liveRow!.dj_heartbeat_at;
    presence.add(live.id, dj.user.id, { hidden: true });
    try {
      await refreshPresentDjHeartbeats(server.runtime.db);
    } finally {
      presence.remove(live.id, dj.user.id);
    }
    const again = await server.runtime.db.one<{ dj_heartbeat_at: number }>(
      'SELECT dj_heartbeat_at FROM rooms WHERE id = ?',
      [live.id],
    );
    assert.equal(again?.dj_heartbeat_at, stamp, 'rewriting inside 30 s must be dropped');
    void touchDjHeartbeat;
  });
});
