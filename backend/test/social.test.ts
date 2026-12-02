/** Social graph, media upload, feed, posts, comments, notifications. */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { expectError, expectOk, startTestServer, tinyPngBase64, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;
let u1: Session;
let u2: Session;
let u3: Session;
let postId: string;

before(async () => {
  server = await startTestServer();
  u1 = await server.devLogin(uniqueEmail('social.u1'), { displayName: 'Người Dùng 1' });
  u2 = await server.devLogin(uniqueEmail('social.u2'), { displayName: 'Người Dùng 2' });
  u3 = await server.devLogin(uniqueEmail('social.u3'), { displayName: 'Người Dùng 3' });
});

after(async () => {
  await server.close();
});

test('profile patch updates self and validates username', async () => {
  const updated = expectOk(
    await server.api('PATCH', '/api/v1/users/me', {
      token: u1.accessToken,
      body: { displayName: 'Lân Ngọc', bio: 'Mỗi tối một bản tình ca.', username: `lan_ngoc_${Date.now() % 100000}`.slice(0, 24) },
    }),
    'patch profile',
  );
  assert.equal(updated.displayName, 'Lân Ngọc');
  assert.equal(updated.bio, 'Mỗi tối một bản tình ca.');
  const me = expectOk(await server.api('GET', '/api/v1/users/me', { token: u1.accessToken }), 'users me');
  assert.equal(me.id, u1.user.id);
  assert.equal(me.username, updated.username);

  expectError(
    await server.api('PATCH', '/api/v1/users/me', { token: u1.accessToken, body: { username: 'A' } }),
    400,
    'VALIDATION_ERROR',
    'short username',
  );
  // u2 cannot take u1's username
  const conflict = await server.api('PATCH', '/api/v1/users/me', {
    token: u2.accessToken,
    body: { username: updated.username },
  });
  expectError(conflict, 409, 'CONFLICT', 'duplicate username');
});

test('avatar upload via JSON base64 returns absolute url + dimensions', async () => {
  const uploaded = expectOk(
    await server.api('POST', '/api/v1/media', {
      token: u1.accessToken,
      body: { dataBase64: tinyPngBase64(), mimeType: 'image/png', purpose: 'avatar' },
    }),
    'upload avatar',
  );
  assert.ok(uploaded.url.startsWith(`${server.baseUrl}/uploads/`), `url must be absolute: ${uploaded.url}`);
  assert.equal(uploaded.width, 1);
  assert.equal(uploaded.height, 1);
  assert.ok(uploaded.size > 0);

  const file = await server.fetchRaw(uploaded.url);
  assert.equal(file.status, 200);
  assert.equal(file.headers.get('content-type'), 'image/png');
  assert.ok((file.headers.get('cache-control') ?? '').includes('immutable'));
  const bytes = Buffer.from(await file.arrayBuffer());
  assert.deepEqual(bytes.subarray(0, 4), Buffer.from([0x89, 0x50, 0x4e, 0x47]));

  // set as avatar
  const patched = expectOk(
    await server.api('PATCH', '/api/v1/users/me', { token: u1.accessToken, body: { avatarUrl: uploaded.url } }),
    'set avatar',
  );
  assert.equal(patched.avatarUrl, uploaded.url);

  const missing = await server.fetchRaw('/uploads/2026/01/does-not-exist.png');
  assert.equal(missing.status, 404);
});

test('avatar upload works via multipart/form-data too', async () => {
  const form = new FormData();
  form.append('file', new Blob([Buffer.from(tinyPngBase64(), 'base64')], { type: 'image/png' }), 'avatar.png');
  const response = await server.fetchRaw('/api/v1/media', {
    method: 'POST',
    headers: { authorization: `Bearer ${u2.accessToken}` },
    body: form,
  });
  const body = (await response.json()) as { url: string; width: number; height: number };
  assert.equal(response.status, 200, JSON.stringify(body));
  assert.ok(body.url.startsWith(`${server.baseUrl}/uploads/`));
  assert.equal(body.width, 1);
});

test('upload rejects invalid payloads', async () => {
  expectError(
    await server.api('POST', '/api/v1/media', {
      token: u1.accessToken,
      body: { dataBase64: Buffer.from('this is not an image at all', 'utf8').toString('base64') },
    }),
    400,
    'VALIDATION_ERROR',
    'non-image payload',
  );
  expectError(
    await server.api('POST', '/api/v1/media', { token: u1.accessToken, body: {} }),
    400,
    'VALIDATION_ERROR',
    'missing dataBase64',
  );
});

test('follow / unfollow updates counts and profile flags', async () => {
  const follow = expectOk(
    await server.api('POST', `/api/v1/users/${u2.user.id}/follow`, { token: u1.accessToken }),
    'follow',
  );
  assert.equal(follow.following, true);
  assert.equal(follow.followerCount, 1);

  const profile = expectOk(
    await server.api('GET', `/api/v1/users/${u2.user.id}`, { token: u1.accessToken }),
    'profile',
  );
  assert.equal(profile.isFollowing, true);
  assert.equal(profile.user.id, u2.user.id);
  assert.equal(profile.followerCount, 1);
  assert.equal(typeof profile.postsCount, 'number');
  assert.equal(profile.user.diamonds, undefined, 'diamonds must never leak on public profiles');

  const followers = expectOk(
    await server.api('GET', `/api/v1/users/${u2.user.id}/followers`, { token: u2.accessToken }),
    'followers',
  );
  assert.ok(followers.items.some((user: any) => user.id === u1.user.id));

  expectError(
    await server.api('POST', `/api/v1/users/${u1.user.id}/follow`, { token: u1.accessToken }),
    400,
    'VALIDATION_ERROR',
    'follow self',
  );

  const unfollow = expectOk(
    await server.api('DELETE', `/api/v1/users/${u2.user.id}/follow`, { token: u1.accessToken }),
    'unfollow',
  );
  assert.equal(unfollow.following, false);
  assert.equal(unfollow.followerCount, 0);
});

test('blocks prevent follows and list blocked users', async () => {
  const block = expectOk(
    await server.api('POST', `/api/v1/blocks/${u2.user.id}`, { token: u1.accessToken }),
    'block',
  );
  assert.equal(block.blocked, true);
  const list = expectOk(await server.api('GET', '/api/v1/blocks', { token: u1.accessToken }), 'blocks list');
  assert.ok(list.items.some((user: any) => user.id === u2.user.id));
  const blockedFollow = await server.api('POST', `/api/v1/users/${u1.user.id}/follow`, { token: u2.accessToken });
  expectError(blockedFollow, 403, 'FORBIDDEN', 'follow while blocked');
  const unblock = expectOk(
    await server.api('DELETE', `/api/v1/blocks/${u2.user.id}`, { token: u1.accessToken }),
    'unblock',
  );
  assert.equal(unblock.blocked, false);
  const after = expectOk(await server.api('GET', '/api/v1/blocks', { token: u1.accessToken }), 'blocks after');
  assert.equal(after.items.length, 0);
});

test('user search matches username and display name', async () => {
  const search = expectOk(
    await server.api('GET', '/api/v1/users/search?q=người dùng 3&limit=10', { token: u1.accessToken }),
    'search',
  );
  assert.ok(Array.isArray(search.items));
  assert.ok(search.items.some((user: any) => user.id === u3.user.id));
  assert.ok(search.items.every((user: any) => user.diamonds === undefined));
  const empty = expectOk(await server.api('GET', '/api/v1/users/search?q=', { token: u1.accessToken }), 'empty search');
  assert.equal(empty.items.length, 0);
});

test('posts: create, like, comment, feed and delete rules', async () => {
  const post = expectOk(
    await server.api('POST', '/api/v1/posts', {
      token: u1.accessToken,
      body: { content: 'Đêm nay 22h phòng Hằng Nga nhé!', mood: 'chill' },
    }),
    'create post',
  );
  postId = post.id;
  assert.equal(post.author.id, u1.user.id);
  assert.equal(post.mood, 'chill');
  assert.equal(post.likeCount, 0);
  assert.equal(post.likedByMe, false);

  const like = expectOk(await server.api('POST', `/api/v1/posts/${postId}/like`, { token: u2.accessToken }), 'like');
  assert.equal(like.liked, true);
  assert.equal(like.likeCount, 1);
  const likeAgain = expectOk(
    await server.api('POST', `/api/v1/posts/${postId}/like`, { token: u2.accessToken }),
    'like again',
  );
  assert.equal(likeAgain.likeCount, 1, 'like must be idempotent');
  const unlike = expectOk(
    await server.api('DELETE', `/api/v1/posts/${postId}/like`, { token: u2.accessToken }),
    'unlike',
  );
  assert.equal(unlike.liked, false);
  assert.equal(unlike.likeCount, 0);

  const comment = expectOk(
    await server.api('POST', `/api/v1/posts/${postId}/comments`, { token: u2.accessToken, body: { content: 'Hẹn tối nay!' } }),
    'comment',
  );
  assert.equal(comment.postId, postId);
  assert.equal(comment.author.id, u2.user.id);
  const comments = expectOk(
    await server.api('GET', `/api/v1/posts/${postId}/comments`, { token: u1.accessToken }),
    'comments list',
  );
  assert.equal(comments.items.length, 1);
  const withComment = expectOk(await server.api('GET', `/api/v1/posts/${postId}`, { token: u1.accessToken }), 'post');
  assert.equal(withComment.commentCount, 1);

  expectError(
    await server.api('DELETE', `/api/v1/posts/${postId}`, { token: u2.accessToken }),
    403,
    'FORBIDDEN',
    'delete other post',
  );
  expectError(
    await server.api('POST', '/api/v1/posts', { token: u1.accessToken, body: { content: '   ' } }),
    400,
    'VALIDATION_ERROR',
    'empty post',
  );
  expectOk(await server.api('DELETE', `/api/v1/posts/${postId}`, { token: u1.accessToken }), 'delete own post');
  expectError(
    await server.api('GET', `/api/v1/posts/${postId}`, { token: u1.accessToken }),
    404,
    'NOT_FOUND',
    'deleted post',
  );
});

test('feed supports paging and following filter', async () => {
  for (let i = 0; i < 3; i += 1) {
    expectOk(
      await server.api('POST', '/api/v1/posts', { token: u1.accessToken, body: { content: `Bài viết ${i}` } }),
      `create post ${i}`,
    );
  }
  expectOk(await server.api('POST', `/api/v1/users/${u1.user.id}/follow`, { token: u2.accessToken }), 'follow u1');

  const feed = expectOk(await server.api('GET', '/api/v1/feed?limit=2', { token: u2.accessToken }), 'feed');
  assert.equal(feed.items.length, 2);
  assert.ok(feed.nextCursor);
  const page2 = expectOk(
    await server.api('GET', `/api/v1/feed?limit=2&cursor=${encodeURIComponent(feed.nextCursor)}`, { token: u2.accessToken }),
    'feed page 2',
  );
  assert.ok(page2.items.length >= 1);
  assert.ok(!page2.items.some((post: any) => post.id === feed.items[0].id), 'cursor must advance');

  const following = expectOk(
    await server.api('GET', '/api/v1/feed?filter=following&limit=10', { token: u2.accessToken }),
    'following feed',
  );
  assert.ok(following.items.length >= 1);
  assert.ok(following.items.every((post: any) => post.author.id === u1.user.id));

  const userPosts = expectOk(
    await server.api('GET', `/api/v1/users/${u1.user.id}/posts?limit=10`, { token: u2.accessToken }),
    'user posts',
  );
  assert.ok(userPosts.items.length >= 3);
  assert.ok(userPosts.items.every((post: any) => post.author.id === u1.user.id));
});

test('follow creates a notification that can be marked read', async () => {
  const notifications = expectOk(
    await server.api('GET', '/api/v1/notifications?limit=20', { token: u1.accessToken }),
    'notifications',
  );
  assert.ok(Array.isArray(notifications.items));
  const followNotification = notifications.items.find((n: any) => n.type === 'follow');
  assert.ok(followNotification, 'expected a follow notification');
  assert.equal(followNotification.read, false);
  const read = expectOk(
    await server.api('POST', '/api/v1/notifications/read', { token: u1.accessToken, body: { all: true } }),
    'mark read',
  );
  assert.equal(read.ok, true);
  const after = expectOk(
    await server.api('GET', '/api/v1/notifications?limit=20', { token: u1.accessToken }),
    'notifications after',
  );
  assert.ok(after.items.every((n: any) => n.read === true));
});

test('feedback endpoint accepts a report', async () => {
  const res = expectOk(
    await server.api('POST', '/api/v1/feedback', {
      token: u3.accessToken,
      body: { subject: 'Góp ý âm thanh', content: 'Âm lượng hơi nhỏ khi nghe bằng tai nghe.', contact: 'qa@dnk.test' },
    }),
    'feedback',
  );
  assert.equal(res.ok, true);
});
