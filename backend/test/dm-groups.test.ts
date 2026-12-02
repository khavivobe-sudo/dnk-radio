/**
 * Group conversation integration tests (contract: 03-docs/API_DM_V2.md §3).
 * Real HTTP + real Socket.IO clients against an ephemeral server.
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { io as socketClient, type Socket } from 'socket.io-client';
import { expectError, expectOk, startTestServer, uniqueEmail, type TestServer } from './helpers.ts';

interface User {
  token: string;
  id: string;
}

async function boot() {
  const server = await startTestServer();
  const [sa, sb, sc, sd] = await Promise.all([
    server.devLogin(uniqueEmail('ga')),
    server.devLogin(uniqueEmail('gb')),
    server.devLogin(uniqueEmail('gc')),
    server.devLogin(uniqueEmail('gd')),
  ]);
  const users: User[] = [sa, sb, sc, sd].map((s) => ({ token: s.accessToken, id: String(s.user.id) }));
  return { server, users };
}

function connect(server: TestServer, token: string): Promise<Socket> {
  return new Promise((resolve, reject) => {
    const socket = socketClient(server.baseUrl, {
      path: '/rt',
      transports: ['websocket'],
      auth: { token, deviceId: `grp-${Math.random().toString(36).slice(2, 8)}` },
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

async function createGroup(server: TestServer, owner: User, memberIds: string[], title = 'Hội bạn thân') {
  return server.api<{ conversation: any }>('POST', '/api/v1/conversations/groups', {
    token: owner.token,
    body: { title, participantIds: memberIds },
  });
}

test('group conversations: create, rename, add/remove members, messaging', async (t) => {
  const { server, users } = await boot();
  t.after(async () => server.close());
  const [a, b, c, d] = users;

  let groupId = '';
  let group: any = null;

  await t.test('create a group with 2 members', async () => {
    const res = await createGroup(server, a, [b.id, c.id]);
    assert.equal(res.status, 201, `expected 201, got ${res.status}: ${res.text}`);
    group = res.body.conversation;
    groupId = String(group.id);
    assert.equal(group.kind, 'group');
    assert.equal(group.title, 'Hội bạn thân');
    assert.equal(group.memberCount, 3, 'owner + 2 members');
    assert.equal(group.myRole, 'owner');
    assert.ok(Array.isArray(group.participants) && group.participants.length === 3);
  });

  await t.test('a member sees the group with myRole member', async () => {
    const res = expectOk(await server.api<{ conversation: any }>('GET', `/api/v1/conversations/${groupId}`, { token: b.token }), 'detail');
    assert.equal(res.conversation.kind, 'group');
    assert.equal(res.conversation.myRole, 'member');
    assert.equal(res.conversation.memberCount, 3);
  });

  await t.test('the group appears in every member\'s conversation list', async () => {
    for (const user of [a, b, c]) {
      const list = expectOk(
        await server.api<{ items: any[] }>('GET', '/api/v1/conversations', { token: user.token }),
        'list',
      );
      const found = list.items.find((item) => item.id === groupId);
      assert.ok(found, 'group is listed');
      assert.equal(found.kind, 'group');
    }
  });

  await t.test('a non-member cannot read the group', async () => {
    expectError(
      await server.api('GET', `/api/v1/conversations/${groupId}`, { token: d.token }),
      403,
      'FORBIDDEN',
      'outsider detail',
    );
  });

  await t.test('messages fan out to all members over sockets', async () => {
    const sockets = await Promise.all([connect(server, a.token), connect(server, b.token), connect(server, c.token)]);
    t.after(() => sockets.forEach((s) => s.close()));

    const waits = sockets.map(
      (socket) => new Promise<any>((resolve) => socket.once('dm:new', resolve)),
    );
    const sent = expectOk(
      await server.api<{ message: any }>('POST', `/api/v1/conversations/${groupId}/messages`, {
        token: b.token,
        body: { type: 'text', text: 'Chào cả nhóm' },
      }),
      'group send',
    );
    const payloads = await Promise.all(waits);
    for (const payload of payloads) {
      assert.equal(payload.conversationId, groupId);
      assert.equal(payload.message.id, sent.message.id);
    }
  });

  await t.test('the owner renames the group', async () => {
    const res = expectOk(
      await server.api<{ conversation: any }>('PATCH', `/api/v1/conversations/${groupId}`, {
        token: a.token,
        body: { title: 'Tên mới' },
      }),
      'rename',
    );
    assert.equal(res.conversation.title, 'Tên mới');
  });

  await t.test('a plain member cannot rename the group', async () => {
    expectError(
      await server.api('PATCH', `/api/v1/conversations/${groupId}`, {
        token: b.token,
        body: { title: 'B chiếm quyền' },
      }),
      403,
      'NOT_GROUP_ADMIN',
      'member rename',
    );
  });

  await t.test('rename rejects an empty title', async () => {
    expectError(
      await server.api('PATCH', `/api/v1/conversations/${groupId}`, {
        token: a.token,
        body: { title: '' },
      }),
      400,
      'VALIDATION_ERROR',
      'empty title',
    );
  });

  await t.test('the owner adds a member', async () => {
    const res = expectOk(
      await server.api<{ conversation: any }>('POST', `/api/v1/conversations/${groupId}/members`, {
        token: a.token,
        body: { userIds: [d.id] },
      }),
      'add member',
    );
    assert.equal(res.conversation.memberCount, 4);

    // The new member can now read the group.
    const detail = expectOk(
      await server.api<{ conversation: any }>('GET', `/api/v1/conversations/${groupId}`, { token: d.token }),
      'new member detail',
    );
    assert.equal(detail.conversation.id, groupId);
  });

  await t.test('adding an existing member conflicts', async () => {
    expectError(
      await server.api('POST', `/api/v1/conversations/${groupId}/members`, {
        token: a.token,
        body: { userIds: [b.id] },
      }),
      409,
      'ALREADY_MEMBER',
      'duplicate member',
    );
  });

  await t.test('a plain member cannot add members', async () => {
    expectError(
      await server.api('POST', `/api/v1/conversations/${groupId}/members`, {
        token: b.token,
        body: { userIds: [d.id] },
      }),
      403,
      'NOT_GROUP_ADMIN',
      'member add',
    );
  });

  await t.test('the owner removes a member', async () => {
    const res = expectOk(
      await server.api<{ conversation: any }>('DELETE', `/api/v1/conversations/${groupId}/members/${c.id}`, {
        token: a.token,
      }),
      'remove member',
    );
    assert.equal(res.conversation.memberCount, 3);

    // The removed member loses access.
    expectError(
      await server.api('GET', `/api/v1/conversations/${groupId}`, { token: c.token }),
      403,
      'FORBIDDEN',
      'removed member detail',
    );
  });

  await t.test('removing someone who is not a member returns 404', async () => {
    expectError(
      await server.api('DELETE', `/api/v1/conversations/${groupId}/members/${c.id}`, { token: a.token }),
      404,
      'NOT_FOUND',
      'remove non-member',
    );
  });

  await t.test('a member may leave voluntarily', async () => {
    expectOk(
      await server.api('DELETE', `/api/v1/conversations/${groupId}/members/${d.id}`, { token: d.token }),
      'leave',
    );
    expectError(
      await server.api('GET', `/api/v1/conversations/${groupId}`, { token: d.token }),
      403,
      'FORBIDDEN',
      'after leaving',
    );
  });

  await t.test('the owner cannot abandon a non-empty group', async () => {
    expectError(
      await server.api('DELETE', `/api/v1/conversations/${groupId}/members/${a.id}`, { token: a.token }),
      400,
      'CANNOT_LEAVE_GROUP',
      'owner leave',
    );
  });

  await t.test('group creation validates the payload', async () => {
    expectError(
      await server.api('POST', '/api/v1/conversations/groups', {
        token: a.token,
        body: { title: 'Không thành viên', participantIds: [] },
      }),
      400,
      'VALIDATION_ERROR',
      'empty participants',
    );
    expectError(
      await server.api('POST', '/api/v1/conversations/groups', {
        token: a.token,
        body: { title: '', participantIds: [b.id] },
      }),
      400,
      'VALIDATION_ERROR',
      'empty title',
    );
    expectError(
      await server.api('POST', '/api/v1/conversations/groups', {
        token: a.token,
        body: { title: 'Người lạ', participantIds: ['00000000-0000-4000-8000-000000000000'] },
      }),
      404,
      'NOT_FOUND',
      'unknown participant',
    );
  });

  await t.test('direct conversations are unaffected by group routes', async () => {
    const dm = expectOk(
      await server.api<{ conversation: any }>('POST', '/api/v1/conversations', {
        token: a.token,
        body: { userId: b.id },
      }),
      'direct get-or-create',
    );
    assert.equal(dm.conversation.kind, 'direct');
    assert.equal(dm.conversation.memberCount, 2);
    // PATCH on a direct conversation must be refused (group-only).
    expectError(
      await server.api('PATCH', `/api/v1/conversations/${dm.conversation.id}`, {
        token: a.token,
        body: { title: 'Đặt tên cho DM' },
      }),
      400,
      'VALIDATION_ERROR',
      'patch direct',
    );
  });

  await t.test('conversation:update is broadcast on membership change', async () => {
    const socketB = await connect(server, b.token);
    t.after(() => socketB.close());
    const wait = new Promise<any>((resolve) => socketB.once('conversation:update', resolve));
    expectOk(
      await server.api('PATCH', `/api/v1/conversations/${groupId}`, {
        token: a.token,
        body: { title: 'Cập nhật realtime' },
      }),
      'rename',
    );
    const payload = await wait;
    assert.equal(payload.conversation.id, groupId);
    assert.equal(payload.conversation.title, 'Cập nhật realtime');
  });
});
