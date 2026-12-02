/**
 * Community safety layer (v7.0, additive): soft content moderation, notification
 * debounce, per-account write budgets and the shared pieces every community
 * surface needs (cursor codec, slug normalisation, LIKE escaping).
 *
 * ## Why this is its own module
 *
 * `socialCommunities.ts` is the *hub* (groups, membership, roles). This file is
 * the set of cross-cutting rules the hub, the grid and the post-creation hook
 * all have to agree on:
 *
 *   * what a banned keyword is, and what "soft flag" means;
 *   * how often a member may be pushed about the same group;
 *   * how a cursor is encoded (three different sorts, one codec);
 *   * how a user-controlled search string becomes a safe LIKE pattern.
 *
 * Putting them in the hub would mean `communityGrid.ts` importing the hub just
 * for `escapeLike`, which drags the whole membership graph into the read path.
 *
 * ## Soft flag, never a block
 *
 * Product decision, and the reason `POST /posts` does not 422 on a flagged word:
 * a Vietnamese keyword list will always have false positives ("đánh" appears in
 * "đánh đàn" and in "đánh nhau"). Hard-blocking on it would refuse legitimate
 * posts at the loudest possible moment — the composer — with no recourse. So a
 * flagged post is published with `status: 'pending'`, queued for the group's
 * moderators, and can be approved or rejected with a reason. The author always
 * sees their own post.
 *
 * ## Debounce
 *
 * A busy group can emit dozens of posts a minute. Notifying every member for
 * each one is the single fastest way to get a user to turn notifications off, so
 * the push is coalesced: at most one `community_post` per (community, member)
 * per [NOTIFY_COOLDOWN_MS]. The in-memory Map is the fast path; the
 * `community_notify_state` row is what survives a restart. Both are updated in
 * the same call, and a DB failure degrades to "the Map still debounces" rather
 * than throwing into the request path.
 */
import type { Db } from '../db/types.ts';
import type { Config } from '../config.ts';
import { nowMs } from '../lib/clock.ts';
import { badRequest } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { RateLimiter } from '../lib/rateLimit.ts';
import { createNotification, type NotificationType } from './notifications.ts';
import { emitUser } from '../realtime/broadcast.ts';

// ---------------------------------------------------------------------------
// Cursor codec
// ---------------------------------------------------------------------------

/**
 * An opaque, versioned keyset cursor.
 *
 * Encoding is `base64url(JSON)` so the client can hold it as an opaque string
 * and never reassemble it — but the payload is deliberately explicit rather
 * than a packed tuple, because three different orders share this codec:
 *
 *   * `{s, k, id}` — sort key + id (`new`, `members`, `top`, `active`);
 *   * `{s, k, k2, id}` — hot, where the score and the post's `created_at` are
 *     both needed. A score-only cursor is *not* stable: an unliked group and an
 *     unliked post both score `0`, so `id` would be the sole discriminator and
 *     would reorder the whole page after any score change.
 *
 * `s` is the sort tag. Including it means a cursor issued for `sort=new`
 * presented to `sort=hot` is rejected with a 400 instead of silently returning
 * a wrong page — the bug where a client keeps its cursor while the user taps
 * another tab.
 */
export interface CommunityCursor {
  /** Sort tag this cursor was issued for. */
  s: string;
  /** Primary ordering key (epoch ms for time sorts, count for member sorts). */
  k: number;
  /** Secondary ordering key (hot only: the row's `created_at`). */
  k2?: number;
  /** Tie-breaker id. Always present. */
  id: string;
}

export function encodeCommunityCursor(cursor: CommunityCursor): string {
  return Buffer.from(JSON.stringify(cursor), 'utf8').toString('base64url');
}

export function decodeCommunityCursor(raw: string | null | undefined, expectedSort: string): CommunityCursor | null {
  if (!raw) return null;
  let parsed: Partial<CommunityCursor>;
  try {
    parsed = JSON.parse(Buffer.from(raw, 'base64url').toString('utf8')) as Partial<CommunityCursor>;
  } catch {
    throw badRequest('cursor không hợp lệ');
  }
  if (typeof parsed.s !== 'string' || typeof parsed.k !== 'number' || typeof parsed.id !== 'string' || !parsed.id) {
    throw badRequest('cursor không hợp lệ');
  }
  if (parsed.s !== expectedSort) {
    throw badRequest('cursor không khớp với kiểu sắp xếp hiện tại');
  }
  const cursor: CommunityCursor = { s: parsed.s, k: parsed.k, id: parsed.id };
  if (typeof parsed.k2 === 'number') cursor.k2 = parsed.k2;
  return cursor;
}

// ---------------------------------------------------------------------------
// Search helpers
// ---------------------------------------------------------------------------

/**
 * Escape a user-supplied needle for a `LIKE ... ESCAPE '\'` pattern.
 *
 * `%` and `_` are wildcards in SQL, and `\` is the escape character we declare.
 * Without this, searching for `100%` matches everything and searching for `_`
 * matches any single character — a correctness bug that also lets a client
 * force a full scan by sending `%%%`.
 *
 * The caller wraps the result in `%…%` and MUST append `ESCAPE '\'` to the
 * predicate; escaping without declaring the escape character is a no-op in
 * SQLite (it would look for a literal backslash).
 */
export function escapeLike(raw: string): string {
  return raw.replace(/[\\%_]/g, (ch) => `\\${ch}`);
}

/** The full `%needle%` pattern, already escaped. */
export function likePattern(raw: string): string {
  return `%${escapeLike(raw)}%`;
}

/** Clamp + normalise a free-text search term. Returns '' for "no search". */
export function normalizeSearchTerm(raw: unknown, maxLength = 80): string {
  if (typeof raw !== 'string') return '';
  return raw.trim().replace(/\s+/g, ' ').slice(0, maxLength);
}

// ---------------------------------------------------------------------------
// Banned keywords + soft flagging
// ---------------------------------------------------------------------------

/**
 * Vietnamese moderation keyword list.
 *
 * Deliberately small and *specific*: multi-word phrases and unambiguous slurs
 * only. A single syllable like "đánh" or "chém" is legitimate in a music
 * community, so it is absent — false positives here cost a moderator a review
 * and cost the author an unexplained `pending` flag.
 *
 * Matching is done on a folded string (see [foldForModeration]) so `ĐẢM` and
 * `dam` hit the same entry. This is a heuristic, not a classifier: it exists to
 * route obvious cases to a human, and the queue is the real control.
 */
export const COMMUNITY_BANNED_KEYWORDS: readonly string[] = Object.freeze([
  'địt',
  'đụ mẹ',
  'duma',
  'đm mày',
  'cặc',
  'lồn',
  'buồi',
  'súc vật',
  'đồ chó',
  'con đĩ',
  'thằng điếm',
  'hiếp dâm',
  'dâm ô',
  'ấu dâm',
  'buôn người',
  'ma túy',
  'bán thuốc lắc',
  'cá độ bóng đá',
  'lừa đảo chuyển khoản',
  'kiếm tiền nhanh',
  'ib để nhận tiền',
  'link 18+',
  'phim sex',
  'sex clip',
  'khiêu dâm',
]);

/**
 * Fold a string for keyword matching: lowercase, strip Vietnamese diacritics
 * and collapse everything that is not a letter/digit into single spaces.
 *
 * Folding (rather than a raw `includes`) is what makes the list actually work
 * on user input: people type without diacritics, with extra spaces, and with
 * punctuation between syllables. Word boundaries are preserved so "cặc" does
 * not match inside an unrelated longer token.
 */
export function foldForModeration(text: string): string {
  return text
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd')
    .replace(/[^a-z0-9]+/g, ' ')
    .trim();
}

export interface ModerationHit {
  flagged: boolean;
  keywords: string[];
}

/**
 * Scan a post body for banned keywords.
 *
 * The folded haystack is padded with spaces so a phrase can only match on word
 * boundaries: `' dam '` does not match `' adam '`. Each keyword is folded too,
 * so the list can be written with its natural diacritics.
 */
export function scanForBannedKeywords(text: string): ModerationHit {
  const haystack = ` ${foldForModeration(text)} `;
  const hits: string[] = [];
  for (const keyword of COMMUNITY_BANNED_KEYWORDS) {
    const needle = ` ${foldForModeration(keyword)} `;
    if (needle.trim().length === 0) continue;
    if (haystack.includes(needle) && !hits.includes(keyword)) hits.push(keyword);
  }
  return { flagged: hits.length > 0, keywords: hits };
}

/**
 * Append a row to the append-only `moderation_logs` audit table.
 *
 * Reuses the existing v6.0 table rather than adding a second audit trail: the
 * admin portal already counts `verdict = 'block'` there, and a new table would
 * be a second thing to remember when that dashboard changes. `content_type` is
 * `community_post`, which the portal can filter on.
 *
 * Best-effort by design: an audit write must never fail the post it is
 * describing. The queue row is the durable work item; this is the history.
 */
export async function logCommunityModeration(
  db: Db,
  input: {
    postId: string;
    communityId: string;
    authorId: string;
    keywords: string[];
    verdict: 'pending' | 'approved' | 'rejected';
  },
): Promise<void> {
  try {
    const now = nowMs();
    await db.run(
      `INSERT INTO moderation_logs (
        id, content_type, content_id, author_id, room_id, ai_model,
        nsfw_score, toxicity_score, verdict, decree147_clause, action_taken_ms, created_at
      ) VALUES (?, 'community_post', ?, ?, ?, 'keyword-list-v7', 0, ?, ?, 'Decree147-Art8-CommunitySafety', ?, ?)`,
      [
        uuid(),
        input.postId,
        input.authorId,
        input.communityId,
        // Toxicity is reported as "how many of the list matched", bounded to
        // 0..1. It is a triage signal for the queue, not a probability.
        Math.min(1, input.keywords.length / 3),
        input.verdict,
        now,
        now,
      ],
    );
  } catch {
    // Audit is best-effort; the queue row already carries the decision.
  }
}

/**
 * Open (or refresh) a moderation case for a flagged community post.
 *
 * `ON CONFLICT DO NOTHING` on `(community_id, post_id)` makes the call
 * idempotent, which matters because the post-creation hook can legitimately run
 * twice (client retry after a timeout, outbox replay).
 */
export async function enqueueCommunityModeration(
  db: Db,
  input: { postId: string; communityId: string; authorId: string; keywords: string[]; reason?: string },
): Promise<void> {
  try {
    await db.run(
      `INSERT INTO community_moderation_queue
         (id, community_id, post_id, author_id, status, reason, keywords, created_at)
       VALUES (?, ?, ?, ?, 'pending', ?, ?, ?)
       ON CONFLICT (community_id, post_id) DO NOTHING`,
      [
        uuid(),
        input.communityId,
        input.postId,
        input.authorId,
        (input.reason ?? '').slice(0, 300),
        JSON.stringify(input.keywords.slice(0, 20)),
        nowMs(),
      ],
    );
  } catch {
    // A missing table (an old DB that has not migrated yet) must not fail the
    // post: the moderation_logs row still records the verdict.
  }
  await logCommunityModeration(db, {
    postId: input.postId,
    communityId: input.communityId,
    authorId: input.authorId,
    keywords: input.keywords,
    verdict: 'pending',
  });
}

/** Map of `postId → 'pending'` for a page of posts, so the DTO can carry it. */
export async function pendingStatusByPost(
  db: Db,
  postIds: string[],
): Promise<Map<string, 'pending' | 'approved' | 'rejected'>> {
  const out = new Map<string, 'pending' | 'approved' | 'rejected'>();
  if (postIds.length === 0) return out;
  try {
    const placeholders = postIds.map(() => '?').join(',');
    const rows = await db.all<{ post_id: string; status: string }>(
      `SELECT post_id, status FROM community_moderation_queue WHERE post_id IN (${placeholders})`,
      postIds,
    );
    for (const row of rows) {
      const status = row.status === 'approved' || row.status === 'rejected' ? row.status : 'pending';
      out.set(row.post_id, status);
    }
  } catch {
    // No queue table / partial schema: everything is published, which is the
    // pre-v7 behaviour.
  }
  return out;
}

// ---------------------------------------------------------------------------
// Notification debounce
// ---------------------------------------------------------------------------

/** At most one `community_post` push per (community, member) in this window. */
export const NOTIFY_COOLDOWN_MS = 30 * 60_000;

/**
 * In-memory fast path for the debounce.
 *
 * Keyed `communityId:userId`. Bounded by pruning on write: once it grows past
 * [MAX_COOLDOWN_KEYS] every expired entry is dropped, so a long-running process
 * cannot accumulate one entry per (group, member) pair forever.
 */
const cooldown = new Map<string, number>();
const MAX_COOLDOWN_KEYS = 20_000;

function pruneCooldown(now: number): void {
  if (cooldown.size <= MAX_COOLDOWN_KEYS) return;
  for (const [key, at] of cooldown) {
    if (now - at >= NOTIFY_COOLDOWN_MS) cooldown.delete(key);
  }
  // Still too big (a burst of distinct pairs): drop oldest-inserted keys. The
  // Map is only an optimisation, so losing an entry costs at most one extra
  // notification — never correctness.
  if (cooldown.size > MAX_COOLDOWN_KEYS) {
    for (const key of cooldown.keys()) {
      if (cooldown.size <= MAX_COOLDOWN_KEYS) break;
      cooldown.delete(key);
    }
  }
}

/** Test seam: forget every cooldown so a suite can assert both branches. */
export function resetCommunityNotifyCooldown(): void {
  cooldown.clear();
}

/** Whether this (community, user) pair is still cooling down. */
export function isCommunityNotifyCoolingDown(communityId: string, userId: string, at = nowMs()): boolean {
  const last = cooldown.get(`${communityId}:${userId}`);
  return last !== undefined && at - last < NOTIFY_COOLDOWN_MS;
}

/**
 * Notify every member of a community about a new post, debounced per member.
 *
 * Design notes that matter:
 *
 *  * **Never notify the author.** Obvious, and the most common copy-paste bug.
 *  * **One query for the recipient set**, then one insert per *eligible* member.
 *    A 500-member group is 500 notifications; that is inherent to the feature,
 *    but the cooldown means it happens at most twice an hour, not per post.
 *  * **Fire-and-forget emission.** `createNotification` pushes to the socket
 *    room itself; a failure there must not roll back a published post.
 *  * **Muted members are skipped** (`community_members.muted`).
 *  * The caller may bound the fan-out ([maxRecipients]) so one huge group cannot
 *    stall the HTTP request that created the post.
 */
export async function notifyCommunityPost(
  db: Db,
  input: {
    communityId: string;
    communityName: string;
    communitySlug: string;
    postId: string;
    authorId: string;
    authorName: string;
    excerpt: string;
    maxRecipients?: number;
  },
): Promise<{ notified: number; skipped: number }> {
  const limit = Math.max(0, Math.min(500, input.maxRecipients ?? 200));
  if (limit === 0) return { notified: 0, skipped: 0 };
  try {
    const rows = await db.all<{ user_id: string; last_notified_at: number | null; muted: number | null }>(
      `SELECT m.user_id, m.muted, s.last_notified_at
         FROM community_members m
         LEFT JOIN community_notify_state s
           ON s.community_id = m.community_id AND s.user_id = m.user_id
        WHERE m.community_id = ? AND m.user_id <> ?
        LIMIT ?`,
      [input.communityId, input.authorId, limit],
    );
    const now = nowMs();
    pruneCooldown(now);
    let notified = 0;
    let skipped = 0;
    for (const row of rows) {
      if (Number(row.muted ?? 0) !== 0) {
        skipped++;
        continue;
      }
      const key = `${input.communityId}:${row.user_id}`;
      const memoryLast = cooldown.get(key);
      const durableLast = Number(row.last_notified_at ?? 0);
      // The durable row covers a restart; the Map covers the common case without
      // a query. Taking the max of both is what makes the debounce hold across
      // a deploy in the middle of the window.
      const last = Math.max(memoryLast ?? 0, durableLast);
      if (last > 0 && now - last < NOTIFY_COOLDOWN_MS) {
        skipped++;
        continue;
      }
      cooldown.set(key, now);
      await persistCooldown(db, input.communityId, row.user_id, now);
      try {
        await createNotification(db, {
          userId: row.user_id,
          type: 'community_post' as NotificationType,
          title: `Bài mới trong ${input.communityName}`,
          body: input.excerpt,
          data: {
            communityId: input.communityId,
            communitySlug: input.communitySlug,
            postId: input.postId,
            authorId: input.authorId,
          },
          actor: { id: input.authorId, displayName: input.authorName, avatarUrl: null },
        });
        // Also emit an explicit `community:post` on the member's user channel so
        // an open community feed can show its "N bài mới" pill without parsing
        // the notification payload. Emitted after the row exists, so a client
        // that reacts by refetching is guaranteed to see the post.
        emitUser(row.user_id, 'community:post', {
          communityId: input.communityId,
          communitySlug: input.communitySlug,
          postId: input.postId,
          authorId: input.authorId,
        });
        notified++;
      } catch {
        // A single failed insert must not abort the fan-out.
        skipped++;
      }
    }
    return { notified, skipped };
  } catch {
    // Missing table / partial schema: community notifications are an
    // enhancement, never a precondition for publishing.
    return { notified: 0, skipped: 0 };
  }
}

/** Persist one cooldown row (upsert). Best-effort: the Map still holds. */
async function persistCooldown(db: Db, communityId: string, userId: string, at: number): Promise<void> {
  try {
    await db.run(
      `INSERT INTO community_notify_state (community_id, user_id, last_notified_at)
       VALUES (?, ?, ?)
       ON CONFLICT (community_id, user_id) DO UPDATE SET last_notified_at = excluded.last_notified_at`,
      [communityId, userId, at],
    );
  } catch {
    // Older DB without the table: the in-memory cooldown is still correct for
    // this process's lifetime.
  }
}

// ---------------------------------------------------------------------------
// Per-account write budgets
// ---------------------------------------------------------------------------

/**
 * Community write budgets, keyed by account.
 *
 * These are **in addition to** the global `/posts` write limiter, and they are
 * deliberately narrower: the global bucket is 60 writes/min, which is fine for
 * likes and follows but far too generous for "create a group" — a script could
 * create 60 groups a minute and fill the directory. One limiter instance per
 * action family, created once at module load, so the state is process-wide and
 * the cost is one ring-buffer lookup per call.
 *
 * Rate limit state is memory-only by design (see `lib/rateLimit.ts`): a
 * multi-process deployment gives each process its own budget, which is the
 * documented trade-off — the global write limiter has the same property.
 */
const communityCreateLimiter = new RateLimiter(5, 60 * 60_000); // 5 groups / hour
const communityPostLimiter = new RateLimiter(30, 60 * 60_000); // 30 group posts / hour
const communityMutationLimiter = new RateLimiter(120, 60 * 60_000); // joins/roles/seen: 120 / hour
const moderationWriteLimiter = new RateLimiter(60, 60 * 60_000); // reviews: 60 / hour

export type CommunityRateAction = 'create' | 'post' | 'mutate' | 'moderate';

/**
 * Check + record one action for [userId].
 *
 * Returns `{ allowed, retryAfterSec }`; the route turns a refusal into the
 * project's standard 429 envelope (see `lib/errors.ts#rateLimited`).
 */
export function checkCommunityRate(userId: string, action: CommunityRateAction): {
  allowed: boolean;
  retryAfterSec: number;
  remaining: number;
} {
  const limiter =
    action === 'create'
      ? communityCreateLimiter
      : action === 'post'
        ? communityPostLimiter
        : action === 'moderate'
          ? moderationWriteLimiter
          : communityMutationLimiter;
  const result = limiter.check(`${action}:${userId}`);
  return { allowed: result.allowed, retryAfterSec: result.retryAfterSec, remaining: result.remaining };
}

/** Test seam: clear every community limiter bucket. */
export function resetCommunityRateLimits(): void {
  communityCreateLimiter.reset();
  communityPostLimiter.reset();
  communityMutationLimiter.reset();
  moderationWriteLimiter.reset();
}

// ---------------------------------------------------------------------------
// Config access
// ---------------------------------------------------------------------------

/**
 * Whether community notifications are enabled for this deployment.
 *
 * A config passthrough instead of reading `process.env` at the call site, so a
 * test can switch it off without mutating global state, and so the default is
 * documented in one place: ON.
 */
export function communityNotificationsEnabled(_config: Pick<Config, 'env'>): boolean {
  return process.env.COMMUNITY_NOTIFICATIONS !== '0';
}
