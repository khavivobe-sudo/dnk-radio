/**
 * Community layer (v3.5.0) — `/api/v1/social/*`.
 *
 * Covers the shapes and the state machines the app depends on:
 *  - `/discover` returns every documented collection + stats
 *  - reactions switch in place (like → love) without double counting
 *  - shares increment `share_count` and hand back a share URL
 *  - `/suggested-users` excludes people I already follow (and myself)
 *  - `/activity` only ever contains events addressed to *me*
 */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { expectError, expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;
let alice: Session;
let bob: Session;
let carol: Session;
let bobPostId: string;

before(async () => {
  server = await startTestServer();
  alice = await server.devLogin(uniqueEmail('social.alice'), { displayName: 'Alice Cộng Đồng' });
  bob = await server.devLogin(uniqueEmail('social.bob'), { displayName: 'Bob Sáng Tác' });
  carol = await server.devLogin(uniqueEmail('social.carol'), { displayName: 'Carol Ca Sĩ' });

  // Bob publishes a post with a hashtag so trending/discover have something.
  const post = expectOk(
    await server.api('POST', '/api/v1/posts', {
      token: bob.accessToken,
      body: { content: 'Đêm nay hát #NhạcTrữTình cùng #DnkRadio nhé cả nhà' },
    }),
    'create bob post',
  );
  bobPostId = post.id;

  // Carol also posts, so `suggestedUsers` has a second candidate.
  expectOk(
    await server.api('POST', '/api/v1/posts', {
      token: carol.accessToken,
      body: { content: 'Một chút #NhạcTrữTình cho đêm khuya' },
    }),
    'create carol post',
  );
});

after(async () => {
  await server.close();
});

// ---------------------------------------------------------------------------
// discover
// ---------------------------------------------------------------------------

test('GET /social/discover returns the full documented shape', async () => {
  const body = expectOk(await server.api('GET', '/api/v1/social/discover?limit=10'), 'discover');

  assert.ok(Array.isArray(body.trendingHashtags), 'trendingHashtags must be an array');
  assert.ok(Array.isArray(body.suggestedUsers), 'suggestedUsers must be an array');
  assert.ok(Array.isArray(body.activeRooms), 'activeRooms must be an array');
  assert.ok(Array.isArray(body.topPosts), 'topPosts must be an array');

  assert.ok(body.stats && typeof body.stats === 'object', 'stats must be an object');
  for (const key of ['liveNow', 'onlineNow', 'postsToday']) {
    assert.equal(typeof body.stats[key], 'number', `stats.${key} must be a number`);
    assert.ok(body.stats[key] >= 0, `stats.${key} must not be negative`);
  }
  assert.ok(body.stats.postsToday >= 2, `postsToday should count our two posts, got ${body.stats.postsToday}`);

  // The hashtag we used must surface, with a numeric delta + direction.
  const tag = body.trendingHashtags.find((item: { tag: string }) => item.tag === 'nhạctrữtình');
  assert.ok(tag, `trending must contain our hashtag, got ${JSON.stringify(body.trendingHashtags)}`);
  assert.equal(typeof tag.postCount, 'number');
  assert.equal(typeof tag.delta, 'number');
  assert.ok(['up', 'down', 'flat'].includes(tag.direction), `bad direction ${tag.direction}`);
  // Nobody posted it in the previous window, so it is an "up" tag.
  assert.equal(tag.direction, 'up');

  assert.ok(body.topPosts.length >= 2, 'topPosts must include the seeded posts');
  assert.ok(body.topPosts[0].author, 'topPosts entries must carry an author');
});

test('GET /social/trending supports window + limit', async () => {
  const body = expectOk(await server.api('GET', '/api/v1/social/trending?window=24h&limit=1'), 'trending 24h');
  assert.equal(body.window, '24h');
  assert.equal(body.items.length, 1, 'limit=1 must return exactly one tag');
  assert.ok(typeof body.since === 'string' && body.since.endsWith('Z'), 'since must be an ISO instant');

  const week = expectOk(await server.api('GET', '/api/v1/social/trending?window=7d'), 'trending 7d');
  assert.equal(week.window, '7d');
  assert.ok(week.items.length >= 1);
});

// ---------------------------------------------------------------------------
// reactions
// ---------------------------------------------------------------------------

test('reactions: like → love switches in place, counts stay correct', async () => {
  const like = expectOk(
    await server.api('POST', `/api/v1/social/posts/${bobPostId}/reaction`, {
      token: alice.accessToken,
      body: { type: 'like' },
    }),
    'react like',
  );
  assert.equal(like.mine, 'like');
  assert.equal(like.changedFrom, null);
  assert.equal(like.counts.like, 1);
  assert.equal(like.counts.love, 0);
  assert.equal(like.total, 1);

  // Switching emoji must MOVE the count, not add a second one.
  const love = expectOk(
    await server.api('POST', `/api/v1/social/posts/${bobPostId}/reaction`, {
      token: alice.accessToken,
      body: { type: 'love' },
    }),
    'react love',
  );
  assert.equal(love.mine, 'love');
  assert.equal(love.changedFrom, 'like', 'server must report the previous emoji');
  assert.equal(love.counts.like, 0, 'like must be decremented');
  assert.equal(love.counts.love, 1, 'love must be incremented');
  assert.equal(love.total, 1, 'total must not double count');

  // A second user adds an independent reaction.
  const carolLove = expectOk(
    await server.api('POST', `/api/v1/social/posts/${bobPostId}/reaction`, {
      token: carol.accessToken,
      body: { type: 'love' },
    }),
    'carol love',
  );
  assert.equal(carolLove.counts.love, 2);
  assert.equal(carolLove.total, 2);

  // Public read (no auth) reports the same tally, and never leaks a `mine`.
  const publicState = expectOk(
    await server.api('GET', `/api/v1/social/posts/${bobPostId}/reactions`),
    'reactions public',
  );
  assert.equal(publicState.counts.love, 2);
  assert.equal(publicState.mine, null);
  assert.ok(Array.isArray(publicState.avatars) && publicState.avatars.length === 2, 'avatar row must list reactors');
  assert.ok(['love', 'like', 'haha', 'wow', 'sad', 'angry'].includes(publicState.avatars[0].type));

  // `like_count` (read by every legacy surface) tracks the total.
  const detail = expectOk(await server.api('GET', `/api/v1/posts/${bobPostId}`, { token: alice.accessToken }), 'post detail');
  assert.equal(detail.likeCount, 2);
  assert.equal(detail.likedByMe, true, 'holding any reaction must read as "liked by me"');

  // Removing the reaction gives the count back.
  const removed = expectOk(
    await server.api('DELETE', `/api/v1/social/posts/${bobPostId}/reaction`, { token: alice.accessToken }),
    'unreact',
  );
  assert.equal(removed.mine, null);
  assert.equal(removed.counts.love, 1);
  assert.equal(removed.total, 1);
});

test('reactions reject an unknown emoji with a validation error', async () => {
  expectError(
    await server.api('POST', `/api/v1/social/posts/${bobPostId}/reaction`, {
      token: alice.accessToken,
      body: { type: 'thumbsup' },
    }),
    400,
    'VALIDATION_ERROR',
    'bad reaction type',
  );
  expectError(
    await server.api('POST', `/api/v1/social/posts/${bobPostId}/reaction`, {
      body: { type: 'like' },
    }),
    401,
    'UNAUTHORIZED',
    'reaction without auth',
  );
});

// ---------------------------------------------------------------------------
// share
// ---------------------------------------------------------------------------

test('share increments share_count and returns an absolute shareUrl', async () => {
  const url = expectOk(
    await server.api('GET', `/api/v1/posts/${bobPostId}`, { token: alice.accessToken }),
    'post before share',
  );
  void url;

  const first = expectOk(
    await server.api('POST', `/api/v1/social/posts/${bobPostId}/share`, {
      token: alice.accessToken,
      body: { channel: 'dm' },
    }),
    'share #1',
  );
  assert.equal(first.shareCount, 1);
  assert.equal(first.channel, 'dm');
  assert.ok(first.shareUrl.endsWith(`/p/${bobPostId}`), `unexpected shareUrl ${first.shareUrl}`);
  assert.ok(/^https?:\/\//.test(first.shareUrl), 'shareUrl must be absolute');

  const second = expectOk(
    await server.api('POST', `/api/v1/social/posts/${bobPostId}/share`, {
      token: carol.accessToken,
      body: { channel: 'link' },
    }),
    'share #2',
  );
  assert.equal(second.shareCount, 2, 'share_count must increment per share');

  // `channel` is validated by the schema: an unknown value is rejected.
  expectError(
    await server.api('POST', `/api/v1/social/posts/${bobPostId}/share`, {
      token: carol.accessToken,
      body: { channel: 'carrier-pigeon' },
    }),
    400,
    'VALIDATION_ERROR',
    'bad share channel',
  );

  // Omitting `channel` still counts (as `link`) — the client must never lose an action.
  const implicit = expectOk(
    await server.api('POST', `/api/v1/social/posts/${bobPostId}/share`, { token: alice.accessToken }),
    'share without channel',
  );
  assert.equal(implicit.channel, 'link');
  assert.equal(implicit.shareCount, 3);
});

// ---------------------------------------------------------------------------
// suggested users
// ---------------------------------------------------------------------------

test('GET /social/suggested-users excludes me and everyone I already follow', async () => {
  const before = expectOk(
    await server.api('GET', '/api/v1/social/suggested-users?limit=10', { token: alice.accessToken }),
    'suggested before follow',
  );
  const idsBefore: string[] = before.items.map((user: { id: string }) => user.id);
  assert.ok(!idsBefore.includes(alice.user.id), 'must never suggest myself');
  assert.ok(idsBefore.includes(bob.user.id), 'bob posted recently → must be suggested');

  expectOk(
    await server.api('POST', `/api/v1/users/${bob.user.id}/follow`, { token: alice.accessToken }),
    'follow bob',
  );

  const after = expectOk(
    await server.api('GET', '/api/v1/social/suggested-users?limit=10', { token: alice.accessToken }),
    'suggested after follow',
  );
  const idsAfter: string[] = after.items.map((user: { id: string }) => user.id);
  assert.ok(!idsAfter.includes(bob.user.id), 'a followed user must drop out of suggestions');
  assert.ok(!idsAfter.includes(alice.user.id), 'must never suggest myself');

  // A block also removes a candidate from the rail.
  expectOk(await server.api('POST', `/api/v1/blocks/${carol.user.id}`, { token: alice.accessToken }), 'block carol');
  const blocked = expectOk(
    await server.api('GET', '/api/v1/social/suggested-users?limit=10', { token: alice.accessToken }),
    'suggested after block',
  );
  const idsBlocked: string[] = blocked.items.map((user: { id: string }) => user.id);
  assert.ok(!idsBlocked.includes(carol.user.id), 'a blocked user must never be suggested');

  // Undo, so later tests can use the follow graph again.
  expectOk(await server.api('DELETE', `/api/v1/blocks/${carol.user.id}`, { token: alice.accessToken }), 'unblock carol');
});

test('suggested-users requires auth', async () => {
  expectError(await server.api('GET', '/api/v1/social/suggested-users'), 401, 'UNAUTHORIZED', 'suggested anonymous');
});

// ---------------------------------------------------------------------------
// activity
// ---------------------------------------------------------------------------

test('GET /social/activity only ever contains events addressed to me', async () => {
  // Alice posts; Bob reacts + comments on it; Carol follows Alice.
  const alicePost = expectOk(
    await server.api('POST', '/api/v1/posts', {
      token: alice.accessToken,
      body: { content: 'Bài của Alice để kiểm tra hoạt động' },
    }),
    'alice post',
  );
  expectOk(
    await server.api('POST', `/api/v1/social/posts/${alicePost.id}/reaction`, {
      token: bob.accessToken,
      body: { type: 'haha' },
    }),
    'bob reacts to alice',
  );
  expectOk(
    await server.api('POST', `/api/v1/posts/${alicePost.id}/comments`, {
      token: bob.accessToken,
      body: { content: 'Hay quá Alice ơi!' },
    }),
    'bob comments on alice',
  );
  expectOk(await server.api('POST', `/api/v1/users/${alice.user.id}/follow`, { token: carol.accessToken }), 'carol follows alice');

  const aliceActivity = expectOk(
    await server.api('GET', '/api/v1/social/activity?limit=30', { token: alice.accessToken }),
    'alice activity',
  );
  assert.ok(Array.isArray(aliceActivity.items));
  assert.ok(aliceActivity.items.length >= 3, `expected >=3 events, got ${aliceActivity.items.length}`);

  const kinds = new Set(aliceActivity.items.map((item: { kind: string }) => item.kind));
  assert.ok(kinds.has('reaction'), 'must include the reaction on my post');
  assert.ok(kinds.has('comment'), 'must include the comment on my post');
  assert.ok(kinds.has('follow'), 'must include the new follower');

  for (const item of aliceActivity.items as Array<Record<string, any>>) {
    assert.ok(item.id && item.kind && item.createdAt, 'every item needs id/kind/createdAt');
    assert.ok(item.actor, 'every item needs an actor');
    assert.notEqual(item.actor.id, alice.user.id, 'my own actions must never appear in my activity');
    if (item.kind === 'reaction' || item.kind === 'comment') {
      assert.equal(item.postId, alicePost.id, 'post-scoped events must point at MY post');
    }
  }

  // Bob's activity must be empty of Alice's events (he did the acting, not the receiving).
  const bobActivity = expectOk(
    await server.api('GET', '/api/v1/social/activity?limit=30', { token: bob.accessToken }),
    'bob activity',
  );
  for (const item of bobActivity.items as Array<Record<string, any>>) {
    assert.notEqual(item.actor?.id, bob.user.id, 'bob must never see his own actions');
    assert.notEqual(item.postId, alicePost.id, "bob must never see activity on alice's post");
  }
});

test('activity requires auth', async () => {
  expectError(await server.api('GET', '/api/v1/social/activity'), 401, 'UNAUTHORIZED', 'activity anonymous');
});

// ---------------------------------------------------------------------------
// people nearby + leaderboard
// ---------------------------------------------------------------------------

test('GET /social/people-nearby returns the online list and live rooms', async () => {
  const body = expectOk(await server.api('GET', '/api/v1/social/people-nearby'), 'people nearby');
  assert.ok(Array.isArray(body.online), 'online must be an array');
  assert.ok(Array.isArray(body.rooms), 'rooms must be an array');
  assert.equal(typeof body.onlineNow, 'number');
  assert.ok(body.onlineNow >= 0);
});

test('GET /social/leaderboard ranks the most-loved people', async () => {
  // Bob's post already collected reactions from the tests above.
  const body = expectOk(await server.api('GET', '/api/v1/social/leaderboard?period=week'), 'leaderboard');
  assert.equal(body.period, 'week');
  assert.ok(Array.isArray(body.items));
  assert.ok(body.items.length >= 1, 'bob must appear after receiving reactions');
  const first = body.items[0];
  assert.equal(first.rank, 1);
  assert.ok(first.user && typeof first.user.displayName === 'string');
  assert.ok(typeof first.score === 'number' && first.score > 0);
  assert.equal(typeof first.reactions, 'number');
  assert.equal(typeof first.giftsReceived, 'number');

  // Ranks are strictly increasing and unique per user.
  const ranks = body.items.map((entry: { rank: number }) => entry.rank);
  assert.deepEqual(ranks, ranks.map((_: number, index: number) => index + 1));
  const userIds = body.items.map((entry: { user: { id: string } }) => entry.user.id);
  assert.equal(new Set(userIds).size, userIds.length, 'a user may only appear once');
});

test('GET /social/trending-posts returns ranked public posts', async () => {
  const body = expectOk(await server.api('GET', '/api/v1/social/trending-posts?limit=5'), 'trending posts');
  assert.ok(Array.isArray(body.items));
  assert.ok(body.items.length >= 1);
  assert.ok(body.items[0].author, 'posts must carry their author');
  assert.equal(typeof body.items[0].likeCount, 'number');
});

// ---------------------------------------------------------------------------
// migration guarantees
// ---------------------------------------------------------------------------

test('post_reactions table + posts.share_count / reaction_counts exist', async () => {
  const { runtime } = server;
  const columns = (await runtime.db.all<{ name: string }>('PRAGMA table_info(posts)')).map((row) => row.name);
  assert.ok(columns.includes('share_count'), `posts.share_count missing (have ${columns.join(',')})`);
  assert.ok(columns.includes('reaction_counts'), `posts.reaction_counts missing (have ${columns.join(',')})`);

  const reactionColumns = (await runtime.db.all<{ name: string }>('PRAGMA table_info(post_reactions)')).map(
    (row) => row.name,
  );
  for (const column of ['post_id', 'user_id', 'type', 'created_at']) {
    assert.ok(reactionColumns.includes(column), `post_reactions.${column} missing`);
  }
});
