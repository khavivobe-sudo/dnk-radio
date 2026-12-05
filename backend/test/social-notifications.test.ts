/** Real social graph + per-event notifications over a real Socket.IO connection.
 *
 * Two real users (A, B) + an admin:
 *  - A follows B  → B gets `notification:new` (type=follow) AND `follow:new`
 *  - B posts; A likes/comments → B gets type=like / type=comment with actor
 *  - B goes live → A (follower) gets type=room_live + `room:started`
 *  - A requests a seat → DJ B gets type=seat_request
 *  - A sends a gift → B gets type=gift
 *  - B ends the room → A gets `room:ended` on the user channel
 *  - A reports B → admin gets type=report; resolve → reporter A gets type=report (actor=admin)
 *  - A unfollows B → B gets `follow:removed`; /followers + /following empty again
 */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { io as ioClient, type Socket } from 'socket.io-client';
import { expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;
let alice: Session;
let bob: Session;
let admin: Session;
let socketAlice: Socket;
let socketBob: Socket;
let socketAdmin: Socket;

let postId: string;
let roomId: string;
let reportId: string;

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

function waitEvent<T = any>(
  socket: Socket,
  event: string,
  predicate: (payload: T) => boolean,
  timeoutMs = 6000,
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

function waitNotification(socket: Socket, type: string, extra?: (n: any) => boolean): Promise<any> {
  return waitEvent(socket, 'notification:new', (payload: any) => {
    const notification = payload?.notification;
    return notification?.type === type && (!extra || extra(notification));
  }).then((payload: any) => payload.notification);
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

before(async () => {
  server = await startTestServer();
  alice = await server.devLogin(uniqueEmail('sn.alice'), { displayName: 'Alice Social' });
  bob = await server.devLogin(uniqueEmail('sn.bob'), { displayName: 'Bob Social' });
  admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');

  const a = await connectSocket(alice.accessToken);
  socketAlice = a.socket;
  await a.ready;
  const b = await connectSocket(bob.accessToken);
  socketBob = b.socket;
  await b.ready;
  const adm = await connectSocket(admin.accessToken);
  socketAdmin = adm.socket;
  await adm.ready;
});

after(async () => {
  socketAlice?.disconnect();
  socketBob?.disconnect();
  socketAdmin?.disconnect();
  await server.close();
});

test('A follows B → B receives notification:new(type=follow) + follow:new; REST state updates', async () => {
  const notificationPromise = waitNotification(socketBob, 'follow', (n) => n?.actor?.id === alice.user.id);
  const followEventPromise = waitEvent(
    socketBob,
    'follow:new',
    (payload: any) => payload?.actor?.id === alice.user.id,
  );

  const follow = expectOk(
    await server.api('POST', `/api/v1/users/${bob.user.id}/follow`, { token: alice.accessToken }),
    'follow',
  );
  assert.equal(follow.following, true);
  assert.equal(follow.isFollowing, true);
  assert.equal(follow.followerCount, 1);
  assert.equal(follow.followingCount, 0);

  const notification = await notificationPromise;
  assert.equal(notification.type, 'follow');
  assert.equal(notification.actor.id, alice.user.id);
  assert.equal(notification.actor.displayName, 'Alice Social');
  assert.equal(notification.actor.avatarUrl, null);
  assert.equal(notification.data.userId, alice.user.id);
  assert.equal(notification.read, false);
  assert.ok(notification.title.includes('Alice Social'), notification.title);

  const followEvent = await followEventPromise;
  assert.equal(followEvent.isFollowing, true);
  assert.equal(followEvent.followerCount, 1);
  assert.equal(followEvent.actor.id, alice.user.id);
});

test('followers / following endpoints return the real rows and counts', async () => {
  const followers = expectOk(
    await server.api('GET', `/api/v1/users/${bob.user.id}/followers`, { token: alice.accessToken }),
    'followers',
  );
  assert.equal(followers.items.length, 1);
  assert.equal(followers.items[0].id, alice.user.id);

  const following = expectOk(
    await server.api('GET', `/api/v1/users/${alice.user.id}/following`, { token: bob.accessToken }),
    'following',
  );
  assert.equal(following.items.length, 1);
  assert.equal(following.items[0].id, bob.user.id);

  const bobProfile = expectOk(
    await server.api('GET', `/api/v1/users/${bob.user.id}`, { token: alice.accessToken }),
    'bob profile',
  );
  assert.equal(bobProfile.user.isFollowing, true);
  assert.equal(bobProfile.followerCount, 1);

  const aliceMe = expectOk(await server.api('GET', '/api/v1/users/me', { token: alice.accessToken }), 'alice me');
  assert.equal(aliceMe.followingCount, 1);
});

test('A likes B post → B receives notification:new(type=like) with actor; self-like is silent', async () => {
  const post = expectOk(
    await server.api('POST', '/api/v1/posts', { token: bob.accessToken, body: { content: 'Bài viết của Bob để test like' } }),
    'bob post',
  );
  postId = post.id;

  const likeNotification = waitNotification(socketBob, 'like', (n) => n?.data?.postId === postId);
  const liked = expectOk(
    await server.api('POST', `/api/v1/posts/${postId}/like`, { token: alice.accessToken }),
    'like post',
  );
  assert.equal(liked.liked, true);
  assert.equal(liked.likeCount, 1);
  const notification = await likeNotification;
  assert.equal(notification.actor.id, alice.user.id);
  assert.equal(notification.actor.displayName, 'Alice Social');
  assert.equal(notification.data.postId, postId);

  // Liking your own post must NOT notify yourself.
  const selfNotifications: any[] = [];
  const collector = (payload: any): void => selfNotifications.push(payload.notification);
  socketBob.on('notification:new', collector);
  try {
    await server.api('POST', `/api/v1/posts/${postId}/like`, { token: bob.accessToken });
    await sleep(500);
    assert.equal(
      selfNotifications.filter((n) => n.type === 'like' && n.data?.postId === postId).length,
      0,
      'self-like must not create a like notification',
    );
  } finally {
    socketBob.off('notification:new', collector);
  }
});

test('A comments on B post → B receives notification:new(type=comment)', async () => {
  const commentNotification = waitNotification(socketBob, 'comment', (n) => n?.data?.postId === postId);
  const comment = expectOk(
    await server.api('POST', `/api/v1/posts/${postId}/comments`, {
      token: alice.accessToken,
      body: { content: 'Tuyệt vời Bob ơi!' },
    }),
    'comment',
  );
  const notification = await commentNotification;
  assert.equal(notification.type, 'comment');
  assert.equal(notification.actor.id, alice.user.id);
  assert.equal(notification.data.postId, postId);
  assert.equal(notification.data.commentId, comment.id);
  assert.equal(notification.body, 'Tuyệt vời Bob ơi!');
});

test('B goes live → follower A receives notification:new(type=room_live) + room:started + following/live rail', async () => {
  const liveNotification = waitNotification(socketAlice, 'room_live', (n) => n?.actor?.id === bob.user.id);
  const startedEvent = waitEvent(socketAlice, 'room:started', (payload: any) => payload?.dj?.id === bob.user.id);

  const room = expectOk(
    await server.api('POST', '/api/v1/rooms', { token: bob.accessToken, body: { title: 'Phòng live của Bob' } }),
    'bob room',
  );
  roomId = room.id;

  const notification = await liveNotification;
  assert.equal(notification.type, 'room_live');
  assert.equal(notification.actor.id, bob.user.id);
  assert.equal(notification.actor.displayName, 'Bob Social');
  assert.equal(notification.data.roomId, roomId);
  assert.equal(notification.data.roomTitle, 'Phòng live của Bob');

  const started = await startedEvent;
  assert.equal(started.roomId, roomId);
  assert.equal(started.room.id, roomId);
  assert.equal(started.room.title, 'Phòng live của Bob');
  assert.equal(started.dj.id, bob.user.id);

  const rail = expectOk(
    await server.api('GET', '/api/v1/users/following/live', { token: alice.accessToken }),
    'following live',
  );
  const item = rail.items.find((entry: any) => entry.roomId === roomId);
  assert.ok(item, 'followed DJ who is live must appear in following/live');
  assert.equal(item.user.id, bob.user.id);
  assert.equal(item.roomTitle, 'Phòng live của Bob');
  assert.equal(item.room.id, roomId);
});

test('A requests a seat → DJ B receives notification:new(type=seat_request)', async () => {
  const seatNotification = waitNotification(socketBob, 'seat_request', (n) => n?.data?.roomId === roomId);
  const request = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/seats/0/request`, { token: alice.accessToken }),
    'seat request',
  );
  assert.equal(request.seat.state, 'requested');
  const notification = await seatNotification;
  assert.equal(notification.type, 'seat_request');
  assert.equal(notification.actor.id, alice.user.id);
  assert.equal(notification.data.roomId, roomId);
  assert.equal(notification.data.seatIndex, 0);
});

test('A sends a gift → B receives notification:new(type=gift) with actor', async () => {
  expectOk(
    await server.api('POST', `/api/v1/admin/users/${alice.user.id}/diamonds`, {
      token: admin.accessToken,
      body: { amount: 20000, note: 'social notifications test' },
    }),
    'grant alice',
  );
  const giftNotification = waitNotification(socketBob, 'gift', (n) => n?.actor?.id === alice.user.id);
  const gift = expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/gifts`, {
      token: alice.accessToken,
      body: { giftCode: 'gift_countryside_couple', receiverId: bob.user.id },
    }),
    'send gift',
  );
  const notification = await giftNotification;
  assert.equal(notification.type, 'gift');
  assert.equal(notification.actor.id, alice.user.id);
  assert.equal(notification.data.giftCode, 'gift_countryside_couple');
  assert.equal(notification.data.count, 1);
  assert.equal(notification.data.eventId, gift.event.eventId);
});

test('B ends the room → follower A receives room:ended on the user channel', async () => {
  const endedPromise = waitEvent(socketAlice, 'room:ended', (payload: any) => payload?.roomId === roomId);
  expectOk(await server.api('POST', `/api/v1/rooms/${roomId}/end`, { token: bob.accessToken }), 'end room');
  const ended = await endedPromise;
  assert.equal(ended.roomId, roomId);
  assert.equal(ended.reason, 'dj_ended');
  assert.equal(ended.stoppedByAdmin, false);

  const rail = expectOk(
    await server.api('GET', '/api/v1/users/following/live', { token: alice.accessToken }),
    'rail after end',
  );
  assert.equal(rail.items.length, 0);
});

test('A reports B → admin gets type=report; resolving notifies reporter with actor=admin', async () => {
  const adminNotification = waitNotification(socketAdmin, 'report', (n) => n?.actor?.id === alice.user.id);
  const created = expectOk(
    await server.api('POST', '/api/v1/reports', {
      token: alice.accessToken,
      body: { targetType: 'user', targetId: bob.user.id, reason: 'spam', description: 'Spam link' },
    }),
    'create report',
  );
  reportId = created.report.id;
  const adminNotif = await adminNotification;
  assert.equal(adminNotif.type, 'report');
  assert.equal(adminNotif.actor.id, alice.user.id);
  assert.equal(adminNotif.data.reportId, reportId);

  const reporterNotification = waitNotification(socketAlice, 'report', (n) => n?.data?.reportId === reportId);
  expectOk(
    await server.api('POST', `/api/v1/admin/reports/${reportId}/resolve`, {
      token: admin.accessToken,
      body: { status: 'dismissed', note: 'Không đủ căn cứ' },
    }),
    'resolve report',
  );
  const reporterNotif = await reporterNotification;
  assert.equal(reporterNotif.type, 'report');
  assert.equal(reporterNotif.data.status, 'dismissed');
  assert.equal(reporterNotif.actor.id, admin.user.id);
  assert.equal(reporterNotif.actor.displayName, 'Thùy Duy');
});

test('A unfollows B → B receives follow:removed and lists become empty', async () => {
  const removedPromise = waitEvent(socketBob, 'follow:removed', (payload: any) => payload?.followerId === alice.user.id);
  const unfollow = expectOk(
    await server.api('DELETE', `/api/v1/users/${bob.user.id}/follow`, { token: alice.accessToken }),
    'unfollow',
  );
  assert.equal(unfollow.following, false);
  assert.equal(unfollow.isFollowing, false);
  assert.equal(unfollow.followerCount, 0);

  const removed = await removedPromise;
  assert.equal(removed.isFollowing, false);
  assert.equal(removed.followerCount, 0);

  const followers = expectOk(
    await server.api('GET', `/api/v1/users/${bob.user.id}/followers`, { token: alice.accessToken }),
    'followers after unfollow',
  );
  assert.equal(followers.items.length, 0);
  const aliceMe = expectOk(await server.api('GET', '/api/v1/users/me', { token: alice.accessToken }), 'alice me');
  assert.equal(aliceMe.followingCount, 0);
});

test('GET /notifications returns typed items with actor payloads', async () => {
  const notifications = expectOk(
    await server.api('GET', '/api/v1/notifications?limit=50', { token: bob.accessToken }),
    'bob notifications',
  );
  assert.ok(notifications.items.length >= 5);
  const types = new Set(notifications.items.map((n: any) => n.type));
  for (const expected of ['follow', 'like', 'comment', 'seat_request', 'gift']) {
    assert.ok(types.has(expected), `missing notification type ${expected} (got ${[...types].join(',')})`);
  }
  for (const item of notifications.items) {
    assert.ok(item.actor === null || (typeof item.actor.id === 'string' && typeof item.actor.displayName === 'string'));
    assert.equal(typeof item.data, 'object');
  }
  const followItem = notifications.items.find((n: any) => n.type === 'follow');
  assert.equal(followItem.actor.id, alice.user.id);
  assert.equal(followItem.actor.displayName, 'Alice Social');

  // The follower (Alice) received the "DJ went live" + report-outcome notifications.
  const aliceNotifications = expectOk(
    await server.api('GET', '/api/v1/notifications?limit=50', { token: alice.accessToken }),
    'alice notifications',
  );
  const aliceTypes = new Set(aliceNotifications.items.map((n: any) => n.type));
  assert.ok(aliceTypes.has('room_live'), `missing room_live for follower (got ${[...aliceTypes].join(',')})`);
  assert.ok(aliceTypes.has('report'), 'reporter must be notified when their report is handled');
  const roomLiveItem = aliceNotifications.items.find((n: any) => n.type === 'room_live');
  assert.equal(roomLiveItem.actor.id, bob.user.id);
  assert.equal(roomLiveItem.data.roomId, roomId);
});
