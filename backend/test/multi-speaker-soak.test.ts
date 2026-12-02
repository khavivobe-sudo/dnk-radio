/** Multi-account / multi-speaker live seat, queue, and RTC signaling soak test. */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { io as ioClient, type Socket } from 'socket.io-client';
import { expectError, expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;
let dj: Session;
let accounts: Session[] = [];
let sockets: Socket[] = [];

function waitEvent<T = any>(
  socket: Socket,
  event: string,
  predicate: (payload: T) => boolean,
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

async function connect(token: string): Promise<Socket> {
  const socket = ioClient(server.baseUrl, {
    path: '/rt',
    auth: { token },
    transports: ['websocket'],
    reconnection: false,
    forceNew: true,
  });
  const ready = waitEvent(socket, 'session:ready', () => true, 5000);
  await new Promise<void>((resolve, reject) => {
    const t = setTimeout(() => reject(new Error('connect timeout')), 5000);
    socket.once('connect', () => { clearTimeout(t); resolve(); });
    socket.once('connect_error', (e) => { clearTimeout(t); reject(e); });
  });
  await ready;
  sockets.push(socket);
  return socket;
}

async function joinRoom(socket: Socket, roomId: string): Promise<void> {
  const snap = waitEvent(socket, 'room:snapshot', (p: any) => p?.room?.id === roomId);
  socket.emit('room:join', { roomId });
  await snap;
}

before(async () => {
  server = await startTestServer();
  dj = await server.devLogin(uniqueEmail('soak.dj'), { displayName: 'Soak DJ' });
  for (let i = 1; i <= 6; i++) {
    accounts.push(await server.devLogin(uniqueEmail(`soak.u${i}`), { displayName: `Soak Guest ${i}` }));
  }
});

after(async () => {
  for (const s of sockets) s.disconnect();
  await server.close();
});

test('multi-account seat rotation, queue auto-seat, micSeq bumps, and speaker role metadata', async () => {
  const room = expectOk(
    await server.api('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Soak Multi-Speaker Room', guestSeatCount: 4 },
    }),
    'create room',
  );
  const roomId = room.id;

  const sDj = await connect(dj.accessToken);
  const s1 = await connect(accounts[0].accessToken);
  const s2 = await connect(accounts[1].accessToken);
  const s3 = await connect(accounts[2].accessToken);
  const s4 = await connect(accounts[3].accessToken);

  await joinRoom(sDj, roomId);
  await joinRoom(s1, roomId);
  await joinRoom(s2, roomId);
  await joinRoom(s3, roomId);
  await joinRoom(s4, roomId);

  // 1. Verify rtc:peers carries role + isSpeaker so listeners prune L↔L connections!
  const peersP = waitEvent(s4, 'rtc:peers', (p: any) => p?.roomId === roomId && Array.isArray(p?.peers));
  sDj.emit('rtc:announce', { roomId, micOn: true, renegotiate: true });
  const peersEvt = await peersP;
  const djPeer = peersEvt.peers.find((p: any) => p.userId === dj.user.id);
  const l1Peer = peersEvt.peers.find((p: any) => p.userId === accounts[0].user.id);
  assert.equal(djPeer.role, 'dj');
  assert.equal(djPeer.isSpeaker, true);
  assert.equal(djPeer.micOn, true);
  assert.ok(djPeer.micSeq >= 1, 'DJ rtc:announce bumps micSeq');
  assert.equal(l1Peer.role, 'listener');
  assert.equal(l1Peer.isSpeaker, false);
  assert.equal(l1Peer.micOn, false);

  // 2. Guest 1 requests Seat 0, DJ accepts -> toast announces Guest 1 (NOT DJ!)
  const toastP = waitEvent(
    s4,
    'room:toast',
    (p: any) => p?.roomId === roomId && p?.kind === 'seat_join',
  );
  expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/seats/0/request`, { token: accounts[0].accessToken }),
    'u1 request seat 0',
  );
  expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/seats/0/accept`, {
      token: dj.accessToken,
      body: { userId: accounts[0].user.id },
    }),
    'dj accept u1',
  );
  const toast = await toastP;
  assert.equal(toast.userId, accounts[0].user.id, 'seat_join toast must name the guest, not the DJ');

  // 3. Guest 1 finishes getUserMedia and sends rtc:announce -> micSeq monotonically bumps!
  const bumpP = waitEvent(
    s2,
    'rtc:peers',
    (p: any) =>
      p?.roomId === roomId &&
      p.peers.some((x: any) => x.userId === accounts[0].user.id && x.micSeq >= 1 && x.isSpeaker === true),
  );
  s1.emit('rtc:announce', { roomId, micOn: true, renegotiate: true });
  await bumpP;

  // 4. Guest 2 joins queue -> DJ accepts directly into seat 1 via acceptSeat (queue auto-seat path!)
  expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/queue`, { token: accounts[1].accessToken }),
    'u2 join queue',
  );
  expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/seats/1/accept`, {
      token: dj.accessToken,
      body: { userId: accounts[1].user.id },
    }),
    'dj auto-seat queued u2 onto empty seat 1 without 409',
  );

  // 5. Locked seat is skipped by queue approve!
  expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/seats/2/lock`, {
      token: dj.accessToken,
      body: { locked: true },
    }),
    'lock seat 2',
  );
  const q3 = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/queue`, { token: accounts[2].accessToken }),
    'u3 join queue',
  );
  const app3 = expectOk(
    await server.api('POST', `/api/v1/rooms/queue/${q3.entry.id}/approve`, { token: dj.accessToken }),
    'approve u3 skips locked seat 2 and lands on seat 3',
  );
  assert.equal(app3.seatIndex, 3);

  // 6. Relay rtc:offer includes roomId so cross-room signals cannot bleed on account/room swap
  const sigP = waitEvent(
    s2,
    'rtc:signal',
    (p: any) => p?.fromUserId === accounts[0].user.id && p?.kind === 'offer',
  );
  s1.emit('rtc:offer', { roomId, toUserId: accounts[1].user.id, sdp: { type: 'offer', sdp: 'v=0\r\n' } });
  const sig = await sigP;
  assert.equal(sig.roomId, roomId);

  // 7. Disconnect while holding a requested seat clears the stale request!
  expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/seats/2/lock`, {
      token: dj.accessToken,
      body: { locked: false },
    }),
    'unlock seat 2',
  );
  const s5 = await connect(accounts[4].accessToken);
  await joinRoom(s5, roomId);
  expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/seats/2/request`, { token: accounts[4].accessToken }),
    'u5 requests seat 2',
  );
  const freedP = waitEvent(
    sDj,
    'seat:update',
    (p: any) => p?.roomId === roomId && p?.seats?.[2]?.state === 'empty',
  );
  s5.disconnect();
  await freedP;

  // Brand-new account 6 can now claim seat 2 cleanly!
  const s6 = await connect(accounts[5].accessToken);
  await joinRoom(s6, roomId);
  expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/seats/2/request`, { token: accounts[5].accessToken }),
    'u6 requests freed seat 2',
  );
  expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/seats/2/accept`, {
      token: dj.accessToken,
      body: { userId: accounts[5].user.id },
    }),
    'dj accepts u6 onto seat 2',
  );

  // Non-queued user still gets 409 on unrequested empty seat (preserves strict security contract!)
  expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/seats/0/leave`, { token: accounts[0].accessToken }),
    'u1 leaves seat 0',
  );
  expectError(
    await server.api('POST', `/api/v1/rooms/${roomId}/seats/0/accept`, {
      token: dj.accessToken,
      body: { userId: accounts[3].user.id },
    }),
    409,
    'CONFLICT',
    'non-requested non-queued user still rejected with 409',
  );
});
