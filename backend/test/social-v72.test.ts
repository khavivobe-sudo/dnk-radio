/**
 * DNK Radio v7.2 — Backend Social integration test suite.
 *
 * Covers items 1–12:
 *  1. Unified likes & reactions (atomic tx, no wiping legacy likes, concurrency-safe)
 *  2. Decree 147 OTP gate on social UGC (createPost, createComment, createStory, community post)
 *  3. Upload-only media validation (posts + stories + R2 + traversal rejection)
 *  4. Image moderation + moderation_logs (purpose='story'/'comment', 422 + file deletion on block)
 *  5. Explore & Following grid filtering + time-decayed ranking
 *  6. Edit post (PATCH /api/v1/posts/:id, author-only, hashtags/mentions re-parse, editedAt)
 *  7. Story viewers (GET /api/v1/stories/:id/viewers, author-only) + DELETE /stories/:id
 *  8. Real share-to-DM with sharedPost preview (REST + dm:new socket) + consistent share_count
 *  9. Zod .nullish() audit across social/reports/posts/stories/users/account routes
 * 10. Follow notifications (notification:new type=follow + follow:new socket)
 * 11. Account data export + deletion (GET /me/export, POST/DELETE /me/delete)
 * 12. Admin isolation on mobile social routes (author-only deletes/edits)
 */
import { describe, test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { io as ioClient, type Socket } from 'socket.io-client';
import {
  expectError,
  expectOk,
  startTestServer,
  tinyPngBase64,
  uniqueEmail,
  verifyTestPhone,
  type Session,
  type TestServer,
} from './helpers.ts';
import { assertOwnMediaUrl } from '../src/services/media.ts';

let server: TestServer;
let alice: Session;
let bob: Session;
let carol: Session;
let admin: Session;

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

async function connectSocket(baseUrl: string, token: string): Promise<{ socket: Socket; ready: Promise<any> }> {
  const socket = ioClient(baseUrl, {
    path: '/rt',
    auth: { token },
    transports: ['websocket'],
    reconnection: false,
    forceNew: true,
  });
  const ready = waitEvent(socket, 'session:ready', () => true, 5000);
  await new Promise<void>((resolve, reject) => {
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
  return { socket, ready };
}

async function uploadImage(
  srv: TestServer,
  token: string,
  purpose = 'post',
  headers?: Record<string, string>,
): Promise<string> {
  const res = await srv.api<{ url: string }>('POST', '/api/v1/media', {
    token,
    headers,
    body: { dataBase64: tinyPngBase64(), mimeType: 'image/png', purpose },
  });
  return expectOk(res, `upload ${purpose}`).url;
}

describe('v7.2 social core (items 1, 3–12)', () => {
  before(async () => {
    server = await startTestServer();
    alice = await server.devLogin(uniqueEmail('v72.alice'), { displayName: 'Alice v72' });
    bob = await server.devLogin(uniqueEmail('v72.bob'), { displayName: 'Bob v72' });
    carol = await server.devLogin(uniqueEmail('v72.carol'), { displayName: 'Carol v72' });
    admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
  });

  after(async () => {
    await server.close();
  });

  // ===========================================================================
  // 1. Unify Likes & Reactions
  // ===========================================================================

test('1. legacy like and emoji reaction unify cleanly without wiping each other', async () => {
  const post = expectOk<any>(
    await server.api('POST', '/api/v1/posts', {
      token: alice.accessToken,
      body: { content: 'Bài test hợp nhất like + reaction' },
    }),
    'create post',
  );

  // User A calls legacy POST /posts/:id/like
  const likeA = expectOk<any>(
    await server.api('POST', `/api/v1/posts/${post.id}/like`, { token: alice.accessToken }),
    'alice legacy like',
  );
  assert.equal(likeA.liked, true);
  assert.equal(likeA.likeCount, 1);

  // User B calls POST /social/posts/:id/react { reaction: 'love' }
  const reactB = expectOk<any>(
    await server.api('POST', `/api/v1/social/posts/${post.id}/react`, {
      token: bob.accessToken,
      body: { reaction: 'love' },
    }),
    'bob react love',
  );
  assert.equal(reactB.likeCount, 2, 'both legacy like and reaction must be counted');
  assert.equal(reactB.total, 2);
  assert.equal(reactB.counts.like, 1, 'legacy like must not be wiped');
  assert.equal(reactB.counts.love, 1);

  // User C calls canonical POST /social/posts/:id/reaction { type: 'haha' }
  const reactC = expectOk<any>(
    await server.api('POST', `/api/v1/social/posts/${post.id}/reaction`, {
      token: carol.accessToken,
      body: { type: 'haha' },
    }),
    'carol reaction haha',
  );
  assert.equal(reactC.likeCount, 3);
  assert.equal(reactC.counts.like, 1);
  assert.equal(reactC.counts.love, 1);
  assert.equal(reactC.counts.haha, 1);

  // Verify post_likes and post_reactions stay strictly in sync
  const likeRows = await server.runtime.db.all<{ user_id: string }>(
    'SELECT user_id FROM post_likes WHERE post_id = ?',
    [post.id],
  );
  assert.equal(likeRows.length, 3);

  // Concurrent likes/reactions never race or lose counts
  const extraUsers = await Promise.all([
    server.devLogin(uniqueEmail('v72.c1')),
    server.devLogin(uniqueEmail('v72.c2')),
    server.devLogin(uniqueEmail('v72.c3')),
  ]);
  await Promise.all([
    server.api('POST', `/api/v1/posts/${post.id}/like`, { token: extraUsers[0].accessToken }),
    server.api('POST', `/api/v1/social/posts/${post.id}/reaction`, {
      token: extraUsers[1].accessToken,
      body: { type: 'wow' },
    }),
    server.api('POST', `/api/v1/social/posts/${post.id}/reaction`, {
      token: extraUsers[2].accessToken,
      body: { type: 'love' },
    }),
  ]);

  const detail = expectOk<any>(
    await server.api('GET', `/api/v1/posts/${post.id}`, { token: alice.accessToken }),
    'detail after concurrent',
  );
  assert.equal(detail.likeCount, 6);
  assert.equal(detail.likedByMe, true);

  // Legacy unlike removes only Alice's reaction
  const unliked = expectOk<any>(
    await server.api('DELETE', `/api/v1/posts/${post.id}/like`, { token: alice.accessToken }),
    'alice unlike',
  );
  assert.equal(unliked.liked, false);
  assert.equal(unliked.likeCount, 5);
});

// ===========================================================================
// 3. Upload-only Media Validation
// ===========================================================================

test('3. upload-only media validation rejects external URLs and path traversal, accepts own uploads & R2', async () => {
  expectError(
    await server.api('POST', '/api/v1/stories', {
      token: alice.accessToken,
      body: { mediaUrl: 'https://evil.example.com/tracker.jpg', caption: 'external' },
    }),
    400,
    'VALIDATION_ERROR',
    'story external url',
  );
  expectError(
    await server.api('POST', '/api/v1/posts', {
      token: alice.accessToken,
      body: { content: 'External image', imageUrls: ['https://evil.example.com/a.jpg'] },
    }),
    400,
    'VALIDATION_ERROR',
    'post external url',
  );
  expectError(
    await server.api('POST', '/api/v1/stories', {
      token: alice.accessToken,
      body: { mediaUrl: '/uploads/../../etc/passwd', caption: 'traversal' },
    }),
    400,
    'VALIDATION_ERROR',
    'story path traversal',
  );

  const ownUrl = await uploadImage(server, alice.accessToken, 'post');
  const postOk = expectOk<any>(
    await server.api('POST', '/api/v1/posts', {
      token: alice.accessToken,
      body: { content: 'Ảnh nội bộ hợp lệ', imageUrls: [ownUrl] },
    }),
    'post own upload url',
  );
  assert.deepEqual(postOk.imageUrls, [ownUrl]);

  // Direct unit checks for relative /uploads/, publicBaseUrl, and r2PublicBaseUrl
  const cfg = { publicBaseUrl: 'https://api.dnkradio.vn', r2PublicBaseUrl: 'https://cdn.dnkradio.vn' };
  assert.equal(assertOwnMediaUrl('/uploads/2026/12/a.png', cfg), '/uploads/2026/12/a.png');
  assert.equal(
    assertOwnMediaUrl('https://api.dnkradio.vn/uploads/2026/12/a.png', cfg),
    'https://api.dnkradio.vn/uploads/2026/12/a.png',
  );
  assert.equal(
    assertOwnMediaUrl('https://cdn.dnkradio.vn/media/a.webp', cfg),
    'https://cdn.dnkradio.vn/media/a.webp',
  );
  assert.throws(() => assertOwnMediaUrl('https://cdn.dnkradio.vn.evil.com/media/a.webp', cfg));
  assert.throws(() => assertOwnMediaUrl('https://api.dnkradio.vn/not-uploads/a.png', cfg));
});

// ===========================================================================
// 4. Image Moderation + moderation_logs
// ===========================================================================

test('4. media upload accepts story/comment purposes, logs moderation_logs, deletes & 422s on block', async () => {
  const storyUrl = await uploadImage(server, alice.accessToken, 'story');
  assert.ok(storyUrl.includes('/uploads/'));
  const commentUrl = await uploadImage(server, alice.accessToken, 'comment');
  assert.ok(commentUrl.includes('/uploads/'));

  const allowLogs = await server.runtime.db.all<any>(
    `SELECT * FROM moderation_logs WHERE author_id = ? AND content_type IN ('image_story', 'image_comment')`,
    [alice.user.id],
  );
  assert.ok(allowLogs.some((r) => r.content_type === 'image_story' && r.verdict === 'allow'));
  assert.ok(allowLogs.some((r) => r.content_type === 'image_comment' && r.verdict === 'allow'));

  // Rejected image via test-only moderation hook → 422, logged as block, file removed from disk
  const blockedRes = await server.api('POST', '/api/v1/media', {
    token: bob.accessToken,
    headers: { 'x-test-moderation-verdict': 'block' },
    body: { dataBase64: tinyPngBase64(), mimeType: 'image/png', purpose: 'story' },
  });
  assert.equal(blockedRes.status, 422, `expected 422, got ${blockedRes.status}: ${blockedRes.text}`);
  assert.ok(blockedRes.body.error?.message?.includes('Nghị định 147'));

  const blockLog = await server.runtime.db.one<any>(
    `SELECT * FROM moderation_logs WHERE author_id = ? AND verdict = 'block' ORDER BY created_at DESC LIMIT 1`,
    [bob.user.id],
  );
  assert.ok(blockLog, 'blocked image must write a moderation_logs row');
  assert.equal(blockLog.content_type, 'image_story');
  assert.equal(blockLog.decree147_clause, 'Decree147-Art8-ImageSafety');

  // Verify the blocked file was actually deleted from disk
  const fileCheck = await server.fetchRaw(blockLog.content_id);
  assert.equal(fileCheck.status, 404, 'rejected image file must be deleted from disk');
});

// ===========================================================================
// 5. Explore & Following Grid Filtering + Time-Decayed Ranking
// ===========================================================================

test('5. explore filters visibility/media/blocks/private-communities/pending-mod and ranks with time decay', async () => {
  const explorer = await server.devLogin(uniqueEmail('v72.explorer'), { displayName: 'Explorer' });
  const blockedAuthor = await server.devLogin(uniqueEmail('v72.blocked'), { displayName: 'Blocked Author' });
  const blockerAuthor = await server.devLogin(uniqueEmail('v72.blocker'), { displayName: 'Blocker Author' });
  const goodAuthor = await server.devLogin(uniqueEmail('v72.good'), { displayName: 'Good Author' });

  const img = await uploadImage(server, goodAuthor.accessToken, 'post');

  // Text-only post (must be excluded from explore)
  const textOnly = expectOk<any>(
    await server.api('POST', '/api/v1/posts', {
      token: goodAuthor.accessToken,
      body: { content: 'Chỉ có chữ không ảnh' },
    }),
    'text only',
  );

  // Followers-only media post (must be excluded from explore)
  const followersOnly = expectOk<any>(
    await server.api('POST', '/api/v1/posts', {
      token: goodAuthor.accessToken,
      body: { content: 'Chỉ người theo dõi', imageUrls: [img], visibility: 'followers' },
    }),
    'followers only',
  );

  // Blocked both directions
  expectOk(await server.api('POST', `/api/v1/blocks/${blockedAuthor.user.id}`, { token: explorer.accessToken }), 'block A');
  expectOk(await server.api('POST', `/api/v1/blocks/${explorer.user.id}`, { token: blockerAuthor.accessToken }), 'block B');
  const blockedPost1 = expectOk<any>(
    await server.api('POST', '/api/v1/posts', {
      token: blockedAuthor.accessToken,
      body: { content: 'Từ người tôi chặn', imageUrls: [img] },
    }),
    'blocked post 1',
  );
  const blockedPost2 = expectOk<any>(
    await server.api('POST', '/api/v1/posts', {
      token: blockerAuthor.accessToken,
      body: { content: 'Từ người chặn tôi', imageUrls: [img] },
    }),
    'blocked post 2',
  );

  // Private community post (must be excluded from explore)
  const privateGroup = expectOk<any>(
    await server.api('POST', '/api/v1/social/communities', {
      token: goodAuthor.accessToken,
      body: { name: 'Nhóm Kín Explore', slug: `kin-exp-${Date.now().toString(36)}`, isPublic: false },
    }),
    'private group',
  );
  const privateGroupPost = expectOk<any>(
    await server.api('POST', '/api/v1/posts', {
      token: goodAuthor.accessToken,
      body: { content: 'Bài trong nhóm kín', imageUrls: [img], communityId: privateGroup.id },
    }),
    'private group post',
  );

  // Pending moderation post (must be excluded from explore)
  const publicGroup = expectOk<any>(
    await server.api('POST', '/api/v1/social/communities', {
      token: goodAuthor.accessToken,
      body: { name: 'Nhóm Công Khai Mod', slug: `pub-mod-${Date.now().toString(36)}`, isPublic: true },
    }),
    'public group',
  );
  const pendingPost = expectOk<any>(
    await server.api('POST', '/api/v1/posts', {
      token: goodAuthor.accessToken,
      body: { content: 'Bài chờ duyệt', imageUrls: [img], communityId: publicGroup.id },
    }),
    'pending mod post',
  );
  await server.runtime.db.run(
    `INSERT INTO community_moderation_queue (id, community_id, post_id, author_id, status, reason, keywords, created_at)
     VALUES (?, ?, ?, ?, 'pending', 'flagged', '[]', ?)`,
    ['cmq-test-1', publicGroup.id, pendingPost.id, goodAuthor.user.id, Date.now()],
  );

  // Two eligible public media posts with identical engagement, one 48h old and one fresh
  const oldPost = expectOk<any>(
    await server.api('POST', '/api/v1/posts', {
      token: goodAuthor.accessToken,
      body: { content: 'Bài cũ có ảnh', imageUrls: [img] },
    }),
    'old post',
  );
  const freshPost = expectOk<any>(
    await server.api('POST', '/api/v1/posts', {
      token: goodAuthor.accessToken,
      body: { content: 'Bài mới có ảnh', imageUrls: [img] },
    }),
    'fresh post',
  );
  expectOk(await server.api('POST', `/api/v1/posts/${oldPost.id}/like`, { token: alice.accessToken }), 'like old');
  expectOk(await server.api('POST', `/api/v1/posts/${freshPost.id}/like`, { token: alice.accessToken }), 'like fresh');
  await server.runtime.db.run('UPDATE posts SET created_at = ? WHERE id = ?', [
    Date.now() - 48 * 3_600_000,
    oldPost.id,
  ]);

  const exploreRes = expectOk<{ items: any[]; nextCursor: string | null }>(
    await server.api('GET', '/api/v1/explore?limit=50', { token: explorer.accessToken }),
    'explore',
  );
  const ids = exploreRes.items.map((p) => p.id);
  assert.ok(!ids.includes(textOnly.id), 'text-only post excluded');
  assert.ok(!ids.includes(followersOnly.id), 'followers-only post excluded');
  assert.ok(!ids.includes(blockedPost1.id), 'blocked author excluded');
  assert.ok(!ids.includes(blockedPost2.id), 'blocker author excluded');
  assert.ok(!ids.includes(privateGroupPost.id), 'private community post excluded');
  assert.ok(!ids.includes(pendingPost.id), 'pending moderation post excluded');

  const idxFresh = ids.indexOf(freshPost.id);
  const idxOld = ids.indexOf(oldPost.id);
  assert.ok(idxFresh >= 0 && idxOld >= 0, 'both eligible posts present');
  assert.ok(idxFresh < idxOld, 'fresh post must outrank 48h older post with same likes (time decay)');

  // Following grid never returns locked shells
  const followingFeed = expectOk<{ items: any[] }>(
    await server.api('GET', '/api/v1/feed?filter=following&limit=50', { token: explorer.accessToken }),
    'following feed',
  );
  assert.ok(followingFeed.items.every((p) => p.isLocked === false), 'following feed must not contain locked shells');

  const followingGrid = expectOk<{ items: any[] }>(
    await server.api('GET', '/api/v1/feed/community?filter=following&limit=50', { token: explorer.accessToken }),
    'following grid',
  );
  assert.ok(followingGrid.items.every((p) => p.isLocked === false), 'following grid must not contain locked shells');
});

// ===========================================================================
// 6. Edit Post (PATCH /api/v1/posts/:id)
// ===========================================================================

test('6. PATCH /posts/:id is author-only, updates content + editedAt, re-parses hashtags & mentions', async () => {
  const post = expectOk<any>(
    await server.api('POST', '/api/v1/posts', {
      token: alice.accessToken,
      body: { content: 'Bài gốc #TagCuBanDau' },
    }),
    'create post to edit',
  );
  assert.equal(post.editedAt, null);

  // Non-author (bob) and admin (non-author) both rejected with 403
  expectError(
    await server.api('PATCH', `/api/v1/posts/${post.id}`, {
      token: bob.accessToken,
      body: { text: 'Bob sửa trộm' },
    }),
    403,
    'FORBIDDEN',
    'bob cannot edit alice post',
  );
  expectError(
    await server.api('PATCH', `/api/v1/posts/${post.id}`, {
      token: admin.accessToken,
      body: { text: 'Admin không sửa trực tiếp trên mobile API' },
    }),
    403,
    'FORBIDDEN',
    'admin cannot edit alice post on mobile route',
  );

  // Author edits with { text } — replaces hashtag and adds new @mention
  const carolMe = expectOk<any>(await server.api('GET', '/api/v1/users/me', { token: carol.accessToken }), 'carol me');
  const edited = expectOk<any>(
    await server.api('PATCH', `/api/v1/posts/${post.id}`, {
      token: alice.accessToken,
      body: { text: `Bài đã sửa #TagMoiCapNhat chào @${carolMe.username}` },
    }),
    'alice edits post',
  );
  assert.equal(edited.content, `Bài đã sửa #TagMoiCapNhat chào @${carolMe.username}`);
  assert.ok(typeof edited.editedAt === 'string' && edited.editedAt.endsWith('Z'), 'editedAt ISO timestamp set');
  assert.ok(edited.mentions.some((m: any) => m.id === carol.user.id), 'new mention resolved');

  // Old hashtag removed, new hashtag indexed
  const oldTag = expectOk<any>(
    await server.api('GET', '/api/v1/hashtags/tagcubandau/posts', { token: alice.accessToken }),
    'old hashtag',
  );
  assert.ok(!oldTag.items.some((p: any) => p.id === post.id), 'old hashtag must be cleared');
  const newTag = expectOk<any>(
    await server.api('GET', '/api/v1/hashtags/tagmoicapnhat/posts', { token: alice.accessToken }),
    'new hashtag',
  );
  assert.ok(newTag.items.some((p: any) => p.id === post.id), 'new hashtag must be indexed');

  // Carol received mention notification
  const carolNotifs = expectOk<any>(
    await server.api('GET', '/api/v1/notifications?limit=50', { token: carol.accessToken }),
    'carol notifications',
  );
  assert.ok(
    carolNotifs.items.some((n: any) => n.type === 'mention' && n.data?.postId === post.id),
    'newly mentioned user notified',
  );

  // `{ content }` alias also works
  const editedAlias = expectOk<any>(
    await server.api('PATCH', `/api/v1/posts/${post.id}`, {
      token: alice.accessToken,
      body: { content: 'Sửa lần hai với content alias' },
    }),
    'edit with content alias',
  );
  assert.equal(editedAlias.content, 'Sửa lần hai với content alias');
});

// ===========================================================================
// 7. Story Viewers (GET /api/v1/stories/:id/viewers) + DELETE /stories/:id
// ===========================================================================

test('7. GET /stories/:id/viewers is author-only (and superadmin), DELETE /stories/:id works for author', async () => {
  expectOk(await server.api('POST', `/api/v1/users/${alice.user.id}/follow`, { token: bob.accessToken }), 'bob follows alice');
  expectOk(await server.api('POST', `/api/v1/users/${alice.user.id}/follow`, { token: carol.accessToken }), 'carol follows alice');

  const mediaUrl = await uploadImage(server, alice.accessToken, 'story');
  const created = expectOk<any>(
    await server.api('POST', '/api/v1/stories', {
      token: alice.accessToken,
      body: { mediaUrl, caption: 'Story kiểm tra người xem' },
    }),
    'create story',
  );
  const storyId = created.story.id;

  expectOk(await server.api('POST', `/api/v1/stories/${storyId}/view`, { token: bob.accessToken }), 'bob views');
  expectOk(await server.api('POST', `/api/v1/stories/${storyId}/view`, { token: carol.accessToken }), 'carol views');

  // Non-author cannot read viewers
  expectError(
    await server.api('GET', `/api/v1/stories/${storyId}/viewers`, { token: bob.accessToken }),
    403,
    'FORBIDDEN',
    'bob cannot view story viewers',
  );

  // Author gets { items: [{ user, viewedAt }], total }
  const viewers = expectOk<any>(
    await server.api('GET', `/api/v1/stories/${storyId}/viewers`, { token: alice.accessToken }),
    'author story viewers',
  );
  assert.equal(viewers.total, 2);
  assert.equal(viewers.items.length, 2);
  const viewerIds = viewers.items.map((x: any) => x.user.id);
  assert.ok(viewerIds.includes(bob.user.id) && viewerIds.includes(carol.user.id));
  assert.ok(viewers.items.every((x: any) => typeof x.viewedAt === 'string' && x.viewedAt.endsWith('Z')));

  // Superadmin also retained access
  const adminViewers = expectOk<any>(
    await server.api('GET', `/api/v1/stories/${storyId}/viewers`, { token: admin.accessToken }),
    'superadmin story viewers',
  );
  assert.equal(adminViewers.total, 2);

  // DELETE /stories/:id: non-author & admin rejected, author succeeds
  expectError(
    await server.api('DELETE', `/api/v1/stories/${storyId}`, { token: bob.accessToken }),
    403,
    'FORBIDDEN',
    'bob cannot delete story',
  );
  expectError(
    await server.api('DELETE', `/api/v1/stories/${storyId}`, { token: admin.accessToken }),
    403,
    'FORBIDDEN',
    'admin cannot delete story on mobile route',
  );
  expectOk(await server.api('DELETE', `/api/v1/stories/${storyId}`, { token: alice.accessToken }), 'alice deletes story');
  expectError(
    await server.api('GET', `/api/v1/stories/${storyId}`, { token: alice.accessToken }),
    404,
    'NOT_FOUND',
    'deleted story gone',
  );
});

// ===========================================================================
// 8. Real Share-to-DM + sharedPost Preview + Consistent Share Count
// ===========================================================================

test('8. share-to-DM stores shared_post_id, emits sharedPost on dm:new & history, keeps share_count consistent', async () => {
  const conv = expectOk<any>(
    await server.api('POST', '/api/v1/conversations', {
      token: alice.accessToken,
      body: { userId: bob.user.id },
    }),
    'create dm conv',
  );
  const convId = conv.conversation.id;
  const imgUrl = await uploadImage(server, alice.accessToken, 'post');
  const post = expectOk<any>(
    await server.api('POST', '/api/v1/posts', {
      token: alice.accessToken,
      body: { content: 'Bài viết đẹp để chia sẻ vào DM', imageUrls: [imgUrl] },
    }),
    'create share post',
  );

  const bobConn = await connectSocket(server.baseUrl, bob.accessToken);
  try {
    await bobConn.ready;
    const dmEvent = waitEvent(
      bobConn.socket,
      'dm:new',
      (payload: any) => payload?.message?.sharedPost?.id === post.id,
    );

    // Share #1: POST /api/v1/posts/:id/share { conversationIds }
    const share1 = expectOk<any>(
      await server.api('POST', `/api/v1/posts/${post.id}/share`, {
        token: alice.accessToken,
        body: { conversationIds: [convId] },
      }),
      'share to dm',
    );
    assert.equal(share1.shareCount, 1);
    assert.equal(share1.sharedTo.length, 1);
    const sentMsg = share1.sharedTo[0].message;
    assert.equal(sentMsg.sharedPostId, post.id);
    assert.ok(sentMsg.sharedPost, 'REST response carries sharedPost preview');
    assert.equal(sentMsg.sharedPost.id, post.id);
    assert.equal(sentMsg.sharedPost.imageUrl, imgUrl);
    assert.equal(sentMsg.sharedPost.text, 'Bài viết đẹp để chia sẻ vào DM');
    assert.equal(sentMsg.sharedPost.author.id, alice.user.id);

    // Realtime dm:new carries sharedPost preview
    const emitted = await dmEvent;
    assert.equal(emitted.message.sharedPost.id, post.id);
    assert.equal(emitted.message.sharedPost.imageUrl, imgUrl);
    assert.equal(emitted.message.sharedPost.author.username, alice.user.username);

    // History read returns sharedPost preview
    const history = expectOk<any>(
      await server.api('GET', `/api/v1/conversations/${convId}/messages?limit=10`, { token: bob.accessToken }),
      'dm history',
    );
    const stored = history.items.find((m: any) => m.id === sentMsg.id);
    assert.ok(stored?.sharedPost, 'history message carries sharedPost');
    assert.equal(stored.sharedPost.id, post.id);
    assert.equal(stored.sharedPost.imageUrl, imgUrl);

    // Share #2: POST /api/v1/social/posts/:id/share { channel: 'dm' } → increments consistently
    const share2 = expectOk<any>(
      await server.api('POST', `/api/v1/social/posts/${post.id}/share`, {
        token: bob.accessToken,
        body: { channel: 'dm' },
      }),
      'social share',
    );
    assert.equal(share2.shareCount, 2, 'posts.share_count must be 2 across both share endpoints');

    // Share #3: POST /api/v1/posts/:id/share {} → increments to 3 (not reset to 2!)
    const share3 = expectOk<any>(
      await server.api('POST', `/api/v1/posts/${post.id}/share`, {
        token: carol.accessToken,
        body: {},
      }),
      'link share after social share',
    );
    assert.equal(share3.shareCount, 3, 'both share endpoints must share one consistent counter');

    // Deleting the post hides sharedPost preview cleanly on history reads
    expectOk(await server.api('DELETE', `/api/v1/posts/${post.id}`, { token: alice.accessToken }), 'delete shared post');
    const historyAfterDelete = expectOk<any>(
      await server.api('GET', `/api/v1/conversations/${convId}/messages?limit=10`, { token: bob.accessToken }),
      'dm history after post delete',
    );
    const storedAfter = historyAfterDelete.items.find((m: any) => m.id === sentMsg.id);
    assert.equal(storedAfter.sharedPost, null, 'deleted post must not leak into sharedPost preview');
  } finally {
    bobConn.socket.disconnect();
  }
});

// ===========================================================================
// 9. Zod .nullish() Audit
// ===========================================================================

test('9. routes accept explicit null on optional fields (Dart serialization compatibility)', async () => {
  const img = await uploadImage(server, alice.accessToken, 'post');

  expectOk(
    await server.api('POST', '/api/v1/reports', {
      token: alice.accessToken,
      body: {
        targetType: 'user',
        targetId: bob.user.id,
        reason: 'spam',
        description: null,
        screenshotUrl: null,
      },
    }),
    'report with nulls',
  );
  expectOk(
    await server.api('POST', '/api/v1/feedback', {
      token: alice.accessToken,
      body: {
        subject: 'Góp ý nullish',
        content: 'Kiểm tra gửi explicit null từ Dart',
        contact: null,
        screenshotUrl: null,
      },
    }),
    'feedback with nulls',
  );
  expectOk(
    await server.api('POST', '/api/v1/notifications/read', {
      token: alice.accessToken,
      body: { ids: null, all: true },
    }),
    'notifications read with null ids',
  );
  expectOk(
    await server.api('POST', '/api/v1/posts', {
      token: alice.accessToken,
      body: {
        content: 'Post với các trường null',
        imageUrls: null,
        mood: null,
        poll: null,
        communityId: null,
        communitySlug: null,
        visibility: null,
      },
    }),
    'post with nulls',
  );
  expectOk(
    await server.api('POST', '/api/v1/stories', {
      token: alice.accessToken,
      body: { mediaUrl: img, caption: null, closeFriendsOnly: null },
    }),
    'story with nulls',
  );
  expectOk(
    await server.api('PATCH', '/api/v1/users/me', {
      token: alice.accessToken,
      body: { displayName: 'Alice Nullish', username: null, bio: null },
    }),
    'profile patch with nulls',
  );
});

// ===========================================================================
// 10. Follow Notifications
// ===========================================================================

test('10. followUser creates type=follow notification and emits follow:new socket event', async () => {
  const fan = await server.devLogin(uniqueEmail('v72.fan'), { displayName: 'Fan Theo Dõi' });
  const star = await server.devLogin(uniqueEmail('v72.star'), { displayName: 'Ngôi Sao' });
  const starConn = await connectSocket(server.baseUrl, star.accessToken);
  try {
    await starConn.ready;
    const notifPromise = waitEvent(
      starConn.socket,
      'notification:new',
      (p: any) => p?.notification?.type === 'follow' && p?.notification?.actor?.id === fan.user.id,
    );
    const followEventPromise = waitEvent(
      starConn.socket,
      'follow:new',
      (p: any) => p?.actor?.id === fan.user.id,
    );

    expectOk(
      await server.api('POST', `/api/v1/users/${star.user.id}/follow`, { token: fan.accessToken }),
      'fan follows star',
    );
    const [notifPayload, followPayload] = await Promise.all([notifPromise, followEventPromise]);
    assert.equal(notifPayload.notification.type, 'follow');
    assert.equal(followPayload.followerCount, 1);
  } finally {
    starConn.socket.disconnect();
  }
});

// ===========================================================================
// 11. Account Export & Deletion + 12. Admin Isolation
// ===========================================================================

test('11 & 12. account export/delete (POST /me/delete) works cleanly and admin cannot delete user post/comment via mobile route', async () => {
  const disposable = await server.devLogin(uniqueEmail('v72.del'), { displayName: 'Tài Khoản Sắp Xoá' });
  const p = expectOk<any>(
    await server.api('POST', '/api/v1/posts', {
      token: disposable.accessToken,
      body: { content: 'Bài viết trước khi xoá tài khoản' },
    }),
    'disposable post',
  );
  const c = expectOk<any>(
    await server.api('POST', `/api/v1/posts/${p.id}/comments`, {
      token: disposable.accessToken,
      body: { content: 'Bình luận test admin isolation' },
    }),
    'disposable comment',
  );

  // Item 12: Admin isolation on mobile social routes
  expectError(
    await server.api('DELETE', `/api/v1/posts/${p.id}`, { token: admin.accessToken }),
    403,
    'FORBIDDEN',
    'admin cannot delete post via mobile route',
  );
  expectError(
    await server.api('DELETE', `/api/v1/comments/${c.id}`, { token: admin.accessToken }),
    403,
    'FORBIDDEN',
    'admin cannot delete comment via mobile route',
  );

  // Item 11: Export account data
  const exported = expectOk<any>(
    await server.api('GET', '/api/v1/me/export', { token: disposable.accessToken }),
    'export account',
  );
  assert.equal(exported.formatVersion, '1.0');
  assert.equal(exported.user.id, disposable.user.id);
  assert.ok(exported.posts.some((row: any) => row.id === p.id));

  // Item 11: POST /api/v1/me/delete alias works end-to-end
  const deleted = expectOk<any>(
    await server.api('POST', '/api/v1/me/delete', {
      token: disposable.accessToken,
      body: { confirmPhrase: 'XÓA TÀI KHOẢN', password: null },
    }),
    'POST /me/delete',
  );
  assert.equal(deleted.ok, true);
  assert.ok(String(deleted.anonymisedUsername).startsWith('deleted_'));

  expectError(
    await server.api('GET', '/api/v1/auth/me', { token: disposable.accessToken }),
    403,
    'ACCOUNT_DELETED',
    'deleted account token rejected',
  );
  expectError(
    await server.api('POST', '/api/v1/auth/refresh', { body: { refreshToken: disposable.refreshToken } }),
    401,
    'UNAUTHORIZED',
    'deleted account refresh token revoked',
  );
});
});

// ===========================================================================
// 2. Decree 147 Gate on Social UGC (dedicated server lifecycle)
// ===========================================================================

describe('v7.2 Decree 147 social UGC enforcement (item 2)', () => {
  let decreeServer: TestServer;

  before(async () => {
    decreeServer = await startTestServer({ env: { DECREE147_ENFORCE: 'true' } });
  });

  after(async () => {
    await decreeServer.close();
  });

  test('2. Decree 147 enforces phone OTP on createPost, createComment, createStory, community post', async () => {
    const unverified = await decreeServer.devLogin(uniqueEmail('v72.d147.u1'), { displayName: 'Chưa Xác Thực' });
    const verified = await decreeServer.devLogin(uniqueEmail('v72.d147.u2'), { displayName: 'Đã Xác Thực' });
    await verifyTestPhone(decreeServer, verified.accessToken, '0901234567', 1998);

    const verifiedPost = expectOk<any>(
      await decreeServer.api('POST', '/api/v1/posts', {
        token: verified.accessToken,
        body: { content: 'Bài từ tài khoản đã xác thực' },
      }),
      'verified createPost',
    );
    const community = expectOk<any>(
      await decreeServer.api('POST', '/api/v1/social/communities', {
        token: verified.accessToken,
        body: { name: 'Nhóm Nghị Định 147', slug: `nd147-${Date.now().toString(36)}` },
      }),
      'create community',
    );
    expectOk(
      await decreeServer.api('POST', `/api/v1/social/communities/${community.slug}/join`, {
        token: unverified.accessToken,
      }),
      'unverified joins community',
    );

    const mediaUrl = await uploadImage(decreeServer, unverified.accessToken, 'story');

    const rPost = await decreeServer.api('POST', '/api/v1/posts', {
      token: unverified.accessToken,
      body: { content: 'Thử đăng bài chưa OTP' },
    });
    expectError(rPost, 403, 'FORBIDDEN', 'unverified createPost');
    assert.equal(rPost.body.error.details?.decree147, 'PHONE_OTP_REQUIRED');

    const rCommPost = await decreeServer.api('POST', '/api/v1/posts', {
      token: unverified.accessToken,
      body: { content: 'Thử đăng bài nhóm chưa OTP', communityId: community.id },
    });
    expectError(rCommPost, 403, 'FORBIDDEN', 'unverified community post');
    assert.equal(rCommPost.body.error.details?.decree147, 'PHONE_OTP_REQUIRED');

    const rComment = await decreeServer.api('POST', `/api/v1/posts/${verifiedPost.id}/comments`, {
      token: unverified.accessToken,
      body: { content: 'Thử bình luận chưa OTP' },
    });
    expectError(rComment, 403, 'FORBIDDEN', 'unverified createComment');
    assert.equal(rComment.body.error.details?.decree147, 'PHONE_OTP_REQUIRED');

    const rStory = await decreeServer.api('POST', '/api/v1/stories', {
      token: unverified.accessToken,
      body: { mediaUrl, caption: 'Story chưa OTP' },
    });
    expectError(rStory, 403, 'FORBIDDEN', 'unverified createStory');
    assert.equal(rStory.body.error.details?.decree147, 'PHONE_OTP_REQUIRED');

    await verifyTestPhone(decreeServer, unverified.accessToken, '0912345678', 1995);

    expectOk(
      await decreeServer.api('POST', '/api/v1/posts', {
        token: unverified.accessToken,
        body: { content: 'Đăng bài sau khi OTP thành công' },
      }),
      'post after OTP',
    );
    expectOk(
      await decreeServer.api('POST', '/api/v1/posts', {
        token: unverified.accessToken,
        body: { content: 'Đăng bài nhóm sau khi OTP', communityId: community.id },
      }),
      'community post after OTP',
    );
    expectOk(
      await decreeServer.api('POST', `/api/v1/posts/${verifiedPost.id}/comments`, {
        token: unverified.accessToken,
        body: { content: 'Bình luận sau khi OTP' },
      }),
      'comment after OTP',
    );
    expectOk(
      await decreeServer.api('POST', '/api/v1/stories', {
        token: unverified.accessToken,
        body: { mediaUrl, caption: 'Story sau khi OTP' },
      }),
      'story after OTP',
    );
  });
});
