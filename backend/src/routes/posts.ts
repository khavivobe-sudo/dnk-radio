/** Social feed / posts / comments routes (contract §2.8, §5.2). */
import { Router } from 'express';
import { z } from 'zod';
import { currentUser } from '../lib/http.ts';
import { notFound } from '../lib/errors.ts';
import { parse, zUuid } from '../lib/validate.ts';
import {
  createComment,
  createPost,
  deleteComment,
  deletePost,
  editPost,
  feed,
  getPost,
  likePost,
  listComments,
  sendPostBouquetTip,
  unlikePost,
} from '../services/posts.ts';
import { MAX_SHARE_TARGETS, sharePost } from '../services/mentions.ts';
import { forYouFeed } from '../services/socialFeed.ts';
import { communityGrid } from '../services/communityGrid.ts';
import { requireAuth } from '../middleware/auth.ts';
import { recordPostView } from '../services/insights.ts';
import { bodyOf, h, param, queryOf, type RouteDeps } from './helpers.ts';

const createPostSchema = z.object({
  // Optional-with-default so a poll-only post can omit the caption. The
  // "1–2000 chars unless there is a poll" rule is enforced in `createPost`, so
  // an ordinary empty post is still rejected with the same 400 as before.
  content: z
    .string()
    .max(2000)
    .nullish()
    .transform((v) => v ?? ''),
  imageUrls: z.array(z.string().max(500)).max(4).nullish(),
  mood: z.enum(['happy', 'sad', 'chill', 'love', 'angry', 'neutral']).nullish(),
  // v3.9.0 additive: attach a poll to the new post. Absent → unchanged behaviour.
  poll: z
    .object({
      question: z.string().trim().min(1).max(200),
      options: z.array(z.string().trim().min(1).max(80)).min(2).max(4),
      durationHours: z.number().int().min(1).max(24 * 14).nullish(),
    })
    .strict()
    .nullish(),
  // v3.9.0 additive: publish into a community the caller is a member of.
  // v7.0 also accepts the human-readable communitySlug, because that is what
  // the client actually holds (a group card carries slug, not an id) — before
  // this the only way to post into a group was to know its internal UUID, and the
  // mobile composer silently posted to the main feed instead.
  communityId: zUuid.nullish(),
  communitySlug: z.string().trim().min(1).max(80).nullish(),
  // v5.1.0 additive: `public` (default) or `followers`. Absent → public, so an
  // old client that never sends the field keeps working unchanged.
  visibility: z.enum(['public', 'followers']).nullish(),
});

const editPostSchema = z
  .object({
    text: z.string().max(2000).nullish(),
    content: z.string().max(2000).nullish(),
  })
  .refine((v) => typeof v.text === 'string' || typeof v.content === 'string', {
    message: 'Thiếu nội dung bài viết (text)',
  });

const commentSchema = z.object({
  content: z.string().min(1).max(500),
  parentId: zUuid.nullish(),
});

// Contract §5.2: optional fan-out targets. Absent/empty keeps the legacy
// link-share behaviour (shareUrl + shareCount only).
const shareSchema = z.object({
  conversationIds: z.array(zUuid).max(MAX_SHARE_TARGETS).nullish(),
});

export function createPostsRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);

  router.get(
    '/feed/community',
    auth,
    h(async (req, res) => {
      // v5.1.0 — the public discovery grid. Auth is required (the response is
      // per-viewer: `likedByMe`, `savedByMe`), and its own rate limit keeps a
      // scroll-happy client from turning the ranked scan into a DoS vector.
      res.json(await communityGrid(deps.db, deps.config, currentUser(req).id, queryOf(req)));
    }),
  );

  router.get(
    '/feed',
    auth,
    h(async (req, res) => {
      const query = queryOf(req);
      // v3.9.0 additive: `?tab=for-you` switches to the time-decayed engagement
      // ranking. Absent/`all`/`following` keep the exact legacy behaviour.
      const tab = typeof query.tab === 'string' ? query.tab : '';
      if (tab === 'for-you' || tab === 'foryou') {
        const page = await forYouFeed(deps.db, currentUser(req).id, query);
        res.json(page);
        return;
      }
      res.json(await feed(deps.db, currentUser(req).id, query));
    }),
  );

  router.post(
    '/posts',
    auth,
    h(async (req, res) => {
      const body = parse(createPostSchema, bodyOf(req));
      // v7.0 — accept either `communityId` (internal UUID) or `communitySlug`
      // (what the client actually holds). Resolving the slug here keeps the
      // service's single-id contract intact while making the documented client
      // call shape work; before this a composer that sent `communitySlug` posted
      // to the main feed with no error, which is the worst possible outcome.
      if (!body.communityId && body.communitySlug) {
        const community = await deps.db.one<{ id: string }>(
          'SELECT id FROM communities WHERE slug = ? OR id = ?',
          [body.communitySlug.toLowerCase(), body.communitySlug],
        );
        if (!community) throw notFound('Không tìm thấy nhóm');
        body.communityId = community.id;
      }
      res.json(await createPost(deps.db, currentUser(req), body, deps.config));
    }),
  );

  router.patch(
    '/posts/:id',
    auth,
    h(async (req, res) => {
      const body = parse(editPostSchema, bodyOf(req));
      res.json(await editPost(deps.db, currentUser(req), param(req, 'id'), body));
    }),
  );

  router.get(
    '/posts/:id',
    auth,
    h(async (req, res) => {
      const viewer = currentUser(req);
      const post = await getPost(deps.db, param(req, 'id'), viewer.id);
      // Hidden insight (super-admins only): who opened this post ('tin').
      await recordPostView(deps.db, param(req, 'id'), viewer.id);
      res.json(post);
    }),
  );

  router.post(
    '/posts/:id/share',
    auth,
    h(async (req, res) => {
      const body = parse(shareSchema, bodyOf(req));
      res.json(await sharePost(deps.db, deps.config, currentUser(req), param(req, 'id'), body.conversationIds ?? []));
    }),
  );

  router.delete(
    '/posts/:id',
    auth,
    h(async (req, res) => {
      res.json(await deletePost(deps.db, currentUser(req), param(req, 'id')));
    }),
  );

  router.post(
    '/posts/:id/like',
    auth,
    h(async (req, res) => {
      res.json(await likePost(deps.db, currentUser(req).id, param(req, 'id')));
    }),
  );

  router.delete(
    '/posts/:id/like',
    auth,
    h(async (req, res) => {
      res.json(await unlikePost(deps.db, currentUser(req).id, param(req, 'id')));
    }),
  );

  router.get(
    '/posts/:id/comments',
    auth,
    h(async (req, res) => {
      res.json(await listComments(deps.db, param(req, 'id'), queryOf(req), currentUser(req).id));
    }),
  );

  router.post(
    '/posts/:id/comments',
    auth,
    h(async (req, res) => {
      const body = parse(commentSchema, bodyOf(req));
      res.json(await createComment(deps.db, currentUser(req), param(req, 'id'), body.content, body.parentId, deps.config));
    }),
  );

  router.post(
    '/posts/:id/bouquet-tip',
    auth,
    h(async (req, res) => {
      const rawBody = bodyOf(req) as { idempotencyKey?: string } | undefined;
      const headerKey = typeof req.headers['idempotency-key'] === 'string' ? req.headers['idempotency-key'] : null;
      const key = rawBody?.idempotencyKey ?? headerKey;
      res.json(await sendPostBouquetTip(deps.db, currentUser(req), param(req, 'id'), key, deps.config));
    }),
  );

  router.delete(
    '/comments/:id',
    auth,
    h(async (req, res) => {
      res.json(await deleteComment(deps.db, currentUser(req), param(req, 'id')));
    }),
  );

  return router;
}
