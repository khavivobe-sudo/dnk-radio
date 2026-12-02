/**
 * DM v2 integration tests — reactions, reply, edit, unsend, pin, forward, search.
 * Contract: 03-docs/API_DM_V2.md §2.
 *
 * Everything runs against the real server (real HTTP + real Socket.IO clients)
 * on an ephemeral port with a throw-away SQLite database.
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { io as socketClient, type Socket } from 'socket.io-client';
import { expectError, expectOk, startTestServer, uniqueEmail, type TestServer } from './helpers.ts';

interface Ctx {
  server: TestServer;
  a: { token: string; id: string };
  b: { token: string; id: string };
  c: { token: string; id: string };
  conversationId: string;
}

async function boot(): Promise<Ctx> {
  const server = await startTestServer();
  const sa = await server.devLogin(uniqueEmail('dma'));
  const sb = await server.devLogin(uniqueEmail('dmb'));
  const sc = await server.devLogin(uniqueEmail('dmc'));
  const a = { token: sa.accessToken, id: String(sa.user.id) };
  const b = { token: sb.accessToken, id: String(sb.user.id) };
  const c = { token: sc.accessToken, id: String(sc.user.id) };

  const created = expectOk(
    await server.api<{ conversation: { id: string } }>('POST', '/api/v1/conversations', {
      token: a.token,
      body: { userId: b.id },
    }),
    'create conversation',
  );
  return { server, a, b, c, conversationId: created.conversation.id };
}

function connect(server: TestServer, token: string): Promise<Socket> {
  return new Promise((resolve, reject) => {
    const socket = socketClient(server.baseUrl, {
      path: '/rt',
      transports: ['websocket'],
      auth: { token, deviceId: `dmv2-${Math.random().toString(36).slice(2, 8)}` },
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

async function send(server: TestServer, token: string, conversationId: string, body: Record<string, unknown>) {
  return server.api<{ message: any }>('POST', `/api/v1/conversations/${conversationId}/messages`, { token, body });
}

test('dm v2: reply, reactions, edit, unsend, pin, forward, search', async (t) => {
  const ctx = await boot();
  t.after(async () => ctx.server.close());
  const { server, a, b, conversationId } = ctx;

  await t.test('reply attaches a preview of the original message', async () => {
    const original = expectOk(await send(server, a.token, conversationId, { type: 'text', text: 'Tin gốc' }), 'send original');
    assert.equal(original.message.replyToId, null, 'new message has no reply target');
    assert.deepEqual(original.message.reactions, [], 'new message has no reactions');
    assert.equal(original.message.pinned, false, 'new message is not pinned');
    assert.equal(original.message.deletedAt, null, 'new message is not deleted');

    const reply = expectOk(
      await send(server, b.token, conversationId, { type: 'text', text: 'Trả lời', replyToId: original.message.id }),
      'send reply',
    );
    assert.equal(reply.message.replyToId, original.message.id);
    assert.ok(reply.message.replyTo, 'reply carries a preview');
    assert.equal(reply.message.replyTo.text, 'Tin gốc');
    assert.equal(reply.message.replyTo.deleted, false);
  });

  await t.test('reply to a message outside the conversation is rejected', async () => {
    const strangerConv = expectOk(
      await server.api<{ conversation: { id: string } }>('POST', '/api/v1/conversations', {
        token: `${a.token}`,
        body: { userId: ctx.c.id },
      }),
      'second conversation',
    );
    const other = expectOk(
      await send(server, a.token, strangerConv.conversation.id, { type: 'text', text: 'Ở hội thoại khác' }),
      'message in other conversation',
    );
    const res = await send(server, a.token, conversationId, {
      type: 'text',
      text: 'Trả lời chéo',
      replyToId: other.message.id,
    });
    expectError(res, 404, 'MESSAGE_NOT_FOUND', 'cross-conversation reply');
  });

  await t.test('react → count 1 mine true → react again is idempotent → unreact → 0', async () => {
    const message = expectOk(await send(server, a.token, conversationId, { type: 'text', text: 'Thả tim nào' }), 'send');
    const id = message.message.id;

    const first = expectOk(
      await server.api<{ message: any }>('POST', `/api/v1/conversations/${conversationId}/messages/${id}/reactions`, {
        token: b.token,
        body: { emoji: '❤️' },
      }),
      'react',
    );
    const heart = first.message.reactions.find((r: any) => r.emoji === '❤️');
    assert.ok(heart, 'heart reaction present');
    assert.equal(heart.count, 1);
    assert.equal(heart.mine, true, 'viewer is the reactor');

    // Repeating the same reaction must not add a second row.
    const again = expectOk(
      await server.api<{ message: any }>('POST', `/api/v1/conversations/${conversationId}/messages/${id}/reactions`, {
        token: b.token,
        body: { emoji: '❤️' },
      }),
      'react again',
    );
    assert.equal(again.message.reactions.find((r: any) => r.emoji === '❤️').count, 1, 'still one heart');

    // A different emoji replaces the previous one (one reaction per user).
    const replaced = expectOk(
      await server.api<{ message: any }>('POST', `/api/v1/conversations/${conversationId}/messages/${id}/reactions`, {
        token: b.token,
        body: { emoji: '🔥' },
      }),
      'change reaction',
    );
    assert.equal(replaced.message.reactions.length, 1, 'only one reaction per user');
    assert.equal(replaced.message.reactions[0].emoji, '🔥');
    assert.equal(replaced.message.reactions[0].mine, true);

    const removed = expectOk(
      await server.api<{ message: any }>(
        'DELETE',
        `/api/v1/conversations/${conversationId}/messages/${id}/reactions`,
        { token: b.token },
      ),
      'unreact',
    );
    assert.deepEqual(removed.message.reactions, [], 'all reactions cleared');
  });

  await t.test('reaction rejects an emoji outside the whitelist', async () => {
    const message = expectOk(await send(server, a.token, conversationId, { type: 'text', text: 'Thử emoji lạ' }), 'send');
    const res = await server.api(
      'POST',
      `/api/v1/conversations/${conversationId}/messages/${message.message.id}/reactions`,
      { token: a.token, body: { emoji: '🦄' } },
    );
    expectError(res, 400, 'VALIDATION_ERROR', 'whitelist');
  });

  await t.test('edit own text message; editedAt is set and text updated', async () => {
    const message = expectOk(await send(server, a.token, conversationId, { type: 'text', text: 'Ban đầu' }), 'send');
    const edited = expectOk(
      await server.api<{ message: any }>(
        'PATCH',
        `/api/v1/conversations/${conversationId}/messages/${message.message.id}`,
        { token: a.token, body: { text: 'Đã sửa' } },
      ),
      'edit own',
    );
    assert.equal(edited.message.text, 'Đã sửa');
    assert.ok(edited.message.editedAt, 'editedAt is set');
  });

  await t.test('editing somebody else\'s message is forbidden', async () => {
    const message = expectOk(await send(server, a.token, conversationId, { type: 'text', text: 'Của A' }), 'send');
    const res = await server.api(
      'PATCH',
      `/api/v1/conversations/${conversationId}/messages/${message.message.id}`,
      { token: b.token, body: { text: 'B chiếm quyền' } },
    );
    expectError(res, 403, 'NOT_MESSAGE_OWNER', 'edit foreign message');
  });

  await t.test('editing a media message is rejected', async () => {
    const message = expectOk(
      await send(server, a.token, conversationId, { type: 'image', mediaUrl: '/uploads/x.png' }),
      'send image',
    );
    const res = await server.api(
      'PATCH',
      `/api/v1/conversations/${conversationId}/messages/${message.message.id}`,
      { token: a.token, body: { text: 'Sửa ảnh' } },
    );
    expectError(res, 400, 'VALIDATION_ERROR', 'edit media');
  });

  await t.test('unsend keeps the row but hides text, media and reactions', async () => {
    const message = expectOk(
      await send(server, b.token, conversationId, { type: 'text', text: 'Sẽ bị thu hồi' }),
      'send',
    );
    const id = message.message.id;
    expectOk(
      await server.api('POST', `/api/v1/conversations/${conversationId}/messages/${id}/reactions`, {
        token: a.token,
        body: { emoji: '😂' },
      }),
      'react before unsend',
    );

    const unsent = expectOk(
      await server.api<{ ok: boolean; message: any }>(
        'DELETE',
        `/api/v1/conversations/${conversationId}/messages/${id}`,
        { token: b.token },
      ),
      'unsend own',
    );
    assert.equal(unsent.message.text, '', 'text cleared');
    assert.equal(unsent.message.mediaUrl, null, 'media cleared');
    assert.deepEqual(unsent.message.reactions, [], 'reactions cleared');
    assert.ok(unsent.message.deletedAt, 'deletedAt set');

    // The row still exists in history (soft delete), so pagination is stable.
    const history = expectOk(
      await server.api<{ items: any[] }>(
        'GET',
        `/api/v1/conversations/${conversationId}/messages?limit=50`,
        { token: a.token },
      ),
      'history',
    );
    const found = history.items.find((item) => item.id === id);
    assert.ok(found, 'recalled message is still listed');
    assert.ok(found.deletedAt, 'and is marked deleted');
  });

  await t.test('unsending somebody else\'s message is forbidden', async () => {
    const message = expectOk(await send(server, a.token, conversationId, { type: 'text', text: 'Của A' }), 'send');
    const res = await server.api(
      'DELETE',
      `/api/v1/conversations/${conversationId}/messages/${message.message.id}`,
      { token: b.token },
    );
    expectError(res, 403, 'NOT_MESSAGE_OWNER', 'unsend foreign');
  });

  await t.test('reply preview marks an unsent original as deleted', async () => {
    const original = expectOk(await send(server, a.token, conversationId, { type: 'text', text: 'Gốc' }), 'send');
    const reply = expectOk(
      await send(server, b.token, conversationId, { type: 'text', text: 'Đáp', replyToId: original.message.id }),
      'reply',
    );
    expectOk(
      await server.api('DELETE', `/api/v1/conversations/${conversationId}/messages/${original.message.id}`, {
        token: a.token,
      }),
      'unsend original',
    );

    const reread = expectOk(
      await server.api<{ message: any }>(
        'GET',
        `/api/v1/conversations/${conversationId}/messages?limit=50`,
        { token: b.token },
      ),
      'reload',
    );
    const fresh = reread.items.find((item: any) => item.id === reply.message.id);
    assert.equal(fresh.replyTo.deleted, true, 'reply preview flagged deleted');
    assert.equal(fresh.replyTo.text, '', 'reply preview hides the body');
  });

  await t.test('pin / list pins / unpin', async () => {
    const message = expectOk(await send(server, a.token, conversationId, { type: 'text', text: 'Ghim tôi' }), 'send');
    const id = message.message.id;

    const pinned = expectOk(
      await server.api<{ pinned: boolean; message: any }>(
        'POST',
        `/api/v1/conversations/${conversationId}/messages/${id}/pin`,
        { token: a.token },
      ),
      'pin',
    );
    assert.equal(pinned.pinned, true);
    assert.equal(pinned.message.pinned, true);

    const list = expectOk(
      await server.api<{ items: any[] }>('GET', `/api/v1/conversations/${conversationId}/pins`, { token: b.token }),
      'list pins',
    );
    assert.equal(list.items.length, 1);
    assert.equal(list.items[0].id, id);

    const unpinned = expectOk(
      await server.api<{ pinned: boolean }>(
        'DELETE',
        `/api/v1/conversations/${conversationId}/messages/${id}/pin`,
        { token: b.token },
      ),
      'unpin',
    );
    assert.equal(unpinned.pinned, false);

    const empty = expectOk(
      await server.api<{ items: any[] }>('GET', `/api/v1/conversations/${conversationId}/pins`, { token: a.token }),
      'list pins after unpin',
    );
    assert.equal(empty.items.length, 0);
  });

  await t.test('a recalled message cannot be pinned', async () => {
    const message = expectOk(await send(server, a.token, conversationId, { type: 'text', text: 'Xoá rồi ghim' }), 'send');
    const id = message.message.id;
    expectOk(
      await server.api('DELETE', `/api/v1/conversations/${conversationId}/messages/${id}`, { token: a.token }),
      'unsend',
    );
    const res = await server.api('POST', `/api/v1/conversations/${conversationId}/messages/${id}/pin`, {
      token: a.token,
    });
    expectError(res, 404, 'MESSAGE_NOT_FOUND', 'pin unsent');
  });

  await t.test('forward copies content and references the source message', async () => {
    const source = expectOk(await send(server, a.token, conversationId, { type: 'text', text: 'Chuyển tôi đi' }), 'send');
    const other = expectOk(
      await server.api<{ conversation: { id: string } }>('POST', '/api/v1/conversations', {
        token: a.token,
        body: { userId: ctx.c.id },
      }),
      'other conversation',
    );

    const forwarded = expectOk(
      await send(server, a.token, other.conversation.id, { forwardFromId: source.message.id }),
      'forward',
    );
    assert.equal(forwarded.message.text, 'Chuyển tôi đi', 'content copied');
    assert.equal(forwarded.message.forwardedFromId, source.message.id, 'source id recorded');
    assert.equal(forwarded.message.conversationId, other.conversation.id, 'landed in the target conversation');
  });

  await t.test('forwarding a message you cannot read is forbidden', async () => {
    // A and B share `conversationId`; C is not a participant there.
    const source = expectOk(await send(server, a.token, conversationId, { type: 'text', text: 'Bí mật' }), 'send');
    // Give C a conversation with A so the request is authenticated and has a target.
    const cWithA = expectOk(
      await server.api<{ conversation: { id: string } }>('POST', '/api/v1/conversations', {
        token: ctx.c.token,
        body: { userId: a.id },
      }),
      'c-a conversation',
    );
    const res = await send(server, ctx.c.token, cWithA.conversation.id, { forwardFromId: source.message.id });
    // C is in a conversation with A but NOT in the A↔B conversation where the source lives.
    expectError(res, 403, 'NOT_PARTICIPANT', 'forward unreadable');
  });

  await t.test('search finds messages inside my conversations only', async () => {
    const marker = `zebra${Date.now()}`;
    expectOk(await send(server, a.token, conversationId, { type: 'text', text: `Tìm ${marker} nhé` }), 'send');

    const found = expectOk(
      await server.api<{ items: Array<{ conversation: any; messages: any[] }> }>(
        'GET',
        `/api/v1/conversations/search?q=${encodeURIComponent(marker)}`,
        { token: b.token },
      ),
      'search',
    );
    assert.ok(found.items.length >= 1, 'search hit at least one conversation');
    const hit = found.items.find((item) => item.conversation.id === conversationId);
    assert.ok(hit, 'the shared conversation is in the results');
    assert.ok(hit!.messages.some((m) => m.text.includes(marker)), 'matching message returned');

    // C is not a participant → must not see that conversation.
    const hidden = expectOk(
      await server.api<{ items: Array<{ conversation: any }> }>(
        'GET',
        `/api/v1/conversations/search?q=${encodeURIComponent(marker)}`,
        { token: ctx.c.token },
      ),
      'search as outsider',
    );
    assert.equal(hidden.items.length, 0, 'outsider sees nothing');
  });

  await t.test('search validates the query length', async () => {
    const res = await server.api('GET', '/api/v1/conversations/search?q=a', { token: a.token });
    expectError(res, 400, 'VALIDATION_ERROR', 'short query');
  });

  await t.test('non-participants cannot react to, edit or pin messages', async () => {
    const message = expectOk(await send(server, a.token, conversationId, { type: 'text', text: 'Riêng tư' }), 'send');
    const id = message.message.id;
    const outsider = ctx.c.token;

    expectError(
      await server.api('POST', `/api/v1/conversations/${conversationId}/messages/${id}/reactions`, {
        token: outsider,
        body: { emoji: '👍' },
      }),
      403,
      'FORBIDDEN',
      'outsider react',
    );
    expectError(
      await server.api('PATCH', `/api/v1/conversations/${conversationId}/messages/${id}`, {
        token: outsider,
        body: { text: 'hack' },
      }),
      403,
      'FORBIDDEN',
      'outsider edit',
    );
    expectError(
      await server.api('POST', `/api/v1/conversations/${conversationId}/messages/${id}/pin`, { token: outsider }),
      403,
      'FORBIDDEN',
      'outsider pin',
    );
  });

  await t.test('unknown message ids return MESSAGE_NOT_FOUND', async () => {
    const missing = '00000000-0000-4000-8000-000000000000';
    const res = await server.api(
      'POST',
      `/api/v1/conversations/${conversationId}/messages/${missing}/reactions`,
      { token: a.token, body: { emoji: '❤️' } },
    );
    expectError(res, 404, 'MESSAGE_NOT_FOUND', 'unknown message');
  });

  await t.test('dm:update is broadcast to both participants', async () => {
    const socketA = await connect(server, a.token);
    const socketB = await connect(server, b.token);
    t.after(() => {
      socketA.close();
      socketB.close();
    });

    const message = expectOk(await send(server, a.token, conversationId, { type: 'text', text: 'Realtime nhé' }), 'send');
    const id = message.message.id;

    const waitA = new Promise<any>((resolve) => socketA.once('dm:update', resolve));
    const waitB = new Promise<any>((resolve) => socketB.once('dm:update', resolve));
    expectOk(
      await server.api('POST', `/api/v1/conversations/${conversationId}/messages/${id}/reactions`, {
        token: a.token,
        body: { emoji: '❤️' },
      }),
      'react',
    );
    const [payloadA, payloadB] = await Promise.all([waitA, waitB]);
    assert.equal(payloadA.conversationId, conversationId);
    assert.equal(payloadB.message.id, id);
    assert.ok(
      payloadB.message.reactions.some((r: any) => r.emoji === '❤️'),
      'broadcast carries the fresh reactions',
    );
  });
});
