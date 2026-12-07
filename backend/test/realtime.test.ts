/** Socket.IO two-client realtime integration tests (contract §3). */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { io as ioClient, type Socket } from 'socket.io-client';
import { expectOk, startTestServer, tinyPngBase64, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;
let admin: Session;
let dj: Session;
let alice: Session;
let bob: Session;
let room: any;
let socketAlice: Socket;
let socketBob: Socket;

function connectSocket(token: string): Promise<{ socket: Socket; ready: Promise<any> }> {
  const socket = ioClient(server.baseUrl, {
    path: '/rt',
    auth: { token },
    transports: ['websocket'],
    reconnection: false,
    forceNew: true,
  });
  // Attach the session:ready listener immediately — it can arrive in the same
  // dispatch batch as the connect event.
  const ready = waitEvent(socket, 'session:ready', 5000);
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

function waitEvent<T = any>(socket: Socket, event: string, timeoutMs = 5000): Promise<T> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      socket.off(event, handler);
      reject(new Error(`timeout waiting for "${event}"`));
    }, timeoutMs);
    const handler = (payload: T): void => {
      clearTimeout(timer);
      socket.off(event, handler);
      resolve(payload);
    };
    socket.on(event, handler);
  });
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

before(async () => {
  server = await startTestServer();
  admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
  dj = await server.devLogin(uniqueEmail('rt.dj'), { displayName: 'RT DJ' });
  alice = await server.devLogin(uniqueEmail('rt.alice'), { displayName: 'Alice' });
  bob = await server.devLogin(uniqueEmail('rt.bob'), { displayName: 'Bob' });

  room = expectOk(
    await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Phòng realtime' } }),
    'create room',
  );
  // Alice joins over REST first, then subscribes with her socket.
  expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: alice.accessToken }), 'alice rest join');
  // Bob needs diamonds to send a gift later.
  expectOk(
    await server.api('POST', `/api/v1/admin/users/${bob.user.id}/diamonds`, {
      token: admin.accessToken,
      body: { amount: 20000, note: 'realtime test' },
    }),
    'grant bob',
  );
});

after(async () => {
  socketAlice?.disconnect();
  socketBob?.disconnect();
  await server.close();
});

test('clients receive session:ready with serverTimeMs and ghostMode', async () => {
  const aliceConn = await connectSocket(alice.accessToken);
  socketAlice = aliceConn.socket;
  const session = await aliceConn.ready;
  assert.equal(session.user.id, alice.user.id);
  assert.equal(session.ghostMode, false);
  assert.equal(typeof session.serverTimeMs, 'number');
  assert.ok(Math.abs(session.serverTimeMs - Date.now()) < 5000);

  const bobConn = await connectSocket(bob.accessToken);
  socketBob = bobConn.socket;
  const bobSession = await bobConn.ready;
  assert.equal(bobSession.user.id, bob.user.id);
});

test('WS room:join replies with room:snapshot', async () => {
  const snapshotPromise = waitEvent(socketAlice, 'room:snapshot');
  socketAlice.emit('room:join', { roomId: room.id });
  const snapshot = await snapshotPromise;
  assert.equal(snapshot.room.id, room.id);
  assert.ok(Array.isArray(snapshot.messages));
  assert.ok(snapshot.serverTimeMs > 0);
  assert.equal(snapshot.room.status, 'live');
});

test('second viewer triggers room:viewer_join and a fresh rtc:peers list', async () => {
  const viewerJoinPromise = waitEvent(socketAlice, 'room:viewer_join');
  const snapshotPromise = waitEvent(socketBob, 'room:snapshot');
  const peersPromise = waitEvent(socketAlice, 'rtc:peers');
  socketBob.emit('room:join', { roomId: room.id });
  const [viewerJoin, snapshot, peers] = await Promise.all([viewerJoinPromise, snapshotPromise, peersPromise]);
  assert.equal(peers.roomId, room.id);
  assert.ok(Array.isArray(peers.peers));
  assert.ok(peers.peers.some((peer: any) => peer.userId === bob.user.id));
  assert.equal(viewerJoin.roomId, room.id);
  assert.equal(viewerJoin.user.id, bob.user.id);
  assert.equal(viewerJoin.ghost, false);
  assert.equal(viewerJoin.count, 2);
  assert.equal(snapshot.room.id, room.id);
});

test('chat:send broadcasts chat:message and acks the sender', async () => {
  const messagePromise = waitEvent(socketAlice, 'chat:message');
  const ack = await new Promise<any>((resolve, reject) => {
    socketBob.timeout(5000).emit(
      'chat:send',
      { roomId: room.id, clientMsgId: 'client-msg-1', type: 'text', text: 'Xin chào cả nhà!' },
      (err: unknown, response: any) => (err ? reject(err) : resolve(response)),
    );
  });
  assert.equal(ack.clientMsgId, 'client-msg-1');
  assert.equal(ack.message.text, 'Xin chào cả nhà!');
  assert.equal(ack.message.user.id, bob.user.id);
  assert.equal(ack.message.type, 'text');

  const broadcast = await messagePromise;
  assert.equal(broadcast.message.id, ack.message.id);
  assert.equal(broadcast.message.roomId, room.id);
  assert.equal(broadcast.message.user.id, bob.user.id);
});

test('chat:send keeps voice + image media fields (upload purpose "live") and stays ephemeral', async () => {
  // The uploads pipeline must accept the `live` purpose + audio mime.
  const imageUpload = expectOk(
    await server.api<any>('POST', '/api/v1/media', {
      token: bob.accessToken,
      body: { dataBase64: tinyPngBase64(), mimeType: 'image/png', purpose: 'live' },
    }),
    'live image upload',
  );
  const voiceBytes = Buffer.from([
    0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 0x4d, 0x34, 0x41, 0x20, 0, 0, 0, 0, 0x4d, 0x34, 0x41, 0x20, 0x69, 0x73,
    0x6f, 0x6d,
  ]);
  const voiceUpload = expectOk(
    await server.api<any>('POST', '/api/v1/media', {
      token: bob.accessToken,
      body: { dataBase64: voiceBytes.toString('base64'), mimeType: 'audio/mp4', purpose: 'live' },
    }),
    'live voice upload',
  );
  assert.match(voiceUpload.url, /\.m4a$/);
  assert.equal(voiceUpload.width, 0);

  // Voice message: mediaUrl + durationMs persisted and broadcast to everyone.
  const voiceEvent = waitEvent<any>(socketAlice, 'chat:message');
  const voiceAck = await new Promise<any>((resolve, reject) => {
    socketBob.timeout(5000).emit(
      'chat:send',
      { roomId: room.id, clientMsgId: 'voice-msg-1', type: 'voice', mediaUrl: voiceUpload.url, durationMs: 4200 },
      (err: unknown, response: any) => (err ? reject(err) : resolve(response)),
    );
  });
  assert.equal(voiceAck.message.type, 'voice');
  assert.equal(voiceAck.message.mediaUrl, voiceUpload.url);
  assert.equal(voiceAck.message.durationMs, 4200);
  const voiceBroadcast = await voiceEvent;
  assert.equal(voiceBroadcast.message.id, voiceAck.message.id);
  assert.equal(voiceBroadcast.message.type, 'voice');
  assert.equal(voiceBroadcast.message.mediaUrl, voiceUpload.url);
  assert.equal(voiceBroadcast.message.durationMs, 4200);

  // Image message: accepts `mediaUrl` (new) and keeps legacy `imageUrl`.
  const imageEvent = waitEvent<any>(socketAlice, 'chat:message');
  const imageAck = await new Promise<any>((resolve, reject) => {
    socketBob.timeout(5000).emit(
      'chat:send',
      { roomId: room.id, clientMsgId: 'image-msg-1', type: 'image', mediaUrl: imageUpload.url, text: 'Ảnh nè' },
      (err: unknown, response: any) => (err ? reject(err) : resolve(response)),
    );
  });
  assert.equal(imageAck.message.type, 'image');
  assert.equal(imageAck.message.mediaUrl, imageUpload.url);
  assert.equal(imageAck.message.imageUrl, imageUpload.url, 'legacy imageUrl alias must stay populated');
  assert.equal(imageAck.message.durationMs, 0);
  const imageBroadcast = await imageEvent;
  assert.equal(imageBroadcast.message.mediaUrl, imageUpload.url);

  // Ephemeral chat (v3.4.0): the media fields are preserved on the broadcast and
  // the ack, but nothing is persisted — REST history must come back EMPTY.
  // This is the product rule: leaving and re-entering a live room loses the chat,
  // and someone who joins later sees only what happens from then on.
  const history = expectOk(
    await server.api<any>('GET', `/api/v1/rooms/${room.id}/messages?limit=30`, { token: alice.accessToken }),
    'room message history',
  );
  assert.deepEqual(history.items, [],
    'live-room chat must not be persisted (ephemeral by design)');
  assert.equal(history.nextCursor, null);
});

test('heart:send broadcasts heart:update', async () => {
  const updatePromise = waitEvent(socketAlice, 'heart:update');
  socketBob.emit('heart:send', { roomId: room.id, count: 3 });
  const update = await updatePromise;
  assert.equal(update.roomId, room.id);
  assert.equal(update.byUserId, bob.user.id);
  assert.ok(update.likeTotal >= 3);
  assert.ok(update.score >= update.likeTotal);
});

test('gift sent over REST broadcasts gift:event to the room', async () => {
  const giftPromise = waitEvent(socketAlice, 'gift:event');
  expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/gifts`, {
      token: bob.accessToken,
      body: { giftCode: 'gift_campfire_meteor_vip', receiverId: dj.user.id },
    }),
    'send gift',
  );
  const event = await giftPromise;
  assert.equal(event.roomId, room.id);
  assert.equal(event.gift.code, 'gift_campfire_meteor_vip');
  assert.equal(event.gift.renderType, 'ULTIMATE_VIP_VFX');
  assert.equal(event.sender.id, bob.user.id);
  assert.equal(event.count, 1);
  assert.ok(event.startsAtMs > Date.now() - 1000, 'startsAtMs is a server epoch-ms timestamp');
  assert.ok(event.durationMs >= 1000);
});

test('rtc signaling is relayed between room peers', async () => {
  const signalPromise = waitEvent(socketAlice, 'rtc:signal');
  socketBob.emit('rtc:offer', { roomId: room.id, toUserId: alice.user.id, sdp: { type: 'offer', sdp: 'v=0' } });
  const signal = await signalPromise;
  assert.equal(signal.fromUserId, bob.user.id);
  assert.equal(signal.kind, 'offer');
  assert.deepEqual(signal.payload, { type: 'offer', sdp: 'v=0' });
});

test('ping:app round-trips to pong:app with server time', async () => {
  const pongPromise = waitEvent(socketAlice, 'pong:app');
  socketAlice.emit('ping:app', { t: 123456 });
  const pong = await pongPromise;
  assert.equal(pong.t, 123456);
  assert.equal(typeof pong.serverTimeMs, 'number');
});

test('ghost admin receives snapshot but triggers no viewer_join', async () => {
  const joins: any[] = [];
  const collector = (payload: any): void => joins.push(payload);
  socketAlice.on('room:viewer_join', collector);
  const ghostConn = await connectSocket(admin.accessToken);
  const ghostSocket = ghostConn.socket;
  try {
    const ready = await ghostConn.ready;
    assert.equal(ready.ghostMode, true);

    const beforeViewers = expectOk(
      await server.api('GET', `/api/v1/rooms/${room.id}/viewers`, { token: alice.accessToken }),
      'viewers before ghost',
    );
    const snapshotPromise = waitEvent(ghostSocket, 'room:snapshot');
    ghostSocket.emit('room:join', { roomId: room.id });
    const snapshot = await snapshotPromise;
    assert.equal(snapshot.room.id, room.id);
    await sleep(500);
    assert.equal(joins.length, 0, 'ghost admin must never trigger room:viewer_join');

    const afterViewers = expectOk(
      await server.api('GET', `/api/v1/rooms/${room.id}/viewers`, { token: alice.accessToken }),
      'viewers after ghost',
    );
    assert.equal(afterViewers.count, beforeViewers.count, 'ghost must not change viewer count');

    const history = expectOk(
      await server.api('GET', `/api/v1/rooms/${room.id}/messages?limit=100`, { token: alice.accessToken }),
      'history after ghost',
    );
    assert.ok(
      !history.items.some((message: any) => message.type === 'join' && message.user?.id === admin.user.id),
      'ghost must not create a join message',
    );
  } finally {
    ghostSocket.removeListener('room:viewer_join', collector);
    ghostSocket.disconnect();
  }
});

test('socket disconnect cleans up presence and broadcasts viewer_leave', async () => {
  const leavePromise = waitEvent(socketAlice, 'room:viewer_leave');
  socketBob.disconnect();
  const leave = await leavePromise;
  assert.equal(leave.roomId, room.id);
  assert.equal(leave.userId, bob.user.id);
  await sleep(200);
  const viewers = expectOk(
    await server.api('GET', `/api/v1/rooms/${room.id}/viewers`, { token: alice.accessToken }),
    'viewers after disconnect',
  );
  assert.ok(!viewers.items.some((user: any) => user.id === bob.user.id));
  assert.equal(viewers.count, 1);
  const detail = expectOk(
    await server.api('GET', `/api/v1/rooms/${room.id}`, { token: alice.accessToken }),
    'room after disconnect',
  );
  assert.equal(detail.listenerCount, 1);
});

test('room:ended is broadcast when the DJ ends the room', async () => {
  const newRoom = expectOk(
    await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Phòng kết thúc realtime' } }),
    'create end room',
  );
  expectOk(
    await server.api('POST', `/api/v1/rooms/${newRoom.id}/join`, { token: alice.accessToken }),
    'alice join',
  );
  const snapshotPromise = waitEvent(socketAlice, 'room:snapshot');
  socketAlice.emit('room:join', { roomId: newRoom.id });
  await snapshotPromise;
  const endedPromise = waitEvent(socketAlice, 'room:ended');
  expectOk(await server.api('POST', `/api/v1/rooms/${newRoom.id}/end`, { token: dj.accessToken }), 'end room');
  const ended = await endedPromise;
  assert.equal(ended.roomId, newRoom.id);
  assert.equal(ended.reason, 'dj_ended');
  assert.equal(ended.stoppedByAdmin, false);
});

test('admin force stop broadcasts room:ended and admin:force_stop', async () => {
  const newRoom = expectOk(
    await server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Phòng force stop realtime' } }),
    'create force-stop room',
  );
  expectOk(
    await server.api('POST', `/api/v1/rooms/${newRoom.id}/join`, { token: alice.accessToken }),
    'alice join',
  );
  const snapshotPromise = waitEvent(socketAlice, 'room:snapshot');
  socketAlice.emit('room:join', { roomId: newRoom.id });
  await snapshotPromise;
  const endedPromise = waitEvent(socketAlice, 'room:ended');
  const forceStopPromise = waitEvent(socketAlice, 'admin:force_stop');
  expectOk(
    await server.api('POST', `/api/v1/rooms/${newRoom.id}/admin-stop`, {
      token: admin.accessToken,
      body: { reason: 'Vi phạm quy định' },
    }),
    'force stop',
  );
  const [ended, forceStop] = await Promise.all([endedPromise, forceStopPromise]);
  assert.equal(ended.roomId, newRoom.id);
  assert.equal(ended.reason, 'admin_stop');
  assert.equal(ended.stoppedByAdmin, true);
  assert.equal(forceStop.roomId, newRoom.id);
  assert.equal(forceStop.reason, 'Vi phạm quy định');
  assert.equal(forceStop.by.username, 'thuyduy');
});

test('report:new is pushed to every connected admin', async () => {
  const adminConn = await connectSocket(admin.accessToken);
  try {
    await adminConn.ready;
    const reportPromise = waitEvent(adminConn.socket, 'report:new');
    const created = expectOk(
      await server.api('POST', '/api/v1/reports', {
        token: alice.accessToken,
        body: { targetType: 'user', targetId: bob.user.id, reason: 'spam', description: 'Spam link' },
      }),
      'create report',
    );
    const payload = await reportPromise;
    assert.equal(payload.report.id, created.report.id);
    assert.equal(payload.report.targetType, 'user');
  } finally {
    adminConn.socket.disconnect();
  }
});

test('invalid socket token is rejected with UNAUTHORIZED', async () => {
  await assert.rejects(
    async () => {
      const socket = ioClient(server.baseUrl, {
        path: '/rt',
        auth: { token: 'invalid.token.value' },
        transports: ['websocket'],
        reconnection: false,
        forceNew: true,
      });
      try {
        await new Promise<void>((resolve, reject) => {
          socket.once('connect', () => resolve());
          socket.once('connect_error', (err) => reject(err));
          setTimeout(() => reject(new Error('no response')), 3000);
        });
      } finally {
        socket.disconnect();
      }
    },
    (err: Error) => {
      assert.equal(err.message, 'UNAUTHORIZED');
      return true;
    },
    'socket auth must reject invalid tokens',
  );
});

test('ghost admin receives private rtc:peers without poking DJ mesh and can relay WebRTC offers', async () => {
  const waitMatch = <T = any>(
    socket: Socket,
    event: string,
    predicate: (payload: T) => boolean,
    timeoutMs = 5000,
  ): Promise<T> =>
    new Promise((resolve, reject) => {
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

  const ghostRoom = expectOk(
    await server.api('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Ghost RTC Isolation Room', topic: 'Audio' },
    }),
    'create ghost rtc room',
  );
  const djConn = await connectSocket(dj.accessToken);
  const ghostConn = await connectSocket(admin.accessToken);
  const djPeersEvents: any[] = [];
  const djPeersListener = (p: any): void => {
    if (p?.roomId === ghostRoom.id) djPeersEvents.push(p);
  };
  try {
    await Promise.all([djConn.ready, ghostConn.ready]);
    const djSnap = waitEvent(djConn.socket, 'room:snapshot');
    djConn.socket.emit('room:join', { roomId: ghostRoom.id });
    await djSnap;
    await sleep(150);

    // Clear initial DJ join peer events, then watch while ghost admin joins + announces.
    djPeersEvents.length = 0;
    djConn.socket.on('rtc:peers', djPeersListener);

    const ghostPeersP = waitMatch(ghostConn.socket, 'rtc:peers', (p: any) => p?.roomId === ghostRoom.id);
    const ghostSnapP = waitEvent(ghostConn.socket, 'room:snapshot');
    ghostConn.socket.emit('room:join', { roomId: ghostRoom.id });
    const [ghostPeers] = await Promise.all([ghostPeersP, ghostSnapP]);
    assert.ok(
      ghostPeers.peers.some((p: any) => p.userId === dj.user.id && p.role === 'dj'),
      'ghost listener must receive DJ in private rtc:peers',
    );
    assert.ok(
      !ghostPeers.peers.some((p: any) => p.userId === admin.user.id),
      'ghost listener must never appear in rtc:peers',
    );

    const ghostAnnouncePeersP = waitMatch(ghostConn.socket, 'rtc:peers', (p: any) => p?.roomId === ghostRoom.id);
    ghostConn.socket.emit('rtc:announce', { roomId: ghostRoom.id, micOn: false });
    await ghostAnnouncePeersP;
    await sleep(200);
    assert.equal(
      djPeersEvents.length,
      0,
      'silent ghost listener join/announce must not broadcast rtc:peers to DJ',
    );

    // Bidirectional WebRTC offer/answer relay between ghost listener and DJ works cleanly.
    const offerToDj = waitMatch(djConn.socket, 'rtc:signal', (p: any) => p?.kind === 'offer');
    ghostConn.socket.emit('rtc:offer', {
      roomId: ghostRoom.id,
      toUserId: dj.user.id,
      sdp: { type: 'offer', sdp: 'v=0-ghost' },
    });
    const receivedOffer = await offerToDj;
    assert.equal(receivedOffer.fromUserId, admin.user.id);

    const answerToGhost = waitMatch(ghostConn.socket, 'rtc:signal', (p: any) => p?.kind === 'answer');
    djConn.socket.emit('rtc:answer', {
      roomId: ghostRoom.id,
      toUserId: admin.user.id,
      sdp: { type: 'answer', sdp: 'v=0-dj' },
    });
    const receivedAnswer = await answerToGhost;
    assert.equal(receivedAnswer.fromUserId, dj.user.id);

    // Epic gift (200 xu) stays room-scoped (no spurious global VIP banner); VIP gift (1000 xu) broadcasts globally.
    const vipEvents: any[] = [];
    const vipCollector = (p: any): void => {
      if (p?.roomId === ghostRoom.id) vipEvents.push(p);
    };
    djConn.socket.on('app:global_vip_gift', vipCollector);
    try {
      const epicEventP = waitMatch(djConn.socket, 'gift:event', (p: any) => p?.gift?.code === 'gift_countryside_couple');
      expectOk(
        await server.api('POST', '/api/v1/gifts/send', {
          token: admin.accessToken,
          body: { roomId: ghostRoom.id, giftId: 'gift_countryside_couple', receiverId: dj.user.id, quantity: 1 },
        }),
        'send epic gift',
      );
      await epicEventP;
      await sleep(200);
      assert.equal(vipEvents.length, 0, '200-diamond epic gift must not fire global VIP broadcast');

      const vipBroadcastP = waitMatch(
        djConn.socket,
        'app:global_vip_gift',
        (p: any) => p?.roomId === ghostRoom.id && p?.giftCode === 'gift_campfire_meteor_vip',
      );
      expectOk(
        await server.api('POST', '/api/v1/gifts/send', {
          token: admin.accessToken,
          body: { roomId: ghostRoom.id, giftId: 'gift_campfire_meteor_vip', receiverId: dj.user.id, quantity: 1 },
        }),
        'send vip gift',
      );
      await vipBroadcastP;
    } finally {
      djConn.socket.off('app:global_vip_gift', vipCollector);
    }
  } finally {
    djConn.socket.off('rtc:peers', djPeersListener);
    ghostConn.socket.disconnect();
    djConn.socket.disconnect();
  }
});
