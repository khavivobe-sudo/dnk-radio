import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { io as ioClient, type Socket } from 'socket.io-client';

import { nowMs } from '../src/lib/clock.ts';
import { uuid } from '../src/lib/ids.ts';
import { createNotification } from '../src/services/notifications.ts';
import { FAMILY_EMBLEM_IDS, FAMILY_MAX_MANAGERS, generateNodeTotp } from '../src/services/v6SuperApp.ts';
import { expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

const TOTP_SECRET = 'JBSWY3DPEHPK3PXP';
const ADMIN_PW = 'ThuyDuy-V84-Test-Password!';

let server: TestServer;

before(async () => {
  server = await startTestServer({
    env: {
      TRUST_PROXY: 'true',
      ADMIN_THUYDUY_PASSWORD: ADMIN_PW,
      ADMIN_PORTAL_TOTP_SECRET: TOTP_SECRET,
      JWT_ADMIN_PORTAL_SECRET: 'test-v84-admin-portal-jwt-secret-0123456789abcdef',
      DECREE147_ENFORCE: 'false',
    },
  });
});

after(async () => {
  await server.close();
});

function connectSocket(
  token: string,
  clientPlatform: 'web' | 'android' | 'ios' | 'desktop' = 'android',
): Promise<{ socket: Socket; ready: Promise<Record<string, unknown>> }> {
  const socket = ioClient(server.baseUrl, {
    path: '/rt',
    auth: { token, clientPlatform },
    transports: ['websocket'],
    reconnection: false,
    forceNew: true,
  });
  const ready = waitEvent<Record<string, unknown>>(socket, 'session:ready', () => true, 6000);
  const connected = new Promise<void>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('socket connect timeout')), 6000);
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

function waitEvent<T = Record<string, unknown>>(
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

test('Notifications flexible deletion (single, selected, read-only, all) + strict anti-IDOR', async () => {
  const alice = await server.devLogin(uniqueEmail('v84.notif.alice'), { displayName: 'Alice Notif' });
  const bob = await server.devLogin(uniqueEmail('v84.notif.bob'), { displayName: 'Bob Notif' });

  const n1 = await createNotification(server.runtime.db, {
    userId: alice.user.id,
    type: 'system',
    title: 'Thông báo 1',
    body: 'Nội dung 1',
  });
  const n2 = await createNotification(server.runtime.db, {
    userId: alice.user.id,
    type: 'system',
    title: 'Thông báo 2',
    body: 'Nội dung 2',
  });
  const n3 = await createNotification(server.runtime.db, {
    userId: alice.user.id,
    type: 'system',
    title: 'Thông báo 3',
    body: 'Nội dung 3',
  });
  const n4 = await createNotification(server.runtime.db, {
    userId: alice.user.id,
    type: 'system',
    title: 'Thông báo 4',
    body: 'Nội dung 4',
  });
  const bobN = await createNotification(server.runtime.db, {
    userId: bob.user.id,
    type: 'system',
    title: 'Riêng tư Bob',
    body: 'Không thể bị Alice xóa',
  });

  // Anti-IDOR: Alice cannot delete Bob's notification (deleted === 0, Bob's row untouched)
  const idorSingle = expectOk(
    await server.api('DELETE', `/api/v1/notifications/${bobN.id}`, {
      token: alice.accessToken,
    }),
    'idor single delete returns 0 deleted',
  );
  assert.equal(idorSingle.deleted, 0);

  // Anti-IDOR bulk: passing Bob's ID alongside Alice's deletes ONLY Alice's ID
  const bulkRes = expectOk(
    await server.api('POST', '/api/v1/notifications/delete', {
      token: alice.accessToken,
      body: { ids: [n1.id, bobN.id] },
    }),
    'bulk delete selected',
  );
  assert.equal(bulkRes.deleted, 1);

  // Confirm Bob's notification is completely untouched
  const bobList = expectOk(
    await server.api('GET', '/api/v1/notifications', { token: bob.accessToken }),
    'bob notifications intact',
  );
  assert.ok(bobList.items.some((n: { id: string }) => n.id === bobN.id));

  // Single delete n2
  const singleRes = expectOk(
    await server.api('DELETE', `/api/v1/notifications/${n2.id}`, { token: alice.accessToken }),
    'single delete',
  );
  assert.equal(singleRes.deleted, 1);

  // Mark n3 as read, keep n4 unread -> delete readOnly=true removes ONLY n3
  expectOk(
    await server.api('POST', '/api/v1/notifications/read', {
      token: alice.accessToken,
      body: { ids: [n3.id] },
    }),
    'mark n3 read',
  );
  const readOnlyRes = expectOk(
    await server.api('DELETE', '/api/v1/notifications?readOnly=true', { token: alice.accessToken }),
    'delete read only',
  );
  assert.equal(readOnlyRes.deleted, 1);

  const afterReadOnly = expectOk(
    await server.api('GET', '/api/v1/notifications', { token: alice.accessToken }),
    'list after readOnly delete',
  );
  assert.ok(!afterReadOnly.items.some((n: { id: string }) => n.id === n3.id));
  assert.ok(afterReadOnly.items.some((n: { id: string }) => n.id === n4.id));

  // Delete all remaining notifications for Alice
  const allRes = expectOk(
    await server.api('DELETE', '/api/v1/notifications', { token: alice.accessToken }),
    'delete all',
  );
  assert.ok(allRes.deleted >= 1);

  const emptyList = expectOk(
    await server.api('GET', '/api/v1/notifications', { token: alice.accessToken }),
    'empty notifications',
  );
  assert.equal(emptyList.items.length, 0);
});

test('Community post likers returns full list (>5), merges legacy post_likes, and hides blocked users', async () => {
  const author = await server.devLogin(uniqueEmail('v84.post.author'), { displayName: 'Tác Giả' });
  const post = expectOk(
    await server.api('POST', '/api/v1/posts', {
      token: author.accessToken,
      body: { content: 'Bài viết test danh sách người đã thích' },
    }),
    'create post',
  );

  // 7 distinct users like/react to the post (previously backend sliced at 5!)
  const fans: Session[] = [];
  for (let i = 0; i < 7; i++) {
    const fan = await server.devLogin(uniqueEmail(`v84.fan.${i}`), { displayName: `Fan Số ${i + 1}` });
    fans.push(fan);
    if (i < 5) {
      expectOk(
        await server.api('POST', `/api/v1/social/posts/${post.id}/react`, {
          token: fan.accessToken,
          body: { reaction: i % 2 === 0 ? 'like' : 'love' },
        }),
        `react fan ${i}`,
      );
    } else {
      // Simulate legacy post_likes rows created before reactions table
      await server.runtime.db.run(
        'INSERT INTO post_likes (post_id, user_id, created_at) VALUES (?, ?, ?)',
        [post.id, fan.user.id, nowMs() + i],
      );
    }
  }

  // Author blocks fan[6] -> fan[6] must NOT appear in author's likers list
  expectOk(
    await server.api('POST', `/api/v1/blocks/${fans[6].user.id}`, { token: author.accessToken }),
    'block fan 6',
  );

  const res = expectOk(
    await server.api('GET', `/api/v1/social/posts/${post.id}/reactions?limit=50`, {
      token: author.accessToken,
    }),
    'fetch post reactions',
  );

  assert.equal(res.total, 6, 'should return 6 unblocked likers including legacy post_likes');
  assert.equal(res.users.length, 6);
  assert.equal(res.avatars.length, 6);
  assert.ok(res.users.every((u: { username?: string }) => typeof u.username === 'string' && u.username.length > 0));
  assert.ok(!res.users.some((u: { id: string }) => u.id === fans[6].user.id));
  assert.ok(res.users.some((u: { id: string }) => u.id === fans[5].user.id), 'legacy post_likes user included');
});

test('Admin Portal real-time online connections splits Web App vs Mobile App and enforces MFA auth', async () => {
  const adminIp = '198.51.100.84';
  const webUser = await server.devLogin(uniqueEmail('v84.web'), { displayName: 'Khách Web App' });
  const androidUser = await server.devLogin(uniqueEmail('v84.android'), { displayName: 'Khách Android App' });
  const iosUser = await server.devLogin(uniqueEmail('v84.ios'), { displayName: 'Khách iOS App' });

  // Non-admin user cannot read admin-portal online connections
  const unauth = await server.api('GET', '/api/v1/admin-portal/online-connections', {
    token: webUser.accessToken,
    headers: { 'x-forwarded-for': adminIp },
  });
  assert.equal(unauth.status, 401);

  // Connect real sockets with explicit clientPlatform + HTTP presence for iOS
  const wsWeb = await connectSocket(webUser.accessToken, 'web');
  await wsWeb.ready;
  const wsAndroid = await connectSocket(androidUser.accessToken, 'android');
  await wsAndroid.ready;
  expectOk(
    await server.api('GET', '/api/v1/users/me', {
      token: iosUser.accessToken,
      headers: { 'x-client-platform': 'ios' },
    }),
    'ios http presence touch',
  );

  const portalSession = expectOk(
    await server.api('POST', '/api/v1/admin-portal/auth/login', {
      headers: { 'x-forwarded-for': adminIp },
      body: {
        username: 'thuyduy',
        password: ADMIN_PW,
        totpCode: generateNodeTotp(TOTP_SECRET),
      },
    }),
    'portal login',
  );

  const online = expectOk(
    await server.api('GET', '/api/v1/admin-portal/online-connections', {
      token: portalSession.accessToken,
      headers: { 'x-forwarded-for': adminIp },
    }),
    'portal online connections',
  );

  assert.ok(online.onlineUsersTotal >= 3, `expected >=3 online, got ${online.onlineUsersTotal}`);
  assert.ok(online.onlineWebUsers >= 1, `expected >=1 web user, got ${online.onlineWebUsers}`);
  assert.ok(online.onlineMobileUsers >= 2, `expected >=2 mobile app users, got ${online.onlineMobileUsers}`);
  assert.ok(online.onlineAndroidUsers >= 1);
  assert.ok(online.onlineIosUsers >= 1);
  assert.ok(online.activeSocketsTotal >= 2);
  assert.ok(online.users.some((u: { userId: string; platforms: string[] }) => u.userId === webUser.user.id && u.platforms.includes('web')));
  assert.ok(online.users.some((u: { userId: string; platforms: string[] }) => u.userId === androidUser.user.id && u.platforms.includes('android')));
  assert.ok(online.users.some((u: { userId: string; platforms: string[] }) => u.userId === iosUser.user.id && u.platforms.includes('ios')));

  // Overview endpoint also exposes online summary
  const overview = expectOk(
    await server.api('GET', '/api/v1/admin-portal/overview', {
      token: portalSession.accessToken,
      headers: { 'x-forwarded-for': adminIp },
    }),
    'portal overview',
  );
  assert.ok(overview.onlineUsersTotal >= 3);
  assert.ok(overview.onlineWebUsers >= 1);
  assert.ok(overview.onlineMobileUsers >= 2);

  wsWeb.socket.disconnect();
  wsAndroid.socket.disconnect();
});

test('Gia tộc complete overhaul: 30 emblems, owner-only edit, max 10 managers, invite/kick RBAC, members-only realtime chat anti-IDOR, leave & delete', async () => {
  assert.equal(FAMILY_EMBLEM_IDS.length, 30);
  assert.equal(FAMILY_MAX_MANAGERS, 10);

  const owner = await server.devLogin(uniqueEmail('v84.fam.owner'), { displayName: 'Chủ Gia Tộc' });
  const outsider = await server.devLogin(uniqueEmail('v84.fam.outsider'), { displayName: 'Người Ngoài' });
  const members: Session[] = [];
  for (let i = 0; i < 12; i++) {
    members.push(await server.devLogin(uniqueEmail(`v84.fam.mem.${i}`), { displayName: `Thành Viên ${i + 1}` }));
  }

  // Invalid emblem is rejected (400)
  const badEmblem = await server.api('POST', '/api/v1/v6/teams', {
    token: owner.accessToken,
    body: { name: 'Gia Tộc Sai Huy Hiệu', emblemId: 'non_existent_emblem' },
  });
  assert.equal(badEmblem.status, 400);

  // Create family with ONLY name + emblemId (no legacy code/badgeLabel required!)
  const created = expectOk(
    await server.api('POST', '/api/v1/v6/teams', {
      token: owner.accessToken,
      body: { name: 'Hoàng Gia Phượng Vũ', emblemId: 'phoenix_gold' },
    }),
    'create minimal family',
  );
  const teamId = created.id as string;
  assert.equal(created.emblemId, 'phoenix_gold');
  assert.equal(created.memberCount, 1);

  // Members 0..10 join (11 members + 1 owner = 12)
  for (let i = 0; i < 11; i++) {
    expectOk(
      await server.api('POST', `/api/v1/v6/teams/${teamId}/join`, { token: members[i].accessToken }),
      `member ${i} join`,
    );
  }

  // Promote 10 managers (members[0..9]) -> all succeed!
  for (let i = 0; i < 10; i++) {
    const res = expectOk(
      await server.api('POST', `/api/v1/v6/teams/${teamId}/members/${members[i].user.id}/role`, {
        token: owner.accessToken,
        body: { role: 'manager' },
      }),
      `promote manager ${i + 1}`,
    );
    assert.equal(res.role, 'manager');
    assert.equal(res.managerCount, i + 1);
  }

  // 11th manager promotion MUST fail with 400!
  const eleventh = await server.api('POST', `/api/v1/v6/teams/${teamId}/members/${members[10].user.id}/role`, {
    token: owner.accessToken,
    body: { role: 'manager' },
  });
  assert.equal(eleventh.status, 400);

  // Demote manager[9] back to member -> managerCount becomes 9 -> promoting members[10] now succeeds!
  const demoted = expectOk(
    await server.api('POST', `/api/v1/v6/teams/${teamId}/members/${members[9].user.id}/role`, {
      token: owner.accessToken,
      body: { role: 'member' },
    }),
    'demote 10th manager',
  );
  assert.equal(demoted.managerCount, 9);

  // Owner-only info edit: Manager & Member get 403; Owner succeeds!
  const managerEdit = await server.api('PATCH', `/api/v1/v6/teams/${teamId}`, {
    token: members[0].accessToken,
    body: { motto: 'Manager không được sửa' },
  });
  assert.equal(managerEdit.status, 403);

  const ownerEdit = expectOk(
    await server.api('PATCH', `/api/v1/v6/teams/${teamId}`, {
      token: owner.accessToken,
      body: {
        name: 'Hoàng Gia Phượng Vũ Pro',
        emblemId: 'royal_crown',
        motto: 'Một nhà đồng lòng, sáng mãi đêm khuya!',
      },
    }),
    'owner edits family info',
  );
  assert.equal(ownerEdit.name, 'Hoàng Gia Phượng Vũ Pro');
  assert.equal(ownerEdit.emblemId, 'royal_crown');
  assert.equal(ownerEdit.motto, 'Một nhà đồng lòng, sáng mãi đêm khuya!');

  // Manager can invite outsider (members[11]); regular member CANNOT invite (403)
  const memberInviteDenied = await server.api('POST', `/api/v1/v6/teams/${teamId}/invites`, {
    token: members[10].accessToken,
    body: { userId: members[11].user.id },
  });
  assert.equal(memberInviteDenied.status, 403);

  const inv = expectOk(
    await server.api('POST', `/api/v1/v6/teams/${teamId}/invites`, {
      token: members[0].accessToken,
      body: { userId: members[11].user.id },
    }),
    'manager invites member 11',
  );
  assert.equal(inv.status, 'pending');

  // Invited user sees invite & accepts -> joins family!
  const myInvites = expectOk(
    await server.api('GET', '/api/v1/v6/teams/invites/mine', { token: members[11].accessToken }),
    'list invites',
  );
  assert.equal(myInvites.items.length, 1);
  assert.equal(myInvites.items[0].teamId, teamId);

  expectOk(
    await server.api('POST', `/api/v1/v6/teams/invites/${inv.inviteId}/respond`, {
      token: members[11].accessToken,
      body: { action: 'accept' },
    }),
    'accept invite',
  );

  // Strict Anti-IDOR on Family Group Chat: outsider CANNOT read or send messages!
  const outsiderRead = await server.api('GET', `/api/v1/v6/teams/${teamId}/messages`, {
    token: outsider.accessToken,
  });
  assert.equal(outsiderRead.status, 403);

  const outsiderSend = await server.api('POST', `/api/v1/v6/teams/${teamId}/messages`, {
    token: outsider.accessToken,
    body: { content: 'Lén gửi tin' },
  });
  assert.equal(outsiderSend.status, 403);

  // Real-time Socket.IO anti-IDOR: outsider cannot join team room, member receives live chat!
  const wsMember = await connectSocket(members[11].accessToken, 'android');
  await wsMember.ready;
  const wsOutsider = await connectSocket(outsider.accessToken, 'web');
  await wsOutsider.ready;

  const joinMemberAck = await new Promise<Record<string, unknown>>((resolve) => {
    wsMember.socket.emit('team:join', { teamId }, (ack: Record<string, unknown>) => resolve(ack));
  });
  assert.equal(joinMemberAck.ok, true);
  assert.equal(joinMemberAck.teamId, teamId);

  const joinOutsiderAck = await new Promise<Record<string, unknown>>((resolve) => {
    wsOutsider.socket.emit('team:join', { teamId }, (ack: Record<string, unknown>) => resolve(ack));
  });
  assert.equal((joinOutsiderAck.error as { code?: string })?.code, 'FORBIDDEN');

  let outsiderSawChat = false;
  wsOutsider.socket.on('team:message', () => {
    outsiderSawChat = true;
  });

  const liveMsgPromise = waitEvent<Record<string, unknown>>(
    wsMember.socket,
    'team:message',
    (m) => m.teamId === teamId && m.content === 'Chào cả Gia tộc buổi tối!',
  );
  expectOk(
    await server.api('POST', `/api/v1/v6/teams/${teamId}/messages`, {
      token: owner.accessToken,
      body: { content: 'Chào cả Gia tộc buổi tối!' },
    }),
    'owner sends family chat',
  );
  const liveMsg = await liveMsgPromise;
  assert.equal(liveMsg.senderId, owner.user.id);
  assert.equal(outsiderSawChat, false, 'outsider must NEVER receive family chat broadcasts');

  // Manager kick hierarchy:
  // - Manager[0] CANNOT kick Manager[1] (403)
  // - Manager[0] CANNOT kick Owner (403)
  // - Manager[0] CAN kick regular member[11] -> immediately revokes chat access!
  const kickPeerManager = await server.api('DELETE', `/api/v1/v6/teams/${teamId}/members/${members[1].user.id}`, {
    token: members[0].accessToken,
  });
  assert.equal(kickPeerManager.status, 403);

  const kickOwner = await server.api('DELETE', `/api/v1/v6/teams/${teamId}/members/${owner.user.id}`, {
    token: members[0].accessToken,
  });
  assert.equal(kickOwner.status, 403);

  expectOk(
    await server.api('DELETE', `/api/v1/v6/teams/${teamId}/members/${members[11].user.id}`, {
      token: members[0].accessToken,
    }),
    'manager kicks regular member',
  );

  // Immediately after kick, member[11] gets 403 reading family chat!
  const kickedRead = await server.api('GET', `/api/v1/v6/teams/${teamId}/messages`, {
    token: members[11].accessToken,
  });
  assert.equal(kickedRead.status, 403);

  // Regular member leaves cleanly
  expectOk(
    await server.api('POST', `/api/v1/v6/teams/${teamId}/leave`, { token: members[10].accessToken }),
    'member leaves family',
  );

  // Owner cannot leave (must delete); non-owner cannot delete (403)
  const ownerLeave = await server.api('POST', `/api/v1/v6/teams/${teamId}/leave`, {
    token: owner.accessToken,
  });
  assert.equal(ownerLeave.status, 400);

  const managerDelete = await server.api('DELETE', `/api/v1/v6/teams/${teamId}`, {
    token: members[0].accessToken,
  });
  assert.equal(managerDelete.status, 403);

  // Owner deletes family -> gone!
  const deleted = expectOk(
    await server.api('DELETE', `/api/v1/v6/teams/${teamId}`, { token: owner.accessToken }),
    'owner deletes family',
  );
  assert.equal(deleted.deleted, true);

  const gone = await server.api('GET', `/api/v1/v6/teams/${teamId}`, { token: owner.accessToken });
  assert.equal(gone.status, 404);

  wsMember.socket.disconnect();
  wsOutsider.socket.disconnect();
});
