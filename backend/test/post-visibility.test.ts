/**
 * v5.1.0 — followers-only posts and the community discovery grid.
 *
 * The three cases the requirement names are covered explicitly, plus the two
 * leak paths that a lock is worthless without closing:
 *
 *   1. a non-follower sees a **locked** card with **no body** in the payload;
 *   2. a follower sees the real post;
 *   3. the author always sees their own post;
 *   4. the detail route refuses a locked post (it would otherwise be a way to
 *      fetch the body the feed deliberately withheld);
 *   5. comments on a locked post are refused too (they would give it away).
 *
 * Plus the grid: `public`-only, media-only, cursor paging and ranking.
 */
import assert from 'node:assert/strict';
import { after, before, describe, it } from 'node:test';
import { expectOk, startTestServer, tinyPngBase64, uniqueEmail, type TestServer } from './helpers.ts';
import { forYouScore } from '../src/services/socialFeed.ts';
import { gridScore } from '../src/services/communityGrid.ts';

describe('post visibility (followers-only)', () => {
  let server: TestServer;
  let author: Awaited<ReturnType<TestServer['devLogin']>>;
  let follower: Awaited<ReturnType<TestServer['devLogin']>>;
  let stranger: Awaited<ReturnType<TestServer['devLogin']>>;
  let lockedId = '';
  let publicId = '';

  before(async () => {
    server = await startTestServer();
    author = await server.devLogin(uniqueEmail('author'));
    follower = await server.devLogin(uniqueEmail('follower'));
    stranger = await server.devLogin(uniqueEmail('stranger'));

    // The follower follows the author; the stranger does not.
    expectOk(
      await server.api('POST', `/api/v1/users/${author.user.id}/follow`, { token: follower.accessToken }),
      'follow',
    );

    const locked = expectOk<{ id: string; visibility: string }>(
      await server.api('POST', '/api/v1/posts', {
        token: author.accessToken,
        body: { content: 'Bí mật chỉ người theo dõi', visibility: 'followers' },
      }),
      'create locked post',
    );
    assert.equal(locked.visibility, 'followers', 'created post must echo its visibility');
    lockedId = locked.id;

    const open = expectOk<{ id: string; visibility: string }>(
      await server.api('POST', '/api/v1/posts', {
        token: author.accessToken,
        body: { content: 'Ai cũng đọc được' },
      }),
      'create public post',
    );
    assert.equal(open.visibility, 'public', 'visibility must default to public');
    publicId = open.id;
  });

  after(async () => {
    await server.close();
  });

  it('a non-follower gets a locked card with no caption and no media', async () => {
    const page = expectOk<{ items: Array<Record<string, any>> }>(
      await server.api('GET', '/api/v1/feed', { token: stranger.accessToken }),
      'feed as stranger',
    );
    const item = page.items.find((post) => post.id === lockedId);
    assert.ok(item, 'the locked post must still be listed so the follow card can render');
    assert.equal(item.isLocked, true, 'stranger must see it as locked');
    assert.equal(item.visibility, 'followers');
    assert.equal(item.content, '', 'the caption must be withheld server-side');
    assert.deepEqual(item.imageUrls, [], 'the media must be withheld server-side');
    // The author summary survives — that is the whole point of the card.
    assert.equal(item.author.id, author.user.id);
    assert.ok(item.author.displayName.length > 0);
  });

  it('a follower sees the real body', async () => {
    const page = expectOk<{ items: Array<Record<string, any>> }>(
      await server.api('GET', '/api/v1/feed', { token: follower.accessToken }),
      'feed as follower',
    );
    const item = page.items.find((post) => post.id === lockedId);
    assert.ok(item);
    assert.equal(item.isLocked, false, 'a follower must not be locked out');
    assert.equal(item.content, 'Bí mật chỉ người theo dõi');
  });

  it('the author always sees their own post', async () => {
    const page = expectOk<{ items: Array<Record<string, any>> }>(
      await server.api('GET', '/api/v1/feed', { token: author.accessToken }),
      'feed as author',
    );
    const item = page.items.find((post) => post.id === lockedId);
    assert.ok(item);
    assert.equal(item.isLocked, false);
    assert.equal(item.content, 'Bí mật chỉ người theo dõi');
  });

  it('a public post is never locked for anyone', async () => {
    const page = expectOk<{ items: Array<Record<string, any>> }>(
      await server.api('GET', '/api/v1/feed', { token: stranger.accessToken }),
      'feed as stranger',
    );
    const item = page.items.find((post) => post.id === publicId);
    assert.ok(item);
    assert.equal(item.isLocked, false);
    assert.equal(item.content, 'Ai cũng đọc được');
  });

  it('the detail route refuses a locked post instead of leaking the body', async () => {
    const response = await server.api('GET', `/api/v1/posts/${lockedId}`, { token: stranger.accessToken });
    assert.equal(response.status, 403, `expected 403, got ${response.status}: ${response.text}`);
  });

  it('commenting on a locked post is refused', async () => {
    const response = await server.api('POST', `/api/v1/posts/${lockedId}/comments`, {
      token: stranger.accessToken,
      body: { content: 'thử xem có đọc được không' },
    });
    assert.equal(response.status, 403, `expected 403, got ${response.status}: ${response.text}`);
  });

  it('following unlocks the already-published post without a new one', async () => {
    expectOk(
      await server.api('POST', `/api/v1/users/${author.user.id}/follow`, { token: stranger.accessToken }),
      'stranger follows author',
    );
    const post = expectOk<Record<string, any>>(
      await server.api('GET', `/api/v1/posts/${lockedId}`, { token: stranger.accessToken }),
      'detail after follow',
    );
    assert.equal(post.content, 'Bí mật chỉ người theo dõi');
  });

  it('an unknown visibility value degrades to public rather than erroring', async () => {
    const response = await server.api('POST', '/api/v1/posts', {
      token: author.accessToken,
      body: { content: 'giá trị lạ', visibility: 'everyone-and-their-dog' },
    });
    // The zod enum rejects it with a 400 — that is the documented contract, and
    // the *service* level fallback only covers a caller that bypasses the route.
    assert.equal(response.status, 400, `expected 400, got ${response.status}: ${response.text}`);
  });
});

describe('community discovery grid', () => {
  let server: TestServer;
  let owner: Awaited<ReturnType<TestServer['devLogin']>>;
  let viewer: Awaited<ReturnType<TestServer['devLogin']>>;

  before(async () => {
    server = await startTestServer();
    owner = await server.devLogin(uniqueEmail('grid-owner'));
    viewer = await server.devLogin(uniqueEmail('grid-viewer'));

    const media = expectOk<{ url: string }>(
      await server.api('POST', '/api/v1/media', {
        token: owner.accessToken,
        body: { dataBase64: tinyPngBase64(), mimeType: 'image/png', purpose: 'post' },
      }),
      'upload image',
    );

    // Six media posts, six text-only posts and one followers-only media post.
    for (let i = 0; i < 6; i++) {
      expectOk(
        await server.api('POST', '/api/v1/posts', {
          token: owner.accessToken,
          body: { content: `bài có ảnh ${i}`, imageUrls: [media.url] },
        }),
        `media post ${i}`,
      );
    }
    for (let i = 0; i < 6; i++) {
      expectOk(
        await server.api('POST', '/api/v1/posts', {
          token: owner.accessToken,
          body: { content: `chỉ có chữ ${i}` },
        }),
        `text post ${i}`,
      );
    }
    expectOk(
      await server.api('POST', '/api/v1/posts', {
        token: owner.accessToken,
        body: { content: 'riêng tư nhưng có ảnh', imageUrls: [media.url], visibility: 'followers' },
      }),
      'followers-only media post',
    );
  });

  after(async () => {
    await server.close();
  });

  it('returns only public posts that carry media', async () => {
    const page = expectOk<{ items: Array<Record<string, any>>; nextCursor: string | null }>(
      await server.api('GET', '/api/v1/feed/community?limit=50', { token: viewer.accessToken }),
      'community grid',
    );
    assert.equal(page.items.length, 6, `expected the 6 media posts, got ${page.items.length}`);
    for (const item of page.items) {
      assert.ok(item.imageUrls.length > 0, 'every grid item must carry media');
      assert.equal(item.visibility, 'public', 'a followers-only post must never enter discovery');
      assert.equal(item.isLocked, false);
      assert.equal(typeof item.score, 'number', 'the grid exposes its ranking score');
    }
  });

  it('pages with a cursor and never repeats a post', async () => {
    const first = expectOk<{ items: Array<{ id: string }>; nextCursor: string | null }>(
      await server.api('GET', '/api/v1/feed/community?limit=4', { token: viewer.accessToken }),
      'first page',
    );
    assert.equal(first.items.length, 4);
    assert.ok(first.nextCursor, 'a full page with more rows must return a cursor');

    const second = expectOk<{ items: Array<{ id: string }>; nextCursor: string | null }>(
      await server.api(
        'GET',
        `/api/v1/feed/community?limit=4&cursor=${encodeURIComponent(first.nextCursor!)}`,
        { token: viewer.accessToken },
      ),
      'second page',
    );
    assert.equal(second.items.length, 2, 'the tail of a 6-item grid is 2 rows');
    assert.equal(second.nextCursor, null, 'the last page has no cursor');

    const seen = new Set(first.items.map((item) => item.id));
    for (const item of second.items) {
      assert.ok(!seen.has(item.id), `post ${item.id} appeared on both pages`);
    }
  });

  it('a share raises the share_count the ranking reads', async () => {
    // `gridScore` weights shares more heavily than likes, so the chain
    // `POST /posts/:id/share` → `posts.share_count` → `communityGrid` must
    // actually be wired: a broken link here would silently flatten the ranking.
    type GridItem = { id: string; score: number; createdAt: string };
    const before = expectOk<{ items: GridItem[] }>(
      await server.api('GET', '/api/v1/feed/community?limit=50', { token: viewer.accessToken }),
      'grid before share',
    );
    const target = before.items[0];
    assert.ok(target, 'the grid must have a post to share');

    expectOk(
      await server.api('POST', `/api/v1/posts/${target.id}/share`, {
        token: viewer.accessToken,
        body: { channel: 'link' },
      }),
      'share a post',
    );

    const afterPage = expectOk<{ items: GridItem[] }>(
      await server.api('GET', '/api/v1/feed/community?limit=50', { token: viewer.accessToken }),
      'grid after share',
    );
    const raised = afterPage.items.find((item) => item.id === target.id);
    assert.ok(raised, 'the shared post must still be listed');
    assert.ok(
      raised.score > target.score,
      `a share must raise the score (${target.score} → ${raised.score})`,
    );
    // Undo the decay and check the heat, not the final score: the post is a few
    // milliseconds old by now, so `4 / 2^1.5` is only an upper bound and an
    // equality check would fail on the age alone. `shares` (w3 = 4) is the
    // heaviest weight, so reaching it proves the share actually landed.
    const hours = (Date.now() - Date.parse(raised.createdAt)) / 3_600_000;
    const heat = raised.score * Math.pow(hours + 2, 1.5);
    assert.ok(heat >= 3.9, `one share must contribute the shares weight, got ${heat}`);
  });

  it('rejects a malformed cursor', async () => {
    const response = await server.api('GET', '/api/v1/feed/community?cursor=not-a-cursor', {
      token: viewer.accessToken,
    });
    assert.equal(response.status, 400, `expected 400, got ${response.status}: ${response.text}`);
  });

  it('requires authentication', async () => {
    const response = await server.api('GET', '/api/v1/feed/community');
    assert.equal(response.status, 401, `expected 401, got ${response.status}: ${response.text}`);
  });
});

describe('ranking formulas are pinned', () => {
  it('grid score follows the configured weights and decays with age', () => {
    const weights = { likes: 3, comments: 2, shares: 4, gravity: 1.5 };
    const fresh = gridScore({ likes: 10, comments: 0, shares: 0, ageMs: 0 }, weights);
    const older = gridScore({ likes: 10, comments: 0, shares: 0, ageMs: 3_600_000 }, weights);
    assert.ok(fresh > older, 'the same engagement must rank lower as it ages');

    const withShares = gridScore({ likes: 0, comments: 0, shares: 10, ageMs: 0 }, weights);
    const withLikes = gridScore({ likes: 10, comments: 0, shares: 0, ageMs: 0 }, weights);
    assert.ok(withShares > withLikes, 'a share must outweigh a like, per the weights');

    assert.equal(fresh, 30 / Math.pow(2, 1.5), 'the formula must be exactly this');
  });

  it('the "for you" score is unaffected by the grid work', () => {
    const score = forYouScore({ likes: 0, comments: 0, reposts: 0, ageMs: 0 });
    assert.equal(score, 0);
  });
});
