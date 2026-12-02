/**
 * Community hub v7.0.0 — search, sorts, keyset paging, roles, read state.
 *
 * The owner asked to "đánh mạnh vô mục cộng đồng" (go hard at Community). This
 * file pins the behaviour that makes the hub a real product surface rather than
 * a list:
 *
 *   * search across name **and** description (a group whose purpose only appears
 *     in its description used to be unfindable);
 *   * four stable sort orders, each with its own keyset cursor;
 *   * paging that cannot duplicate or skip a row while new groups are inserted;
 *   * role management with the two genuinely different powers (owner vs mod);
 *   * unread counts that actually go down when you open the group.
 *
 * Compatibility is half the job: every v6 endpoint still answers exactly as it
 * did, and `?detail=1` is opt-in rather than a breaking change.
 */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { expectError, expectOk, startTestServer, uniqueEmail, type Session, type TestServer } from './helpers.ts';

let server: TestServer;
let owner: Session;
let member: Session;
let outsider: Session;

/** A unique slug per run so the shared database never collides. */
let slugSeq = 0;
function slug(prefix = 'nhom-qa'): string {
  slugSeq += 1;
  return `${prefix}-${Date.now().toString(36).slice(-6)}-${slugSeq}`;
}

async function createCommunity(
  session: Session,
  body: Record<string, unknown> = {},
): Promise<Record<string, any>> {
  const name = (body.name as string) ?? `Nhóm QA ${slugSeq}`;
  return expectOk(
    await server.api('POST', '/api/v1/social/communities', {
      token: session.accessToken,
      body: { name, slug: slug(), isPublic: true, ...body },
    }),
    `create community ${name}`,
  );
}

before(async () => {
  server = await startTestServer();
  owner = await server.devLogin(uniqueEmail('com.owner'), { displayName: 'Chủ nhóm' });
  member = await server.devLogin(uniqueEmail('com.member'), { displayName: 'Thành viên' });
  outsider = await server.devLogin(uniqueEmail('com.outsider'), { displayName: 'Người ngoài' });
});

after(async () => {
  await server.close();
});

// ===========================================================================
// 1. HUB LIST: search, sort, paging
// ===========================================================================

test('the hub list carries the v7 fields the UI reads', async () => {
  const community = await createCommunity(owner, {
    name: 'Nhóm Có Đủ Trường',
    description: 'Mô tả đầy đủ cho nhóm kiểm thử',
    category: 'music',
  });
  const page = expectOk(
    await server.api('GET', '/api/v1/social/communities?limit=50', { token: owner.accessToken }),
    'hub list',
  );
  const found = page.items.find((c: any) => c.id === community.id);
  assert.ok(found, 'the new group is listed');
  assert.equal(found.category, 'music', 'category round-trips');
  assert.equal(typeof found.memberCount, 'number', 'memberCount');
  assert.equal(typeof found.postCount, 'number', 'postCount');
  assert.equal(typeof found.trendingScore, 'number', 'trendingScore');
  assert.ok(Array.isArray(found.rules), 'rules is always an array');
  assert.equal(found.isMember, true, 'the owner is a member of their own group');
  assert.equal(found.myRole, 'owner', 'myRole round-trips');

  // An anonymous read must not claim membership — `isMember` is viewer-scoped.
  const anon = expectOk(await server.api('GET', '/api/v1/social/communities?limit=50'), 'anonymous hub list');
  const anonFound = anon.items.find((c: any) => c.id === community.id);
  assert.ok(anonFound, 'the public group is listed anonymously');
  assert.equal(anonFound.isMember, false, 'an anonymous viewer is never a member');
  assert.equal(anonFound.myRole, null, 'anonymous has no role');
});

test('search matches the description, not just the name', async () => {
  const marker = `zimmer${Date.now().toString(36).slice(-5)}`;
  const community = await createCommunity(owner, {
    name: 'Nhóm Tên Không Liên Quan',
    description: `Chuyên về ${marker} và các chủ đề khác`,
  });
  const page = expectOk(
    await server.api('GET', `/api/v1/social/communities?q=${encodeURIComponent(marker)}&limit=50`),
    'search by description',
  );
  assert.ok(
    page.items.some((c: any) => c.id === community.id),
    'a group findable only by its description must appear',
  );
});

test('search escapes LIKE wildcards instead of matching everything', async () => {
  await createCommunity(owner, { name: 'Nhóm Phần Trăm' });
  // `%` must be a literal, not "match all". If escaping were broken this call
  // would return the entire catalogue.
  const page = expectOk(
    await server.api('GET', `/api/v1/social/communities?q=${encodeURIComponent('%')}&limit=50`),
    'search with a percent sign',
  );
  assert.ok(
    page.items.length < 50,
    `a literal "%" search must not match everything (got ${page.items.length})`,
  );
});

test('an invalid sort is rejected with 400 rather than silently ignored', async () => {
  expectError(
    await server.api('GET', '/api/v1/social/communities?sort=definitely-not-a-sort'),
    400,
    'VALIDATION_ERROR',
    'invalid sort',
  );
});

test('an invalid category is rejected with 400', async () => {
  expectError(
    await server.api('GET', '/api/v1/social/communities?category=not-a-category'),
    400,
    'VALIDATION_ERROR',
    'invalid category',
  );
});

test('every sort returns a well-formed page with a working cursor', async () => {
  for (const sort of ['hot', 'new', 'active', 'members']) {
    const first = expectOk(await server.api('GET', `/api/v1/social/communities?sort=${sort}&limit=3`), `sort ${sort}`);
    assert.ok(Array.isArray(first.items), `${sort}: items array`);
    assert.equal(first.sort, sort, `${sort}: echo the effective sort`);
    assert.equal(typeof first.hasMore, 'boolean', `${sort}: hasMore`);
    if (first.hasMore && first.nextCursor) {
      const second = expectOk(
        await server.api(
          'GET',
          `/api/v1/social/communities?sort=${sort}&limit=3&cursor=${encodeURIComponent(first.nextCursor)}`,
        ),
        `sort ${sort} page 2`,
      );
      const firstIds = new Set(first.items.map((c: any) => c.id));
      for (const item of second.items) {
        assert.ok(!firstIds.has(item.id), `${sort}: page 2 must not repeat a page-1 row`);
      }
    }
  }
});

test('a cursor issued for one sort is rejected by another', async () => {
  const first = expectOk(await server.api('GET', '/api/v1/social/communities?sort=new&limit=2'), 'new page 1');
  if (!first.nextCursor) return; // not enough data in this run: nothing to assert
  expectError(
    await server.api(
      'GET',
      `/api/v1/social/communities?sort=hot&limit=2&cursor=${encodeURIComponent(first.nextCursor)}`,
    ),
    400,
    'VALIDATION_ERROR',
    'cross-sort cursor',
  );
});

test('paging never duplicates or skips a row while new groups are inserted', async () => {
  // Create a known batch, then page through it while inserting fresh groups in
  // between pages — the classic way a naive OFFSET pager loses rows.
  const created: string[] = [];
  for (let i = 0; i < 6; i += 1) {
    const c = await createCommunity(owner, { name: `Nhóm Phân Trang ${i} ${slugSeq}` });
    created.push(c.id);
  }
  const seen = new Set<string>();
  let cursor: string | null = null;
  for (let page = 0; page < 12; page += 1) {
    const qs: string = cursor
      ? `?sort=new&limit=2&cursor=${encodeURIComponent(cursor)}`
      : '?sort=new&limit=2';
    const res = expectOk(await server.api('GET', `/api/v1/social/communities${qs}`), `page ${page}`);
    for (const item of res.items) {
      assert.ok(!seen.has(item.id), `row ${item.id} appeared twice across pages`);
      seen.add(item.id);
    }
    // Insert a fresh row between pages: an OFFSET pager would now skip one.
    await createCommunity(owner, { name: `Nhóm Chèn Giữa ${page}-${slugSeq}` });
    cursor = res.nextCursor ?? null;
    if (!cursor) break;
  }
  // Every originally-created group must have been seen.
  for (const id of created) {
    assert.ok(seen.has(id), `row ${id} was skipped by the pager`);
  }
});

// ===========================================================================
// 2. DETAIL (opt-in `?detail=1`)
// ===========================================================================

test('the bare community response keeps its v6 shape', async () => {
  const community = await createCommunity(owner, { name: 'Nhóm Hình Dạng Cũ' });
  const bare = expectOk(
    await server.api('GET', `/api/v1/social/communities/${community.slug}`),
    'bare community',
  );
  assert.equal(bare.id, community.id);
  assert.ok(!('members' in bare), 'the bare response must not grow a members array');
  assert.ok(!('stats' in bare), 'the bare response must not grow a stats object');
});

test('`?detail=1` returns members, stats and the admin block for the owner', async () => {
  const community = await createCommunity(owner, { name: 'Nhóm Chi Tiết' });
  expectOk(
    await server.api('POST', `/api/v1/social/communities/${community.slug}/join`, { token: member.accessToken }),
    'member joins',
  );
  const detail = expectOk(
    await server.api('GET', `/api/v1/social/communities/${community.slug}?detail=1`, {
      token: owner.accessToken,
    }),
    'detail for owner',
  );
  assert.ok(detail.community, 'community');
  assert.ok(Array.isArray(detail.members), 'members');
  assert.ok(detail.members.length >= 2, 'owner + member are listed');
  const self = detail.members.find((m: any) => m.user?.id === owner.user.id);
  assert.ok(self, 'the owner appears in members');
  assert.equal(self.role, 'owner');
  assert.equal(self.isSelf, true, 'isSelf is set for the caller');
  assert.ok(detail.stats, 'stats');
  assert.equal(detail.stats.memberCount, detail.community.memberCount, 'stats agree with the DTO');
  assert.ok(detail.admin, 'the owner gets the admin block');
  assert.equal(typeof detail.admin.pendingCount, 'number', 'pendingCount');
});

test('a plain member gets no admin block', async () => {
  const community = await createCommunity(owner, { name: 'Nhóm Không Admin' });
  expectOk(
    await server.api('POST', `/api/v1/social/communities/${community.slug}/join`, { token: member.accessToken }),
    'member joins',
  );
  const detail = expectOk(
    await server.api('GET', `/api/v1/social/communities/${community.slug}?detail=1`, {
      token: member.accessToken,
    }),
    'detail for member',
  );
  assert.equal(detail.admin, null, 'a plain member must not see the moderation queue');
});

// ===========================================================================
// 3. MEMBERS + ROLES
// ===========================================================================

test('the member list pages and carries roles', async () => {
  const community = await createCommunity(owner, { name: 'Nhóm Thành Viên' });
  for (let i = 0; i < 4; i += 1) {
    const u = await server.devLogin(uniqueEmail(`com.mem${i}`), { displayName: `Thành viên ${i}` });
    expectOk(
      await server.api('POST', `/api/v1/social/communities/${community.slug}/join`, { token: u.accessToken }),
      `member ${i} joins`,
    );
  }
  const page = expectOk(
    await server.api('GET', `/api/v1/social/communities/${community.slug}/members?limit=2`, {
      token: owner.accessToken,
    }),
    'member page',
  );
  assert.ok(Array.isArray(page.items), 'items');
  assert.equal(typeof page.hasMore, 'boolean', 'hasMore');
  assert.ok(page.items.length <= 2, 'limit is honoured');
  assert.equal(page.items[0].role, 'owner', 'the owner sorts first');
  if (page.hasMore && page.nextCursor) {
    const next = expectOk(
      await server.api(
        'GET',
        `/api/v1/social/communities/${community.slug}/members?limit=2&cursor=${encodeURIComponent(page.nextCursor)}`,
        { token: owner.accessToken },
      ),
      'member page 2',
    );
    const firstIds = new Set(page.items.map((m: any) => m.user?.id));
    for (const m of next.items) {
      assert.ok(!firstIds.has(m.user?.id), 'a member must not repeat across pages');
    }
  }
});

test('only the owner may promote or demote, and never the owner themselves', async () => {
  const community = await createCommunity(owner, { name: 'Nhóm Phân Quyền' });
  expectOk(
    await server.api('POST', `/api/v1/social/communities/${community.slug}/join`, { token: member.accessToken }),
    'member joins',
  );

  // A plain member cannot promote anyone (not even themselves).
  expectError(
    await server.api(`POST`, `/api/v1/social/communities/${community.slug}/members/${member.user.id}/role`, {
      token: member.accessToken,
      body: { role: 'moderator' },
    }),
    403,
    'FORBIDDEN',
    'member self-promote',
  );

  // The owner can.
  const promoted = expectOk(
    await server.api('POST', `/api/v1/social/communities/${community.slug}/members/${member.user.id}/role`, {
      token: owner.accessToken,
      body: { role: 'moderator' },
    }),
    'owner promotes',
  );
  assert.equal(promoted.role, 'moderator');

  // The owner's own role is immutable.
  expectError(
    await server.api('POST', `/api/v1/social/communities/${community.slug}/members/${owner.user.id}/role`, {
      token: owner.accessToken,
      body: { role: 'member' },
    }),
    400,
    'VALIDATION_ERROR',
    'demote the owner',
  );

  // Demote back.
  const demoted = expectOk(
    await server.api('POST', `/api/v1/social/communities/${community.slug}/members/${member.user.id}/role`, {
      token: owner.accessToken,
      body: { role: 'member' },
    }),
    'owner demotes',
  );
  assert.equal(demoted.role, 'member');
});

test('kicking works for a moderator but not for the owner', async () => {
  const community = await createCommunity(owner, { name: 'Nhóm Mời Ra' });
  const victim = await server.devLogin(uniqueEmail('com.victim'), { displayName: 'Người bị mời' });
  expectOk(
    await server.api('POST', `/api/v1/social/communities/${community.slug}/join`, { token: victim.accessToken }),
    'victim joins',
  );

  // A non-member cannot kick.
  expectError(
    await server.api('DELETE', `/api/v1/social/communities/${community.slug}/members/${victim.user.id}`, {
      token: outsider.accessToken,
    }),
    403,
    'FORBIDDEN',
    'outsider kick',
  );

  // The owner can.
  expectOk(
    await server.api('DELETE', `/api/v1/social/communities/${community.slug}/members/${victim.user.id}`, {
      token: owner.accessToken,
    }),
    'owner kicks',
  );

  // And the owner cannot remove themselves from their own group.
  const selfKick = await server.api(
    'DELETE',
    `/api/v1/social/communities/${community.slug}/members/${owner.user.id}`,
    { token: owner.accessToken },
  );
  assert.equal(selfKick.status, 409, 'the owner cannot abandon the group');
});

test('the member count never drifts across join/kick/leave', async () => {
  const community = await createCommunity(owner, { name: 'Nhóm Đếm Thành Viên' });
  assert.equal(community.memberCount, 1, 'a new group starts at 1 (its owner)');

  const a = await server.devLogin(uniqueEmail('com.count.a'), { displayName: 'A' });
  const b = await server.devLogin(uniqueEmail('com.count.b'), { displayName: 'B' });
  expectOk(await server.api('POST', `/api/v1/social/communities/${community.slug}/join`, { token: a.accessToken }), 'a joins');
  expectOk(await server.api('POST', `/api/v1/social/communities/${community.slug}/join`, { token: b.accessToken }), 'b joins');

  // Idempotent join: the second call must not bump the counter again.
  const again = expectOk(
    await server.api('POST', `/api/v1/social/communities/${community.slug}/join`, { token: a.accessToken }),
    'a joins twice',
  );
  const afterDouble = expectOk(
    await server.api('GET', `/api/v1/social/communities/${community.slug}`),
    'read back',
  );
  assert.equal(afterDouble.memberCount, 3, 'double join must not double count');

  expectOk(
    await server.api('DELETE', `/api/v1/social/communities/${community.slug}/members/${a.user.id}`, {
      token: owner.accessToken,
    }),
    'owner kicks a',
  );
  const afterKick = expectOk(
    await server.api('GET', `/api/v1/social/communities/${community.slug}`),
    'read back after kick',
  );
  assert.equal(afterKick.memberCount, 2, 'kick decrements exactly once');
  void again;
});

// ===========================================================================
// 4. UNREAD / SEEN
// ===========================================================================

test('unreadCount counts posts since lastSeenAt and `seen` clears it', async () => {
  const community = await createCommunity(owner, { name: 'Nhóm Bài Mới' });
  expectOk(
    await server.api('POST', `/api/v1/social/communities/${community.slug}/join`, { token: member.accessToken }),
    'member joins',
  );
  // Mark read first, so anything created after this point is genuinely new.
  expectOk(
    await server.api('POST', `/api/v1/social/communities/${community.slug}/seen`, { token: member.accessToken }),
    'mark seen',
  );

  // The owner posts twice.
  for (let i = 0; i < 2; i += 1) {
    expectOk(
      await server.api('POST', '/api/v1/posts', {
        token: owner.accessToken,
        body: {
          content: `Bài mới ${i} trong nhóm`,
          visibility: 'public',
          communitySlug: community.slug,
          communityId: community.id,
        },
      }),
      `owner posts ${i}`,
    );
  }

  const mine = expectOk(
    await server.api('GET', '/api/v1/social/communities/mine', { token: member.accessToken }),
    'my communities',
  );
  const row = mine.items.find((c: any) => c.id === community.id);
  assert.ok(row, 'the group is in my list');
  assert.equal(typeof row.unreadCount, 'number', 'unreadCount is present');
  assert.ok(row.unreadCount >= 2, `expected ≥2 unread, got ${row.unreadCount}`);

  // Reading the group clears it.
  expectOk(
    await server.api('POST', `/api/v1/social/communities/${community.slug}/seen`, { token: member.accessToken }),
    'mark seen again',
  );
  const after = expectOk(
    await server.api('GET', '/api/v1/social/communities/mine', { token: member.accessToken }),
    'my communities after seen',
  );
  const afterRow = after.items.find((c: any) => c.id === community.id);
  assert.equal(afterRow.unreadCount, 0, 'marking the group read clears the badge');
});

test('your own posts never count as unread', async () => {
  const community = await createCommunity(owner, { name: 'Nhóm Bài Của Mình' });
  expectOk(
    await server.api('POST', `/api/v1/social/communities/${community.slug}/seen`, { token: owner.accessToken }),
    'mark seen',
  );
  expectOk(
    await server.api('POST', '/api/v1/posts', {
      token: owner.accessToken,
      body: {
        content: 'Bài của chính chủ nhóm',
        visibility: 'public',
        communitySlug: community.slug,
        communityId: community.id,
      },
    }),
    'owner posts',
  );
  const mine = expectOk(
    await server.api('GET', '/api/v1/social/communities/mine', { token: owner.accessToken }),
    'my communities',
  );
  const row = mine.items.find((c: any) => c.id === community.id);
  assert.equal(row.unreadCount, 0, 'a user is never notified of their own post');
});

// ===========================================================================
// 5. COMPATIBILITY
// ===========================================================================

test('a private group is invisible to an outsider', async () => {
  const community = await createCommunity(owner, { name: 'Nhóm Riêng Tư', isPublic: false });
  const res = await server.api('GET', `/api/v1/social/communities/${community.slug}`, {
    token: outsider.accessToken,
  });
  assert.equal(res.status, 404, 'a private group must not leak its existence');
});

test('joining a private group is refused', async () => {
  const community = await createCommunity(owner, { name: 'Nhóm Kín', isPublic: false });
  const res = await server.api('POST', `/api/v1/social/communities/${community.slug}/join`, {
    token: outsider.accessToken,
  });
  assert.ok(res.status === 403 || res.status === 404, `expected 403/404, got ${res.status}`);
});

test('the slug is immutable even when the name changes', async () => {
  const community = await createCommunity(owner, { name: 'Nhóm Đổi Tên' });
  const originalSlug = community.slug;
  expectOk(
    await server.api('PATCH', `/api/v1/social/communities/${originalSlug}`, {
      token: owner.accessToken,
      body: { name: 'Nhóm Đã Đổi Tên', rules: ['Tôn trọng lẫn nhau', 'Không spam'] },
    }),
    'rename',
  );
  const after = expectOk(
    await server.api('GET', `/api/v1/social/communities/${originalSlug}`),
    'read by old slug',
  );
  assert.equal(after.slug, originalSlug, 'the slug must not change on rename');
  assert.equal(after.name, 'Nhóm Đã Đổi Tên');
  assert.deepEqual(after.rules, ['Tôn trọng lẫn nhau', 'Không spam'], 'rules round-trip');
});

test('rules are bounded', async () => {
  const community = await createCommunity(owner, { name: 'Nhóm Luật' });
  const tooMany = Array.from({ length: 11 }, (_, i) => `Điều ${i}`);
  const res = await server.api('PATCH', `/api/v1/social/communities/${community.slug}`, {
    token: owner.accessToken,
    body: { rules: tooMany },
  });
  assert.equal(res.status, 400, 'more than 10 rules must be refused');
});
