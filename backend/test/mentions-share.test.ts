/**
 * Social v2 integration tests (contract: 03-docs/API_DM_V2.md §5.1 + §5.2).
 *
 * Real HTTP + real Socket.IO clients against an ephemeral server:
 *  - @mention parsing on post captions and comment bodies
 *  - `mention` notifications for existing, non-blocked users (never self)
 *  - additive `mentions[]` on PostDto / CommentDto
 *  - POST /posts/:id/share with `conversationIds[]` → real DM messages
 *  - 403 when sharing into a conversation the caller is not part of
 *  - 404 for a non-existent post
 */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { io as ioClient, type Socket } from 'socket.io-client';
import { expectError, expectOk, startTestServer, tinyPngBase64, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;
let author: Session;
let friend: Session;
let blockedUser: Session;
let stranger: Session;

let postId = '';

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

/** Usernames are generated from the email local-part, so read them back from /me. */
async function usernameOf(session: Session): Promise<string> {
  const me = expectOk(await server.api<any>('GET', '/api/v1/users/me', { token: session.accessToken }), 'me');
  return String(me.username);
}

async function notificationsOf(session: Session, type: string): Promise<any[]> {
  const res = expectOk(
    await server.api<any>('GET', '/api/v1/notifications?limit=100', { token: session.accessToken }),
    'notifications',
  );
  return res.items.filter((item: any) => item.type === type);
}

before(async () => {
  server = await startTestServer();
  author = await server.devLogin(uniqueEmail('ms.author'), { displayName: 'Tác Giả Bài Viết' });
  friend = await server.devLogin(uniqueEmail('ms.friend'), { displayName: 'Bạn Thân' });
  blockedUser = await server.devLogin(uniqueEmail('ms.blocked'), { displayName: 'Người Bị Chặn' });
  stranger = await server.devLogin(uniqueEmail('ms.stranger'), { displayName: 'Người Lạ' });
});

after(async () => {
  await server.close();
});

// ---------------------------------------------------------------------------
// §5.1 — @mention parsing + notifications
// ---------------------------------------------------------------------------

test('mention regex: extracts usernames, dedupes, caps at 10, ignores emails', async () => {
  const { extractMentionUsernames } = await import('../src/services/mentions.ts');
  assert.equal(extractMentionUsernames('@alice')[0], 'alice', 'flagship mention matches');
  assert.deepEqual(extractMentionUsernames('Chào @alice và @bob_2 nhé'), ['alice', 'bob_2']);
  assert.deepEqual(extractMentionUsernames('@alice @alice @ALICE'), ['alice'], 'deduped case-insensitively');
  assert.deepEqual(extractMentionUsernames('mail: lien@example.com'), [], 'email must not produce a mention');
  assert.deepEqual(extractMentionUsernames('lien@example.com'), [], 'bare email must not produce a mention');
  // Any non-word char is a valid boundary, so "@@bob_smith" still mentions bob_smith.
  assert.deepEqual(extractMentionUsernames('@@notamention'), ['notamention'], 'a preceding @ is a boundary');
  assert.deepEqual(extractMentionUsernames('(@alice)'), ['alice'], 'punctuation is a boundary');
  assert.deepEqual(extractMentionUsernames('@ab'), [], 'shorter than 3 chars');
  assert.deepEqual(extractMentionUsernames('@a'.repeat(1) + 'x'.repeat(30)), [], 'longer than 20 chars');
  const many = Array.from({ length: 15 }, (_, i) => `@user${String(i).padStart(2, '0')}`).join(' ');
  assert.equal(extractMentionUsernames(many).length, 10, 'caps at 10 per item');
});

test('post caption with @username creates a mention notification for that user', async () => {
  const friendUsername = await usernameOf(friend);
  const post = expectOk(
    await server.api<any>('POST', '/api/v1/posts', {
      token: author.accessToken,
      body: { content: `Tối nay hát cùng @${friendUsername} nhé!`, mood: 'chill' },
    }),
    'create post with mention',
  );
  postId = post.id;
  assert.equal(post.mentions.length, 1, 'PostDto carries the resolved mention');
  assert.equal(post.mentions[0].id, friend.user.id);
  assert.equal(post.mentions[0].username, friendUsername);
  assert.equal(post.mentions[0].displayName, 'Bạn Thân');
  // The mention field is additive: the legacy shape is untouched.
  assert.equal(post.author.id, author.user.id);
  assert.equal(post.likeCount, 0);

  const mentionNotifications = await notificationsOf(friend, 'mention');
  const notification = mentionNotifications.find((item: any) => item.data.postId === postId);
  assert.ok(notification, 'mentioned user received a type=mention notification');
  assert.equal(notification.title, 'Tác Giả Bài Viết đã nhắc đến bạn');
  assert.equal(notification.data.actorId, author.user.id);
  assert.equal(notification.data.commentId, null);
  assert.equal(notification.read, false);
  assert.equal(notification.actor.id, author.user.id);
});

test('mention notifications are delivered over the socket as notification:new', async () => {
  const conn = await connectSocket(friend.accessToken);
  const socket = conn.socket;
  try {
    await conn.ready;
    const friendUsername = await usernameOf(friend);
    const event = waitEvent(
      socket,
      'notification:new',
      (payload: any) => payload?.notification?.type === 'mention' && payload.notification.data.actorId === author.user.id,
    );
    const post = expectOk(
      await server.api<any>('POST', '/api/v1/posts', {
        token: author.accessToken,
        body: { content: `Realtime @${friendUsername} ơi` },
      }),
      'realtime mention post',
    );
    const payload = await event;
    assert.equal(payload.notification.type, 'mention');
    assert.equal(payload.notification.data.postId, post.id);
    assert.equal(payload.notification.title, 'Tác Giả Bài Viết đã nhắc đến bạn');
  } finally {
    socket.disconnect();
  }
});

test('self-mention, unknown username and blocked user never create a mention notification', async () => {
  const authorUsername = await usernameOf(author);
  const blockedUsername = await usernameOf(blockedUser);

  // Author blocks the blocked user → mentions of them are suppressed.
  expectOk(
    await server.api('POST', `/api/v1/blocks/${blockedUser.user.id}`, { token: author.accessToken }),
    'author blocks target',
  );

  const beforeBlocked = (await notificationsOf(blockedUser, 'mention')).length;
  const beforeAuthor = (await notificationsOf(author, 'mention')).length;

  const selfPost = expectOk(
    await server.api<any>('POST', '/api/v1/posts', {
      token: author.accessToken,
      body: { content: `Tự nhắc mình @${authorUsername}` },
    }),
    'self mention post',
  );
  assert.equal(selfPost.mentions.length, 1, 'self is listed in mentions but never notified');
  assert.equal(selfPost.mentions[0].id, author.user.id);

  const mixed = expectOk(
    await server.api<any>('POST', '/api/v1/posts', {
      token: author.accessToken,
      body: { content: `Chào @${authorUsername} và @${blockedUsername} và @khong_ton_tai_xyz` },
    }),
    'mixed mention post',
  );
  // Unknown usernames resolve to nothing; self + blocked both resolve.
  assert.equal(mixed.mentions.length, 2, 'only real accounts are echoed');
  assert.ok(!mixed.mentions.some((m: any) => m.username === 'khong_ton_tai_xyz'));

  assert.equal((await notificationsOf(author, 'mention')).length, beforeAuthor, 'self-mention must not notify');
  assert.equal(
    (await notificationsOf(blockedUser, 'mention')).length,
    beforeBlocked,
    'blocked user must not be notified',
  );

  expectOk(
    await server.api('DELETE', `/api/v1/blocks/${blockedUser.user.id}`, { token: author.accessToken }),
    'unblock target',
  );
});

test('comment body mentions notify the user and CommentDto carries mentions[]', async () => {
  const friendUsername = await usernameOf(friend);
  const before = (await notificationsOf(friend, 'mention')).length;

  const comment = expectOk(
    await server.api<any>('POST', `/api/v1/posts/${postId}/comments`, {
      token: author.accessToken,
      body: { content: `Cảm ơn @${friendUsername} đã ghé nhé` },
    }),
    'comment with mention',
  );
  assert.equal(comment.mentions.length, 1);
  assert.equal(comment.mentions[0].id, friend.user.id);
  assert.equal(comment.mentions[0].username, friendUsername);
  assert.equal(comment.mentions[0].displayName, 'Bạn Thân');
  assert.equal(comment.mentions[0].avatarUrl, null);

  const after = (await notificationsOf(friend, 'mention')).length;
  assert.equal(after, before + 1, 'comment mention created one notification');
  const notifications = await notificationsOf(friend, 'mention');
  const commentNotification = notifications.find((item: any) => item.data.commentId === comment.id);
  assert.ok(commentNotification, 'notification carries the commentId');
  assert.equal(commentNotification.data.postId, postId);
  assert.equal(commentNotification.data.actorId, author.user.id);
});

test('comment and post replies expose mentions[] (empty array when none)', async () => {
  const plainPost = expectOk(
    await server.api<any>('POST', '/api/v1/posts', {
      token: author.accessToken,
      body: { content: 'Một bài viết không nhắc ai cả' },
    }),
    'plain post',
  );
  assert.deepEqual(plainPost.mentions, [], 'empty array, never missing');

  const plainComment = expectOk(
    await server.api<any>('POST', `/api/v1/posts/${plainPost.id}/comments`, {
      token: friend.accessToken,
      body: { content: 'Bình luận bình thường' },
    }),
    'plain comment',
  );
  assert.deepEqual(plainComment.mentions, []);

  const friendUsername = await usernameOf(friend);
  const reply = expectOk(
    await server.api<any>('POST', `/api/v1/posts/${plainPost.id}/comments`, {
      token: author.accessToken,
      body: { content: `Trả lời @${friendUsername}`, parentId: plainComment.id },
    }),
    'reply with mention',
  );
  assert.equal(reply.mentions.length, 1);

  // The comments list also carries the field, replies included.
  const list = expectOk(
    await server.api<any>('GET', `/api/v1/posts/${plainPost.id}/comments`, { token: author.accessToken }),
    'comments list',
  );
  const top = list.items.find((item: any) => item.id === plainComment.id);
  assert.ok(top);
  assert.deepEqual(top.mentions, []);
  assert.equal(top.replies.length, 1);
  assert.equal(top.replies[0].mentions.length, 1);
  assert.deepEqual(list.items.map((item: any) => item.mentions.length >= 0), list.items.map(() => true));

  // Feed/get endpoints carry it too.
  const fetched = expectOk(await server.api<any>('GET', `/api/v1/posts/${plainPost.id}`, { token: author.accessToken }), 'get post');
  assert.deepEqual(fetched.mentions, []);
  const feed = expectOk(await server.api<any>('GET', '/api/v1/feed?limit=50', { token: author.accessToken }), 'feed');
  assert.ok(feed.items.every((item: any) => Array.isArray(item.mentions)), 'every feed item has mentions[]');
});

// ---------------------------------------------------------------------------
// §5.2 — share a post into DM conversations
// ---------------------------------------------------------------------------

test('share without conversationIds keeps the legacy link-share shape and counts +1', async () => {
  const plainPost = expectOk(
    await server.api<any>('POST', '/api/v1/posts', { token: author.accessToken, body: { content: 'Bài để chia sẻ' } }),
    'shareable post',
  );
  const first = expectOk(
    await server.api<any>('POST', `/api/v1/posts/${plainPost.id}/share`, { token: friend.accessToken, body: {} }),
    'share link',
  );
  assert.equal(first.shareCount, 1);
  assert.ok(first.shareUrl.endsWith(`/p/${plainPost.id}`), `unexpected shareUrl: ${first.shareUrl}`);
  assert.deepEqual(first.sharedTo, [], 'no DM fan-out when conversationIds is omitted');

  const second = expectOk(
    await server.api<any>('POST', `/api/v1/posts/${plainPost.id}/share`, {
      token: friend.accessToken,
      body: { conversationIds: [] },
    }),
    'share link again',
  );
  assert.equal(second.shareCount, 2, 'shareCount increments once per call');

  // Both callers contribute to the same counter.
  const third = expectOk(
    await server.api<any>('POST', `/api/v1/posts/${plainPost.id}/share`, { token: author.accessToken, body: {} }),
    'share link from author',
  );
  assert.equal(third.shareCount, 3);
});

test('share with conversationIds delivers real DM messages that the peer can read', async () => {
  // author ↔ friend 1:1 conversation, plus one image on the post.
  const conversation = expectOk(
    await server.api<any>('POST', '/api/v1/conversations', {
      token: author.accessToken,
      body: { userId: friend.user.id },
    }),
    'create conversation',
  );
  const conversationId = String(conversation.conversation.id);

  const uploaded = expectOk<{ url: string }>(
    await server.api('POST', '/api/v1/media', {
      token: author.accessToken,
      body: { dataBase64: tinyPngBase64(), mimeType: 'image/png', purpose: 'post' },
    }),
    'upload post cover',
  );

  const shareable = expectOk(
    await server.api<any>('POST', '/api/v1/posts', {
      token: author.accessToken,
      body: {
        content: 'Bài hát hay nhất đêm nay, nghe cùng mình nhé!',
        imageUrls: [uploaded.url],
      },
    }),
    'post with image',
  );

  const shared = expectOk(
    await server.api<any>('POST', `/api/v1/posts/${shareable.id}/share`, {
      token: author.accessToken,
      body: { conversationIds: [conversationId] },
    }),
    'share into conversation',
  );
  assert.equal(shared.sharedTo.length, 1);
  assert.equal(shared.sharedTo[0].conversationId, conversationId);
  const message = shared.sharedTo[0].message;
  assert.equal(message.type, 'text');
  assert.equal(message.conversationId, conversationId);
  assert.equal(message.senderId, author.user.id);
  assert.equal(message.forwardedFromId, shareable.id, 'forwardedFromId carries the post id');
  assert.equal(message.mediaUrl, uploaded.url, 'first post image is attached');
  assert.ok(message.text.includes(shared.shareUrl), `share text must include the url: ${message.text}`);
  assert.ok(message.text.includes('Bài hát hay nhất đêm nay'), 'share text carries the caption');
  assert.equal(shared.shareCount, 1, 'shareCount still +1 per call, not +number of targets');

  // The recipient sees it through the normal DM pipeline.
  const messages = expectOk(
    await server.api<any>('GET', `/api/v1/conversations/${conversationId}/messages?limit=20`, {
      token: friend.accessToken,
    }),
    'peer messages',
  );
  const stored = messages.items.find((item: any) => item.id === message.id);
  assert.ok(stored, 'shared message is persisted in the conversation');
  assert.equal(stored.forwardedFromId, shareable.id);
  assert.equal(stored.text, message.text);

  // Unread state and the conversation preview reflect the share.
  const conversations = expectOk(
    await server.api<any>('GET', '/api/v1/conversations', { token: friend.accessToken }),
    'peer conversations',
  );
  const entry = conversations.items.find((item: any) => item.id === conversationId);
  assert.ok(entry);
  assert.ok(entry.unreadCount >= 1, 'share counts as an unread DM');
  assert.equal(entry.lastMessage.id, message.id);
});

test('sharing also fans out to the socket as dm:new with forwardedFromId', async () => {
  const conversation = expectOk(
    await server.api<any>('POST', '/api/v1/conversations', {
      token: author.accessToken,
      body: { userId: friend.user.id },
    }),
    'reuse conversation',
  );
  const conversationId = String(conversation.conversation.id);
  const conn = await connectSocket(friend.accessToken);
  const socket = conn.socket;
  try {
    await conn.ready;
    const post = expectOk(
      await server.api<any>('POST', '/api/v1/posts', { token: author.accessToken, body: { content: 'Chia sẻ realtime' } }),
      'post',
    );
    const event = waitEvent(socket, 'dm:new', (payload: any) => payload?.message?.forwardedFromId === post.id);
    const shared = expectOk(
      await server.api<any>('POST', `/api/v1/posts/${post.id}/share`, {
        token: author.accessToken,
        body: { conversationIds: [conversationId] },
      }),
      'share realtime',
    );
    const payload = await event;
    assert.equal(payload.conversationId, conversationId);
    assert.equal(payload.message.id, shared.sharedTo[0].message.id);
    assert.equal(payload.message.forwardedFromId, post.id);
  } finally {
    socket.disconnect();
  }
});

test('sharing into a conversation the caller is not part of is rejected with 403', async () => {
  const conversation = expectOk(
    await server.api<any>('POST', '/api/v1/conversations', {
      token: author.accessToken,
      body: { userId: friend.user.id },
    }),
    'author-friend conversation',
  );
  const conversationId = String(conversation.conversation.id);
  const post = expectOk(
    await server.api<any>('POST', '/api/v1/posts', { token: author.accessToken, body: { content: 'Không cho người ngoài share' } }),
    'post',
  );

  const messagesBefore = expectOk(
    await server.api<any>('GET', `/api/v1/conversations/${conversationId}/messages?limit=100`, {
      token: friend.accessToken,
    }),
    'messages before rejected share',
  ).items as any[];

  expectError(
    await server.api('POST', `/api/v1/posts/${post.id}/share`, {
      token: stranger.accessToken,
      body: { conversationIds: [conversationId] },
    }),
    403,
    'FORBIDDEN',
    'stranger share',
  );

  // Nothing was written: message count is unchanged (earlier tests may already
  // have put share messages in this conversation, so compare counts).
  const messagesAfter = expectOk(
    await server.api<any>('GET', `/api/v1/conversations/${conversationId}/messages?limit=100`, {
      token: friend.accessToken,
    }),
    'messages after rejected share',
  );
  assert.equal(messagesBefore.length, messagesAfter.items.length, 'no message written by the rejected share');
  assert.ok(!messagesAfter.items.some((item: any) => item.forwardedFromId === post.id), 'no share of this post leaked');

  const retry = expectOk(
    await server.api<any>('POST', `/api/v1/posts/${post.id}/share`, { token: author.accessToken, body: {} }),
    'legit share after failed one',
  );
  assert.equal(retry.shareCount, 1, 'the failed attempt did not count as a share');
});

test('sharing into a non-existent conversation is rejected with 404', async () => {
  const post = expectOk(
    await server.api<any>('POST', '/api/v1/posts', { token: author.accessToken, body: { content: 'Share vào hội thoại ma' } }),
    'post',
  );
  expectError(
    await server.api('POST', `/api/v1/posts/${post.id}/share`, {
      token: author.accessToken,
      body: { conversationIds: ['00000000-0000-4000-8000-000000000000'] },
    }),
    404,
    'NOT_FOUND',
    'missing conversation',
  );
});

test('sharing a non-existent post returns 404', async () => {
  expectError(
    await server.api('POST', '/api/v1/posts/00000000-0000-4000-8000-000000000000/share', {
      token: author.accessToken,
      body: {},
    }),
    404,
    'NOT_FOUND',
    'missing post',
  );
});

test('share validates the conversationIds payload (max 10)', async () => {
  const post = expectOk(
    await server.api<any>('POST', '/api/v1/posts', { token: author.accessToken, body: { content: 'Validate share payload' } }),
    'post',
  );
  const eleven = Array.from({ length: 11 }, (_, i) => `00000000-0000-4000-8000-0000000000${String(i).padStart(2, '0')}`);
  expectError(
    await server.api('POST', `/api/v1/posts/${post.id}/share`, {
      token: author.accessToken,
      body: { conversationIds: eleven },
    }),
    400,
    'VALIDATION_ERROR',
    'too many targets',
  );
  expectError(
    await server.api('POST', `/api/v1/posts/${post.id}/share`, {
      token: author.accessToken,
      body: { conversationIds: ['not-a-uuid'] },
    }),
    400,
    'VALIDATION_ERROR',
    'bad uuid',
  );
});

test('sharing into a group conversation is rejected with 403 (direct only)', async () => {
  const group = expectOk(
    await server.api<any>('POST', '/api/v1/conversations/groups', {
      token: author.accessToken,
      body: { title: 'Nhóm thử share', participantIds: [friend.user.id] },
    }),
    'create group',
  );
  const groupId = String(group.conversation.id);
  const post = expectOk(
    await server.api<any>('POST', '/api/v1/posts', { token: author.accessToken, body: { content: 'Share vào nhóm' } }),
    'post',
  );
  expectError(
    await server.api('POST', `/api/v1/posts/${post.id}/share`, {
      token: author.accessToken,
      body: { conversationIds: [groupId] },
    }),
    403,
    'NOT_DIRECT_CONVERSATION',
    'group share',
  );
});

test('sharing into a conversation with a blocked peer is rejected and writes nothing', async () => {
  const conversation = expectOk(
    await server.api<any>('POST', '/api/v1/conversations', {
      token: stranger.accessToken,
      body: { userId: friend.user.id },
    }),
    'stranger-friend conversation',
  );
  const conversationId = String(conversation.conversation.id);
  const post = expectOk(
    await server.api<any>('POST', '/api/v1/posts', { token: stranger.accessToken, body: { content: 'Share khi bị chặn' } }),
    'post',
  );

  expectOk(await server.api('POST', `/api/v1/blocks/${stranger.user.id}`, { token: friend.accessToken }), 'friend blocks stranger');
  const before = expectOk(
    await server.api<any>('GET', `/api/v1/conversations/${conversationId}/messages?limit=100`, {
      token: friend.accessToken,
    }),
    'messages before',
  ).items as any[];
  expectError(
    await server.api('POST', `/api/v1/posts/${post.id}/share`, {
      token: stranger.accessToken,
      body: { conversationIds: [conversationId] },
    }),
    403,
    'BLOCKED',
    'blocked share',
  );
  const after = expectOk(
    await server.api<any>('GET', `/api/v1/conversations/${conversationId}/messages?limit=100`, {
      token: friend.accessToken,
    }),
    'messages after',
  ).items as any[];
  assert.equal(after.length, before.length, 'no message written for a blocked share');
  assert.ok(!after.some((item: any) => item.forwardedFromId === post.id));

  expectOk(await server.api('DELETE', `/api/v1/blocks/${stranger.user.id}`, { token: friend.accessToken }), 'unblock');
});

test('sharing a deleted post returns 404', async () => {
  const post = expectOk(
    await server.api<any>('POST', '/api/v1/posts', { token: author.accessToken, body: { content: 'Sắp bị xoá' } }),
    'post',
  );
  expectOk(await server.api('DELETE', `/api/v1/posts/${post.id}`, { token: author.accessToken }), 'delete post');
  expectError(
    await server.api('POST', `/api/v1/posts/${post.id}/share`, { token: author.accessToken, body: {} }),
    404,
    'NOT_FOUND',
    'deleted post share',
  );
});
