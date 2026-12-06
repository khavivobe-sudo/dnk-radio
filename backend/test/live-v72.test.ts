/**
 * DNK Radio v7.2 — Backend Live comprehensive integration & unit tests.
 * Covers all 15 W1 Backend Live contracts & bug fixes.
 */
import assert from 'node:assert/strict';
import { after, before, describe, test } from 'node:test';
import { io as ioClient, type Socket } from 'socket.io-client';
import { loadConfig } from '../src/config.ts';
import { nowMs } from '../src/lib/clock.ts';
import { DJ_OFFLINE_AFTER_MS, sweepStaleRooms, sweepStaleSeats } from '../src/jobs/roomReaper.ts';
import { hasRoomBatcher } from '../src/realtime/broadcast.ts';
import { presence } from '../src/realtime/presence.ts';
import { ephemeralCount } from '../src/services/liveChat.ts';
import { vnPeriodStartMs } from '../src/services/rankings.ts';
import { scanScheduleReminders } from '../src/services/schedule.ts';
import { dispatchVietnamSmsOtp } from '../src/services/v6SuperApp.ts';
import {
  expectError,
  expectOk,
  startTestServer,
  uniqueEmail,
  verifyTestPhone,
  type Session,
  type TestServer,
} from './helpers.ts';

function waitEvent<T = any>(
  socket: Socket,
  event: string,
  predicate: (payload: T) => boolean = () => true,
  timeoutMs = 5000,
): Promise<T> {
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

async function connectSocket(baseUrl: string, token: string): Promise<Socket> {
  const socket = ioClient(baseUrl, {
    path: '/rt',
    auth: { token },
    transports: ['websocket'],
    reconnection: false,
    forceNew: true,
  });
  const ready = waitEvent(socket, 'session:ready', () => true, 5000);
  await new Promise<void>((resolve, reject) => {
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
  await ready;
  return socket;
}

async function joinRoomWs(socket: Socket, roomId: string): Promise<any> {
  const snapP = waitEvent(socket, 'room:snapshot', (p: any) => p?.room?.id === roomId, 5000);
  socket.emit('room:join', { roomId });
  return snapP;
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function emitChatAck(socket: Socket, payload: any, timeoutMs = 4000): Promise<any> {
  return new Promise((resolve, reject) => {
    socket.timeout(timeoutMs).emit('chat:send', payload, (err: unknown, response: any) => {
      if (err) reject(err);
      else resolve(response);
    });
  });
}

// ---------------------------------------------------------------------------
// Primary suite (default test server config)
// ---------------------------------------------------------------------------
describe('DNK Radio v7.2 Backend Live suite', () => {
  let server: TestServer;
  let admin: Session;
  const openSockets: Socket[] = [];

  const trackSocket = (s: Socket): Socket => {
    openSockets.push(s);
    return s;
  };

  before(async () => {
    server = await startTestServer();
    admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
  });

  after(async () => {
    for (const s of openSockets) s.disconnect();
    await server.close();
  });

  // 1. Reactions bug fix
  test('1. room:reaction broadcasts to other room members and excludes sender', async () => {
    const dj = await server.devLogin(uniqueEmail('v72.rx.dj'), { displayName: 'RX DJ' });
    const l1 = await server.devLogin(uniqueEmail('v72.rx.l1'), { displayName: 'RX L1' });
    const l2 = await server.devLogin(uniqueEmail('v72.rx.l2'), { displayName: 'RX L2' });

    const room = expectOk(
      await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Reactions Room' } }),
      'create rx room',
    );
    const s1 = trackSocket(await connectSocket(server.baseUrl, l1.accessToken));
    const s2 = trackSocket(await connectSocket(server.baseUrl, l2.accessToken));
    await joinRoomWs(s1, room.id);
    await joinRoomWs(s2, room.id);

    let senderEcho = false;
    s1.on('room:reaction', () => {
      senderEcho = true;
    });

    const receivedP = waitEvent(s2, 'room:reaction', (p: any) => p?.roomId === room.id);
    s1.emit('room:reaction', { roomId: room.id, emoji: '🔥', count: 3 });
    const received = await receivedP;

    assert.equal(received.roomId, room.id);
    assert.equal(received.userId, l1.user.id);
    assert.equal(received.emoji, '🔥');
    assert.equal(received.count, 3);
    await sleep(150);
    assert.equal(senderEcho, false, 'sender must not receive own reaction echo');
  });

  // 2. Kick / ban enforcement + nullish schemas
  test('2. kick evicts sockets, frees seat, emits room:kicked, enforces role_bans on WS join & chat:send, and accepts null reason', async () => {
    const dj = await server.devLogin(uniqueEmail('v72.kick.dj'), { displayName: 'Kick DJ' });
    const target = await server.devLogin(uniqueEmail('v72.kick.target'), { displayName: 'Kick Target' });
    const witness = await server.devLogin(uniqueEmail('v72.kick.witness'), { displayName: 'Kick Witness' });

    const room = expectOk(
      await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Kick Room' } }),
      'create kick room',
    );

    const sTarget = trackSocket(await connectSocket(server.baseUrl, target.accessToken));
    const sWitness = trackSocket(await connectSocket(server.baseUrl, witness.accessToken));
    await joinRoomWs(sTarget, room.id);
    await joinRoomWs(sWitness, room.id);

    // Put target on seat 0 first
    expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/seats/0/request`, { token: target.accessToken }),
      'target request seat',
    );
    expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/seats/0/accept`, {
        token: dj.accessToken,
        body: { userId: target.user.id },
      }),
      'dj accept target',
    );

    // Kick & ban with explicit `reason: null` (must not 400!)
    const kickedP = waitEvent(sTarget, 'room:kicked', (p: any) => p?.roomId === room.id);
    expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/kick`, {
        token: dj.accessToken,
        body: { userId: target.user.id, ban: true, reason: null },
      }),
      'kick with null reason',
    );
    const kicked = await kickedP;
    assert.equal(kicked.roomId, room.id);
    assert.equal(kicked.reason, null);
    assert.equal(kicked.by, dj.user.id);
    assert.equal(kicked.banned, true);

    // Seat was freed
    const detail = expectOk(await server.api('GET', `/api/v1/rooms/${room.id}`, { token: dj.accessToken }), 'detail');
    assert.equal(detail.seats[0].state, 'empty');

    // Kicked socket must no longer receive room chat broadcasts
    let leakedChat = false;
    sTarget.on('chat:message', (p: any) => {
      if (p?.message?.roomId === room.id) leakedChat = true;
    });
    const chatAck = await emitChatAck(sWitness, { roomId: room.id, type: 'text', text: 'After kick' });
    assert.ok(chatAck?.message?.id);
    await sleep(200);
    assert.equal(leakedChat, false, 'kicked user socket must have left the room channel');

    // Banned user cannot rejoin over WS
    const joinErrP = waitEvent(sTarget, 'error', (e: any) => e?.code === 'FORBIDDEN');
    sTarget.emit('room:join', { roomId: room.id });
    const joinErr = await joinErrP;
    assert.equal(joinErr.code, 'FORBIDDEN');

    // Banned user cannot auto-join via chat:send
    const chatErrAck = await emitChatAck(sTarget, { roomId: room.id, type: 'text', text: 'Bypass ban' });
    assert.equal(chatErrAck?.error?.code, 'FORBIDDEN');

    // Ending room with explicit `{ reason: null }` must succeed (no 400)
    expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/end`, {
        token: dj.accessToken,
        body: { reason: null },
      }),
      'end room with null reason',
    );
  });

  // 3. Multi-socket handover, 25s seat disconnect grace, room:ping
  test('3. multi-socket Wi-Fi->4G handover preserves presence, seat disconnect grace holds/frees seat, and room:ping touches presence', async () => {
    const prevGrace = process.env.SEAT_DISCONNECT_GRACE_MS;
    process.env.SEAT_DISCONNECT_GRACE_MS = '350';
    try {
      const dj = await server.devLogin(uniqueEmail('v72.ho.dj'), { displayName: 'HO DJ' });
      const guest = await server.devLogin(uniqueEmail('v72.ho.guest'), { displayName: 'HO Guest' });
      const watcher = await server.devLogin(uniqueEmail('v72.ho.watcher'), { displayName: 'HO Watcher' });

      const room = expectOk(
        await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Handover Room' } }),
        'create handover room',
      );
      const sWatcher = trackSocket(await connectSocket(server.baseUrl, watcher.accessToken));
      await joinRoomWs(sWatcher, room.id);

      // Guest connects socket 1 (Wi-Fi) and takes seat 0
      const sWifi = trackSocket(await connectSocket(server.baseUrl, guest.accessToken));
      await joinRoomWs(sWifi, room.id);
      expectOk(
        await server.api('POST', `/api/v1/rooms/${room.id}/seats/0/request`, { token: guest.accessToken }),
        'guest request seat',
      );
      expectOk(
        await server.api('POST', `/api/v1/rooms/${room.id}/seats/0/accept`, {
          token: dj.accessToken,
          body: { userId: guest.user.id },
        }),
        'dj accept guest',
      );

      // Handover: socket 2 (4G) joins BEFORE socket 1 disconnects
      const s4g = trackSocket(await connectSocket(server.baseUrl, guest.accessToken));
      await joinRoomWs(s4g, room.id);
      assert.equal(presence.userSocketCount(room.id, guest.user.id), 2);

      let leaveEvents = 0;
      sWatcher.on('room:viewer_leave', (p: any) => {
        if (p?.userId === guest.user.id) leaveEvents += 1;
      });
      sWifi.disconnect();
      await sleep(200);
      assert.equal(leaveEvents, 0, 'dropping first socket during handover must not emit viewer_leave');
      assert.equal(presence.isPresent(room.id, guest.user.id), true);

      // room:ping keeps presence fresh
      s4g.emit('room:ping', { roomId: room.id });
      await sleep(100);
      assert.equal(presence.isPresent(room.id, guest.user.id), true);

      // Now drop the LAST socket -> viewer_leave fires, but seat stays occupied during grace!
      const leaveP = waitEvent(sWatcher, 'room:viewer_leave', (p: any) => p?.userId === guest.user.id);
      s4g.disconnect();
      await leaveP;
      await sleep(100);
      const midGrace = expectOk(await server.api('GET', `/api/v1/rooms/${room.id}`, { token: dj.accessToken }), 'mid grace');
      assert.equal(midGrace.seats[0].state, 'occupied', 'seat must stay occupied during disconnect grace');

      // Rejoin BEFORE grace expires -> cancels grace timer and keeps seat!
      const sRejoin = trackSocket(await connectSocket(server.baseUrl, guest.accessToken));
      await joinRoomWs(sRejoin, room.id);
      await sleep(450);
      const afterRejoin = expectOk(await server.api('GET', `/api/v1/rooms/${room.id}`, { token: dj.accessToken }), 'after rejoin');
      assert.equal(afterRejoin.seats[0].state, 'occupied', 'rejoining before grace expiry must cancel seat eviction');

      // Disconnect again and DO NOT rejoin -> after grace expires, seat is freed!
      const freedP = waitEvent(
        sWatcher,
        'seat:update',
        (p: any) => p?.roomId === room.id && p?.seats?.[0]?.state === 'empty',
        3000,
      );
      sRejoin.disconnect();
      await freedP;
      const afterGrace = expectOk(await server.api('GET', `/api/v1/rooms/${room.id}`, { token: dj.accessToken }), 'after grace');
      assert.equal(afterGrace.seats[0].state, 'empty', 'seat must be freed once disconnect grace expires');
    } finally {
      if (prevGrace === undefined) delete process.env.SEAT_DISCONNECT_GRACE_MS;
      else process.env.SEAT_DISCONNECT_GRACE_MS = prevGrace;
    }
  });

  // 4. Reaper cleanup
  test('4. sweepStaleRooms cleans up presence, seats, ephemeral chat, room music, and batcher state', async () => {
    const dj = await server.devLogin(uniqueEmail('v72.reap.dj'), { displayName: 'Reap DJ' });
    const guest = await server.devLogin(uniqueEmail('v72.reap.guest'), { displayName: 'Reap Guest' });
    const room = expectOk(
      await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Reap Cleanup Room' } }),
      'create reap room',
    );
    const sGuest = trackSocket(await connectSocket(server.baseUrl, guest.accessToken));
    await joinRoomWs(sGuest, room.id);

    // Seat guest, set music, send chat + heart to populate every resource
    expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/seats/0/request`, { token: guest.accessToken }), 'req');
    expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/seats/0/accept`, {
        token: dj.accessToken,
        body: { userId: guest.user.id },
      }),
      'acc',
    );
    expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/music`, {
        token: dj.accessToken,
        body: { mediaUrl: '/uploads/reap.mp3', title: 'Reap Track', durationMs: 60_000 },
      }),
      'music',
    );
    await emitChatAck(sGuest, { roomId: room.id, type: 'text', text: 'before reap' });
    sGuest.emit('heart:send', { roomId: room.id, count: 2 });
    await sleep(50);

    assert.ok(presence.count(room.id) >= 1);
    assert.ok(ephemeralCount(room.id) >= 1);

    // Age heartbeat & sweep
    await server.runtime.db.run('UPDATE rooms SET dj_heartbeat_at = ? WHERE id = ?', [
      nowMs() - DJ_OFFLINE_AFTER_MS - 10_000,
      room.id,
    ]);
    const reaped = await sweepStaleRooms(server.runtime.db);
    assert.ok(reaped.some((r) => r.id === room.id));

    assert.equal(presence.count(room.id), 0, 'presence cleared');
    assert.equal(ephemeralCount(room.id), 0, 'ephemeral chat cleared');
    assert.equal(hasRoomBatcher(room.id), false, 'batcher state cleared');
    const musicRow = await server.runtime.db.one('SELECT * FROM room_music WHERE room_id = ?', [room.id]);
    assert.equal(musicRow, null, 'room_music cleared');
    const seatRow = await server.runtime.db.one<{ state: string; user_id: string | null }>(
      'SELECT state, user_id FROM seats WHERE room_id = ? AND seat_index = 0',
      [room.id],
    );
    assert.equal(seatRow?.state, 'empty', 'seat cleared');
    assert.equal(seatRow?.user_id, null);
  });

  // 5. 250ms Server Micro-Batching
  test('5. 250ms micro-batcher enforces Lane 0 zero-drop, Lane 1 cap of 20 chat/250ms, and Lane 2 500ms heart/reaction aggregation', async () => {
    const dj = await server.devLogin(uniqueEmail('v72.batch.dj'), { displayName: 'Batch DJ' });
    const senders: Session[] = [];
    for (let i = 0; i < 3; i++) {
      senders.push(await server.devLogin(uniqueEmail(`v72.batch.u${i}`), { displayName: `Batch U${i}` }));
    }
    const listener = await server.devLogin(uniqueEmail('v72.batch.l'), { displayName: 'Batch Listener' });

    const room = expectOk(
      await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Micro-Batch Room' } }),
      'create batch room',
    );
    const sListener = trackSocket(await connectSocket(server.baseUrl, listener.accessToken));
    await joinRoomWs(sListener, room.id);
    const senderSockets: Socket[] = [];
    for (const s of senders) {
      const sock = trackSocket(await connectSocket(server.baseUrl, s.accessToken));
      await joinRoomWs(sock, room.id);
      senderSockets.push(sock);
    }

    const batches: any[] = [];
    const individualChatIds = new Set<string>();
    sListener.on('room:batch', (frame: any) => {
      if (frame?.roomId === room.id) batches.push(frame);
    });
    sListener.on('chat:message', (payload: any) => {
      if (payload?.message?.roomId === room.id) individualChatIds.add(payload.message.id);
    });

    // Enqueue Lane 0 (moderation:update), Lane 1 (24 chat msgs across 3 users within 1 tick), and Lane 2 (hearts + reactions)
    expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/moderate`, {
        token: dj.accessToken,
        body: { listenOnly: true },
      }),
      'lane 0 moderation',
    );

    const sendPromises: Promise<any>[] = [];
    for (let i = 0; i < 24; i++) {
      const sock = senderSockets[i % senderSockets.length];
      sendPromises.push(emitChatAck(sock, { roomId: room.id, type: 'text', text: `msg-${i}` }));
    }
    await Promise.all(sendPromises);
    senderSockets[0].emit('heart:send', { roomId: room.id, count: 4 });
    senderSockets[1].emit('heart:send', { roomId: room.id, count: 6 });
    senderSockets[0].emit('room:reaction', { roomId: room.id, emoji: '❤️', count: 2 });
    senderSockets[1].emit('room:reaction', { roomId: room.id, emoji: '❤️', count: 3 });

    // Wait for >= 2 ticks (600ms) so Lane 0, Lane 1, and Lane 2 (500ms) all flush
    await sleep(750);

    assert.ok(batches.length >= 1, 'at least one room:batch frame must be emitted');
    for (const b of batches) {
      assert.equal(b.t, 'room:batch', 'exact client parser tag t=room:batch');
      assert.equal(typeof b.listenerCount, 'number');
      assert.ok(Array.isArray(b.priority));
      assert.ok(Array.isArray(b.chat));
      assert.ok(b.chat.length <= 20, `Lane 1 chat per 250ms tick capped at 20, got ${b.chat.length}`);
    }

    // Lane 0 zero-drop check
    const allPriority = batches.flatMap((b) => b.priority);
    assert.ok(
      allPriority.some((p: any) => p.kind === 'moderation:update' && p.payload?.listenOnly === true),
      'Lane 0 moderation:update must never be dropped',
    );

    // Every batched chat message id matches individual chat:message id (client dedupes cleanly!)
    const allBatchedChats = batches.flatMap((b) => b.chat);
    assert.ok(allBatchedChats.length >= 1);
    for (const line of allBatchedChats) {
      assert.ok(line.id && line.userId && line.displayName && line.kind === 'text');
      assert.ok(individualChatIds.has(line.id), 'batched chat id must match chat:message id for client dedupe');
    }

    // Lane 2 500ms aggregated hearts + reactions check
    const heartFrames = batches.filter((b) => b.hearts && b.hearts.delta > 0);
    assert.ok(heartFrames.length >= 1, 'Lane 2 500ms heart aggregation must flush');
    const summedDelta = heartFrames.reduce((acc, b) => acc + Number(b.hearts.delta), 0);
    assert.equal(summedDelta, 10, 'heart deltas must aggregate accurately');
    assert.equal(heartFrames[heartFrames.length - 1].hearts.total, 10);

    const reactionFrames = batches.filter((b) => b.reactions && b.reactions['❤️']);
    assert.ok(reactionFrames.length >= 1, 'Lane 2 500ms reaction aggregation must flush');
    const summedReactions = reactionFrames.reduce((acc, b) => acc + Number(b.reactions['❤️']), 0);
    assert.equal(summedReactions, 5);
  });

  // 6. Atomic Seat State Machine + empty removeSeat + chat-mute/mic-mute split + seat heartbeat reaper
  test('6. atomic seats: single pending request, monotonic seat_version, invite expiry, lock guard, empty remove no toast, chat/mic mute split, heartbeat reaper', async () => {
    const prevTtl = process.env.SEAT_INVITE_TTL_MS;
    process.env.SEAT_INVITE_TTL_MS = '150';
    try {
      const dj = await server.devLogin(uniqueEmail('v72.seat.dj'), { displayName: 'Seat DJ' });
      const g1 = await server.devLogin(uniqueEmail('v72.seat.g1'), { displayName: 'Seat G1' });
      const g2 = await server.devLogin(uniqueEmail('v72.seat.g2'), { displayName: 'Seat G2' });
      const room = expectOk(
        await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Atomic Seat Room' } }),
        'create seat room',
      );
      const sDj = trackSocket(await connectSocket(server.baseUrl, dj.accessToken));
      await joinRoomWs(sDj, room.id);

      const getVer = async (): Promise<number> => {
        const r = await server.runtime.db.one<{ seat_version: number }>('SELECT seat_version FROM rooms WHERE id = ?', [
          room.id,
        ]);
        return Number(r?.seat_version ?? 0);
      };

      const v0 = await getVer();
      // Remove on empty seat must NOT emit a "DJ đã rời ghế" toast!
      const toasts: any[] = [];
      sDj.on('room:toast', (t: any) => {
        if (t?.roomId === room.id) toasts.push(t);
      });
      expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/seats/0/remove`, { token: dj.accessToken }), 'remove empty');
      await sleep(150);
      assert.equal(toasts.length, 0, 'removeSeat on empty seat must NOT emit room:toast');

      // Single pending request per user per room
      expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/seats/0/request`, { token: g1.accessToken }), 'req 0');
      const v1 = await getVer();
      assert.ok(v1 > v0, 'seat_version must bump on request');

      const secondReq = await server.api('POST', `/api/v1/rooms/${room.id}/seats/1/request`, { token: g1.accessToken });
      expectError(secondReq, 409, 'CONFLICT', 'second pending seat request by same user must fail');

      // Invite g2 to seat 1 (must join first because sDj socket is active in room)
      const sG2 = trackSocket(await connectSocket(server.baseUrl, g2.accessToken));
      await joinRoomWs(sG2, room.id);

      // Locked seat blocks invite & accept
      expectOk(
        await server.api('POST', `/api/v1/rooms/${room.id}/seats/2/lock`, {
          token: dj.accessToken,
          body: { locked: true },
        }),
        'lock seat 2',
      );
      expectError(
        await server.api('POST', `/api/v1/rooms/${room.id}/seats/2/invite`, {
          token: dj.accessToken,
          body: { userId: g2.user.id },
        }),
        403,
        'SEAT_LOCKED',
        'invite on locked seat',
      );

      // Invite expiry after TTL (150ms)
      expectOk(
        await server.api('POST', `/api/v1/rooms/${room.id}/seats/1/invite`, {
          token: dj.accessToken,
          body: { userId: g2.user.id },
        }),
        'invite g2 to seat 1',
      );
      await sleep(220);
      const expiredAccept = await server.api('POST', `/api/v1/rooms/${room.id}/seats/1/accept`, {
        token: g2.accessToken,
        body: {},
      });
      expectError(expiredAccept, 409, 'INVITE_EXPIRED', 'expired invite must be rejected');

      // Fresh invite on seat 0 while g1 has pending request -> invite blocked (does not overwrite g1's pending request)
      expectError(
        await server.api('POST', `/api/v1/rooms/${room.id}/seats/0/invite`, {
          token: dj.accessToken,
          body: { userId: g2.user.id },
        }),
        409,
        'CONFLICT',
        'invite must not overwrite another user pending request',
      );

      // Accept g1 onto seat 0 -> bumps seat_version
      expectOk(
        await server.api('POST', `/api/v1/rooms/${room.id}/seats/0/accept`, {
          token: dj.accessToken,
          body: { userId: g1.user.id },
        }),
        'accept g1',
      );
      const v2 = await getVer();
      assert.ok(v2 > v1, 'seat_version must bump on accept');

      // Split chat-mute from mic-mute: g1 mutes mic -> DJ chat-mutes & chat-unmutes g1 -> mic stays muted!
      expectOk(
        await server.api('POST', `/api/v1/rooms/${room.id}/seats/0/mic`, {
          token: g1.accessToken,
          body: { muted: true },
        }),
        'g1 self-mute mic',
      );
      expectOk(
        await server.api('POST', `/api/v1/rooms/${room.id}/mute-user`, {
          token: dj.accessToken,
          body: { userId: g1.user.id, muted: true },
        }),
        'dj chat mute g1',
      );
      expectOk(
        await server.api('POST', `/api/v1/rooms/${room.id}/mute-user`, {
          token: dj.accessToken,
          body: { userId: g1.user.id, muted: false },
        }),
        'dj chat unmute g1',
      );
      const afterUnmute = expectOk(await server.api('GET', `/api/v1/rooms/${room.id}`, { token: dj.accessToken }), 'detail');
      assert.equal(afterUnmute.seats[0].micMuted, true, 'chat unmute must NOT flip seat mic_muted to false');

      // Seat heartbeat reaper: stale heartbeat while absent frees seat
      expectOk(
        await server.api('POST', `/api/v1/rooms/${room.id}/seats/0/heartbeat`, { token: g1.accessToken }),
        'g1 heartbeat',
      );
      await server.runtime.db.run('UPDATE seats SET last_heartbeat_at = ? WHERE room_id = ? AND seat_index = 0', [
        nowMs() - 60_000,
        room.id,
      ]);
      // Ensure g1 is not in presence -> reaper frees seat
      presence.remove(room.id, g1.user.id);
      const freedCount = await sweepStaleSeats(server.runtime.db);
      assert.equal(freedCount, 1, 'stale absent seated user must be freed by sweepStaleSeats');
      const afterReap = expectOk(await server.api('GET', `/api/v1/rooms/${room.id}`, { token: dj.accessToken }), 'after seat reap');
      assert.equal(afterReap.seats[0].state, 'empty');
      assert.ok((await getVer()) > v2, 'seat reaper must bump seat_version');
    } finally {
      if (prevTtl === undefined) delete process.env.SEAT_INVITE_TTL_MS;
      else process.env.SEAT_INVITE_TTL_MS = prevTtl;
    }
  });

  // 7. Room Managers
  test('7. room managers: DJ appoints max 3, managers moderate listeners, cannot target DJ or fellow managers', async () => {
    const dj = await server.devLogin(uniqueEmail('v72.mgr.dj'), { displayName: 'Mgr DJ' });
    const m1 = await server.devLogin(uniqueEmail('v72.mgr.1'), { displayName: 'Mgr 1' });
    const m2 = await server.devLogin(uniqueEmail('v72.mgr.2'), { displayName: 'Mgr 2' });
    const m3 = await server.devLogin(uniqueEmail('v72.mgr.3'), { displayName: 'Mgr 3' });
    const m4 = await server.devLogin(uniqueEmail('v72.mgr.4'), { displayName: 'Mgr 4' });
    const fan = await server.devLogin(uniqueEmail('v72.mgr.fan'), { displayName: 'Mgr Fan' });

    const room = expectOk(
      await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Managers Room' } }),
      'create mgr room',
    );
    const sFan = trackSocket(await connectSocket(server.baseUrl, fan.accessToken));
    await joinRoomWs(sFan, room.id);

    // Appoint 3 managers; room:update carries managerIds
    const updateP = waitEvent(sFan, 'room:update', (p: any) => p?.room?.managerIds?.includes(m1.user.id));
    const r1 = expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/managers/${m1.user.id}`, { token: dj.accessToken }),
      'add m1',
    );
    assert.deepEqual(r1.managerIds, [m1.user.id]);
    await updateP;

    expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/managers/${m2.user.id}`, { token: dj.accessToken }), 'add m2');
    const r3 = expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/managers/${m3.user.id}`, { token: dj.accessToken }),
      'add m3',
    );
    assert.equal(r3.managerIds.length, 3);

    // 4th manager rejected
    const r4 = await server.api('POST', `/api/v1/rooms/${room.id}/managers/${m4.user.id}`, { token: dj.accessToken });
    expectError(r4, 409, 'CONFLICT', 'max 3 managers');

    // Non-DJ (even a manager) cannot appoint managers
    expectError(
      await server.api('POST', `/api/v1/rooms/${room.id}/managers/${fan.user.id}`, { token: m1.accessToken }),
      403,
      'FORBIDDEN',
      'manager cannot appoint manager',
    );

    // Manager CAN lock chat, approve queue, lock seat, accept seat, host-mute fan, chat-mute fan, kick fan
    expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/moderate`, {
        token: m1.accessToken,
        body: { chatLocked: true },
      }),
      'manager lock chat',
    );
    expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/moderate`, {
        token: m1.accessToken,
        body: { chatLocked: false },
      }),
      'manager unlock chat',
    );
    const q = expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/queue`, { token: fan.accessToken }), 'fan queue');
    expectOk(await server.api('POST', `/api/v1/rooms/queue/${q.entry.id}/approve`, { token: m1.accessToken }), 'm1 approve queue');
    expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/seats/0/host-mute`, {
        token: m1.accessToken,
        body: { muted: true },
      }),
      'm1 host mute fan',
    );
    expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/mute-user`, {
        token: m1.accessToken,
        body: { userId: fan.user.id, muted: true },
      }),
      'm1 mute fan',
    );

    // Put m2 on seat 1 -> m1 CANNOT kick, mute, remove, or host-mute DJ or m2 (403)!
    expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/seats/1/request`, { token: m2.accessToken }), 'm2 req seat 1');
    expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/seats/1/accept`, {
        token: dj.accessToken,
        body: { userId: m2.user.id },
      }),
      'dj accept m2',
    );
    for (const targetId of [dj.user.id, m2.user.id]) {
      expectError(
        await server.api('POST', `/api/v1/rooms/${room.id}/kick`, {
          token: m1.accessToken,
          body: { userId: targetId },
        }),
        403,
        'FORBIDDEN',
        'manager cannot kick dj/manager',
      );
      expectError(
        await server.api('POST', `/api/v1/rooms/${room.id}/mute-user`, {
          token: m1.accessToken,
          body: { userId: targetId, muted: true },
        }),
        403,
        'FORBIDDEN',
        'manager cannot mute dj/manager',
      );
    }
    expectError(
      await server.api('POST', `/api/v1/rooms/${room.id}/seats/1/remove`, { token: m1.accessToken }),
      403,
      'FORBIDDEN',
      'manager cannot remove fellow manager from seat',
    );
    expectError(
      await server.api('POST', `/api/v1/rooms/${room.id}/seats/1/host-mute`, {
        token: m1.accessToken,
        body: { muted: true },
      }),
      403,
      'FORBIDDEN',
      'manager cannot host-mute fellow manager',
    );

    // Manager CAN kick regular fan
    expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/kick`, {
        token: m1.accessToken,
        body: { userId: fan.user.id, ban: false },
      }),
      'm1 kick fan',
    );

    // DJ revokes m1
    const afterDel = expectOk(
      await server.api('DELETE', `/api/v1/rooms/${room.id}/managers/${m1.user.id}`, { token: dj.accessToken }),
      'remove m1',
    );
    assert.ok(!afterDel.managerIds.includes(m1.user.id));
    expectError(
      await server.api('POST', `/api/v1/rooms/${room.id}/moderate`, {
        token: m1.accessToken,
        body: { chatLocked: true },
      }),
      403,
      'FORBIDDEN',
      'revoked manager cannot moderate',
    );
  });

  // 9. Soundboard & Word-Chain authorization + rate limit
  test('9. soundboard & word-chain enforce live room, role/presence authorization, and word-chain rate limit', async () => {
    const dj = await server.devLogin(uniqueEmail('v72.sb.dj'), { displayName: 'SB DJ' });
    const listener = await server.devLogin(uniqueEmail('v72.sb.l'), { displayName: 'SB Listener' });
    const outsider = await server.devLogin(uniqueEmail('v72.sb.out'), { displayName: 'SB Outsider' });
    const room = expectOk(
      await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'SB Room' } }),
      'create sb room',
    );
    expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: listener.accessToken }), 'listener join');

    // Outsider rejected on both
    expectError(
      await server.api('POST', `/api/v1/v6/rooms/${room.id}/soundboard`, {
        token: outsider.accessToken,
        body: { fxCode: 'applause' },
      }),
      403,
      'FORBIDDEN',
      'outsider soundboard',
    );
    expectError(
      await server.api('POST', `/api/v1/v6/rooms/${room.id}/minigame/word-chain`, {
        token: outsider.accessToken,
        body: { phrase: 'mưa đêm' },
      }),
      403,
      'FORBIDDEN',
      'outsider word-chain',
    );

    // Present unseated listener: forbidden on soundboard, allowed on word-chain
    expectError(
      await server.api('POST', `/api/v1/v6/rooms/${room.id}/soundboard`, {
        token: listener.accessToken,
        body: { fxCode: 'applause' },
      }),
      403,
      'FORBIDDEN',
      'unseated listener soundboard',
    );
    expectOk(
      await server.api('POST', `/api/v1/v6/rooms/${room.id}/minigame/word-chain`, {
        token: listener.accessToken,
        body: { phrase: 'đêm mưa' },
      }),
      'present listener word-chain',
    );

    // Word-chain burst rate limit (>5 rapid calls -> 429)
    let got429 = false;
    for (let i = 0; i < 6; i++) {
      const res = await server.api('POST', `/api/v1/v6/rooms/${room.id}/minigame/word-chain`, {
        token: listener.accessToken,
        body: { phrase: `từ ${i}` },
      });
      if (res.status === 429) {
        got429 = true;
        break;
      }
    }
    assert.equal(got429, true, 'word-chain must rate-limit rapid spam with 429');

    // DJ can trigger soundboard; ended room returns 410
    expectOk(
      await server.api('POST', `/api/v1/v6/rooms/${room.id}/soundboard`, {
        token: dj.accessToken,
        body: { fxCode: 'lofi_rain' },
      }),
      'dj soundboard',
    );
    expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/end`, { token: dj.accessToken }), 'end sb room');
    expectError(
      await server.api('POST', `/api/v1/v6/rooms/${room.id}/soundboard`, {
        token: dj.accessToken,
        body: { fxCode: 'lofi_rain' },
      }),
      410,
      'ROOM_ENDED',
      'ended room soundboard',
    );
  });

  // 10. v6 payload fixes
  test('10. v6 payloads include flat fields on gift:vap_pag, following-live, and moments-24h', async () => {
    const dj = await server.devLogin(uniqueEmail('v72.v6.dj'), { displayName: 'V6 DJ Flat' });
    const fan = await server.devLogin(uniqueEmail('v72.v6.fan'), { displayName: 'V6 Fan Flat' });
    await verifyTestPhone(server, dj.accessToken, '0901119901');
    await verifyTestPhone(server, fan.accessToken, '0901119902');

    // Mutual follow + same team
    expectOk(await server.api('POST', `/api/v1/users/${dj.user.id}/follow`, { token: fan.accessToken }), 'f1');
    expectOk(await server.api('POST', `/api/v1/users/${fan.user.id}/follow`, { token: dj.accessToken }), 'f2');
    const team = expectOk(
      await server.api('POST', '/api/v1/v6/teams', {
        token: dj.accessToken,
        body: { code: 'V72TEAM', name: 'Team V72', badgeLabel: 'V72' },
      }),
      'create team',
    );
    expectOk(await server.api('POST', `/api/v1/v6/teams/${team.id}/join`, { token: fan.accessToken }), 'join team');
    expectOk(
      await server.api('POST', `/api/v1/admin/users/${fan.user.id}/diamonds`, {
        token: admin.accessToken,
        body: { amount: 5000, note: 'v6 payload test' },
      }),
      'grant diamonds',
    );

    const room = expectOk(
      await server.api('POST', '/api/v1/rooms', {
        token: dj.accessToken,
        body: { title: 'V6 Live Flat Room', topic: 'Lofi' },
      }),
      'create room',
    );
    const sFan = trackSocket(await connectSocket(server.baseUrl, fan.accessToken));
    await joinRoomWs(sFan, room.id);

    // 10a. gift:vap_pag socket + REST flat fields + sameTeamBonusApplied
    const sockGiftP = waitEvent(sFan, 'gift:vap_pag', (p: any) => p?.roomId === room.id);
    const giftRes = expectOk(
      await server.api('POST', '/api/v1/v6/gifts/vap-pag/send', {
        token: fan.accessToken,
        body: {
          roomId: room.id,
          receiverId: dj.user.id,
          giftCode: 'gift_bicycle',
          count: 2,
          idempotencyKey: `v72-vap-${Date.now()}`,
        },
      }),
      'send vap gift',
    );
    assert.ok(typeof giftRes.eventId === 'string' && giftRes.eventId.length > 0);
    assert.equal(giftRes.sameTeamBonusApplied, true);
    assert.equal(giftRes.senderId, fan.user.id);
    assert.equal(giftRes.senderName, 'V6 Fan Flat');
    assert.equal(giftRes.diamonds, 20);

    const sockGift = await sockGiftP;
    assert.equal(sockGift.eventId, giftRes.eventId);
    assert.equal(sockGift.senderId, fan.user.id);
    assert.equal(sockGift.senderName, 'V6 Fan Flat');
    assert.equal(sockGift.diamonds, 20);
    assert.equal(sockGift.sender.id, fan.user.id);

    // 10b. following-live flat fields + nested dj
    const fl = expectOk(await server.api('GET', '/api/v1/v6/presence/following-live', { token: fan.accessToken }), 'fl');
    const flItem = fl.items.find((i: any) => i.roomId === room.id);
    assert.ok(flItem);
    assert.equal(flItem.userId, dj.user.id);
    assert.equal(flItem.displayName, 'V6 DJ Flat');
    assert.equal(flItem.roomTitle, 'V6 Live Flat Room');
    assert.ok(typeof flItem.aiTopicSummary === 'string' && flItem.aiTopicSummary.length > 0);
    assert.equal(flItem.dj.id, dj.user.id);

    // 10c. moments-24h flat fields + nested author
    expectOk(
      await server.api('POST', '/api/v1/v6/moments-24h', {
        token: dj.accessToken,
        body: { mediaUrl: 'https://cdn.dnkradio.app/m72.webp', caption: 'V72 moment' },
      }),
      'post moment',
    );
    const moments = expectOk(await server.api('GET', '/api/v1/v6/moments-24h/feed', { token: fan.accessToken }), 'moments');
    const mItem = moments.items.find((i: any) => i.caption === 'V72 moment');
    assert.ok(mItem);
    assert.equal(mItem.userId, dj.user.id);
    assert.equal(mItem.displayName, 'V6 DJ Flat');
    assert.equal(mItem.authorName, 'V6 DJ Flat');
    assert.equal(mItem.author.id, dj.user.id);
  });

  // 11 & 13. Gift leaderboard paid_diamonds accuracy + DJ/Fan Rankings + Top Fans
  test('11 & 13. gift leaderboard uses paid_diamonds; DJ/Fan rankings & top-fans aggregate paid diamonds with VN calendar boundaries', async () => {
    // Verify Asia/Ho_Chi_Minh (UTC+7) calendar boundary math directly:
    // 2026-05-15T18:00:00Z is 2026-05-16 01:00:00+07:00 (Saturday)
    const sampleUtc = Date.UTC(2026, 4, 15, 18, 0, 0);
    assert.equal(vnPeriodStartMs('day', sampleUtc), Date.UTC(2026, 4, 15, 17, 0, 0), 'VN day boundary is 17:00 UTC');
    assert.equal(vnPeriodStartMs('week', sampleUtc), Date.UTC(2026, 4, 10, 17, 0, 0), 'VN ISO week starts Monday 00:00+07');
    assert.equal(vnPeriodStartMs('month', sampleUtc), Date.UTC(2026, 3, 30, 17, 0, 0), 'VN month starts 1st 00:00+07');

    const dj = await server.devLogin(uniqueEmail('v72.rank.dj'), { displayName: 'Rank DJ' });
    const whale = await server.devLogin(uniqueEmail('v72.rank.whale'), { displayName: 'Rank Whale' });
    const fan2 = await server.devLogin(uniqueEmail('v72.rank.fan2'), { displayName: 'Rank Fan 2' });
    const room = expectOk(
      await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Ranking Room' } }),
      'create rank room',
    );
    expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: whale.accessToken }), 'whale join');
    expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: fan2.accessToken }), 'fan2 join');

    // v8.0.0: VIP tier grows strictly from verified recharges and never grants gift discount arbitrage (discountPct = 0)
    await server.runtime.db.run('UPDATE users SET vip_recharged_diamonds = 100, vip_points = 6000, vip_tier = 3 WHERE id = ?', [whale.user.id]);
    expectOk(
      await server.api('POST', `/api/v1/admin/users/${whale.user.id}/diamonds`, {
        token: admin.accessToken,
        body: { amount: 50_000, note: 'rank test' },
      }),
      'grant whale',
    );
    expectOk(
      await server.api('POST', `/api/v1/admin/users/${fan2.user.id}/diamonds`, {
        token: admin.accessToken,
        body: { amount: 50_000, note: 'rank test' },
      }),
      'grant fan2',
    );

    // Whale sends VIP gift at full catalog price (0% discount — anti-arbitrage v8.0.0)
    const sentWhale = expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/gifts`, {
        token: whale.accessToken,
        body: { giftCode: 'gift_campfire_meteor_vip', receiverId: dj.user.id, count: 1 },
      }),
      'whale send solar',
    );
    assert.equal(sentWhale.event.discountPct, 0);
    const paidByWhale = Number(sentWhale.event.paidDiamonds);
    assert.equal(paidByWhale, Number(sentWhale.event.gift.diamonds), 'v8.0.0 charges exact catalog price with 0% discount arbitrage');

    // Fan2 sends smaller gift
    const sentFan2 = expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/gifts`, {
        token: fan2.accessToken,
        body: { giftCode: 'gift_countryside_couple', receiverId: dj.user.id, count: 1 },
      }),
      'fan2 send aurora',
    );
    const paidByFan2 = Number(sentFan2.event.paidDiamonds);

    // Gift leaderboard must report exact paid_diamonds for whale, not undiscounted catalog price!
    const lb = expectOk(
      await server.api('GET', `/api/v1/rooms/${room.id}/gift-leaderboard?limit=10`, { token: dj.accessToken }),
      'gift leaderboard',
    );
    const whaleLb = lb.items.find((i: any) => i.user.id === whale.user.id);
    assert.equal(whaleLb.diamonds, paidByWhale, 'gift leaderboard must sum paid_diamonds');

    // DJ rankings, Fan rankings, and Top Fans for this DJ
    const djRank = expectOk(await server.api('GET', '/api/v1/rankings/djs?period=day&limit=50'), 'dj rankings');
    const djEntry = djRank.items.find((i: any) => i.user.id === dj.user.id);
    assert.ok(djEntry, 'DJ must appear in daily rankings');
    assert.equal(djEntry.diamonds, paidByWhale + paidByFan2);
    assert.equal(djEntry.giftCount, 2);
    assert.equal(typeof djEntry.rank, 'number');

    const fanRank = expectOk(await server.api('GET', '/api/v1/rankings/fans?period=week&limit=50'), 'fan rankings');
    const whaleEntry = fanRank.items.find((i: any) => i.user.id === whale.user.id);
    assert.ok(whaleEntry);
    assert.equal(whaleEntry.diamonds, paidByWhale);
    assert.equal(whaleEntry.giftCount, 1);

    const topFans = expectOk(await server.api('GET', `/api/v1/users/${dj.user.id}/top-fans?limit=10`), 'top fans');
    assert.equal(topFans.items.length, 2);
    assert.equal(topFans.items[0].rank, 1);
    assert.equal(topFans.items[0].user.id, whale.user.id);
    assert.equal(topFans.items[0].diamonds, paidByWhale);
    assert.equal(topFans.items[1].rank, 2);
    assert.equal(topFans.items[1].user.id, fan2.user.id);
    assert.equal(topFans.items[1].diamonds, paidByFan2);
  });

  // 12. Rooms list filtering & sorting
  test('12. GET /api/v1/rooms supports normalized topic filter and sort=popular|new|listeners', async () => {
    const dj1 = await server.devLogin(uniqueEmail('v72.sort.dj1'), { displayName: 'Sort DJ 1' });
    const dj2 = await server.devLogin(uniqueEmail('v72.sort.dj2'), { displayName: 'Sort DJ 2' });
    const dj3 = await server.devLogin(uniqueEmail('v72.sort.dj3'), { displayName: 'Sort DJ 3' });
    const l1 = await server.devLogin(uniqueEmail('v72.sort.l1'));
    const l2 = await server.devLogin(uniqueEmail('v72.sort.l2'));

    const r1 = expectOk(
      await server.api('POST', '/api/v1/rooms', {
        token: dj1.accessToken,
        body: { title: 'Sort Popular', topic: 'Nhạc cổ phong' },
      }),
      'r1',
    );
    await sleep(30);
    const r2 = expectOk(
      await server.api('POST', '/api/v1/rooms', {
        token: dj2.accessToken,
        body: { title: 'Sort Listeners', topic: 'Tâm sự đêm khuya' },
      }),
      'r2',
    );
    await sleep(30);
    const r3 = expectOk(
      await server.api('POST', '/api/v1/rooms', {
        token: dj3.accessToken,
        body: { title: 'Sort Newest', topic: 'Tâm sự đêm khuya' },
      }),
      'r3',
    );

    // r1 gets high score; r2 gets 2 live listeners; r3 is newest
    await server.runtime.db.run('UPDATE rooms SET score = 999999 WHERE id = ?', [r1.id]);
    await server.runtime.db.run('UPDATE rooms SET started_at = ? WHERE id = ?', [nowMs() + 50_000, r3.id]);
    expectOk(await server.api('POST', `/api/v1/rooms/${r2.id}/join`, { token: l1.accessToken }), 'l1 join r2');
    expectOk(await server.api('POST', `/api/v1/rooms/${r2.id}/join`, { token: l2.accessToken }), 'l2 join r2');

    // Topic filter: normalized slug & exact Vietnamese match
    const bySlug = expectOk(await server.api('GET', '/api/v1/rooms?topic=nhac-co-phong'), 'topic slug');
    assert.ok(bySlug.items.some((r: any) => r.id === r1.id));
    assert.ok(!bySlug.items.some((r: any) => r.id === r2.id));

    const byExact = expectOk(
      await server.api('GET', `/api/v1/rooms?topic=${encodeURIComponent('Tâm sự đêm khuya')}`),
      'topic exact',
    );
    assert.ok(byExact.items.some((r: any) => r.id === r2.id));
    assert.ok(byExact.items.some((r: any) => r.id === r3.id));
    assert.ok(!byExact.items.some((r: any) => r.id === r1.id));

    // Sort orders (filter to the 3 rooms created by this test so concurrent rooms from earlier tests don't skew index 0)
    const ids = new Set([r1.id, r2.id, r3.id]);
    const popular = expectOk(await server.api('GET', '/api/v1/rooms?sort=popular&limit=50'), 'sort popular');
    const popIds = popular.items.map((r: any) => r.id).filter((id: string) => ids.has(id));
    assert.equal(popIds[0], r1.id, 'popular sorts by score DESC');

    const newest = expectOk(await server.api('GET', '/api/v1/rooms?sort=new&limit=50'), 'sort new');
    const newIds = newest.items.map((r: any) => r.id).filter((id: string) => ids.has(id));
    assert.equal(newIds[0], r3.id, 'new sorts by started_at DESC');

    const listeners = expectOk(await server.api('GET', '/api/v1/rooms?sort=listeners&limit=50'), 'sort listeners');
    const lisIds = listeners.items.map((r: any) => r.id).filter((id: string) => ids.has(id));
    assert.equal(lisIds[0], r2.id, 'listeners sorts by live presence count DESC');
    assert.equal(lisIds[1], r1.id, 'listeners tie-breaks by score DESC');
  });

  // 14. Schedule upgrades
  test('14. schedule: coverUrl, upcoming endpoint, remind toggle, VN-TZ subscriber reminders, and createRoom auto-links ±30m schedule', async () => {
    const dj = await server.devLogin(uniqueEmail('v72.sched.dj'), { displayName: 'Sched DJ' });
    const fan = await server.devLogin(uniqueEmail('v72.sched.fan'), { displayName: 'Sched Fan' });
    const sFan = trackSocket(await connectSocket(server.baseUrl, fan.accessToken));

    const scheduledAt = new Date(Date.now() + 10 * 60_000).toISOString();
    const created = expectOk(
      await server.api('POST', '/api/v1/rooms/schedule', {
        token: dj.accessToken,
        body: {
          title: 'Show Lofi Cuối Tuần',
          scheduledAt,
          topic: 'Lofi',
          coverUrl: 'https://cdn.dnkradio.app/covers/lofi.webp',
        },
      }),
      'create schedule',
    );
    const schedId = created.schedule.id;
    assert.equal(created.schedule.coverUrl, 'https://cdn.dnkradio.app/covers/lofi.webp');
    assert.equal(created.schedule.subscriberCount, 0);
    assert.equal(created.schedule.subscribedByMe, false);
    assert.equal(created.schedule.roomId, null);

    // Toggle subscribe ON -> OFF -> ON
    const sub1 = expectOk(
      await server.api('POST', `/api/v1/rooms/schedule/${schedId}/remind`, { token: fan.accessToken }),
      'remind on',
    );
    assert.deepEqual(sub1, { subscribed: true, subscriberCount: 1 });

    const upcomingAuthed = expectOk(
      await server.api('GET', '/api/v1/rooms/schedule/upcoming?limit=20', { token: fan.accessToken }),
      'upcoming authed',
    );
    const found = upcomingAuthed.items.find((i: any) => i.id === schedId);
    assert.ok(found);
    assert.equal(found.subscribedByMe, true);
    assert.equal(found.subscriberCount, 1);
    assert.equal(found.coverUrl, 'https://cdn.dnkradio.app/covers/lofi.webp');

    const sub2 = expectOk(
      await server.api('POST', `/api/v1/rooms/schedule/${schedId}/remind`, { token: fan.accessToken }),
      'remind off',
    );
    assert.deepEqual(sub2, { subscribed: false, subscriberCount: 0 });
    expectOk(
      await server.api('POST', `/api/v1/rooms/schedule/${schedId}/remind`, { token: fan.accessToken }),
      'remind on again',
    );

    // scanScheduleReminders notifies subscriber too
    const remSocketP = waitEvent(sFan, 'schedule:reminder', (p: any) => p?.schedule?.id === schedId);
    const sent = await scanScheduleReminders(server.runtime.db);
    assert.ok(sent >= 1);
    await remSocketP;

    // DJ opens room within ±30 min -> marks schedule 'live', sets room_id, notifies subscriber!
    const liveAlertP = waitEvent(sFan, 'schedule:live', (p: any) => p?.scheduleId === schedId);
    const room = expectOk(
      await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Show Lofi Đã Lên Sóng' } }),
      'dj create room matching schedule',
    );
    const liveAlert = await liveAlertP;
    assert.equal(liveAlert.roomId, room.id);

    const row = await server.runtime.db.one<{ status: string; room_id: string | null }>(
      'SELECT status, room_id FROM room_schedule WHERE id = ?',
      [schedId],
    );
    assert.equal(row?.status, 'live');
    assert.equal(row?.room_id, room.id);
  });
});

// ---------------------------------------------------------------------------
// 8. Decree 147 enforced on Live UGC + Pluggable SMS + production downgrade warning
// ---------------------------------------------------------------------------
describe('8. Decree 147 live UGC enforcement & pluggable SMS', () => {
  let server: TestServer;
  const sockets: Socket[] = [];

  before(async () => {
    server = await startTestServer({ env: { DECREE147_ENFORCE: 'true' } });
  });

  after(async () => {
    for (const s of sockets) s.disconnect();
    await server.close();
  });

  test('blocks unverified users on createRoom, requestSeat, acceptSeat, and WS chat:send; passes after OTP', async () => {
    const dj = await server.devLogin(uniqueEmail('v72.d147.dj'), { displayName: 'D147 DJ' });
    const guest = await server.devLogin(uniqueEmail('v72.d147.guest'), { displayName: 'D147 Guest' });

    // Unverified DJ cannot create room -> 403 with details.decree147 = 'PHONE_OTP_REQUIRED'
    const blockedRoom = await server.api('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Blocked Room' },
    });
    assert.equal(blockedRoom.status, 403);
    assert.equal(blockedRoom.body?.error?.details?.decree147, 'PHONE_OTP_REQUIRED');

    // Verify DJ -> createRoom succeeds
    await verifyTestPhone(server, dj.accessToken, '0905551111');
    const room = expectOk(
      await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'D147 Verified Room' } }),
      'verified create room',
    );

    // Unverified guest blocked on requestSeat
    const blockedSeatReq = await server.api('POST', `/api/v1/rooms/${room.id}/seats/0/request`, {
      token: guest.accessToken,
    });
    assert.equal(blockedSeatReq.status, 403);
    assert.equal(blockedSeatReq.body?.error?.details?.decree147, 'PHONE_OTP_REQUIRED');

    // Unverified guest invited by DJ -> blocked on acceptSeat too
    expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/seats/1/invite`, {
        token: dj.accessToken,
        body: { userId: guest.user.id },
      }),
      'invite unverified guest',
    );
    const blockedSeatAccept = await server.api('POST', `/api/v1/rooms/${room.id}/seats/1/accept`, {
      token: guest.accessToken,
      body: {},
    });
    assert.equal(blockedSeatAccept.status, 403);
    assert.equal(blockedSeatAccept.body?.error?.details?.decree147, 'PHONE_OTP_REQUIRED');

    // Unverified guest blocked on WS chat:send -> error event AND ack carry details.decree147
    const sGuest = await connectSocket(server.baseUrl, guest.accessToken);
    sockets.push(sGuest);
    await joinRoomWs(sGuest, room.id);

    const errP = waitEvent(sGuest, 'error', (e: any) => e?.details?.decree147 === 'PHONE_OTP_REQUIRED');
    const chatAck = await emitChatAck(sGuest, { roomId: room.id, type: 'text', text: 'Chưa xác thực' });
    const errEvt = await errP;
    assert.equal(errEvt.code, 'FORBIDDEN');
    assert.equal(errEvt.details.decree147, 'PHONE_OTP_REQUIRED');
    assert.equal(chatAck?.error?.details?.decree147, 'PHONE_OTP_REQUIRED');

    // Verify guest phone -> seat request, invite accept, and WS chat all succeed!
    await verifyTestPhone(server, guest.accessToken, '0905552222');
    expectOk(
      await server.api('POST', `/api/v1/rooms/${room.id}/seats/1/accept`, {
        token: guest.accessToken,
        body: {},
      }),
      'verified guest accept invite',
    );
    const okAck = await emitChatAck(sGuest, { roomId: room.id, type: 'text', text: 'Đã xác thực OTP!' });
    assert.ok(okAck?.message?.id);
  });

  test('pluggable SMS helper dispatches twilio/esms and prod config sets decree147DowngradedWarning when SMS_PROVIDER=none', async () => {
    const noneRes = await dispatchVietnamSmsOtp({ smsProvider: 'none' }, '+84901234567', '123456');
    assert.deepEqual(noneRes, { dispatched: false, provider: 'none' });

    const calls: Array<{ url: string; init?: RequestInit }> = [];
    const mockFetch = (async (url: string | URL | Request, init?: RequestInit) => {
      calls.push({ url: String(url), init });
      return new Response(JSON.stringify({ ok: true }), { status: 200 });
    }) as typeof fetch;

    const prevSid = process.env.TWILIO_ACCOUNT_SID;
    const prevTok = process.env.TWILIO_AUTH_TOKEN;
    const prevFrom = process.env.TWILIO_FROM_NUMBER;
    try {
      process.env.TWILIO_ACCOUNT_SID = 'AC_test_123';
      process.env.TWILIO_AUTH_TOKEN = 'tok_test_456';
      process.env.TWILIO_FROM_NUMBER = '+15551234567';
      const tw = await dispatchVietnamSmsOtp({ smsProvider: 'twilio' }, '+84901234567', '654321', mockFetch);
      assert.deepEqual(tw, { dispatched: true, provider: 'twilio' });
      assert.match(calls[0].url, /api\.twilio\.com\/2010-04-01\/Accounts\/AC_test_123\/Messages\.json/);
    } finally {
      if (prevSid === undefined) delete process.env.TWILIO_ACCOUNT_SID;
      else process.env.TWILIO_ACCOUNT_SID = prevSid;
      if (prevTok === undefined) delete process.env.TWILIO_AUTH_TOKEN;
      else process.env.TWILIO_AUTH_TOKEN = prevTok;
      if (prevFrom === undefined) delete process.env.TWILIO_FROM_NUMBER;
      else process.env.TWILIO_FROM_NUMBER = prevFrom;
    }

    // Production without SMS_PROVIDER auto-downgrades DECREE147_ENFORCE with warning flag
    const prodCfg = loadConfig({
      NODE_ENV: 'production',
      PUBLIC_BASE_URL: 'https://api.dnkradio.app',
      JWT_ACCESS_SECRET: 'prod-access-secret-0123456789abcdef0123456789abcdef',
      JWT_REFRESH_SECRET: 'prod-refresh-secret-0123456789abcdef0123456789abcdef',
      ENABLE_DEV_LOGIN: 'false',
      ADMIN_THUYDUY_PASSWORD: 'ProdPassword123!',
      ADMIN_CHUBOSUA_PASSWORD: 'ProdPassword456!',
      JWT_ADMIN_PORTAL_SECRET: 'prod-admin-portal-jwt-secret-0123456789abcdef',
      ADMIN_PORTAL_TOTP_SECRET: 'KRSXG5CTMVRXEZLUKN2XAZLSKNSWG4TFOQ',
      SMS_PROVIDER: 'none',
    });
    assert.equal(prodCfg.decree147Enforce, false);
    assert.equal(prodCfg.decree147DowngradedWarning, true);
  });
});

// ---------------------------------------------------------------------------
// 15. Wallet & IAP production security guards
// ---------------------------------------------------------------------------
describe('15. Wallet & IAP security guards when disabled', () => {
  let server: TestServer;

  before(async () => {
    delete process.env.APPLE_IAP_SHARED_SECRET;
    delete process.env.GOOGLE_PLAY_SERVICE_ACCOUNT;
    server = await startTestServer({
      env: {
        ENABLE_DEMO_TOPUP: 'false',
        ENABLE_DEV_IAP: 'false',
      },
    });
  });

  after(async () => {
    await server.close();
  });

  test('exposes demoTopupEnabled=false, refuses demo topup with 403 DEMO_TOPUP_DISABLED, and refuses unconfigured IAP with 503 IAP_VERIFICATION_UNCONFIGURED', async () => {
    const cfg = expectOk(await server.api('GET', '/api/v1/config'), 'get config');
    assert.equal(cfg.demoTopupEnabled, false);

    const opts = expectOk(await server.api('GET', '/api/v1/wallet/topup-options'), 'topup options');
    assert.equal(opts.demoTopupEnabled, false);
    assert.ok(Array.isArray(opts.packages) && opts.packages.length > 0);

    const user = await server.devLogin(uniqueEmail('v72.wallet.u'));
    const demoRes = await server.api('POST', '/api/v1/wallet/topup', {
      token: user.accessToken,
      body: { packageId: 'p_60', method: 'demo', idempotencyKey: 'demo-blocked-001' },
    });
    expectError(demoRes, 403, 'DEMO_TOPUP_DISABLED', 'demo topup must be refused when disabled');

    const iapRes = await server.api('POST', '/api/v1/v6/wallet/iap/verify', {
      token: user.accessToken,
      body: {
        store: 'apple_app_store',
        productId: 'diamonds_135',
        transactionId: 'prod_tx_unconfigured_1',
        idempotencyKey: 'idem_unconfigured_1',
        attestationToken: 'valid_app_attest_token_12345',
      },
    });
    expectError(iapRes, 503, 'IAP_VERIFICATION_UNCONFIGURED', 'unconfigured prod IAP must return 503');
  });
});
