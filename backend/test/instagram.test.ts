/** Instagram layer: stories (24h), explore/hashtags, saved/archive, replies + comment likes. */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { io as ioClient, type Socket } from 'socket.io-client';
import { expectError, expectOk, startTestServer, tinyPngBase64, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;
let userA: Session;
let userB: Session;
let userC: Session;
let admin: Session;
let socketA: Socket;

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

async function connectSocket(token: string): Promise<{ socket: Socket; ready: Promise<any> }> {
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

async function uploadImage(token: string): Promise<string> {
  const saved = expectOk(
    await server.api<{ url: string }>('POST', '/api/v1/media', {
      token,
      body: { dataBase64: tinyPngBase64(), mimeType: 'image/png' },
    }),
    'upload image',
  );
  return saved.url;
}

function createPost(token: string, content: string, imageUrls?: string[]): Promise<any> {
  return server
    .api<any>('POST', '/api/v1/posts', { token, body: { content, ...(imageUrls ? { imageUrls } : {}) } })
    .then((res) => expectOk(res, 'create post'));
}

before(async () => {
  server = await startTestServer();
  userA = await server.devLogin(uniqueEmail('ig.a'), { displayName: 'IG Alice' });
  userB = await server.devLogin(uniqueEmail('ig.b'), { displayName: 'IG Bob' });
  userC = await server.devLogin(uniqueEmail('ig.c'), { displayName: 'IG Carol' });
  admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
  const conn = await connectSocket(userA.accessToken);
  socketA = conn.socket;
  await conn.ready;
});

after(async () => {
  socketA?.disconnect();
  await server.close();
});

test('stories: follow-gated feed, viewer recording, 24h expiry, delete, live story:new', async () => {
  expectOk(await server.api('POST', `/api/v1/users/${userB.user.id}/follow`, { token: userA.accessToken }), 'A follows B');
  const mediaUrl = await uploadImage(userB.accessToken);

  const storyEvent = waitEvent(socketA, 'story:new', (payload: any) => payload?.story?.caption === 'first story');
  const created = expectOk(
    await server.api<any>('POST', '/api/v1/stories', {
      token: userB.accessToken,
      body: { mediaUrl, caption: 'first story' },
    }),
    'create story',
  );
  const story = created.story;
  assert.ok(story.id);
  assert.equal(story.caption, 'first story');
  assert.equal(story.author.id, userB.user.id);
  assert.ok(Date.parse(story.expiresAt) > Date.now());
  // Viewers must never be exposed in a public shape.
  for (const leaked of ['viewers', 'viewerCount', 'viewedBy', 'viewCount']) {
    assert.equal(leaked in story, false, `story shape must not expose ${leaked}`);
  }
  const socketStory = await storyEvent;
  assert.equal(socketStory.story.id, story.id);

  // A follows B → sees the story; C does not follow → nothing.
  const feedA = expectOk(await server.api<any>('GET', '/api/v1/stories/feed', { token: userA.accessToken }), 'feed A');
  const groupB = feedA.items.find((item: any) => item.author.id === userB.user.id);
  assert.ok(groupB, 'A sees B story group');
  assert.equal(groupB.stories[0].id, story.id);
  const feedC = expectOk(await server.api<any>('GET', '/api/v1/stories/feed', { token: userC.accessToken }), 'feed C');
  assert.ok(!feedC.items.some((item: any) => item.author.id === userB.user.id));
  expectError(await server.api('GET', `/api/v1/stories/${story.id}`, { token: userC.accessToken }), 404, 'NOT_FOUND', 'C story detail');
  expectError(await server.api('POST', `/api/v1/stories/${story.id}/view`, { token: userC.accessToken }), 404, 'NOT_FOUND', 'C story view');

  // C follows B → now allowed (follow + whoCanSeeProfile checks pass).
  expectOk(await server.api('POST', `/api/v1/users/${userB.user.id}/follow`, { token: userC.accessToken }), 'C follows B');
  expectOk(await server.api('GET', `/api/v1/stories/${story.id}`, { token: userC.accessToken }), 'C story detail after follow');

  // A views it → viewedByMe flips, private by default.
  expectOk(await server.api('POST', `/api/v1/stories/${story.id}/view`, { token: userA.accessToken }), 'A views story');
  const viewed = expectOk(await server.api<any>('GET', `/api/v1/stories/${story.id}`, { token: userA.accessToken }), 'story after view');
  assert.equal(viewed.story.viewedByMe, true);

  // Expiry: once expires_at passes it disappears from feed + detail.
  await server.runtime.db.run('UPDATE stories SET expires_at = ? WHERE id = ?', [Date.now() - 1000, story.id]);
  const feedAfterExpiry = expectOk(await server.api<any>('GET', '/api/v1/stories/feed', { token: userA.accessToken }), 'feed after expiry');
  assert.ok(!feedAfterExpiry.items.some((item: any) => item.stories.some((entry: any) => entry.id === story.id)));
  expectError(await server.api('GET', `/api/v1/stories/${story.id}`, { token: userA.accessToken }), 404, 'NOT_FOUND', 'expired detail');

  // Deleting: only the author (or admin) may delete.
  const second = expectOk(
    await server.api<any>('POST', '/api/v1/stories', { token: userB.accessToken, body: { mediaUrl, caption: 'delete me' } }),
    'create story 2',
  );
  expectError(
    await server.api('DELETE', `/api/v1/stories/${second.story.id}`, { token: userC.accessToken }),
    403,
    'FORBIDDEN',
    'delete other user story',
  );
  expectOk(await server.api('DELETE', `/api/v1/stories/${second.story.id}`, { token: userB.accessToken }), 'delete own story');
  expectError(await server.api('GET', `/api/v1/stories/${second.story.id}`, { token: userB.accessToken }), 404, 'NOT_FOUND', 'deleted story');
});

test('story viewers are super-admin-only insight data, never in public responses', async () => {
  const mediaUrl = await uploadImage(userB.accessToken);
  const created = expectOk(
    await server.api<any>('POST', '/api/v1/stories', {
      token: userB.accessToken,
      body: { mediaUrl, caption: 'viewers secret' },
    }),
    'create story',
  );
  const storyId = created.story.id;
  expectOk(await server.api('POST', `/api/v1/stories/${storyId}/view`, { token: userA.accessToken }), 'A views');

  const detail = expectOk(await server.api<any>('GET', `/api/v1/stories/${storyId}`, { token: userA.accessToken }), 'detail');
  for (const leaked of ['viewers', 'viewerCount', 'viewedBy']) {
    assert.equal(leaked in detail.story, false, `public story must not expose ${leaked}`);
  }
  const feed = expectOk(await server.api<any>('GET', '/api/v1/stories/feed', { token: userA.accessToken }), 'feed');
  for (const group of feed.items) {
    for (const entry of group.stories) {
      assert.equal('viewers' in entry, false);
      assert.equal('viewerCount' in entry, false);
    }
  }

  // Normal user / ordinary admin blocked; super-admin gets the real list.
  expectError(
    await server.api('GET', `/api/v1/insights/story-viewers/${storyId}`, { token: userA.accessToken }),
    403,
    'FORBIDDEN',
    'normal user viewers',
  );
  const viewers = expectOk(
    await server.api<any>('GET', `/api/v1/insights/story-viewers/${storyId}`, { token: admin.accessToken }),
    'superadmin viewers',
  );
  assert.equal(viewers.viewerCount, 1);
  assert.equal(viewers.items[0].user.id, userA.user.id);
  assert.ok(typeof viewers.items[0].viewedAt === 'string');
  expectError(
    await server.api('GET', '/api/v1/insights/story-viewers/00000000-0000-4000-8000-000000000000', {
      token: admin.accessToken,
    }),
    404,
    'NOT_FOUND',
    'unknown story viewers',
  );
});

test('explore ranks by likes with cursor paging; hashtags are parsed at write time', async () => {
  const imgA = await uploadImage(userA.accessToken);
  const imgB = await uploadImage(userB.accessToken);
  const postA = await createPost(userA.accessToken, '#NhạcCổĐiển #music hay quá', [imgA]);
  const postB = await createPost(userB.accessToken, 'Chỉ có #music thôi', [imgB]);
  expectOk(await server.api('POST', `/api/v1/posts/${postA.id}/like`, { token: userB.accessToken }), 'B likes A');
  expectOk(await server.api('POST', `/api/v1/posts/${postA.id}/like`, { token: userC.accessToken }), 'C likes A');

  const explore = expectOk(await server.api<any>('GET', '/api/v1/explore?limit=1', { token: userC.accessToken }), 'explore');
  assert.equal(explore.items.length, 1);
  assert.equal(explore.items[0].id, postA.id, 'most-liked post ranks first');
  assert.equal(explore.items[0].likeCount, 2);
  assert.ok(explore.nextCursor);
  const page2 = expectOk(
    await server.api<any>('GET', `/api/v1/explore?limit=1&cursor=${encodeURIComponent(explore.nextCursor)}`, {
      token: userC.accessToken,
    }),
    'explore page 2',
  );
  assert.equal(page2.items.length, 1);
  assert.notEqual(page2.items[0].id, explore.items[0].id);

  const music = expectOk(await server.api<any>('GET', '/api/v1/hashtags/music/posts', { token: userC.accessToken }), 'hashtag music');
  const musicIds = music.items.map((item: any) => item.id);
  assert.ok(musicIds.includes(postA.id) && musicIds.includes(postB.id));
  const unicodeTag = expectOk(
    await server.api<any>('GET', `/api/v1/hashtags/${encodeURIComponent('nhạccổđiển')}/posts`, { token: userA.accessToken }),
    'hashtag unicode',
  );
  assert.ok(unicodeTag.items.some((item: any) => item.id === postA.id));

  // Explore + hashtag lists are public (no token) but still work with a token.
  expectOk(await server.api('GET', '/api/v1/explore'), 'anonymous explore');
  expectOk(await server.api('GET', '/api/v1/hashtags/music/posts'), 'anonymous hashtag posts');
  const trending = expectOk(await server.api<any>('GET', '/api/v1/hashtags/trending'), 'trending');
  const musicTrend = trending.items.find((item: any) => item.tag === 'music');
  assert.ok(musicTrend);
  assert.equal(musicTrend.postCount, 2);
  assert.equal(trending.items.find((item: any) => item.tag === 'nhạccổđiển')?.postCount, 1);
});

test('saved posts and archives: per-user, hidden from public surfaces', async () => {
  const post = await createPost(userA.accessToken, 'Bài viết để lưu trữ #archive');
  // Saved
  expectOk(await server.api('POST', `/api/v1/posts/${post.id}/save`, { token: userB.accessToken }), 'B saves');
  const saved = expectOk(await server.api<any>('GET', '/api/v1/me/saved', { token: userB.accessToken }), 'B saved list');
  const savedEntry = saved.items.find((item: any) => item.id === post.id);
  assert.ok(savedEntry);
  assert.equal(savedEntry.savedByMe, true);
  expectOk(await server.api('DELETE', `/api/v1/posts/${post.id}/save`, { token: userB.accessToken }), 'B unsaves');
  const savedAfter = expectOk(await server.api<any>('GET', '/api/v1/me/saved', { token: userB.accessToken }), 'B saved after');
  assert.ok(!savedAfter.items.some((item: any) => item.id === post.id));

  // Archive (author only)
  expectError(
    await server.api('POST', `/api/v1/posts/${post.id}/archive`, { token: userB.accessToken }),
    403,
    'FORBIDDEN',
    'B cannot archive A post',
  );
  expectOk(await server.api('POST', `/api/v1/posts/${post.id}/archive`, { token: userA.accessToken }), 'A archives');
  const archiveList = expectOk(await server.api<any>('GET', '/api/v1/me/archive', { token: userA.accessToken }), 'A archive');
  assert.ok(archiveList.items.some((item: any) => item.id === post.id));

  // Hidden from feed, profile list, explore and from other users' direct read.
  const feedA = expectOk(await server.api<any>('GET', '/api/v1/feed', { token: userA.accessToken }), 'feed A');
  assert.ok(!feedA.items.some((item: any) => item.id === post.id));
  const profileA = expectOk(await server.api<any>('GET', `/api/v1/users/${userA.user.id}/posts`, { token: userC.accessToken }), 'A profile');
  assert.ok(!profileA.items.some((item: any) => item.id === post.id));
  expectError(await server.api('GET', `/api/v1/posts/${post.id}`, { token: userC.accessToken }), 404, 'NOT_FOUND', 'archived post for stranger');
  expectOk(await server.api('GET', `/api/v1/posts/${post.id}`, { token: userA.accessToken }), 'archived post for author');
});

test('comment replies (1 level) + comment likes', async () => {
  const post = await createPost(userA.accessToken, 'Bài viết cho bình luận');
  const top = expectOk(
    await server.api<any>('POST', `/api/v1/posts/${post.id}/comments`, {
      token: userB.accessToken,
      body: { content: 'Bình luận gốc' },
    }),
    'create top comment',
  );
  assert.equal(top.parentId, null);
  assert.deepEqual(top.replies, []);

  const reply = expectOk(
    await server.api<any>('POST', `/api/v1/posts/${post.id}/comments`, {
      token: userC.accessToken,
      body: { content: 'Trả lời cấp 1', parentId: top.id },
    }),
    'create reply',
  );
  assert.equal(reply.parentId, top.id);

  // Reply nesting > 1 level is rejected.
  expectError(
    await server.api('POST', `/api/v1/posts/${post.id}/comments`, {
      token: userA.accessToken,
      body: { content: 'Trả lời cấp 2', parentId: reply.id },
    }),
    400,
    'VALIDATION_ERROR',
    'nested reply level 2',
  );

  const comments = expectOk(
    await server.api<any>('GET', `/api/v1/posts/${post.id}/comments`, { token: userA.accessToken }),
    'list comments',
  );
  assert.equal(comments.items.length, 1, 'top-level only at the root');
  assert.equal(comments.items[0].id, top.id);
  assert.equal(comments.items[0].replies.length, 1);
  assert.equal(comments.items[0].replies[0].parentId, top.id);
  assert.equal(comments.items[0].replies[0].author.id, userC.user.id);

  // Comment likes (idempotent like / unlike + notification to the author).
  const liked = expectOk(
    await server.api<any>('POST', `/api/v1/comments/${top.id}/like`, { token: userC.accessToken }),
    'like comment',
  );
  assert.equal(liked.liked, true);
  assert.equal(liked.likeCount, 1);
  const likedAgain = expectOk(
    await server.api<any>('POST', `/api/v1/comments/${top.id}/like`, { token: userC.accessToken }),
    'like comment again',
  );
  assert.equal(likedAgain.likeCount, 1);
  const asB = expectOk(await server.api<any>('GET', `/api/v1/posts/${post.id}/comments`, { token: userB.accessToken }), 'comments as B');
  assert.equal(asB.items[0].likeCount, 1);
  assert.equal(asB.items[0].likedByMe, false);
  const asC = expectOk(await server.api<any>('GET', `/api/v1/posts/${post.id}/comments`, { token: userC.accessToken }), 'comments as C');
  assert.equal(asC.items[0].likedByMe, true);
  const notifications = expectOk(await server.api<any>('GET', '/api/v1/notifications?limit=100', { token: userB.accessToken }), 'B notifications');
  assert.ok(notifications.items.some((item: any) => item.type === 'like' && String(item.title).includes('bình luận')));
  const unliked = expectOk(
    await server.api<any>('DELETE', `/api/v1/comments/${top.id}/like`, { token: userC.accessToken }),
    'unlike comment',
  );
  assert.equal(unliked.likeCount, 0);

  // Deleting the parent hides its replies too.
  expectOk(await server.api('DELETE', `/api/v1/comments/${top.id}`, { token: userB.accessToken }), 'delete parent comment');
  const afterDelete = expectOk(
    await server.api<any>('GET', `/api/v1/posts/${post.id}/comments`, { token: userA.accessToken }),
    'comments after delete',
  );
  assert.deepEqual(afterDelete.items, []);
});
