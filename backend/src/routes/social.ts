/**
 * Community routes (v3.5.0): discovery, trending, suggested users, activity,
 * people-nearby, six-emoji reactions, share counting and the "most loved"
 * leaderboard.
 *
 * Mounted at `/api/v1/social` by `app.ts`, so every path here is relative to
 * that prefix (`/discover`, `/posts/:id/reaction`, â€¦).
 *
 * Auth is optional on read surfaces (so a visitor can browse Discover) and
 * required on every write (reaction / share) â€” `requireAuth` also enforces the
 * account-banned and device-blocked checks the rest of the API relies on.
 */
import { Router } from 'express';
import { z } from 'zod';
import { currentUser, currentUserOrNull } from '../lib/http.ts';
import { parse } from '../lib/validate.ts';
import { optionalAuth, requireAuth } from '../middleware/auth.ts';
import { REACTION_TYPES } from '../services/socialDiscovery.ts';
import {
  activityFeed,
  batchReactionSummaries,
  discover,
  hashtagPage,
  peopleNearby,
  postReactions,
  reactToPost,
  sharePostToChannel,
  socialLeaderboard,
  suggestHashtags,
  suggestedUsers,
  trending,
  trendingPosts,
  trendingV2,
  unreactToPost,
} from '../services/socialDiscovery.ts';
import {
  communityFeed,
  createCommunity,
  getCommunity,
  joinCommunity,
  getCommunityDetail,
  leaveCommunity,
  listCommunities,
  listCommunityMembers,
  markCommunitySeen,
  removeCommunityMember,
  setCommunityMemberRole,
  myCommunities,
  updateCommunity,
} from '../services/socialCommunities.ts';
import { forYouFeed, trendingTopics } from '../services/socialFeed.ts';
import { listReposts, postsMentioningUser, repostPost } from '../services/socialReposts.ts';
import { votePoll } from '../services/socialPolls.ts';
import { bodyOf, h, param, queryOf, type RouteDeps } from './helpers.ts';

/** The six emoji reactions are the only accepted values (400 otherwise). */
const reactionSchema = z
  .object({
    type: z.enum(REACTION_TYPES).nullish(),
    reaction: z.enum(REACTION_TYPES).nullish(),
  })
  .refine((v) => Boolean(v.type ?? v.reaction), {
    message: `Cảm xúc phải là một trong: ${REACTION_TYPES.join(', ')}`,
  });

const shareSchema = z.object({
  channel: z.enum(['dm', 'link', 'feed', 'story', 'copy']).nullish(),
});

/** v3.9.0: repost / quote. `quote` absent-or-empty = a plain repost. */
const repostSchema = z.object({
  quote: z.string().max(500).nullish(),
});

/** v3.9.0: poll vote â€” the option id the viewer picks. */
const pollVoteSchema = z.object({
  optionId: z.string().min(1).max(64),
});

/** v3.9.0: create / update a community. */
// v7.0 adds `category` (a closed vocabulary, validated in the service) and
// `rules` on create; both are optional so a v6 client is unaffected.
const createCommunitySchema = z.object({
  name: z.string().trim().min(2).max(60),
  description: z.string().max(500).nullish(),
  coverUrl: z.string().max(500).nullish(),
  avatarUrl: z.string().max(500).nullish(),
  category: z.string().max(24).nullish(),
  rules: z.array(z.string()).max(10).nullish(),
  slug: z.string().max(60).nullish(),
  isPublic: z.boolean().nullish(),
});

const communityRoleSchema = z.object({ role: z.enum(['moderator', 'member']) });

const updateCommunitySchema = z.object({
  name: z.string().trim().min(2).max(60).nullish(),
  description: z.string().max(500).nullish(),
  coverUrl: z.string().max(500).nullish(),
  isPublic: z.boolean().nullish(),
  // v7.0 additive fields. `rules` is bounded by the service too (count + length),
  // but a schema cap keeps an oversized body out before it reaches it.
  avatarUrl: z.string().max(500).nullish(),
  category: z.string().max(24).nullish(),
  rules: z.array(z.string()).max(10).nullish(),
  pinnedPostId: z.string().max(64).nullish(),
});

export function createSocialRouter(deps: RouteDeps): Router {
  const router = Router();
  const auth = requireAuth(deps.db);
  const maybeAuth = optionalAuth(deps.db);

  // ---- discovery ----------------------------------------------------------
  router.get(
    '/discover',
    maybeAuth,
    h(async (req, res) => {
      res.json(await discover(deps.db, currentUserOrNull(req)?.id ?? null, queryOf(req)));
    }),
  );

  router.get(
    '/trending',
    maybeAuth,
    h(async (req, res) => {
      res.json(await trending(deps.db, queryOf(req)));
    }),
  );

  router.get(
    '/trending-posts',
    maybeAuth,
    h(async (req, res) => {
      res.json(await trendingPosts(deps.db, currentUserOrNull(req)?.id ?? null, queryOf(req)));
    }),
  );

  // ---- v3.6.0: hashtag pages ----------------------------------------------
  // `trending-v2` composes the whole Explore header in one round-trip
  // (hashtags + posts + people + the sounds live rooms are playing).
  router.get(
    '/trending-v2',
    maybeAuth,
    h(async (req, res) => {
      res.json(await trendingV2(deps.db, currentUserOrNull(req)?.id ?? null, queryOf(req)));
    }),
  );

  // Autocomplete MUST be declared before `/hashtags/:tag` so `?q=` and the bare
  // collection path are not swallowed by the parameterised page route.
  router.get(
    '/hashtags',
    maybeAuth,
    h(async (req, res) => {
      res.json(await suggestHashtags(deps.db, queryOf(req)));
    }),
  );

  router.get(
    '/hashtags/:tag',
    maybeAuth,
    h(async (req, res) => {
      res.json(await hashtagPage(deps.db, currentUserOrNull(req)?.id ?? null, param(req, 'tag'), queryOf(req)));
    }),
  );

  router.get(
    '/suggested-users',
    auth,
    h(async (req, res) => {
      res.json(await suggestedUsers(deps.db, currentUser(req).id, queryOf(req)));
    }),
  );

  router.get(
    '/activity',
    auth,
    h(async (req, res) => {
      res.json(await activityFeed(deps.db, currentUser(req).id, queryOf(req)));
    }),
  );

  router.get(
    '/people-nearby',
    maybeAuth,
    h(async (req, res) => {
      res.json(await peopleNearby(deps.db, currentUserOrNull(req)?.id ?? null, queryOf(req)));
    }),
  );

  router.get(
    '/leaderboard',
    maybeAuth,
    h(async (req, res) => {
      res.json(await socialLeaderboard(deps.db, currentUserOrNull(req)?.id ?? null, queryOf(req)));
    }),
  );

  // ---- reactions ----------------------------------------------------------
  // Batch first, so `/reactions` never shadows a future `/posts/:id` route.
  router.get(
    '/reactions',
    maybeAuth,
    h(async (req, res) => {
      res.json(await batchReactionSummaries(deps.db, currentUserOrNull(req)?.id ?? null, queryOf(req)));
    }),
  );

  router.get(
    '/posts/:id/reactions',
    maybeAuth,
    h(async (req, res) => {
      res.json(await postReactions(deps.db, currentUserOrNull(req)?.id ?? null, param(req, 'id'), queryOf(req)));
    }),
  );

  const handleReact = h(async (req, res) => {
    const body = parse(reactionSchema, bodyOf(req));
    res.json(await reactToPost(deps.db, currentUser(req), param(req, 'id'), body.type ?? body.reaction));
  });

  const handleUnreact = h(async (req, res) => {
    res.json(await unreactToPost(deps.db, currentUser(req).id, param(req, 'id')));
  });

  router.post('/posts/:id/reaction', auth, handleReact);
  router.post('/posts/:id/react', auth, handleReact);
  router.delete('/posts/:id/reaction', auth, handleUnreact);
  router.delete('/posts/:id/react', auth, handleUnreact);

  // ---- share --------------------------------------------------------------
  router.post(
    '/posts/:id/share',
    auth,
    h(async (req, res) => {
      // `channel` is advisory: an unknown value is counted as `link` rather
      // than rejecting the share (the client must never lose a user action).
      const body = parse(shareSchema, bodyOf(req));
      res.json(
        await sharePostToChannel(deps.db, deps.config, currentUser(req), param(req, 'id'), body.channel ?? 'link'),
      );
    }),
  );

  // =========================================================================
  // v3.9.0 â€” polls, reposts, communities, ranked feed and trending topics.
  // Every block below is additive: no legacy path changes behaviour.
  // =========================================================================

  // ---- polls --------------------------------------------------------------
  // The poll itself is created through `POST /posts {poll}` (routes/posts.ts) so
  // there is only one way to create a post. Voting lives here next to the other
  // post actions.
  router.post(
    '/posts/:id/poll/vote',
    auth,
    h(async (req, res) => {
      const body = parse(pollVoteSchema, bodyOf(req));
      res.json(await votePoll(deps.db, currentUser(req).id, param(req, 'id'), body.optionId));
    }),
  );

  // ---- reposts / quotes ---------------------------------------------------
  // Declared before the generic `/posts/:id/...` routes above would matter only
  // for a literal collision; `repost` is a distinct last segment so order is safe.
  router.post(
    '/posts/:id/repost',
    auth,
    h(async (req, res) => {
      const body = parse(repostSchema, bodyOf(req));
      res.json(await repostPost(deps.db, currentUser(req), param(req, 'id'), body.quote));
    }),
  );

  router.get(
    '/posts/:id/reposts',
    maybeAuth,
    h(async (req, res) => {
      res.json(await listReposts(deps.db, currentUserOrNull(req)?.id ?? null, param(req, 'id'), queryOf(req)));
    }),
  );

  // ---- @tag (posts that mention a user) -----------------------------------
  router.get(
    '/tags/:userId/posts',
    maybeAuth,
    h(async (req, res) => {
      res.json(await postsMentioningUser(deps.db, currentUserOrNull(req)?.id ?? null, param(req, 'userId'), queryOf(req)));
    }),
  );

  // ---- ranked feed --------------------------------------------------------
  // Also reachable as `GET /feed?tab=for-you` (routes/posts.ts); this alias keeps
  // every v3.9.0 surface under the same `/social` prefix for the app layer.
  router.get(
    '/feed',
    auth,
    h(async (req, res) => {
      res.json(await forYouFeed(deps.db, currentUser(req).id, queryOf(req)));
    }),
  );

  // ---- trending topics (region-aware) -------------------------------------
  router.get(
    '/trending-topics',
    maybeAuth,
    h(async (req, res) => {
      res.json(await trendingTopics(deps.db, currentUserOrNull(req)?.id ?? null, queryOf(req)));
    }),
  );

  // ---- communities --------------------------------------------------------
  // Literal routes before `/communities/:slug` so `mine` is never captured as a
  // slug (the slug space is user-controlled and may legitimately be "mine").
  router.get(
    '/communities',
    maybeAuth,
    h(async (req, res) => {
      res.json(await listCommunities(deps.db, currentUserOrNull(req)?.id ?? null, queryOf(req)));
    }),
  );

  router.get(
    '/communities/mine',
    auth,
    h(async (req, res) => {
      res.json(await myCommunities(deps.db, currentUser(req).id, queryOf(req)));
    }),
  );

  router.post(
    '/communities',
    auth,
    h(async (req, res) => {
      const body = parse(createCommunitySchema, bodyOf(req));
      res.json(await createCommunity(deps.db, currentUser(req), body));
    }),
  );

  router.get(
    '/communities/:slug',
    maybeAuth,
    h(async (req, res) => {
      // v7.0: `?detail=1` returns the full hub payload (members, stats,
      // moderators, admin queue depth) instead of the bare DTO. Opt-in so the
      // v6 response shape stays byte-identical for an older client.
      const wantsDetail = `${req.query.detail ?? ''}` === '1' || `${req.query.detail ?? ''}` === 'true';
      const viewerId = currentUserOrNull(req)?.id ?? null;
      if (wantsDetail) {
        res.json(await getCommunityDetail(deps.db, viewerId, param(req, 'slug')));
        return;
      }
      res.json(await getCommunity(deps.db, viewerId, param(req, 'slug')));
    }),
  );

  router.get(
    '/communities/:slug/members',
    maybeAuth,
    h(async (req, res) => {
      res.json(
        await listCommunityMembers(deps.db, currentUserOrNull(req)?.id ?? null, param(req, 'slug'), queryOf(req)),
      );
    }),
  );

  router.post(
    '/communities/:slug/members/:userId/role',
    auth,
    h(async (req, res) => {
      const body = parse(communityRoleSchema, bodyOf(req));
      res.json(
        await setCommunityMemberRole(
          deps.db,
          currentUser(req),
          param(req, 'slug'),
          param(req, 'userId'),
          body.role,
        ),
      );
    }),
  );

  router.delete(
    '/communities/:slug/members/:userId',
    auth,
    h(async (req, res) => {
      res.json(await removeCommunityMember(deps.db, currentUser(req), param(req, 'slug'), param(req, 'userId')));
    }),
  );

  router.post(
    '/communities/:slug/seen',
    auth,
    h(async (req, res) => {
      res.json(await markCommunitySeen(deps.db, currentUser(req), param(req, 'slug')));
    }),
  );

  router.patch(
    '/communities/:slug',
    auth,
    h(async (req, res) => {
      const body = parse(updateCommunitySchema, bodyOf(req));
      res.json(await updateCommunity(deps.db, currentUser(req), param(req, 'slug'), body));
    }),
  );

  router.post(
    '/communities/:slug/join',
    auth,
    h(async (req, res) => {
      res.json(await joinCommunity(deps.db, currentUser(req), param(req, 'slug')));
    }),
  );

  router.delete(
    '/communities/:slug/join',
    auth,
    h(async (req, res) => {
      res.json(await leaveCommunity(deps.db, currentUser(req), param(req, 'slug')));
    }),
  );

  router.get(
    '/communities/:slug/posts',
    maybeAuth,
    h(async (req, res) => {
      res.json(
        await communityFeed(deps.db, currentUserOrNull(req)?.id ?? null, param(req, 'slug'), queryOf(req)),
      );
    }),
  );

  return router;
}
