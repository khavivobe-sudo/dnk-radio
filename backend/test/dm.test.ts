/** DM: real-time 1:1 conversations, media messages, receipts, typing, privacy. */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { io as ioClient, type Socket } from 'socket.io-client';
import { expectError, expectOk, startTestServer, tinyPngBase64, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;
let userA: Session;
let userB: Session;
let userC: Session;
let socketA: Socket;
let socketB: Socket;
let conversationId: string;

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

async function upload(dataBase64: string, mimeType: string, purpose = 'dm'): Promise<{ url: string }> {
  return expectOk(
    await server.api<{ url: string }>('POST', '/api/v1/media', {
      token: userA.accessToken,
      body: { dataBase64, mimeType, purpose },
    }),
    'media upload',
  );
}

/** Fake but structurally valid m4a header (upload pipeline only checks mime/size). */
const VOICE_BASE64 = Buffer.from([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 0x4d, 0x34, 0x41, 0x20, 0, 0, 0, 0, 0x4d, 0x34, 0x41, 0x20, 0x69, 0x73, 0x6f, 0x6d]).toString('base64');

before(async () => {
  server = await startTestServer();
  userA = await server.devLogin(uniqueEmail('dm.a'), { displayName: 'DM Alice' });
  userB = await server.devLogin(uniqueEmail('dm.b'), { displayName: 'DM Bob' });
  userC = await server.devLogin(uniqueEmail('dm.c'), { displayName: 'DM Carol' });
  const [connA, connB] = await Promise.all([connectSocket(userA.accessToken), connectSocket(userB.accessToken)]);
  socketA = connA.socket;
  socketB = connB.socket;
  await Promise.all([connA.ready, connB.ready]);
});

after(async () => {
  socketA?.disconnect();
  socketB?.disconnect();
  await server.close();
});

test('conversations: get-or-create is idempotent, list/detail expose the peer + unread count', async () => {
  const created = expectOk(
    await server.api<any>('POST', '/api/v1/conversations', { token: userA.accessToken, body: { userId: userB.user.id } }),
    'create conversation',
  );
  conversationId = created.conversation.id;
  assert.ok(conversationId);
  assert.equal(created.conversation.otherUser.id, userB.user.id);
  assert.equal(created.conversation.unreadCount, 0);
  assert.equal(created.conversation.lastMessage, null);
  assert.equal(created.conversation.participants.length, 2);

  const again = expectOk(
    await server.api<any>('POST', '/api/v1/conversations', { token: userA.accessToken, body: { userId: userB.user.id } }),
    'get-or-create again',
  );
  assert.equal(again.conversation.id, conversationId);
  assert.equal(again.created, false);

  const listB = expectOk(await server.api<any>('GET', '/api/v1/conversations', { token: userB.accessToken }), 'B list');
  const entry = listB.items.find((item: any) => item.id === conversationId);
  assert.ok(entry);
  assert.equal(entry.otherUser.id, userA.user.id);
  assert.equal(entry.unreadCount, 0);

  const detail = expectOk(
    await server.api<any>('GET', `/api/v1/conversations/${conversationId}`, { token: userA.accessToken }),
    'detail',
  );
  assert.equal(detail.conversation.id, conversationId);
  assert.deepEqual(
    detail.conversation.participants.map((part: any) => part.id).sort(),
    [userA.user.id, userB.user.id].sort(),
  );

  // Third parties can't read the conversation.
  expectError(
    await server.api('GET', `/api/v1/conversations/${conversationId}`, { token: userC.accessToken }),
    403,
    'FORBIDDEN',
    'stranger detail',
  );
  expectError(
    await server.api('GET', `/api/v1/conversations/${conversationId}/messages`, { token: userC.accessToken }),
    403,
    'FORBIDDEN',
    'stranger messages',
  );
});

test('text message fans out dm:new to both participants and updates unread counts', async () => {
  const aEvent = waitEvent(socketA, 'dm:new', (payload: any) => payload?.message?.text === 'Chào Bob nhé');
  const bEvent = waitEvent(socketB, 'dm:new', (payload: any) => payload?.message?.text === 'Chào Bob nhé');
  const sent = expectOk(
    await server.api<any>('POST', `/api/v1/conversations/${conversationId}/messages`, {
      token: userA.accessToken,
      body: { type: 'text', text: 'Chào Bob nhé' },
    }),
    'send text',
  );
  assert.equal(sent.message.type, 'text');
  assert.equal(sent.message.sender.id, userA.user.id);
  assert.equal(sent.message.conversationId, conversationId);
  const [eventA, eventB] = await Promise.all([aEvent, bEvent]);
  assert.equal(eventA.conversationId, conversationId);
  assert.equal(eventB.message.id, sent.message.id);

  const listB = expectOk(await server.api<any>('GET', '/api/v1/conversations', { token: userB.accessToken }), 'B list');
  const entryB = listB.items.find((item: any) => item.id === conversationId);
  assert.equal(entryB.unreadCount, 1, 'recipient has 1 unread');
  assert.equal(entryB.lastMessage.text, 'Chào Bob nhé');
  const listA = expectOk(await server.api<any>('GET', '/api/v1/conversations', { token: userA.accessToken }), 'A list');
  assert.equal(listA.items.find((item: any) => item.id === conversationId).unreadCount, 0, 'sender has none');
});

test('image and voice messages reuse the uploads pipeline and carry media metadata', async () => {
  const image = await upload(tinyPngBase64(), 'image/png');
  assert.match(image.url, /\/uploads\/\d{4}\/\d{2}\/.+\.png$/);
  const imageEvent = waitEvent(socketB, 'dm:new', (payload: any) => payload?.message?.type === 'image');
  const imageMessage = expectOk(
    await server.api<any>('POST', `/api/v1/conversations/${conversationId}/messages`, {
      token: userA.accessToken,
      body: { type: 'image', mediaUrl: image.url, text: 'Ảnh nè' },
    }),
    'send image',
  );
  assert.equal(imageMessage.message.mediaUrl, image.url);
  assert.equal(imageMessage.message.text, 'Ảnh nè');
  assert.equal((await imageEvent).message.mediaUrl, image.url);

  const voice = await upload(VOICE_BASE64, 'audio/mp4');
  assert.match(voice.url, /\.m4a$/);
  const voiceEvent = waitEvent(socketB, 'dm:new', (payload: any) => payload?.message?.type === 'voice');
  const voiceMessage = expectOk(
    await server.api<any>('POST', `/api/v1/conversations/${conversationId}/messages`, {
      token: userA.accessToken,
      body: { type: 'voice', mediaUrl: voice.url, durationMs: 4200 },
    }),
    'send voice',
  );
  assert.equal(voiceMessage.message.type, 'voice');
  assert.equal(voiceMessage.message.durationMs, 4200);
  assert.equal(voiceMessage.message.mediaUrl, voice.url);
  const voiceEventPayload = await voiceEvent;
  assert.equal(voiceEventPayload.message.durationMs, 4200);

  // Validation: media types require mediaUrl, text types require text.
  expectError(
    await server.api('POST', `/api/v1/conversations/${conversationId}/messages`, {
      token: userA.accessToken,
      body: { type: 'image' },
    }),
    400,
    'VALIDATION_ERROR',
    'image without mediaUrl',
  );
  expectError(
    await server.api('POST', `/api/v1/conversations/${conversationId}/messages`, {
      token: userA.accessToken,
      body: { type: 'text', text: '   ' },
    }),
    400,
    'VALIDATION_ERROR',
    'empty text',
  );
});

test('read receipts clear unread counts and fan out dm:read to both sides', async () => {
  expectOk(
    await server.api('POST', `/api/v1/conversations/${conversationId}/messages`, {
      token: userB.accessToken,
      body: { type: 'text', text: 'Bob trả lời 1' },
    }),
    'B send 1',
  );
  const lastMessage = expectOk(
    await server.api<any>('POST', `/api/v1/conversations/${conversationId}/messages`, {
      token: userB.accessToken,
      body: { type: 'text', text: 'Bob trả lời 2' },
    }),
    'B send 2',
  );
  const beforeRead = expectOk(await server.api<any>('GET', '/api/v1/conversations', { token: userA.accessToken }), 'A list');
  assert.equal(beforeRead.items.find((item: any) => item.id === conversationId).unreadCount, 2);

  const readA = waitEvent(socketA, 'dm:read', (payload: any) => payload?.userId === userA.user.id);
  const readB = waitEvent(socketB, 'dm:read', (payload: any) => payload?.userId === userA.user.id);
  const receipt = expectOk(
    await server.api<any>('PATCH', `/api/v1/conversations/${conversationId}/read`, {
      token: userA.accessToken,
      body: { messageId: lastMessage.message.id },
    }),
    'mark read',
  );
  assert.equal(receipt.ok, true);
  assert.equal(receipt.lastReadMessageId, lastMessage.message.id);
  assert.equal(receipt.unreadCount, 0);
  const [readEventA, readEventB] = await Promise.all([readA, readB]);
  assert.equal(readEventA.conversationId, conversationId);
  assert.equal(readEventA.lastReadMessageId, lastMessage.message.id);
  assert.equal(readEventB.userId, userA.user.id);

  const afterRead = expectOk(await server.api<any>('GET', '/api/v1/conversations', { token: userA.accessToken }), 'A list after');
  assert.equal(afterRead.items.find((item: any) => item.id === conversationId).unreadCount, 0);
});

test('typing indicator is delivered to the peer only', async () => {
  const typingOn = waitEvent(socketB, 'dm:typing', (payload: any) => payload?.userId === userA.user.id && payload.isTyping === true);
  socketA.emit('dm:typing', { conversationId, isTyping: true });
  const on = await typingOn;
  assert.equal(on.conversationId, conversationId);

  const typingOff = waitEvent(socketB, 'dm:typing', (payload: any) => payload?.userId === userA.user.id && payload.isTyping === false);
  socketA.emit('dm:typing', { conversationId, isTyping: false });
  const off = await typingOff;
  assert.equal(off.isTyping, false);
});

test('messages paginate newest-first with a cursor', async () => {
  for (let i = 0; i < 5; i += 1) {
    expectOk(
      await server.api('POST', `/api/v1/conversations/${conversationId}/messages`, {
        token: userA.accessToken,
        body: { type: 'text', text: `Phân trang ${i}` },
      }),
      `page seed ${i}`,
    );
  }
  const page1 = expectOk(
    await server.api<any>('GET', `/api/v1/conversations/${conversationId}/messages?limit=2`, { token: userB.accessToken }),
    'page 1',
  );
  assert.equal(page1.items.length, 2);
  assert.ok(page1.nextCursor);
  assert.equal(page1.items[0].text, 'Phân trang 4');
  assert.equal(page1.items[1].text, 'Phân trang 3');
  const page2 = expectOk(
    await server.api<any>(
      'GET',
      `/api/v1/conversations/${conversationId}/messages?limit=2&cursor=${encodeURIComponent(page1.nextCursor)}`,
      { token: userB.accessToken },
    ),
    'page 2',
  );
  assert.equal(page2.items.length, 2);
  assert.notEqual(page2.items[0].id, page1.items[0].id);
  const page3 = expectOk(
    await server.api<any>(
      'GET',
      `/api/v1/conversations/${conversationId}/messages?limit=2&cursor=${encodeURIComponent(page2.nextCursor)}`,
      { token: userB.accessToken },
    ),
    'page 3',
  );
  assert.ok(page3.items.length >= 1);
  assert.ok(!page3.items.some((item: any) => item.id === page1.items[0].id));
});

test('privacy whoCanMessage and the block list are enforced with 403', async () => {
  // B restricts DMs to followers → A (not following) is blocked.
  expectOk(
    await server.api('PATCH', '/api/v1/me/privacy', { token: userB.accessToken, body: { whoCanMessage: 'nobody' } }),
    'B privacy nobody',
  );
  expectError(
    await server.api('POST', `/api/v1/conversations/${conversationId}/messages`, {
      token: userA.accessToken,
      body: { type: 'text', text: 'Bị chặn bởi privacy' },
    }),
    403,
    'MESSAGE_BLOCKED',
    'privacy block',
  );
  // B can still write to A (A's privacy is open).
  expectOk(
    await server.api('POST', `/api/v1/conversations/${conversationId}/messages`, {
      token: userB.accessToken,
      body: { type: 'text', text: 'Bob vẫn nhắn được' },
    }),
    'B can still send',
  );
  expectOk(
    await server.api('PATCH', '/api/v1/me/privacy', { token: userB.accessToken, body: { whoCanMessage: 'everyone' } }),
    'B privacy reset',
  );

  // Block list: either direction blocks sending.
  expectOk(await server.api('POST', `/api/v1/blocks/${userB.user.id}`, { token: userA.accessToken }), 'A blocks B');
  expectError(
    await server.api('POST', `/api/v1/conversations/${conversationId}/messages`, {
      token: userB.accessToken,
      body: { type: 'text', text: 'Bị chặn bởi block' },
    }),
    403,
    'BLOCKED',
    'blocked sender',
  );
  expectError(
    await server.api('POST', `/api/v1/conversations/${conversationId}/messages`, {
      token: userA.accessToken,
      body: { type: 'text', text: 'Mình đã chặn' },
    }),
    403,
    'BLOCKED',
    'blocker sender',
  );
  expectOk(await server.api('DELETE', `/api/v1/blocks/${userB.user.id}`, { token: userA.accessToken }), 'A unblocks B');
  expectOk(
    await server.api('POST', `/api/v1/conversations/${conversationId}/messages`, {
      token: userB.accessToken,
      body: { type: 'text', text: 'Hết bị chặn' },
    }),
    'send after unblock',
  );
});

test('dm notification is created for an inactive recipient and suppressed while they view the chat', async () => {
  // A read a message earlier, which marks the conversation "active"; simulate
  // leaving the chat screen so the recipient is genuinely inactive again.
  socketA.emit('dm:close', { conversationId });
  await new Promise((resolve) => setTimeout(resolve, 100));
  const countDm = async (): Promise<number> => {
    const notifications = expectOk(
      await server.api<any>('GET', '/api/v1/notifications?limit=100', { token: userA.accessToken }),
      'notifications',
    );
    return notifications.items.filter((item: any) => item.type === 'dm').length;
  };
  const before = await countDm();
  expectOk(
    await server.api('POST', `/api/v1/conversations/${conversationId}/messages`, {
      token: userB.accessToken,
      body: { type: 'text', text: 'Thông báo khi A không mở chat' },
    }),
    'B sends while A inactive',
  );
  const withNotification = await countDm();
  assert.equal(withNotification, before + 1);
  const notifications = expectOk(
    await server.api<any>('GET', '/api/v1/notifications?limit=100', { token: userA.accessToken }),
    'notifications 2',
  );
  const dmNotification = notifications.items.find((item: any) => item.type === 'dm');
  assert.equal(dmNotification.data.conversationId, conversationId);
  assert.ok(dmNotification.title.length > 0);

  // A opens the conversation → further messages must NOT create another notification.
  socketA.emit('dm:open', { conversationId });
  await new Promise((resolve) => setTimeout(resolve, 100));
  expectOk(
    await server.api('POST', `/api/v1/conversations/${conversationId}/messages`, {
      token: userB.accessToken,
      body: { type: 'text', text: 'A đang mở chat, không thông báo' },
    }),
    'B sends while A active',
  );
  const afterActive = await countDm();
  assert.equal(afterActive, withNotification, 'no notification spam while the peer is viewing');
  socketA.emit('dm:close', { conversationId });
});
