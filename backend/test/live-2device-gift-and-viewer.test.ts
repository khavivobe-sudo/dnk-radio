/**
 * Round 4 — 2-Device Live Gift Stress, Unlimited-Coin (`∞ xu`), Viewer Count & Reconnect Suite
 *
 * Verifies:
 *  1. Normal listener joining DJ's room increments `listenerCount` & `viewerCount` >= 1
 *     immediately across REST, `room:snapshot`, `room:viewer_join`, and `room:batch` (`room:count`),
 *     with zero `room:join` vs `room:resync`/`rtc:announce` race and zero spurious `error`
 *     events on stale WebRTC `rtc:ice`/`rtc:bye` teardown signals.
 *  2. Unlimited-coin superadmin (`chubosua`, `ghost_mode=1`, `∞ xu`) & VFX-only `testqua`
 *     (0-coin, VIP 10, visible listener) sending all 6 gifts (`gift_flower`, `gift_bicycle`,
 *     `gift_forever_together`, `gift_fireworks`, `gift_countryside_couple`,
 *     `gift_campfire_meteor_vip`):
 *       - finite JSON (`balance: -1`, `unlimited: true`, zero NaN/Infinity)
 *       - exact 1 `gift:received` broadcast per send on both DJ & listener sockets
 *       - VIP global broadcast (`app:global_vip_gift`) restricted to VIP/legendary/>=500 gifts
 *       - double-entry ledger invariant (`SUM = 0`, zero drift)
 *  3. Normal funded listener concurrent 2-device gift stress (10 concurrent sends + all 6 tiers):
 *       - zero SQLite `SQLITE_BUSY` / deadlock (uses `BEGIN IMMEDIATE`)
 *       - exact atomic wallet debit, tiered 0%/10% fee, and `SUM = 0` ledger reconciliation.
 *  4. Rapid consecutive 8-gift burst within 250ms (incl. repeated `gift_forever_together` &
 *     `gift_bicycle`) + lobby `coverUrl`/`dj.avatarUrl`/`dj.coverUrl` contract & SSRF guard.
 */
import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { io as ioClient, type Socket } from 'socket.io-client';
import { expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

const TESTQUA_PW = 'TestQua-Round4-Strong!2026';

let server: TestServer;
const sockets: Socket[] = [];

function waitEvent<T = any>(
  socket: Socket,
  event: string,
  predicate: (payload: T) => boolean = () => true,
  timeoutMs = 5000,
): Promise<T> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      socket.off(event, handler);
      reject(new Error(`Timeout waiting for socket event "${event}"`));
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

async function connectSocket(token: string): Promise<{ socket: Socket; errors: any[] }> {
  const socket = ioClient(server.baseUrl, {
    path: '/rt',
    auth: { token },
    transports: ['websocket'],
    reconnection: false,
    forceNew: true,
  });
  sockets.push(socket);
  const errors: any[] = [];
  socket.on('error', (err) => errors.push(err));
  const ready = waitEvent(socket, 'session:ready');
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
  return { socket, errors };
}

before(async () => {
  server = await startTestServer({
    env: {
      VFX_TEST_ACCOUNT_ENABLED: 'true',
      VFX_TEST_ACCOUNT_PASSWORD: TESTQUA_PW,
      DECREE147_ENFORCE: 'false',
    },
  });
});

after(async () => {
  for (const s of sockets) {
    try {
      s.disconnect();
    } catch {
      // ignore
    }
  }
  await server.close();
});

test('1. 2-device viewer count, room:join/resync race protection, reconnect & silent stale rtc:ice/bye', async () => {
  const dj = await server.devLogin(uniqueEmail('r4.dj'), { displayName: 'DJ Thùy Duy' });
  const listener = await server.devLogin(uniqueEmail('r4.listener'), { displayName: 'Thính Giả Chrome' });

  const room = expectOk<{ id: string }>(
    await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'hello' } }),
    'create room',
  );
  const roomId = room.id;

  const djConn = await connectSocket(dj.accessToken);
  const djSnap = waitEvent(djConn.socket, 'room:snapshot', (p) => p?.room?.id === roomId);
  djConn.socket.emit('room:join', { roomId });
  const initialDjSnap = await djSnap;
  assert.equal(initialDjSnap.room.listenerCount, 0);

  // Listener joins via REST first (mirrors Flutter LiveRoomController.start())
  const djViewerJoin = waitEvent(djConn.socket, 'room:viewer_join', (p) => p?.roomId === roomId && p?.count === 1);
  const joinRes = expectOk<{ room: { listenerCount: number } }>(
    await server.api('POST', `/api/v1/rooms/${roomId}/join`, { token: listener.accessToken, body: {} }),
    'REST join',
  );
  assert.equal(joinRes.room.listenerCount, 1, 'REST join must report listenerCount === 1');
  await djViewerJoin;

  const detailRes = expectOk<{ listenerCount: number; viewerCount: number }>(
    await server.api('GET', `/api/v1/rooms/${roomId}`, { token: listener.accessToken }),
    'GET room detail',
  );
  assert.equal(detailRes.listenerCount, 1);
  assert.equal(detailRes.viewerCount, 1);

  // Listener connects socket and emits room:join + room:resync + rtc:announce + room:ping in the SAME tick!
  const lConn1 = await connectSocket(listener.accessToken);
  const lSnapP = waitEvent(lConn1.socket, 'room:snapshot', (p) => p?.room?.id === roomId);
  const lResyncP = waitEvent(lConn1.socket, 'room:resync', (p) => p?.roomId === roomId);
  const batchCountP = waitEvent(
    djConn.socket,
    'room:batch',
    (p) => p?.roomId === roomId && p?.listenerCount === 1 && Array.isArray(p?.priority) && p.priority.some((i: any) => i.kind === 'room:count'),
  );

  lConn1.socket.emit('room:join', { roomId });
  lConn1.socket.emit('room:resync', { roomId, afterMs: Date.now() - 10_000 });
  lConn1.socket.emit('rtc:announce', { roomId, micOn: false });
  lConn1.socket.emit('room:ping', { roomId });

  const [lSnap, lResync] = await Promise.all([lSnapP, lResyncP, batchCountP]);
  assert.equal(lSnap.room.listenerCount, 1, 'Listener snapshot must show listenerCount === 1');
  assert.equal(lResync.roomId, roomId, 'Immediate room:resync after room:join must NOT be dropped');
  assert.equal(lConn1.errors.length, 0, 'No socket errors during normal join burst');

  // Listener disconnects -> DJ immediately gets count 0, then late rtc:ice & rtc:bye from DJ MUST NOT emit socket error!
  const djLeaveP = waitEvent(djConn.socket, 'room:viewer_leave', (p) => p?.roomId === roomId && p?.count === 0);
  lConn1.socket.disconnect();
  await djLeaveP;

  djConn.socket.emit('rtc:ice', { roomId, toUserId: listener.user.id, candidate: { candidate: 'late-ice' } });
  djConn.socket.emit('rtc:bye', { roomId, toUserId: listener.user.id });
  await new Promise((r) => setTimeout(r, 150));
  assert.equal(djConn.errors.length, 0, 'Late rtc:ice and rtc:bye to departed peer must NOT emit Socket.IO error');

  // Listener reconnects -> count immediately returns to 1 on both DJ and Listener!
  const lConn2 = await connectSocket(listener.accessToken);
  const djRejoinP = waitEvent(djConn.socket, 'room:viewer_join', (p) => p?.roomId === roomId && p?.count === 1);
  const lSnap2P = waitEvent(lConn2.socket, 'room:snapshot', (p) => p?.room?.id === roomId);
  lConn2.socket.emit('room:join', { roomId });
  const [, lSnap2] = await Promise.all([djRejoinP, lSnap2P]);
  assert.equal(lSnap2.room.listenerCount, 1, 'Reconnected listener must see listenerCount === 1');
  assert.equal(lConn2.errors.length, 0);
});

test('2. Unlimited-coin superadmin (∞ xu) & 0-coin VFX testqua send all 6 gifts cleanly across 2 devices', async () => {
  const thuyduy = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
  const chubosua = await server.adminLogin('chubosua', 'Dnk@ChuBoSua2026');
  const testquaRes = expectOk<{ user: Record<string, any>; accessToken: string }>(
    await server.api('POST', '/api/v1/auth/login', {
      body: { identifier: 'testqua', password: TESTQUA_PW, deviceId: 'r4-testqua-device' },
    }),
    'login testqua',
  );
  const normalPeer = await server.devLogin(uniqueEmail('r4.peer2'), { displayName: 'Khán Giả Phòng B' });

  // DJ Thùy Duy opens Room A ("hello") and normalPeer opens/listens in Room B to verify cross-room VIP broadcast
  const roomA = expectOk<{ id: string }>(
    await server.api('POST', '/api/v1/rooms', { token: thuyduy.accessToken, body: { title: 'hello' } }),
    'thuyduy roomA',
  );
  const roomB = expectOk<{ id: string }>(
    await server.api('POST', '/api/v1/rooms', { token: normalPeer.accessToken, body: { title: 'Phòng Khác' } }),
    'peer roomB',
  );

  const djSock = await connectSocket(thuyduy.accessToken);
  const chuSock = await connectSocket(chubosua.accessToken);
  const peerBSock = await connectSocket(normalPeer.accessToken);

  const djJoined = waitEvent(djSock.socket, 'room:snapshot', (p) => p?.room?.id === roomA.id);
  const chuJoined = waitEvent(chuSock.socket, 'room:snapshot', (p) => p?.room?.id === roomA.id);
  const bJoined = waitEvent(peerBSock.socket, 'room:snapshot', (p) => p?.room?.id === roomB.id);
  djSock.socket.emit('room:join', { roomId: roomA.id });
  chuSock.socket.emit('room:join', { roomId: roomA.id });
  peerBSock.socket.emit('room:join', { roomId: roomB.id });
  const [, chuSnap] = await Promise.all([djJoined, chuJoined, bJoined]);

  // Ghost superadmin chubosua is invisible by design -> listenerCount 0 when alone
  assert.equal(chuSnap.room.listenerCount, 0);

  // Track socket events on DJ, Chú Bò Sữa, and Room B listener
  const djGifts: any[] = [];
  const chuGifts: any[] = [];
  const chuWalletUpdates: any[] = [];
  const globalVipBroadcasts: any[] = [];
  djSock.socket.on('gift:received', (p) => djGifts.push(p));
  chuSock.socket.on('gift:received', (p) => chuGifts.push(p));
  chuSock.socket.on('wallet:update', (p) => chuWalletUpdates.push(p));
  peerBSock.socket.on('app:global_vip_gift', (p) => globalVipBroadcasts.push(p));

  const allSix = [
    'gift_flower',
    'gift_bicycle',
    'gift_forever_together',
    'gift_fireworks',
    'gift_countryside_couple',
    'gift_campfire_meteor_vip',
  ];

  // Send ALL 6 gifts as unlimited-coin chubosua (using both v7.3 /gifts/send and /rooms/:id/gifts)
  for (let i = 0; i < allSix.length; i += 1) {
    const giftId = allSix[i];
    const reqId = `r4-unlim-${i}-${Date.now()}`;
    const res = expectOk<any>(
      i % 2 === 0
        ? await server.api('POST', '/api/v1/gifts/send', {
            token: chubosua.accessToken,
            body: { roomId: roomA.id, receiverId: thuyduy.user.id, giftId, quantity: 1, clientRequestId: reqId },
          })
        : await server.api('POST', `/api/v1/rooms/${roomA.id}/gifts`, {
            token: chubosua.accessToken,
            headers: { 'Idempotency-Key': reqId },
            body: { giftCode: giftId, receiverId: thuyduy.user.id, count: 1 },
          }),
      `unlimited send ${giftId}`,
    );
    assert.equal(res.unlimited, true);
    assert.equal(res.balance, -1, 'Unlimited balance must stay finite -1 (never NaN/Infinity)');
    assert.ok(Number.isFinite(res.event.paidDiamonds));
    assert.equal(res.event.gift.code, giftId);
  }

  await new Promise((r) => setTimeout(r, 400));
  assert.equal(djGifts.length, 6, 'DJ must receive all 6 gift:received events exactly once');
  assert.equal(chuGifts.length, 6, 'Web listener must receive all 6 gift:received events exactly once');
  assert.equal(chuWalletUpdates.length, 0, 'Unlimited sender must not receive negative wallet:update');
  // ONLY gift_campfire_meteor_vip (1000 💎) should trigger cross-room VIP broadcast — NOT 10/100/200 gifts!
  assert.equal(globalVipBroadcasts.length, 1, 'Only VIP/legendary gift triggers cross-room app:global_vip_gift');
  assert.equal(globalVipBroadcasts[0].giftCode, 'gift_campfire_meteor_vip');
  assert.equal(globalVipBroadcasts[0].roomTitle, 'hello');

  // Now testqua joins Room A -> visible non-ghost listener increments count to 1, and sends 0-coin VFX gifts!
  const testquaJoin = expectOk<{ room: { listenerCount: number } }>(
    await server.api('POST', `/api/v1/rooms/${roomA.id}/join`, { token: testquaRes.accessToken, body: {} }),
    'testqua join',
  );
  assert.equal(testquaJoin.room.listenerCount, 1, 'Non-ghost testqua must increment listenerCount to 1');

  const djBeforeVfx = await server.runtime.db.one<{ diamonds: number }>('SELECT diamonds FROM users WHERE id = ?', [
    thuyduy.user.id,
  ]);
  const vfxSend = expectOk<any>(
    await server.api('POST', '/api/v1/gifts/send', {
      token: testquaRes.accessToken,
      body: {
        roomId: roomA.id,
        receiverId: thuyduy.user.id,
        giftId: 'gift_countryside_couple',
        quantity: 1,
        clientRequestId: `r4-vfx-${Date.now()}`,
      },
    }),
    'testqua countryside gift',
  );
  assert.equal(vfxSend.unlimited, true);
  assert.equal(vfxSend.event.paidDiamonds, 0);
  const djAfterVfx = await server.runtime.db.one<{ diamonds: number }>('SELECT diamonds FROM users WHERE id = ?', [
    thuyduy.user.id,
  ]);
  assert.equal(Number(djAfterVfx?.diamonds), Number(djBeforeVfx?.diamonds), 'testqua must credit 0 xu to DJ');

  assert.equal(djSock.errors.length, 0);
  assert.equal(chuSock.errors.length, 0);
  assert.equal(peerBSock.errors.length, 0);

  const audit = expectOk<{ ok: boolean; unbalancedTransactions: unknown[]; driftedUsers: unknown[] }>(
    await server.api('GET', '/api/v1/admin/ledger/audit', { token: thuyduy.accessToken }),
    'ledger audit after unlimited gifts',
  );
  assert.equal(audit.ok, true);
  assert.equal(audit.unbalancedTransactions.length, 0);
  assert.equal(audit.driftedUsers.length, 0);
});

test('3. Normal funded listener concurrent 2-device gift burst: zero lock errors, exact balance & SUM=0 ledger', async () => {
  const admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
  const dj = await server.devLogin(uniqueEmail('r4.stress.dj'), { displayName: 'Stress DJ' });
  const fan = await server.devLogin(uniqueEmail('r4.stress.fan'), { displayName: 'Stress Fan' });

  // Credit 5,000 diamonds cleanly via admin grant (records balanced double-entry ledger)
  expectOk(
    await server.api('POST', `/api/v1/admin/users/${fan.user.id}/diamonds`, {
      token: admin.accessToken,
      body: { amount: 5000, note: 'Round 4 gift stress funding' },
    }),
    'fund fan',
  );

  const room = expectOk<{ id: string }>(
    await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Stress Room' } }),
    'create stress room',
  );
  expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: fan.accessToken, body: {} }), 'fan join');

  const djSock = await connectSocket(dj.accessToken);
  const fanSock = await connectSocket(fan.accessToken);
  const djJoinP = waitEvent(djSock.socket, 'room:snapshot', (p) => p?.room?.id === room.id);
  const fanJoinP = waitEvent(fanSock.socket, 'room:snapshot', (p) => p?.room?.id === room.id);
  djSock.socket.emit('room:join', { roomId: room.id });
  fanSock.socket.emit('room:join', { roomId: room.id });
  await Promise.all([djJoinP, fanJoinP]);

  const djReceived = new Set<string>();
  const fanReceived = new Set<string>();
  djSock.socket.on('gift:received', (p) => djReceived.add(p.eventId));
  fanSock.socket.on('gift:received', (p) => fanReceived.add(p.eventId));

  // Fire 10 concurrent gift_flower sends simultaneously (tests BEGIN IMMEDIATE serialization!)
  const burstResults = await Promise.all(
    Array.from({ length: 10 }, (_, idx) =>
      server.api<any>('POST', '/api/v1/gifts/send', {
        token: fan.accessToken,
        body: {
          roomId: room.id,
          receiverId: dj.user.id,
          giftId: 'gift_flower',
          quantity: 1,
          clientRequestId: `r4-burst-${idx}-${Date.now()}`,
        },
      }),
    ),
  );
  for (const r of burstResults) {
    assert.equal(r.status, 200, `Concurrent burst gift must succeed (got ${r.status}: ${r.text})`);
  }

  // Send the other 5 gifts sequentially (bicycle 10, forever_together 10, fireworks 100, countryside 200, vip 1000)
  for (const giftId of ['gift_bicycle', 'gift_forever_together', 'gift_fireworks', 'gift_countryside_couple', 'gift_campfire_meteor_vip']) {
    const r = await server.api<any>('POST', '/api/v1/gifts/send', {
      token: fan.accessToken,
      body: {
        roomId: room.id,
        receiverId: dj.user.id,
        giftId,
        quantity: 1,
        clientRequestId: `r4-seq-${giftId}-${Date.now()}`,
      },
    });
    assert.equal(r.status, 200, `Gift ${giftId} must return 200 (got ${r.status}: ${r.text})`);
  }

  await new Promise((r) => setTimeout(r, 400));
  assert.equal(djReceived.size, 15, 'DJ must receive all 15 distinct gift events');
  assert.equal(fanReceived.size, 15, 'Listener must receive all 15 distinct gift events');

  // Verify exact wallet balance: 5000 - (10*1 + 10 + 10 + 100 + 200 + 1000) = 5000 - 1330 = 3670
  const fanRow = await server.runtime.db.one<{ diamonds: number }>('SELECT diamonds FROM users WHERE id = ?', [fan.user.id]);
  assert.equal(Number(fanRow?.diamonds), 3670);

  // Verify double-entry ledger invariant SUM = 0 and zero user wallet drift
  const audit = expectOk<{ ok: boolean; unbalancedTransactions: unknown[]; driftedUsers: unknown[] }>(
    await server.api('GET', '/api/v1/admin/ledger/audit', { token: admin.accessToken }),
    'ledger audit after stress',
  );
  assert.equal(audit.ok, true);
  assert.equal(audit.unbalancedTransactions.length, 0);
  assert.equal(audit.driftedUsers.length, 0);
  assert.equal(djSock.errors.length, 0);
  assert.equal(fanSock.errors.length, 0);
});

test('4. Rapid consecutive 8-gift burst (zero Lane-0 drop) + lobby coverUrl/dj.avatarUrl/dj.coverUrl contract', async () => {
  const admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
  const dj = await server.devLogin(uniqueEmail('r6.lobby.dj'), { displayName: 'DJ Hoàng Hôn' });
  const fan = await server.devLogin(uniqueEmail('r6.lobby.fan'), { displayName: 'Fan Mãi Mãi' });

  // Give DJ an avatarUrl and profile coverUrl so lobby cards can fall back cleanly.
  const djAvatarUrl = '/uploads/dj-sunset.webp';
  const djCoverUrl = '/uploads/dj-profile-bg.webp';
  const roomCoverUrl = '/uploads/room-hill-sunset.webp';
  expectOk(
    await server.api('PATCH', '/api/v1/users/me', {
      token: dj.accessToken,
      body: { avatarUrl: djAvatarUrl, coverUrl: djCoverUrl },
    }),
    'update dj avatar & cover',
  );

  // SSRF / XSS URLs on room coverUrl must be rejected with 400.
  const badXss = await server.api('POST', '/api/v1/rooms', {
    token: dj.accessToken,
    body: { title: 'Bad XSS Cover', coverUrl: 'javascript:alert(1)' },
  });
  assert.equal(badXss.status, 400, 'javascript: room coverUrl must be blocked');
  const badSsrf = await server.api('POST', '/api/v1/rooms', {
    token: dj.accessToken,
    body: { title: 'Bad SSRF Cover', coverUrl: 'http://169.254.169.254/latest/meta-data/' },
  });
  assert.equal(badSsrf.status, 400, 'cloud metadata SSRF room coverUrl must be blocked');

  const room = expectOk<any>(
    await server.api('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Đồi Gió Lộng Hoàng Hôn', coverUrl: roomCoverUrl },
    }),
    'create room with coverUrl',
  );
  assert.equal(room.coverUrl, roomCoverUrl);
  assert.equal(room.dj.avatarUrl, djAvatarUrl);
  assert.equal(room.dj.coverUrl, djCoverUrl);

  // Verify GET /api/v1/rooms (Lobby list) and GET /api/v1/rooms/:id expose all 3 image fields.
  const listRes = expectOk<{ items: any[] }>(await server.api('GET', '/api/v1/rooms'), 'list rooms');
  const listed = listRes.items.find((r) => r.id === room.id);
  assert.ok(listed, 'newly created room must appear in GET /api/v1/rooms');
  assert.equal(listed.coverUrl, roomCoverUrl);
  assert.equal(listed.dj.avatarUrl, djAvatarUrl);
  assert.equal(listed.dj.coverUrl, djCoverUrl);

  const detailRes = expectOk<any>(
    await server.api('GET', `/api/v1/rooms/${room.id}`, { token: fan.accessToken }),
    'room detail',
  );
  assert.equal(detailRes.coverUrl, roomCoverUrl);
  assert.equal(detailRes.dj.avatarUrl, djAvatarUrl);
  assert.equal(detailRes.dj.coverUrl, djCoverUrl);

  // Fund fan & join room to verify 8 rapid consecutive gifts within <250ms (zero Lane-0 drop).
  expectOk(
    await server.api('POST', `/api/v1/admin/users/${fan.user.id}/diamonds`, {
      token: admin.accessToken,
      body: { amount: 2000, note: 'Round 6 rapid consecutive gift test' },
    }),
    'fund r6 fan',
  );
  expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: fan.accessToken, body: {} }), 'fan join');

  const fanSock = await connectSocket(fan.accessToken);
  const joinSnap = waitEvent(fanSock.socket, 'room:snapshot', (p) => p?.room?.id === room.id);
  fanSock.socket.emit('room:join', { roomId: room.id });
  await joinSnap;

  const directIds: string[] = [];
  const batchLane0Ids: string[] = [];
  fanSock.socket.on('gift:received', (p) => {
    if (p?.roomId === room.id && p?.eventId) directIds.push(p.eventId);
  });
  fanSock.socket.on('room:batch', (b) => {
    if (b?.roomId !== room.id || !Array.isArray(b?.priority)) return;
    for (const item of b.priority) {
      if (item?.kind === 'gift:received' && item?.payload?.eventId) {
        batchLane0Ids.push(item.payload.eventId);
      }
    }
  });

  const sequence = [
    'gift_forever_together',
    'gift_forever_together',
    'gift_forever_together',
    'gift_bicycle',
    'gift_bicycle',
    'gift_bicycle',
    'gift_flower',
    'gift_fireworks',
  ];

  // Fire all 8 back-to-back inside the same 250ms micro-batch window.
  const sentIds: string[] = [];
  const results = await Promise.all(
    sequence.map((giftId, idx) =>
      server.api<any>('POST', '/api/v1/gifts/send', {
        token: fan.accessToken,
        body: {
          roomId: room.id,
          receiverId: dj.user.id,
          giftId,
          quantity: 1,
          clientRequestId: `r6-rapid-${idx}-${Date.now()}`,
        },
      }),
    ),
  );
  for (let i = 0; i < results.length; i += 1) {
    const r = results[i]!;
    assert.equal(r.status, 200, `Rapid gift #${i} (${sequence[i]}) must succeed (got ${r.status}: ${r.text})`);
    sentIds.push(r.body.event.eventId);
  }
  assert.equal(new Set(sentIds).size, 8, 'every consecutive gift send must allocate a unique eventId');

  // Wait > 250ms micro-batch flush interval + margin.
  await new Promise((r) => setTimeout(r, 450));
  assert.equal(new Set(directIds).size, 8, 'all 8 consecutive gifts must arrive on direct gift:received');
  assert.equal(new Set(batchLane0Ids).size, 8, 'all 8 consecutive gifts must flush in Lane-0 room:batch priority with zero drop');
  for (const id of sentIds) {
    assert.ok(directIds.includes(id), `direct gift:received missing ${id}`);
    assert.ok(batchLane0Ids.includes(id), `Lane-0 room:batch missing ${id}`);
  }
  assert.equal(fanSock.errors.length, 0);
});
