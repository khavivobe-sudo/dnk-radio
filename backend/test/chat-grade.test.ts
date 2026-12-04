/**
 * Chat/Telegram-grade backend tests (v3.5.0 R1, task-5).
 *
 * Covers the *new* surface added on top of the v2 DM contract:
 *   · conversation-scoped and global message search
 *   · batch multi-conversation forward (`messageIds[]` × `targetConversationIds[]`)
 *   · conversation-agnostic `POST/DELETE /messages/:id/reaction`
 *   · sticker catalog + sticker messages
 *   · `message:typing` / `message:read` / `message:reaction` realtime aliases
 *
 * Everything runs against the real HTTP server and real Socket.IO clients on a
 * throw-away SQLite database — no mocks, no stubbed services.
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { io as socketClient, type Socket } from 'socket.io-client';
import { expectError, expectOk, startTestServer, uniqueEmail, type TestServer } from './helpers.ts';

interface Actor {
  token: string;
  id: string;
}

interface Ctx {
  server: TestServer;
  a: Actor;
  b: Actor;
  c: Actor;
  conversationId: string;
  secondConversationId: string;
}

function connect(server: TestServer, token: string): Promise<Socket> {
  return new Promise((resolve, reject) => {
    const socket = socketClient(server.baseUrl, {
      path: '/rt',
      transports: ['websocket'],
      auth: { token, deviceId: `chatgrade-${Math.random().toString(36).slice(2, 8)}` },
      reconnection: false,
      forceNew: true,
      timeout: 8000,
    });
    const timer = setTimeout(() => reject(new Error('socket connect timeout')), 9000);
    socket.once('session:ready', () => {
      clearTimeout(timer);
      resolve(socket);
    });
    socket.once('connect_error', (err) => {
      clearTimeout(timer);
      reject(err);
    });
  });
}

function waitEvent<T = any>(socket: Socket, event: string, timeoutMs = 6000): Promise<T> {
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

async function boot(): Promise<Ctx> {
  const server = await startTestServer();
  const sa = await server.devLogin(uniqueEmail('grade.a'));
  const sb = await server.devLogin(uniqueEmail('grade.b'));
  const sc = await server.devLogin(uniqueEmail('grade.c'));
  const a = { token: sa.accessToken, id: String(sa.user.id) };
  const b = { token: sb.accessToken, id: String(sb.user.id) };
  const c = { token: sc.accessToken, id: String(sc.user.id) };

  const first = expectOk(
    await server.api<{ conversation: { id: string } }>('POST', '/api/v1/conversations', {
      token: a.token,
      body: { userId: b.id },
    }),
    'conversation a↔b',
  );
  const second = expectOk(
    await server.api<{ conversation: { id: string } }>('POST', '/api/v1/conversations', {
      token: a.token,
      body: { userId: c.id },
    }),
    'conversation a↔c',
  );
  return {
    server,
    a,
    b,
    c,
    conversationId: first.conversation.id,
    secondConversationId: second.conversation.id,
  };
}

async function send(
  server: TestServer,
  token: string,
  conversationId: string,
  body: Record<string, unknown>,
): Promise<{ status: number; body: { message?: any; error?: any } }> {
  return server.api('POST', `/api/v1/conversations/${conversationId}/messages`, { token, body }) as Promise<any>;
}

// ===========================================================================
// stickers
// ===========================================================================

test('stickers: catalog is public, grouped by pack and stable', async (t) => {
  const ctx = await boot();
  t.after(async () => ctx.server.close());

  const catalog = expectOk(await ctx.server.api<any>('GET', '/api/v1/stickers'), 'sticker catalog');
  assert.ok(Array.isArray(catalog.packs), 'packs must be an array');
  assert.ok(catalog.packs.length >= 3, 'at least three packs');
  assert.ok(catalog.total >= 18, `expected >= 18 stickers, got ${catalog.total}`);

  const ids = new Set<string>();
  for (const pack of catalog.packs) {
    assert.equal(typeof pack.pack, 'string');
    assert.ok(pack.items.length > 0, `pack ${pack.pack} must not be empty`);
    for (const item of pack.items) {
      assert.equal(typeof item.id, 'string');
      assert.equal(typeof item.name, 'string');
      assert.equal(typeof item.emoji, 'string');
      assert.equal(item.pack, pack.pack);
      assert.ok(!ids.has(item.id), `duplicate sticker id ${item.id}`);
      ids.add(item.id);
    }
  }
  assert.equal(ids.size, catalog.total, 'total must match the flattened count');
});

test('stickers: a sticker message stores stickerId, not media, and fans out', async (t) => {
  const ctx = await boot();
  const socketB = await connect(ctx.server, ctx.b.token);
  t.after(async () => {
    socketB.disconnect();
    await ctx.server.close();
  });
  const incoming = waitEvent<any>(socketB, 'dm:new');

  const catalog = expectOk(await ctx.server.api<any>('GET', '/api/v1/stickers'), 'catalog');
  const stickerId = catalog.packs[0].items[0].id as string;

  const sent = expectOk(
    await send(ctx.server, ctx.a.token, ctx.conversationId, { type: 'sticker', stickerId }),
    'send sticker',
  );
  assert.equal(sent.message.type, 'sticker');
  assert.equal(sent.message.stickerId, stickerId);
  assert.equal(sent.message.mediaUrl, null, 'sticker carries no media');
  assert.ok(sent.message.sticker, 'resolved sticker metadata is returned');
  assert.equal(sent.message.sticker.id, stickerId);
  assert.ok(sent.message.text.length > 0, 'emoji fallback text is filled in');

  const event = await incoming;
  assert.equal(event.message.id, sent.message.id);
  assert.equal(event.message.stickerId, stickerId);

  // Reply preview must render the sticker (type + stickerId), not blank text.
  const reply = expectOk(
    await send(ctx.server, ctx.b.token, ctx.conversationId, {
      type: 'text',
      text: 'Nhãn dán dễ thương',
      replyToId: sent.message.id,
    }),
    'reply to sticker',
  );
  assert.equal(reply.message.replyTo.type, 'sticker');
  assert.equal(reply.message.replyTo.stickerId, stickerId);
});

test('stickers: unknown / missing sticker ids are rejected', async (t) => {
  const ctx = await boot();
  t.after(async () => ctx.server.close());

  expectError(
    await send(ctx.server, ctx.a.token, ctx.conversationId, { type: 'sticker', stickerId: 'khong_ton_tai' }),
    400,
    'VALIDATION_ERROR',
    'unknown sticker',
  );
  expectError(
    await send(ctx.server, ctx.a.token, ctx.conversationId, { type: 'sticker' }),
    400,
    'VALIDATION_ERROR',
    'sticker without id',
  );
});

// ===========================================================================
// conversation-agnostic reactions
// ===========================================================================

test('generic /messages/:id/reaction works without knowing the conversation', async (t) => {
  const ctx = await boot();
  const socketB = await connect(ctx.server, ctx.b.token);
  t.after(async () => {
    socketB.disconnect();
    await ctx.server.close();
  });

  const message = expectOk(
    await send(ctx.server, ctx.a.token, ctx.conversationId, { type: 'text', text: 'Thả tim đi' }),
    'send',
  );
  const messageId = message.message.id as string;

  const reactionEvent = waitEvent<any>(socketB, 'message:reaction');
  const reacted = expectOk(
    await ctx.server.api<any>('POST', `/api/v1/messages/${messageId}/reaction`, {
      token: ctx.b.token,
      body: { emoji: '❤️' },
    }),
    'react by id',
  );
  assert.equal(reacted.conversationId, ctx.conversationId, 'server resolves the conversation');
  assert.equal(reacted.message.id, messageId);
  const heart = reacted.message.reactions.find((r: any) => r.emoji === '❤️');
  assert.ok(heart);
  assert.equal(heart.count, 1);
  assert.equal(heart.mine, true);

  const event = await reactionEvent;
  assert.equal(event.messageId, messageId);
  assert.equal(event.conversationId, ctx.conversationId);
  assert.ok(Array.isArray(event.reactions));

  // Unreact through the alias, with the emoji query param.
  const cleared = expectOk(
    await ctx.server.api<any>('DELETE', `/api/v1/messages/${messageId}/reaction?emoji=${encodeURIComponent('❤️')}`, {
      token: ctx.b.token,
    }),
    'unreact by id',
  );
  assert.deepEqual(cleared.message.reactions, []);

  // Unknown id → 404 MESSAGE_NOT_FOUND (not a 500).
  expectError(
    await ctx.server.api('POST', '/api/v1/messages/00000000-0000-4000-8000-000000000000/reaction', {
      token: ctx.b.token,
      body: { emoji: '❤️' },
    }),
    404,
    'MESSAGE_NOT_FOUND',
    'unknown message',
  );
});

test('generic reaction still enforces membership and the emoji whitelist', async (t) => {
  const ctx = await boot();
  t.after(async () => ctx.server.close());

  const message = expectOk(
    await send(ctx.server, ctx.a.token, ctx.conversationId, { type: 'text', text: 'Riêng tư' }),
    'send',
  );
  // c is not a participant of a↔b.
  expectError(
    await ctx.server.api('POST', `/api/v1/messages/${message.message.id}/reaction`, {
      token: ctx.c.token,
      body: { emoji: '❤️' },
    }),
    403,
    'FORBIDDEN',
    'outsider reaction',
  );
  expectError(
    await ctx.server.api('POST', `/api/v1/messages/${message.message.id}/reaction`, {
      token: ctx.a.token,
      body: { emoji: '💩' },
    }),
    400,
    'VALIDATION_ERROR',
    'non-whitelisted emoji',
  );
});

// ===========================================================================
// search
// ===========================================================================

test('conversation search: scoped, paginated and membership-guarded', async (t) => {
  const ctx = await boot();
  t.after(async () => ctx.server.close());

  for (const text of ['bản tình ca mùa thu', 'mùa thu Hà Nội', 'mùa hè Sài Gòn']) {
    expectOk(await send(ctx.server, ctx.a.token, ctx.conversationId, { type: 'text', text }), `send ${text}`);
  }
  expectOk(
    await send(ctx.server, ctx.a.token, ctx.secondConversationId, { type: 'text', text: 'mùa thu trong hội thoại khác' }),
    'send in other conversation',
  );

  const hit = expectOk(
    await ctx.server.api<any>(
      'GET',
      `/api/v1/conversations/${ctx.conversationId}/search?q=${encodeURIComponent('mùa thu')}`,
      { token: ctx.b.token },
    ),
    'scoped search',
  );
  assert.equal(hit.total, 2, 'only this conversation matches');
  assert.equal(hit.items.length, 2);
  for (const item of hit.items) {
    assert.equal(item.conversationId, ctx.conversationId);
    assert.ok(item.text.includes('mùa thu'));
  }
  // Newest first.
  const times = hit.items.map((item: any) => Date.parse(item.createdAt));
  assert.deepEqual(times, [...times].sort((a, b) => b - a));

  // Pagination returns a cursor.
  const page1 = expectOk(
    await ctx.server.api<any>(
      'GET',
      `/api/v1/conversations/${ctx.conversationId}/search?q=${encodeURIComponent('mùa thu')}&limit=1`,
      { token: ctx.b.token },
    ),
    'search page 1',
  );
  assert.equal(page1.items.length, 1);
  assert.ok(page1.nextCursor, 'a second match must produce a cursor');
  const page2 = expectOk(
    await ctx.server.api<any>(
      'GET',
      `/api/v1/conversations/${ctx.conversationId}/search?q=${encodeURIComponent('mùa thu')}&limit=1&cursor=${encodeURIComponent(page1.nextCursor)}`,
      { token: ctx.b.token },
    ),
    'search page 2',
  );
  assert.equal(page2.items.length, 1);
  assert.notEqual(page2.items[0].id, page1.items[0].id);

  // An outsider cannot search a conversation they do not belong to.
  expectError(
    await ctx.server.api('GET', `/api/v1/conversations/${ctx.conversationId}/search?q=${encodeURIComponent('mùa')}`, {
      token: ctx.c.token,
    }),
    403,
    'FORBIDDEN',
    'outsider search',
  );

  // Query length is validated exactly like the global search.
  expectError(
    await ctx.server.api('GET', `/api/v1/conversations/${ctx.conversationId}/search?q=a`, { token: ctx.b.token }),
    400,
    'VALIDATION_ERROR',
    'one-char query',
  );
});

test('conversation search: LIKE wildcards are escaped, not interpreted', async (t) => {
  const ctx = await boot();
  t.after(async () => ctx.server.close());

  expectOk(await send(ctx.server, ctx.a.token, ctx.conversationId, { type: 'text', text: 'trăm phần trăm' }), 'send 1');
  expectOk(await send(ctx.server, ctx.a.token, ctx.conversationId, { type: 'text', text: 'trăm phần ngàn' }), 'send 2');

  // A literal `%` must NOT match everything (it would without ESCAPE). The
  // term needs the shared 2-char minimum, so `%%` is the shortest legal probe.
  const literal = expectOk(
    await ctx.server.api<any>(
      'GET',
      `/api/v1/conversations/${ctx.conversationId}/search?q=${encodeURIComponent('%%')}`,
      { token: ctx.b.token },
    ),
    'literal percent search',
  );
  assert.equal(literal.total, 0, 'a %% term must not act as a wildcard');

  // `_` is the other LIKE wildcard: `tr_m` must not match `trăm`.
  const underscore = expectOk(
    await ctx.server.api<any>(
      'GET',
      `/api/v1/conversations/${ctx.conversationId}/search?q=${encodeURIComponent('tr_m')}`,
      { token: ctx.b.token },
    ),
    'literal underscore search',
  );
  assert.equal(underscore.total, 0, 'a _ term must not match a single character');
});

test('global message search spans every conversation the viewer belongs to', async (t) => {
  const ctx = await boot();
  t.after(async () => ctx.server.close());

  expectOk(await send(ctx.server, ctx.a.token, ctx.conversationId, { type: 'text', text: 'gặp nhau cuối tuần' }), 'send 1');
  expectOk(
    await send(ctx.server, ctx.a.token, ctx.secondConversationId, { type: 'text', text: 'gặp nhau ở quán quen' }),
    'send 2',
  );

  const mine = expectOk(
    await ctx.server.api<any>('GET', `/api/v1/messages/search?q=${encodeURIComponent('gặp nhau')}`, {
      token: ctx.a.token,
    }),
    'global search (a)',
  );
  assert.equal(mine.items.length, 2, 'a sees both conversations');
  const conversationIds = new Set(mine.items.map((item: any) => item.conversation.id));
  assert.ok(conversationIds.has(ctx.conversationId));
  assert.ok(conversationIds.has(ctx.secondConversationId));
  for (const item of mine.items) {
    assert.ok(item.message && item.conversation, 'each hit carries both objects');
    assert.ok(item.message.text.includes('gặp nhau'));
  }

  // b only belongs to the first conversation.
  const theirs = expectOk(
    await ctx.server.api<any>('GET', `/api/v1/messages/search?q=${encodeURIComponent('gặp nhau')}`, {
      token: ctx.b.token,
    }),
    'global search (b)',
  );
  assert.equal(theirs.items.length, 1, 'b never sees the a↔c thread');
  assert.equal(theirs.items[0].conversation.id, ctx.conversationId);

  // c belongs only to the second thread, so it sees exactly that one hit.
  const otherSide = expectOk(
    await ctx.server.api<any>('GET', `/api/v1/messages/search?q=${encodeURIComponent('gặp nhau')}`, {
      token: ctx.c.token,
    }),
    'global search (c)',
  );
  assert.equal(otherSide.items.length, 1, 'c never sees the a↔b thread');
  assert.equal(otherSide.items[0].conversation.id, ctx.secondConversationId);

  // A query shorter than two characters is rejected on the global endpoint too.
  expectError(
    await ctx.server.api('GET', `/api/v1/messages/search?q=${encodeURIComponent('g')}`, {
      token: ctx.a.token,
    }),
    400,
    'VALIDATION_ERROR',
    'too-short query',
  );
});

test('global search never returns recalled messages', async (t) => {
  const ctx = await boot();
  t.after(async () => ctx.server.close());

  const sent = expectOk(
    await send(ctx.server, ctx.a.token, ctx.conversationId, { type: 'text', text: 'tin sẽ thu hồi ngay' }),
    'send',
  );
  const before = expectOk(
    await ctx.server.api<any>('GET', `/api/v1/messages/search?q=${encodeURIComponent('thu hồi')}`, {
      token: ctx.a.token,
    }),
    'search before recall',
  );
  assert.equal(before.items.length, 1);

  expectOk(
    await ctx.server.api<any>('DELETE', `/api/v1/conversations/${ctx.conversationId}/messages/${sent.message.id}`, {
      token: ctx.a.token,
    }),
    'unsend',
  );
  const after = expectOk(
    await ctx.server.api<any>('GET', `/api/v1/messages/search?q=${encodeURIComponent('thu hồi')}`, {
      token: ctx.a.token,
    }),
    'search after recall',
  );
  assert.deepEqual(after.items, [], 'recalled text is never searchable');
});

// ===========================================================================
// batch forward
// ===========================================================================

test('batch forward copies several messages into several conversations', async (t) => {
  const ctx = await boot();
  const socketB = await connect(ctx.server, ctx.b.token);
  t.after(async () => {
    socketB.disconnect();
    await ctx.server.close();
  });

  const first = expectOk(await send(ctx.server, ctx.a.token, ctx.conversationId, { type: 'text', text: 'Tin một' }), 'm1');
  const second = expectOk(await send(ctx.server, ctx.a.token, ctx.conversationId, { type: 'text', text: 'Tin hai' }), 'm2');

  // Register AFTER the two source sends, so the first `dm:new` b sees is a copy.
  const forwardedForB = new Promise<any>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('timeout waiting for forwarded dm:new')), 6000);
    const handler = (payload: any): void => {
      if (!payload?.message?.forwardedFromId) return;
      clearTimeout(timer);
      socketB.off('dm:new', handler);
      resolve(payload);
    };
    socketB.on('dm:new', handler);
  });

  const result = expectOk(
    await ctx.server.api<any>('POST', `/api/v1/conversations/${ctx.conversationId}/messages/forward`, {
      token: ctx.a.token,
      body: {
        messageIds: [first.message.id, second.message.id],
        targetConversationIds: [ctx.conversationId, ctx.secondConversationId],
      },
    }),
    'batch forward',
  );
  assert.equal(result.ok, true);
  assert.equal(result.results.length, 2, 'one result per target');
  assert.equal(result.totalCreated, 4, '2 messages × 2 targets');
  for (const item of result.results) {
    assert.equal(item.ok, true);
    assert.equal(item.messages.length, 2);
  }
  // Order inside each target follows the source order.
  const intoFirst = result.results.find((r: any) => r.conversationId === ctx.conversationId);
  assert.deepEqual(
    intoFirst.messages.map((m: any) => m.text),
    ['Tin một', 'Tin hai'],
  );
  // Each copy points at its source and is marked forwarded.
  for (const item of result.results) {
    for (const copy of item.messages) {
      assert.ok(copy.forwardedFromId, 'copy records the source message');
      assert.notEqual(copy.id, first.message.id);
      assert.notEqual(copy.id, second.message.id);
    }
  }

  // The peer really received a realtime copy (not a synthetic echo).
  const event = await forwardedForB;
  assert.ok(event.message.forwardedFromId, 'dm:new carries the forwarded copy');

  // The second conversation actually holds the copies.
  const inSecond = expectOk(
    await ctx.server.api<any>('GET', `/api/v1/conversations/${ctx.secondConversationId}/messages?limit=20`, {
      token: ctx.a.token,
    }),
    'messages of target 2',
  );
  assert.equal(inSecond.items.length, 2);
});

test('batch forward validates ids, caps and target membership', async (t) => {
  const ctx = await boot();
  t.after(async () => ctx.server.close());

  const message = expectOk(
    await send(ctx.server, ctx.a.token, ctx.conversationId, { type: 'text', text: 'Nguồn' }),
    'source',
  );
  const url = `/api/v1/conversations/${ctx.conversationId}/messages/forward`;

  expectError(
    await ctx.server.api('POST', url, { token: ctx.a.token, body: { messageIds: [], targetConversationIds: [ctx.secondConversationId] } }),
    400,
    'VALIDATION_ERROR',
    'empty messageIds',
  );
  expectError(
    await ctx.server.api('POST', url, { token: ctx.a.token, body: { messageIds: [message.message.id], targetConversationIds: [] } }),
    400,
    'VALIDATION_ERROR',
    'empty targets',
  );
  expectError(
    await ctx.server.api('POST', url, {
      token: ctx.a.token,
      body: {
        messageIds: Array.from({ length: 21 }, () => message.message.id),
        targetConversationIds: [ctx.conversationId],
      },
    }),
    400,
    'VALIDATION_ERROR',
    'too many messages',
  );
  expectError(
    await ctx.server.api('POST', url, {
      token: ctx.a.token,
      body: {
        messageIds: [message.message.id],
        targetConversationIds: Array.from({ length: 11 }, () => ctx.conversationId),
      },
    }),
    400,
    'VALIDATION_ERROR',
    'too many targets',
  );

  // A target the sender cannot access fails that row (and, when it is the only
  // target, the whole call) instead of silently succeeding.
  expectError(
    await ctx.server.api('POST', url, {
      token: ctx.a.token,
      body: { messageIds: [message.message.id], targetConversationIds: ['00000000-0000-4000-8000-000000000001'] },
    }),
    403,
    'FORBIDDEN',
    'unknown target',
  );

  // Sources must come from the conversation named in the path.
  const other = expectOk(
    await send(ctx.server, ctx.a.token, ctx.secondConversationId, { type: 'text', text: 'Khác thread' }),
    'other conversation message',
  );
  expectError(
    await ctx.server.api('POST', `/api/v1/conversations/${ctx.conversationId}/messages/forward`, {
      token: ctx.a.token,
      body: { messageIds: [other.message.id], targetConversationIds: [ctx.conversationId] },
    }),
    404,
    'MESSAGE_NOT_FOUND',
    'source from another conversation',
  );
});

test('batch forward partially succeeds and reports per-target errors', async (t) => {
  const ctx = await boot();
  t.after(async () => ctx.server.close());

  const message = expectOk(
    await send(ctx.server, ctx.a.token, ctx.conversationId, { type: 'text', text: 'Một nửa thành công' }),
    'source',
  );
  const result = expectOk(
    await ctx.server.api<any>('POST', `/api/v1/conversations/${ctx.conversationId}/messages/forward`, {
      token: ctx.a.token,
      body: {
        messageIds: [message.message.id],
        targetConversationIds: [ctx.secondConversationId, '00000000-0000-4000-8000-000000000001'],
      },
    }),
    'mixed forward',
  );
  assert.equal(result.totalCreated >= 1, true, 'at least the valid target succeeded');
  const good = result.results.find((r: any) => r.conversationId === ctx.secondConversationId);
  const bad = result.results.find((r: any) => r.conversationId === '00000000-0000-4000-8000-000000000001');
  assert.equal(good.ok, true);
  assert.equal(good.messages.length, 1);
  assert.equal(bad.ok, false);
  assert.equal(typeof bad.error, 'string');
});

// ===========================================================================
// realtime aliases
// ===========================================================================

test('message:typing and message:read aliases reach the peer', async (t) => {
  const ctx = await boot();
  const socketA = await connect(ctx.server, ctx.a.token);
  const socketB = await connect(ctx.server, ctx.b.token);
  t.after(async () => {
    socketA.disconnect();
    socketB.disconnect();
    await ctx.server.close();
  });

  // b listens for typing emitted by a.
  const typingPromise = waitEvent<any>(socketB, 'message:typing');
  socketA.emit('dm:typing', { conversationId: ctx.conversationId, isTyping: true });
  const typing = await typingPromise;
  assert.equal(typing.conversationId, ctx.conversationId);
  assert.equal(typing.userId, ctx.a.id);
  assert.equal(typing.typing, true);
  assert.equal(typing.isTyping, true, 'both field spellings are present');

  // Read receipt alias: b reads, a is notified via message:read.
  const message = expectOk(
    await send(ctx.server, ctx.a.token, ctx.conversationId, { type: 'text', text: 'Đã đọc chưa?' }),
    'send',
  );
  const readPromise = waitEvent<any>(socketA, 'message:read');
  expectOk(
    await ctx.server.api<any>('PATCH', `/api/v1/conversations/${ctx.conversationId}/read`, {
      token: ctx.b.token,
      body: { messageId: message.message.id },
    }),
    'mark read',
  );
  const read = await readPromise;
  assert.equal(read.conversationId, ctx.conversationId);
  assert.equal(read.userId, ctx.b.id);
  assert.equal(read.lastReadMessageId, message.message.id);
  assert.ok(typeof read.readAt === 'string');
});

test('typing alias is never echoed back to the typing user', async (t) => {
  const ctx = await boot();
  const socketA = await connect(ctx.server, ctx.a.token);
  t.after(async () => {
    socketA.disconnect();
    await ctx.server.close();
  });

  let selfEcho = 0;
  socketA.on('message:typing', () => {
    selfEcho += 1;
  });
  socketA.emit('dm:typing', { conversationId: ctx.conversationId, isTyping: true });
  await new Promise((resolve) => setTimeout(resolve, 350));
  assert.equal(selfEcho, 0, 'the typing user must not receive their own alias event');
});
