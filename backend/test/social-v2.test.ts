/**
 * v3.6.0 — hashtag pages, trending-v2 and named saved collections.
 *
 * Covers the three additions the app depends on:
 *  - `GET /social/hashtags/:tag` returns the true post count, the top posts and
 *    the co-occurring tags (and never lists the tag under itself);
 *  - `GET /social/hashtags?q=` type-aheads over tags that actually exist, with
 *    prefix matches ranked first and an empty query falling back to trending;
 *  - `GET /social/trending-v2` composes hashtags + posts + users + sounds;
 *  - `/saved/collections` CRUD is private (someone else's shelf is a 404), filing
 *    a post is idempotent, keeps `post_saves` in sync and validates the name.
 */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { expectError, expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;
let alice: Session;
let bob: Session;
let alicePostId: string;

before(async () => {
  server = await startTestServer();
  alice = await server.devLogin(uniqueEmail('hashtag.alice'), { displayName: 'Alice Hashtag' });
  bob = await server.devLogin(uniqueEmail('hashtag.bob'), { displayName: 'Bob Hashtag' });

  // Alice writes two posts sharing #NhạcTrữTình; the second also carries
  // #GuitarAcoustic so there is real co-occurrence data to rank.
  alicePostId = expectOk(
    await server.api('POST', '/api/v1/posts', {
      token: alice.accessToken,
      body: { content: 'Đêm này nghe #NhạcTrữTình thật chill #GuitarAcoustic' },
    }),
    'alice post 1',
  ).id;
  expectOk(
    await server.api('POST', '/api/v1/posts', {
      token: alice.accessToken,
      body: { content: 'Thêm một bản #NhạcTrữTình cho sáng mai' },
    }),
    'alice post 2',
  );

  // Bob writes a third post so `suggestHashtags` has a prefix-distinct tag.
  expectOk(
    await server.api('POST', '/api/v1/posts', {
      token: bob.accessToken,
      body: { content: 'Học #GuitarCổĐiển cùng #NhạcTrữTình' },
    }),
    'bob post',
  );
});

after(async () => {
  await server.close();
});

// ---------------------------------------------------------------------------
// hashtag page
// ---------------------------------------------------------------------------

test('GET /social/hashtags/:tag returns count, top posts and related tags', async () => {
  const body = expectOk(
    await server.api('GET', '/api/v1/social/hashtags/Nh%E1%BA%A1cTr%E1%BB%AFT%C3%ACnh?limit=10'),
    'hashtag page',
  );

  assert.equal(body.tag, 'nhạctrữtình', 'the tag is normalised to lowercase');
  assert.equal(body.postCount, 3, `expected 3 posts, got ${body.postCount}`);
  assert.ok(Array.isArray(body.topPosts));
  assert.equal(body.topPosts.length, 3);
  assert.ok(body.topPosts.every((post: Record<string, any>) => Boolean(post.author)), 'posts carry authors');

  assert.ok(Array.isArray(body.relatedTags));
  assert.ok(body.relatedTags.length >= 1, 'guitar tags co-occur with the main tag');
  const related = body.relatedTags.map((item: { tag: string }) => item.tag);
  assert.ok(!related.includes('nhạctrữtình'), 'a tag must never be related to itself');
  assert.ok(related.includes('guitaracoustic'));
  for (const item of body.relatedTags as Array<{ tag: string; postCount: number }>) {
    assert.ok(item.postCount >= 1);
  }
});

test('GET /social/hashtags/:tag is public and tolerates an unknown tag', async () => {
  const missing = expectOk(
    await server.api('GET', '/api/v1/social/hashtags/kh%C3%B4ngt%E1%BB%93nt%E1%BA%A1i'),
    'unknown hashtag',
  );
  assert.equal(missing.postCount, 0);
  assert.deepEqual(missing.topPosts, []);
  assert.deepEqual(missing.relatedTags, []);
});

test('GET /social/hashtags/:tag validates an empty tag', async () => {
  expectError(
    await server.api('GET', `/api/v1/social/hashtags/${'x'.repeat(60)}`),
    400,
    'VALIDATION_ERROR',
    'over-long tag',
  );
});

// ---------------------------------------------------------------------------
// autocomplete
// ---------------------------------------------------------------------------

test('GET /social/hashtags?q= type-aheads with prefix matches first', async () => {
  const body = expectOk(await server.api('GET', '/api/v1/social/hashtags?q=guitar'), 'hashtag suggest');
  assert.equal(body.q, 'guitar');
  assert.ok(Array.isArray(body.items));
  assert.ok(body.items.length >= 2, `expected both guitar tags, got ${JSON.stringify(body.items)}`);
  const tags = body.items.map((item: { tag: string }) => item.tag);
  assert.ok(tags.includes('guitaracoustic'));
  assert.ok(tags.includes('guitarcổđiển'));
  // Every suggestion must contain the needle.
  for (const tag of tags as string[]) assert.ok(tag.includes('guitar'), `${tag} does not contain "guitar"`);
  // Prefix matches come before substring-only ones.
  const firstNonPrefix = (tags as string[]).findIndex((tag) => !tag.startsWith('guitar'));
  if (firstNonPrefix !== -1) {
    for (let i = firstNonPrefix; i < tags.length; i += 1) {
      assert.ok(!tags[i].startsWith('guitar'), 'prefix matches must all be ranked before the rest');
    }
  }
  for (const item of body.items as Array<{ tag: string; postCount: number }>) {
    assert.equal(typeof item.postCount, 'number');
    assert.ok(item.postCount >= 1);
  }
});

test('GET /social/hashtags?q= with no query returns trending tags', async () => {
  const body = expectOk(await server.api('GET', '/api/v1/social/hashtags'), 'hashtag suggest empty');
  assert.equal(body.q, '');
  assert.ok(Array.isArray(body.items));
  assert.ok(body.items.length >= 1, 'an empty query falls back to trending tags');
  const tags = body.items.map((item: { tag: string }) => item.tag);
  assert.ok(tags.includes('nhạctrữtình'));
});

test('GET /social/hashtags?q= with no match returns an empty list', async () => {
  const body = expectOk(await server.api('GET', '/api/v1/social/hashtags?q=zzzznope'), 'no match');
  assert.deepEqual(body.items, []);
});

// ---------------------------------------------------------------------------
// trending v2
// ---------------------------------------------------------------------------

test('GET /social/trending-v2 composes hashtags, posts, users and sounds', async () => {
  const body = expectOk(await server.api('GET', '/api/v1/social/trending-v2?limit=5'), 'trending v2');
  assert.ok(['24h', '7d'].includes(body.window));
  assert.ok(Array.isArray(body.hashtags));
  assert.ok(Array.isArray(body.posts));
  assert.ok(Array.isArray(body.users));
  assert.ok(Array.isArray(body.sounds), 'sounds must always be an array (possibly empty)');

  const tags = body.hashtags.map((item: { tag: string }) => item.tag);
  assert.ok(tags.includes('nhạctrữtình'), `trending-v2 must include our tag, got ${tags.join(',')}`);
  assert.ok(body.posts.length >= 1, 'the trending posts collection is populated');
  assert.ok(body.users.length >= 1, 'the trending people collection is populated');
  for (const user of body.users as Array<Record<string, any>>) {
    assert.ok(typeof user.displayName === 'string');
  }
});

// ---------------------------------------------------------------------------
// saved collections
// ---------------------------------------------------------------------------

test('saved collections: create, list, rename, delete', async () => {
  const created = expectOk(
    await server.api('POST', '/api/v1/saved/collections', {
      token: alice.accessToken,
      body: { name: '  Công thức   hay  ' },
    }),
    'create collection',
  );
  const collection = created.collection;
  assert.ok(collection.id);
  assert.equal(collection.name, 'Công thức hay', 'whitespace is collapsed and trimmed');
  assert.equal(collection.itemCount, 0);
  assert.deepEqual(collection.coverUrls, []);

  const listed = expectOk(
    await server.api('GET', '/api/v1/saved/collections', { token: alice.accessToken }),
    'list collections',
  );
  const ids = listed.items.map((item: { id: string }) => item.id);
  assert.ok(ids.includes(collection.id));

  const renamed = expectOk(
    await server.api('PATCH', `/api/v1/saved/collections/${collection.id}`, {
      token: alice.accessToken,
      body: { name: 'Nhạc hay' },
    }),
    'rename collection',
  );
  assert.equal(renamed.collection.name, 'Nhạc hay');

  const deleted = expectOk(
    await server.api('DELETE', `/api/v1/saved/collections/${collection.id}`, { token: alice.accessToken }),
    'delete collection',
  );
  assert.equal(deleted.ok, true);

  const after = expectOk(
    await server.api('GET', '/api/v1/saved/collections', { token: alice.accessToken }),
    'list after delete',
  );
  assert.ok(!after.items.some((item: { id: string }) => item.id === collection.id));
});

test('saved collections: filing a post is idempotent and syncs the bookmark', async () => {
  const created = expectOk(
    await server.api('POST', '/api/v1/saved/collections', {
      token: alice.accessToken,
      body: { name: 'Guitar' },
    }),
    'create guitar shelf',
  );
  const id = created.collection.id;

  const first = expectOk(
    await server.api('POST', `/api/v1/saved/collections/${id}/items`, {
      token: alice.accessToken,
      body: { postId: alicePostId },
    }),
    'file post',
  );
  assert.equal(first.added, true, 'the first filing inserts');
  assert.equal(first.itemCount, 1);

  const second = expectOk(
    await server.api('POST', `/api/v1/saved/collections/${id}/items`, {
      token: alice.accessToken,
      body: { postId: alicePostId },
    }),
    'file post twice',
  );
  assert.equal(second.added, false, 'filing the same post twice is a no-op');
  assert.equal(second.itemCount, 1, 'the count must not double');

  // Filing also bookmarks, so `/me/saved` lists it.
  const saved = expectOk(await server.api('GET', '/api/v1/me/saved', { token: alice.accessToken }), 'me saved');
  assert.ok(
    saved.items.some((post: { id: string }) => post.id === alicePostId),
    'filing must also save the post',
  );

  const items = expectOk(
    await server.api('GET', `/api/v1/saved/collections/${id}/items`, { token: alice.accessToken }),
    'collection items',
  );
  assert.equal(items.collection.id, id);
  assert.equal(items.collection.itemCount, 1);
  assert.equal(items.items.length, 1);
  assert.equal(items.items[0].id, alicePostId);

  const removed = expectOk(
    await server.api('DELETE', `/api/v1/saved/collections/${id}/items/${alicePostId}`, {
      token: alice.accessToken,
    }),
    'unfile post',
  );
  assert.equal(removed.removed, true);
  assert.equal(removed.itemCount, 0);

  // Unfiling must NOT un-bookmark: the user still saved the post.
  const stillSaved = expectOk(await server.api('GET', '/api/v1/me/saved', { token: alice.accessToken }), 'me saved 2');
  assert.ok(
    stillSaved.items.some((post: { id: string }) => post.id === alicePostId),
    'removing from a collection keeps the bookmark',
  );
});

test('saved collections are private: another user gets a 404', async () => {
  const created = expectOk(
    await server.api('POST', '/api/v1/saved/collections', {
      token: alice.accessToken,
      body: { name: 'Riêng tư' },
    }),
    'create private shelf',
  );
  const id = created.collection.id;

  expectError(
    await server.api('GET', `/api/v1/saved/collections/${id}/items`, { token: bob.accessToken }),
    404,
    'NOT_FOUND',
    "bob reading alice's shelf",
  );
  expectError(
    await server.api('POST', `/api/v1/saved/collections/${id}/items`, {
      token: bob.accessToken,
      body: { postId: alicePostId },
    }),
    404,
    'NOT_FOUND',
    "bob filing into alice's shelf",
  );
  expectError(
    await server.api('DELETE', `/api/v1/saved/collections/${id}`, { token: bob.accessToken }),
    404,
    'NOT_FOUND',
    "bob deleting alice's shelf",
  );

  // …and bob's own list never contains it.
  const bobList = expectOk(
    await server.api('GET', '/api/v1/saved/collections', { token: bob.accessToken }),
    'bob list',
  );
  assert.ok(!bobList.items.some((item: { id: string }) => item.id === id));
});

test('saved collections validate input and require auth', async () => {
  expectError(
    await server.api('POST', '/api/v1/saved/collections', { token: alice.accessToken, body: { name: '   ' } }),
    400,
    'VALIDATION_ERROR',
    'blank name',
  );
  expectError(
    await server.api('POST', '/api/v1/saved/collections', {
      token: alice.accessToken,
      body: { name: 'x'.repeat(61) },
    }),
    400,
    'VALIDATION_ERROR',
    'over-long name',
  );
  expectError(
    await server.api('GET', '/api/v1/saved/collections'),
    401,
    'UNAUTHORIZED',
    'anonymous list',
  );

  const created = expectOk(
    await server.api('POST', '/api/v1/saved/collections', {
      token: alice.accessToken,
      body: { name: 'Kiểm tra' },
    }),
    'create for validation',
  );
  expectError(
    await server.api('POST', `/api/v1/saved/collections/${created.collection.id}/items`, {
      token: alice.accessToken,
      body: { postId: 'does-not-exist' },
    }),
    404,
    'NOT_FOUND',
    'filing a missing post',
  );
});
