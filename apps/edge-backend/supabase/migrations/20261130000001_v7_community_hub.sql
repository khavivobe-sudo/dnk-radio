-- ============================================================================
-- DNK Radio v7.0 — Community Hub (Cộng đồng) deepening
--
-- Mirrors the additive changes in `backend/src/db/migrations.ts` so the
-- Supabase/RLS deployment stays byte-compatible with the Node backend:
--   * communities:   rules, avatar_url, pinned_post_id, last_activity_at
--   * community_members: last_seen_at, muted
--   * posts:         repost_count
--   * new tables:    community_moderation_queue, community_notify_state
--   * supporting indexes for the four community sort orders
--
-- Everything here is additive and idempotent: `ADD COLUMN IF NOT EXISTS` plus
-- `CREATE TABLE/INDEX IF NOT EXISTS`. Re-running it is a no-op, which is what
-- the Supabase CLI expects from a migration that may be replayed.
-- ============================================================================

BEGIN;

-- ----------------------------------------------------------------------------
-- 1. Communities: presentation + ordering columns
-- ----------------------------------------------------------------------------
-- `rules` is a JSON array of short strings (max 10 × 200 chars, validated in
-- the API). NOT NULL DEFAULT '[]' keeps every pre-v7 row readable without a
-- client-side null branch.
ALTER TABLE public.communities
  ADD COLUMN IF NOT EXISTS rules TEXT NOT NULL DEFAULT '[]';

-- Square avatar. The legacy `cover_url` stays the wide banner.
ALTER TABLE public.communities
  ADD COLUMN IF NOT EXISTS avatar_url TEXT;

-- Exactly one pinned post per group. No FK on purpose: posts are soft-deleted,
-- so a dangling id is a normal state and must not block the delete.
ALTER TABLE public.communities
  ADD COLUMN IF NOT EXISTS pinned_post_id TEXT;

-- Denormalised "newest post" timestamp. The `hot` and `active` sorts read it;
-- ordering by a correlated MAX() would scan posts for every row of every page.
ALTER TABLE public.communities
  ADD COLUMN IF NOT EXISTS last_activity_at BIGINT;

-- The hub's filter-chip vocabulary. `general` is the default so every pre-v7
-- group falls into a real, filterable bucket instead of an "unknown" branch the
-- client has to special-case.
ALTER TABLE public.communities
  ADD COLUMN IF NOT EXISTS category TEXT NOT NULL DEFAULT 'general';

-- Backfill so no legacy group sorts as NULL (NULLs are first in DESC).
UPDATE public.communities c
   SET last_activity_at = COALESCE(
         (SELECT MAX(p.created_at) FROM public.posts p
           WHERE p.community_id = c.id AND p.deleted = 0),
         c.created_at
       )
 WHERE c.last_activity_at IS NULL;

-- ----------------------------------------------------------------------------
-- 2. Membership read state
-- ----------------------------------------------------------------------------
-- 0 = never opened the group → every post is unread, which is the honest
-- answer for a member who joined and never looked.
ALTER TABLE public.community_members
  ADD COLUMN IF NOT EXISTS last_seen_at BIGINT;

-- Muted members still count as members but get no `community_post` pushes.
ALTER TABLE public.community_members
  ADD COLUMN IF NOT EXISTS muted BOOLEAN NOT NULL DEFAULT FALSE;

-- ----------------------------------------------------------------------------
-- 3. Post counters used by the ranked feed
-- ----------------------------------------------------------------------------
-- Cheap read path for the ranking; `repost_of_id` remains the source of truth
-- for the repost graph.
ALTER TABLE public.posts
  ADD COLUMN IF NOT EXISTS repost_count INTEGER NOT NULL DEFAULT 0;

-- ----------------------------------------------------------------------------
-- 4. Soft moderation queue
-- ----------------------------------------------------------------------------
-- A flagged post is NOT blocked: it stays visible with `status='pending'` and
-- appears as work for the group's moderators. The append-only
-- `moderation_logs` table keeps the audit trail of every verdict, so a
-- rejected post never loses its history.
CREATE TABLE IF NOT EXISTS public.community_moderation_queue (
  id            TEXT PRIMARY KEY,
  community_id  TEXT NOT NULL,
  post_id       TEXT NOT NULL,
  author_id     TEXT NOT NULL,
  status        TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'approved', 'rejected')),
  reason        TEXT NOT NULL DEFAULT '',
  keywords      TEXT NOT NULL DEFAULT '[]',
  created_at    BIGINT NOT NULL,
  reviewed_by   TEXT,
  reviewed_at   BIGINT,
  -- Idempotent auto-flag: a retried post-creation hook cannot open two cases.
  UNIQUE (community_id, post_id)
);

-- ----------------------------------------------------------------------------
-- 5. Notification debounce state
-- ----------------------------------------------------------------------------
-- The in-memory Map is the fast path; this row is what survives a restart.
-- One row per (community, user), always overwritten in place.
CREATE TABLE IF NOT EXISTS public.community_notify_state (
  community_id      TEXT NOT NULL,
  user_id           TEXT NOT NULL,
  last_notified_at  BIGINT NOT NULL DEFAULT 0,
  PRIMARY KEY (community_id, user_id)
);

-- ----------------------------------------------------------------------------
-- 6. Indexes for the four community sort orders
-- ----------------------------------------------------------------------------
--   hot/active → last_activity_at DESC   new → created_at DESC
--   members    → member_count DESC
-- `id` is included so the keyset predicate
-- `(last_activity_at, id) < (?, ?)` is served entirely from the index.
CREATE INDEX IF NOT EXISTS idx_communities_activity
  ON public.communities (is_public, last_activity_at, id);
CREATE INDEX IF NOT EXISTS idx_communities_created
  ON public.communities (is_public, created_at, id);
CREATE INDEX IF NOT EXISTS idx_communities_members
  ON public.communities (is_public, member_count, id);

-- Ranked community grid: filter by group + recency.
CREATE INDEX IF NOT EXISTS idx_posts_community_created
  ON public.posts (community_id, created_at);

-- Member paging orders by role then join time inside one group.
CREATE INDEX IF NOT EXISTS idx_community_members_role
  ON public.community_members (community_id, role, joined_at);

-- Queue reads: "what is pending in this group, newest first".
CREATE INDEX IF NOT EXISTS idx_cmq_community_status
  ON public.community_moderation_queue (community_id, status, created_at);
CREATE INDEX IF NOT EXISTS idx_cmq_post
  ON public.community_moderation_queue (post_id);

-- ----------------------------------------------------------------------------
-- 7. Row-Level Security
-- ----------------------------------------------------------------------------
-- Same posture as the rest of the schema: reads are open to any authenticated
-- app token (communities are a public discovery surface), writes are scoped to
-- the caller. `author_id`/`reviewed_by` can only ever hold the app's own sub.

ALTER TABLE public.community_moderation_queue ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS cmq_read ON public.community_moderation_queue;
CREATE POLICY cmq_read ON public.community_moderation_queue
  FOR SELECT
  USING (public.current_jwt_audience() = 'dnk-mobile-app');

-- Only a group owner/moderator may review a case; the API enforces the same
-- rule, this is the defence-in-depth backstop.
DROP POLICY IF EXISTS cmq_moderator_review ON public.community_moderation_queue;
CREATE POLICY cmq_moderator_review ON public.community_moderation_queue
  FOR UPDATE
  USING (
    public.current_jwt_audience() = 'dnk-mobile-app'
    AND EXISTS (
      SELECT 1 FROM public.community_members m
      WHERE m.community_id = community_moderation_queue.community_id
        AND m.user_id = public.current_app_user_id()
        AND m.role IN ('owner', 'moderator')
    )
  );

ALTER TABLE public.community_notify_state ENABLE ROW LEVEL SECURITY;

-- Debounce state is private bookkeeping: a user may only ever read/write their
-- own row. No cross-user visibility, by construction.
DROP POLICY IF EXISTS cns_own_rows ON public.community_notify_state;
CREATE POLICY cns_own_rows ON public.community_notify_state
  FOR ALL
  USING (
    public.current_jwt_audience() = 'dnk-mobile-app'
    AND user_id = public.current_app_user_id()
  )
  WITH CHECK (
    public.current_jwt_audience() = 'dnk-mobile-app'
    AND user_id = public.current_app_user_id()
  );

COMMIT;
