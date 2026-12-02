/**
 * v3.9.0 — "Cộng đồng" upgrade: polls, reposts/quotes, communities, trending
 * topics, @tag pages and the time-decayed "for you" ranking.
 *
 * Every block below is additive, so a big part of this file is *compatibility*:
 * the legacy `POST /posts` / `GET /feed` / `GET /posts/:id` paths must behave
 * exactly as before when the new fields are absent.
 */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { expectError, expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;
let alice: Session;
let bob: Session;
let carol: Session;

async function newPost(token: string, body: Record<string, unknown>): Promise<any> {
  return expectOk(await server.api('POST', '/api/v1/posts', { token, body }), `post ${JSON.stringify(body).slice(0, 60)}`);
}

before(async () => {
  server = await startTestServer();
  alice = await server.devLogin(uniqueEmail('v390.alice'), { displayName: 'Alice Poll' });
  bob = await server.devLogin(uniqueEmail('v390.bob'), { displayName: 'Bob Repost' });
  carol = await server.devLogin(uniqueEmail('v390.carol'), { displayName: 'Carol Community' });
});

after(async () => {
  await server.close();
});

// ===========================================================================
// 1. POLLS
// ===========================================================================

test('POST /posts with a poll returns the poll and the vote tallies', async () => {
  const post = await newPost(alice.accessToken, {
    content: 'Mọi người thích nghe gì tối nay?',
    poll: { question: 'Thể loại nào tối nay?', options: ['Nhạc trữ tình', 'EDM', 'Acoustic'] },
  });

  assert.ok(post.id, 'post id');
  assert.ok(post.poll, 'the response must carry the poll it just created');
  assert.equal(post.poll.question, 'Thể loại nào tối nay?');
  assert.equal(post.poll.totalVotes, 0);
  assert.equal(post.poll.options.length, 3);
  assert.deepEqual(
    post.poll.options.map((option: any) => option.text),
    ['Nhạc trữ tình', 'EDM', 'Acoustic'],
  );
  for (const option of post.poll.options) {
    assert.equal(option.votes, 0);
    assert.equal(option.percent, 0);
    assert.ok(option.id, 'each option gets a stable id');
  }
  assert.equal(post.poll.myOptionId, null, 'the creator has not voted yet');
  assert.equal(post.poll.closed, false);
  assert.equal(typeof post.poll.endsAt, 'string');

  // The same payload comes back from the detail endpoint.
  const detail = expectOk(await server.api('GET', `/api/v1/posts/${post.id}`, { token: bob.accessToken }), 'post detail');
  assert.equal(detail.poll.question, 'Thể loại nào tối nay?');
  assert.equal(detail.poll.options.length, 3);
});

test('poll votes are unique per user, changeable, and percentages add up', async () => {
  const post = await newPost(alice.accessToken, {
    poll: { question: 'Chọn một', options: ['A', 'B', 'C'] },
  });
  const [optA, optB] = post.poll.options;

  const first = expectOk(
    await server.api('POST', `/api/v1/social/posts/${post.id}/poll/vote`, {
      token: bob.accessToken,
      body: { optionId: optA.id },
    }),
    'bob votes A',
  );
  assert.equal(first.totalVotes, 1);
  assert.equal(first.myOptionId, optA.id);
  assert.equal(first.options.find((o: any) => o.id === optA.id).votes, 1);
  assert.equal(first.options.find((o: any) => o.id === optA.id).percent, 100);

  // Same answer again → idempotent, total unchanged.
  const replay = expectOk(
    await server.api('POST', `/api/v1/social/posts/${post.id}/poll/vote`, {
      token: bob.accessToken,
      body: { optionId: optA.id },
    }),
    'bob votes A again',
  );
  assert.equal(replay.totalVotes, 1, 'the same answer must not double-count');

  // Changing the answer moves the vote instead of adding one.
  const changed = expectOk(
    await server.api('POST', `/api/v1/social/posts/${post.id}/poll/vote`, {
      token: bob.accessToken,
      body: { optionId: optB.id },
    }),
    'bob changes to B',
  );
  assert.equal(changed.totalVotes, 1, 'changing an answer keeps the total');
  assert.equal(changed.myOptionId, optB.id);
  assert.equal(changed.options.find((o: any) => o.id === optA.id).votes, 0);
  assert.equal(changed.options.find((o: any) => o.id === optB.id).votes, 1);

  // Carol votes A → 1/1 split, 50 % each.
  const carolVote = expectOk(
    await server.api('POST', `/api/v1/social/posts/${post.id}/poll/vote`, {
      token: carol.accessToken,
      body: { optionId: optA.id },
    }),
    'carol votes A',
  );
  assert.equal(carolVote.totalVotes, 2);
  const byId = new Map(carolVote.options.map((option: any) => [option.id, option]));
  assert.equal((byId.get(optA.id) as any).votes, 1);
  assert.equal((byId.get(optA.id) as any).percent, 50);
  assert.equal((byId.get(optB.id) as any).votes, 1);
  assert.equal((byId.get(optB.id) as any).percent, 50);
  assert.equal((byId.get(post.poll.options[2].id) as any).votes, 0);

  // Each viewer sees their own choice on the read path.
  const bobView = expectOk(await server.api('GET', `/api/v1/posts/${post.id}`, { token: bob.accessToken }), 'bob view');
  assert.equal(bobView.poll.myOptionId, optB.id);
  const carolView = expectOk(
    await server.api('GET', `/api/v1/posts/${post.id}`, { token: carol.accessToken }),
    'carol view',
  );
  assert.equal(carolView.poll.myOptionId, optA.id);
});

test('poll validation rejects malformed polls without creating a post', async () => {
  const before = expectOk(await server.api('GET', `/api/v1/users/${alice.user.id}/posts`, { token: alice.accessToken }), 'before');
  const beforeCount = before.items.length;

  expectError(
    await server.api('POST', '/api/v1/posts', {
      token: alice.accessToken,
      body: { content: 'Thiếu lựa chọn', poll: { question: 'Hỏi', options: ['chỉ một'] } },
    }),
    400,
    'VALIDATION_ERROR',
    'poll with a single option',
  );
  expectError(
    await server.api('POST', '/api/v1/posts', {
      token: alice.accessToken,
      body: { content: 'Quá nhiều', poll: { question: 'Hỏi', options: ['a', 'b', 'c', 'd', 'e'] } },
    }),
    400,
    'VALIDATION_ERROR',
    'poll with five options',
  );

  const after = expectOk(await server.api('GET', `/api/v1/users/${alice.user.id}/posts`, { token: alice.accessToken }), 'after');
  assert.equal(after.items.length, beforeCount, 'a rejected poll must not leave a post behind');

  // Voting on a post without a poll is a 404.
  const plain = await newPost(alice.accessToken, { content: 'Không có bình chọn' });
  expectError(
    await server.api('POST', `/api/v1/social/posts/${plain.id}/poll/vote`, {
      token: bob.accessToken,
      body: { optionId: 'whatever' },
    }),
    404,
    'NOT_FOUND',
    'vote on a post without a poll',
  );
});

test('a closed poll rejects new votes but still reports its results', async () => {
  const post = await newPost(alice.accessToken, {
    poll: { question: 'Đã hết hạn', options: ['X', 'Y'], durationHours: 1 },
  });
  // Fast-forward: end the poll directly in the DB (no waiting in a unit test).
  await server.runtime.db.run('UPDATE post_polls SET ends_at = ? WHERE post_id = ?', [Date.now() - 1000, post.id]);

  const detail = expectOk(await server.api('GET', `/api/v1/posts/${post.id}`, { token: bob.accessToken }), 'closed poll');
  assert.equal(detail.poll.closed, true);

  const res = await server.api('POST', `/api/v1/social/posts/${post.id}/poll/vote`, {
    token: bob.accessToken,
    body: { optionId: post.poll.options[0].id },
  });
  expectError(res, 400, 'VALIDATION_ERROR', 'vote on a closed poll');
  assert.match(res.body.error.message, /kết thúc/i);
});

// ===========================================================================
// 2. REPOSTS / QUOTES
// ===========================================================================

test('a plain repost is idempotent and notifies the original author', async () => {
  const original = await newPost(alice.accessToken, { content: 'Bài gốc để đăng lại' });

  const first = expectOk(
    await server.api('POST', `/api/v1/social/posts/${original.id}/repost`, { token: bob.accessToken, body: {} }),
    'repost #1',
  );
  assert.equal(first.created, true);
  assert.equal(first.repostCount, 1);
  assert.notEqual(first.post.id, original.id, 'a repost is its own post row');
  assert.equal(first.post.author.id, bob.user.id);
  assert.ok(first.post.repostOf, 'the repost carries the original');
  assert.equal(first.post.repostOf.id, original.id);
  assert.equal(first.post.quoteText, null);

  const second = expectOk(
    await server.api('POST', `/api/v1/social/posts/${original.id}/repost`, { token: bob.accessToken, body: {} }),
    'repost #2',
  );
  assert.equal(second.created, false, 'a double-tap must not duplicate the repost');
  assert.equal(second.post.id, first.post.id);
  assert.equal(second.repostCount, 1);

  // Alice gets a `repost` notification with the actor attached.
  const notifications = expectOk(
    await server.api('GET', '/api/v1/notifications?limit=50', { token: alice.accessToken }),
    'alice notifications',
  );
  const repostNotification = notifications.items.find(
    (item: any) => item.type === 'repost' && item.actor?.id === bob.user.id,
  );
  assert.ok(repostNotification, 'the original author must be notified once about the repost');
  assert.equal(repostNotification.data.originalPostId, original.id);
  assert.ok(String(repostNotification.title).includes('đăng lại'));
});

test('a quote-post carries the commentary and appears in the repost list', async () => {
  const original = await newPost(alice.accessToken, { content: 'Câu nói hay để trích dẫn' });
  const quote = expectOk(
    await server.api('POST', `/api/v1/social/posts/${original.id}/repost`, {
      token: carol.accessToken,
      body: { quote: 'Đồng ý hoàn toàn với #tríchdẫn này' },
    }),
    'quote post',
  );
  assert.equal(quote.created, true);
  assert.equal(quote.post.quoteText, 'Đồng ý hoàn toàn với #tríchdẫn này');
  assert.equal(quote.post.repostOf.id, original.id);
  assert.equal(quote.post.repostCount, 1);

  // A second quote is allowed (different commentary, same original).
  const second = expectOk(
    await server.api('POST', `/api/v1/social/posts/${original.id}/repost`, {
      token: carol.accessToken,
      body: { quote: 'Một lần nữa' },
    }),
    'second quote',
  );
  assert.equal(second.created, true);
  assert.equal(second.repostCount, 2);

  const list = expectOk(
    await server.api('GET', `/api/v1/social/posts/${original.id}/reposts`, { token: bob.accessToken }),
    'repost list',
  );
  assert.equal(list.originalId, original.id);
  assert.equal(list.items.length, 2);
  for (const item of list.items) {
    assert.ok(item.author, 'each repost row carries its author');
  }
  assert.ok(list.items.every((item: any) => item.repostOf === undefined || item.repostOf.id === original.id));
});

test('you cannot repost your own post, and self-reposts create no notification', async () => {
  const own = await newPost(carol.accessToken, { content: 'Bài của chính tôi' });
  expectError(
    await server.api('POST', `/api/v1/social/posts/${own.id}/repost`, { token: carol.accessToken, body: {} }),
    400,
    'VALIDATION_ERROR',
    'repost own post',
  );

  const notifications = expectOk(
    await server.api('GET', '/api/v1/notifications?limit=50', { token: carol.accessToken }),
    'carol notifications',
  );
  assert.ok(
    !notifications.items.some((item: any) => item.type === 'repost' && item.data?.originalPostId === own.id),
    'no self-repost notification',
  );
});

// ===========================================================================
// 3. COMMUNITIES
// ===========================================================================

test('community lifecycle: create → join → post → feed → leave', async () => {
  const created = expectOk(
    await server.api('POST', '/api/v1/social/communities', {
      token: alice.accessToken,
      body: { name: 'Nhạc Trữ Tình Việt', description: 'Nơi chia sẻ nhạc trữ tình', slug: 'nhac-tru-tinh-viet' },
    }),
    'create community',
  );
  assert.equal(created.slug, 'nhac-tru-tinh-viet');
  assert.equal(created.name, 'Nhạc Trữ Tình Việt');
  assert.equal(created.memberCount, 1, 'the creator is the first member');
  assert.equal(created.isMember, true);
  assert.equal(created.myRole, 'owner');
  assert.equal(created.owner.id, alice.user.id);
  assert.equal(created.isPublic, true);
  assert.equal(created.postCount, 0);

  // Public listing finds it.
  const list = expectOk(await server.api('GET', '/api/v1/social/communities'), 'community list');
  assert.ok(list.items.some((item: any) => item.slug === 'nhac-tru-tinh-viet'));

  // Bob joins (idempotent).
  const joined = expectOk(
    await server.api('POST', '/api/v1/social/communities/nhac-tru-tinh-viet/join', { token: bob.accessToken }),
    'bob joins',
  );
  assert.equal(joined.joined, true);
  assert.equal(joined.community.memberCount, 2);
  assert.equal(joined.community.myRole, 'member');

  const joinedAgain = expectOk(
    await server.api('POST', '/api/v1/social/communities/nhac-tru-tinh-viet/join', { token: bob.accessToken }),
    'bob joins again',
  );
  assert.equal(joinedAgain.joined, false);
  assert.equal(joinedAgain.community.memberCount, 2, 'joining twice must not inflate the counter');

  // A member can post into the group; a non-member cannot.
  const inGroup = await newPost(bob.accessToken, {
    content: 'Bài đầu tiên trong nhóm #nhactrutinh',
    communityId: created.id,
  });
  assert.equal(inGroup.content, 'Bài đầu tiên trong nhóm #nhactrutinh');

  expectError(
    await server.api('POST', '/api/v1/posts', {
      token: carol.accessToken,
      body: { content: 'Tôi chưa tham gia nhóm', communityId: created.id },
    }),
    403,
    'FORBIDDEN',
    'non-member posts into a group',
  );

  const feed = expectOk(
    await server.api('GET', '/api/v1/social/communities/nhac-tru-tinh-viet/posts', { token: carol.accessToken }),
    'community feed',
  );
  assert.equal(feed.community.slug, 'nhac-tru-tinh-viet');
  assert.equal(feed.community.postCount, 1);
  assert.equal(feed.items.length, 1);
  assert.equal(feed.items[0].id, inGroup.id);
  assert.equal(feed.items[0].author.id, bob.user.id);

  // Bob leaves; the counter goes back down and the owner cannot leave.
  const left = expectOk(
    await server.api('DELETE', '/api/v1/social/communities/nhac-tru-tinh-viet/join', { token: bob.accessToken }),
    'bob leaves',
  );
  assert.equal(left.left, true);
  assert.equal(left.community.memberCount, 1);
  assert.equal(left.community.isMember, false);

  const ownerLeave = await server.api('DELETE', '/api/v1/social/communities/nhac-tru-tinh-viet/join', {
    token: alice.accessToken,
  });
  expectError(ownerLeave, 409, 'CONFLICT', 'the owner cannot leave');

  // Members-only listing.
  const mine = expectOk(await server.api('GET', '/api/v1/social/communities/mine', { token: alice.accessToken }), 'my groups');
  assert.ok(mine.items.some((item: any) => item.slug === 'nhac-tru-tinh-viet'));
  const bobMine = expectOk(await server.api('GET', '/api/v1/social/communities/mine', { token: bob.accessToken }), 'bob groups');
  assert.ok(!bobMine.items.some((item: any) => item.slug === 'nhac-tru-tinh-viet'));
});

test('community slugs are unique and validated', async () => {
  const first = expectOk(
    await server.api('POST', '/api/v1/social/communities', {
      token: alice.accessToken,
      body: { name: 'Trùng Tên', slug: 'trung-ten' },
    }),
    'first community',
  );
  assert.equal(first.slug, 'trung-ten');

  // Same slug requested again → the server derives a unique one, never a 500.
  const second = expectOk(
    await server.api('POST', '/api/v1/social/communities', {
      token: carol.accessToken,
      body: { name: 'Trùng Tên', slug: 'trung-ten' },
    }),
    'duplicate slug',
  );
  assert.notEqual(second.slug, first.slug, 'slugs must stay unique');
  assert.ok(second.slug.startsWith('trung-ten'));

  expectError(
    await server.api('POST', '/api/v1/social/communities', { token: alice.accessToken, body: { name: 'x' } }),
    400,
    'VALIDATION_ERROR',
    'too-short name',
  );
});

test('only the owner (or a moderator) may edit a community', async () => {
  const community = expectOk(
    await server.api('POST', '/api/v1/social/communities', {
      token: alice.accessToken,
      body: { name: 'Nhóm sửa được', slug: 'nhom-sua-duoc' },
    }),
    'community',
  );

  const updated = expectOk(
    await server.api('PATCH', `/api/v1/social/communities/${community.slug}`, {
      token: alice.accessToken,
      body: { description: 'Mô tả mới', name: 'Nhóm sửa được luôn' },
    }),
    'owner edits',
  );
  assert.equal(updated.description, 'Mô tả mới');
  assert.equal(updated.name, 'Nhóm sửa được luôn');
  assert.equal(updated.slug, community.slug, 'the slug is immutable so old links keep working');

  expectOk(await server.api('POST', `/api/v1/social/communities/${community.slug}/join`, { token: bob.accessToken }), 'bob joins');
  expectError(
    await server.api('PATCH', `/api/v1/social/communities/${community.slug}`, {
      token: bob.accessToken,
      body: { description: 'Bob sửa trộm' },
    }),
    403,
    'FORBIDDEN',
    'a plain member cannot edit',
  );
});

// ===========================================================================
// 4. TRENDING TOPICS + @TAG PAGES
// ===========================================================================

test('GET /social/trending-topics ranks tags and admits the region fallback', async () => {
  // A fresh tag used twice in the test window.
  await newPost(bob.accessToken, { content: 'Nghe #TrendingHomNay đi' });
  await newPost(carol.accessToken, { content: 'Cũng #TrendingHomNay luôn' });

  const global = expectOk(await server.api('GET', '/api/v1/social/trending-topics?window=7d&limit=10'), 'trending topics');
  assert.equal(global.region, 'global');
  assert.equal(global.regionApplied, false);
  assert.equal(global.fallbackReason, null);
  assert.ok(Array.isArray(global.items));
  const tag = global.items.find((item: any) => item.tag === 'trendinghomnay');
  assert.ok(tag, 'the new tag must be in the trending list');
  assert.equal(tag.postCount, 2);
  assert.ok(['up', 'down', 'flat'].includes(tag.direction));
  assert.ok(tag.samplePost, 'each topic carries a representative post');

  // A regional request is echoed back but honestly reported as global.
  const regional = expectOk(
    await server.api('GET', '/api/v1/social/trending-topics?region=vn'),
    'regional trending',
  );
  assert.equal(regional.region, 'vn', 'the requested region is echoed');
  assert.equal(regional.regionApplied, false);
  assert.equal(regional.fallbackReason, 'no_geo_data');
  assert.equal(regional.items.length, global.items.length, 'the fallback returns the global ranking');

  // Unknown regions degrade to global instead of failing.
  const bogus = expectOk(await server.api('GET', '/api/v1/social/trending-topics?region=atlantis'), 'bogus region');
  assert.equal(bogus.region, 'global');
});

test('GET /social/tags/:userId/posts returns posts that mention the user', async () => {
  const handle = bob.user.username;
  const mentioned = await newPost(alice.accessToken, { content: `Chào @${handle} hôm nay thế nào?` });
  await newPost(carol.accessToken, { content: `Cảm ơn @${handle} nhé` });
  // Boundary decoy: a LONGER handle that starts with the same string must not
  // match (`@bob` must never match `@bobby`). This mirrors MENTION_REGEX.
  const decoy = await newPost(carol.accessToken, { content: `Gọi @${handle}xyz xem sao` });

  const tagged = expectOk(
    await server.api('GET', `/api/v1/social/tags/${bob.user.id}/posts`, { token: alice.accessToken }),
    'tagged posts',
  );
  assert.equal(tagged.user.username, bob.user.username);
  const ids = tagged.items.map((item: any) => item.id);
  assert.ok(ids.includes(mentioned.id), 'the exact @mention is listed');
  assert.ok(!ids.includes(decoy.id), 'a longer lookalike handle must not match');
  for (const id of ids) {
    assert.ok(tagged.items.find((item: any) => item.id === id).content.includes(`@${handle}`));
  }
});

// ===========================================================================
// 5. "FOR YOU" RANKING
// ===========================================================================

test('GET /feed?tab=for-you returns the ranked payload and keeps the legacy feed intact', async () => {
  // The diversity rule is a STRICT guarantee once at least
  // `DIVERSITY_HEAD / MAX_PER_AUTHOR_IN_HEAD` (= 5) authors have content, which
  // is exactly the condition a real feed must meet. Give every extra writer two
  // posts so the head of ten can actually be filled under the cap (this is the
  // scenario the rule exists for), and let Alice/Bob/Carol above contribute the
  // rest — including more than two posts by the same author, which must be
  // demoted rather than repeated.
  const extras = await Promise.all([
    server.devLogin(uniqueEmail('v390.extra1')),
    server.devLogin(uniqueEmail('v390.extra2')),
    server.devLogin(uniqueEmail('v390.extra3')),
  ]);
  for (const extra of extras) {
    await newPost(extra.accessToken, { content: 'Bài viết cho feed xếp hạng' });
    await newPost(extra.accessToken, { content: 'Bài viết thứ hai cho feed xếp hạng' });
  }

  const legacy = expectOk(await server.api('GET', '/api/v1/feed?limit=5', { token: alice.accessToken }), 'legacy feed');
  assert.ok(Array.isArray(legacy.items));
  assert.ok(legacy.items.length > 0);

  const ranked = expectOk(
    await server.api('GET', '/api/v1/feed?tab=for-you&limit=10', { token: alice.accessToken }),
    'for-you feed',
  );
  assert.ok(Array.isArray(ranked.items));
  assert.ok(ranked.items.length > 0, 'the ranked feed must not be empty when posts exist');
  assert.equal(typeof ranked.scored, 'number');
  assert.ok(ranked.scored >= ranked.items.length);
  assert.ok('nextCursor' in ranked);

  // No more than 2 posts by one author inside the first 10 slots.
  const head = ranked.items.slice(0, 10).map((item: any) => item.author?.id);
  const counts = new Map<string, number>();
  for (const authorId of head) {
    if (!authorId) continue;
    counts.set(authorId, (counts.get(authorId) ?? 0) + 1);
  }
  for (const [authorId, n] of counts) {
    assert.ok(n <= 2, `author ${authorId} appears ${n} times in the top 10 (max 2)`);
  }

  // The alias under /social returns the same shape.
  const alias = expectOk(
    await server.api('GET', '/api/v1/social/feed?limit=5', { token: alice.accessToken }),
    'social feed alias',
  );
  assert.ok(Array.isArray(alias.items));
});

test('the ranking formula decays with age and rewards engagement', async () => {
  const { forYouScore, applyAuthorDiversity, RANK_WEIGHTS, DIVERSITY_HEAD, MAX_PER_AUTHOR_IN_HEAD } = await import(
    '../src/services/socialFeed.ts'
  );

  const fresh = forYouScore({ likes: 10, comments: 2, reposts: 1, ageMs: 0 });
  const old = forYouScore({ likes: 10, comments: 2, reposts: 1, ageMs: 24 * 3_600_000 });
  assert.ok(fresh > old, 'an older post with the same heat must rank lower');

  const cold = forYouScore({ likes: 0, comments: 0, reposts: 0, ageMs: 0 });
  assert.equal(cold, 0, 'no engagement → no score');

  const hot = forYouScore({ likes: RANK_WEIGHTS.like, comments: RANK_WEIGHTS.comment, reposts: RANK_WEIGHTS.repost, ageMs: 0 });
  assert.ok(hot > 0);

  // Diversity with enough distinct authors: 3 posts by 'a' → only two in the
  // head; the third is demoted (appended), never dropped.
  const mk = (id: string, authorId: string, score: number): any => ({
    dto: { id, author: { id: authorId } },
    score,
    createdAtMs: 0,
  });
  const diverse = applyAuthorDiversity([
    mk('p1', 'a', 5),
    mk('p2', 'a', 4),
    mk('p3', 'a', 3),
    mk('p4', 'b', 2),
    mk('p5', 'c', 1),
    mk('p6', 'd', 1),
    mk('p7', 'e', 1),
  ]);
  assert.deepEqual(
    diverse.slice(0, DIVERSITY_HEAD).map((entry: any) => entry.dto.id),
    ['p1', 'p2', 'p4', 'p5', 'p6', 'p7', 'p3'],
    'the third post by the same author is demoted, not dropped',
  );
  assert.equal(diverse.length, 7, 'nothing disappears');

  // Best-effort short feed: with only one author the head is still filled
  // (an empty first screen would be worse than a repeated author).
  const single = applyAuthorDiversity([mk('q1', 'solo', 9), mk('q2', 'solo', 8), mk('q3', 'solo', 7)]);
  assert.deepEqual(
    single.map((entry: any) => entry.dto.id),
    ['q1', 'q2', 'q3'],
  );
  assert.equal(MAX_PER_AUTHOR_IN_HEAD, 2);
});
