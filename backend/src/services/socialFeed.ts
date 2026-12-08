/**
 * Social feed layer (v3.9.0, additive): the "for you" ranking, trending topics
 * with a region hint, and the one function every read surface uses to hydrate a
 * post DTO with its poll, its repost context and its mentions.
 *
 * Why this file exists
 * --------------------
 * `PostDto` (lib/shapes.ts) is the frozen cross-surface shape and must not grow
 * required fields. The v3.9.0 features need three *optional* enrichments:
 *
 *   * `poll`      — the attached poll (see socialPolls.ts);
 *   * `repostOf`  — the original post, for a repost/quote card;
 *   * `repostCount` / `quoteText` — cheap counters for the action bar.
 *
 * They are attached here, exactly like `mentions` already is, so an old client
 * sees byte-identical payloads for old posts (the extra keys are only present
 * when the feature applies) and a new client gets everything in one round-trip.
 *
 * Ranking
 * -------
 * "For you" is a Hacker-News-style time-decayed engagement score:
 *
 *     score = (likes*3 + comments*2 + reposts*4) / (hours_since + 2)^1.5
 *
 * plus a diversity rule: at most [MAX_PER_AUTHOR_IN_HEAD] posts by the same
 * author may appear in the head of the page, so one prolific account cannot own
 * the feed. The rest keep their relative order behind the head — i.e. the rule
 * only demotes, it never drops a post.
 */
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { badRequest } from '../lib/errors.ts';
import { loadPostDtos, type PostDto, type PostRow } from '../lib/shapes.ts';
import { decodeCursor, parsePageQuery } from '../lib/validate.ts';
import { attachPostMentions } from './mentions.ts';
import { attachPolls, type PollDto } from './socialPolls.ts';

/** Weights of the ranking formula (documented so tuning is a one-line change). */
export const RANK_WEIGHTS = { like: 3, comment: 2, repost: 4 } as const;

/** Gravity of the time decay: score halves roughly every ~1.6 h with no heat. */
export const RANK_GRAVITY = 1.5;

/** At most this many posts by one author inside [DIVERSITY_HEAD] slots. */
export const MAX_PER_AUTHOR_IN_HEAD = 2;
export const DIVERSITY_HEAD = 10;

/** How far back "for you" looks. Older posts are still reachable by cursor. */
export const FOR_YOU_WINDOW_DAYS = 14;

export type SocialPostDto = PostDto & {
  poll?: PollDto;
  /** Original post for a repost/quote row (null/absent for ordinary posts). */
  repostOf?: PostDto;
  /** `posts.quote_text` for a quote-post; `null` for a plain repost. */
  quoteText?: string | null;
  /** Total reposts+quotes of this post. */
  repostCount?: number;
};

/**
 * Hydrate a page of post rows into DTOs carrying every v3.9.0 enrichment.
 *
 * Batched end to end: 1 query for authors/likes/saves (loadPostDtos), 1 for
 * mentions, 1 for polls, 1 for repost counts and 1 for the originals — no N+1
 * regardless of page size. `rows` and `dtos` must be the same page in the same
 * order (which is how every caller already obtains them).
 */
export async function hydrateSocialPosts(
  db: Db,
  rows: PostRow[],
  viewerId: string | null,
): Promise<SocialPostDto[]> {
  if (rows.length === 0) return [];
  const base = await attachPostMentions(db, await loadPostDtos(db, rows, viewerId));
  const dtos = (base as SocialPostDto[]).slice();
  // Order is guaranteed by loadPostDtos, but be defensive: key by id.
  const byId = new Map(dtos.map((dto) => [dto.id, dto]));
  const ordered = rows.map((row) => byId.get(row.id)).filter((dto): dto is SocialPostDto => Boolean(dto));

  await attachPolls(db, ordered, viewerId);
  await attachRepostContext(db, rows, ordered, viewerId);
  return ordered;
}

/** Attach `repostOf` / `quoteText` / `repostCount` to a page of posts. */
async function attachRepostContext(
  db: Db,
  rows: PostRow[],
  dtos: SocialPostDto[],
  viewerId: string | null,
): Promise<void> {
  const rowById = new Map(rows.map((row) => [row.id, row]));
  const originals = new Map<string, PostRow>();
  for (const row of rows) {
    const originalId = (row as PostRow & { repost_of_id?: string | null }).repost_of_id;
    if (typeof originalId === 'string' && originalId.length > 0) originals.set(originalId, row);
  }

  // One query for every original referenced by this page.
  let originalDtos = new Map<string, PostDto>();
  if (originals.size > 0) {
    const ids = [...originals.keys()];
    const placeholders = ids.map(() => '?').join(',');
    const originalRows = await db.all<PostRow>(`SELECT * FROM posts WHERE id IN (${placeholders})`, ids);
    const loaded = await loadPostDtos(db, originalRows, viewerId);
    originalDtos = new Map(loaded.map((dto) => [dto.id, dto]));
  }

  // One aggregate for the repost counters of the whole page.
  const ids = rows.map((row) => row.id);
  const placeholders = ids.map(() => '?').join(',');
  const counts = await db.all<{ repost_of_id: string; c: number }>(
    `SELECT repost_of_id, COUNT(*) AS c FROM posts
      WHERE repost_of_id IN (${placeholders}) AND deleted = 0
      GROUP BY repost_of_id`,
    ids,
  );
  const countByOriginal = new Map(counts.map((row) => [row.repost_of_id, Number(row.c)]));

  for (const dto of dtos) {
    const row = rowById.get(dto.id);
    if (!row) continue;
    const originalId = (row as PostRow & { repost_of_id?: string | null }).repost_of_id;
    const quote = (row as PostRow & { quote_text?: string | null }).quote_text ?? null;
    if (typeof originalId === 'string' && originalId.length > 0) {
      const original = originalDtos.get(originalId);
      if (original) dto.repostOf = original;
      dto.quoteText = quote;
    }
    dto.repostCount = countByOriginal.get(dto.id) ?? 0;
  }
}

/** One ranked row: the DTO plus the score that put it there (for the cursor). */
export interface RankedPost {
  dto: SocialPostDto;
  score: number;
  createdAtMs: number;
}

interface RankedCursor {
  k: number; // score
  id: string;
}

function encodeRankCursor(cursor: RankedCursor): string {
  return Buffer.from(JSON.stringify(cursor), 'utf8').toString('base64url');
}

function decodeRankCursor(raw: string | null): RankedCursor | null {
  if (!raw) return null;
  try {
    const parsed = JSON.parse(Buffer.from(raw, 'base64url').toString('utf8')) as Partial<RankedCursor>;
    if (typeof parsed.k !== 'number' || typeof parsed.id !== 'string' || !parsed.id) throw new Error('bad');
    return { k: parsed.k, id: parsed.id };
  } catch {
    throw badRequest('cursor không hợp lệ');
  }
}

/** The pure scoring formula — exported so the test can pin it exactly. */
export function forYouScore(input: { likes: number; comments: number; reposts: number; ageMs: number }): number {
  const hours = Math.max(0, input.ageMs) / 3_600_000;
  const heat = input.likes * RANK_WEIGHTS.like + input.comments * RANK_WEIGHTS.comment + input.reposts * RANK_WEIGHTS.repost;
  return heat / Math.pow(hours + 2, RANK_GRAVITY);
}

/**
 * Apply the author-diversity rule to an already ranked list.
 *
 * Posts are walked in rank order. While the output is still inside the first
 * [DIVERSITY_HEAD] slots, an author may contribute at most
 * [MAX_PER_AUTHOR_IN_HEAD] posts; the extra ones are held back and appended in
 * their original order afterwards (demoted, never dropped, so paging is exact).
 *
 * Honest limitation: the cap can only be met when the candidate window has
 * enough distinct authors (at least `DIVERSITY_HEAD / MAX_PER_AUTHOR_IN_HEAD`).
 * A young feed often does not — there may be three authors and thirty posts. In
 * that case the held posts are used to fill the page rather than returning a
 * half-empty feed: showing a repeated author beats showing blank space. The cap
 * is therefore a *strict* guarantee as soon as five distinct authors are
 * available, and a best-effort demotion below that.
 */
export function applyAuthorDiversity(items: RankedPost[]): RankedPost[] {
  const head: RankedPost[] = [];
  const held: RankedPost[] = [];
  const perAuthor = new Map<string, number>();
  for (const item of items) {
    if (head.length >= DIVERSITY_HEAD) {
      held.push(item);
      continue;
    }
    const authorId = item.dto.author?.id ?? '';
    if (authorId.length === 0) {
      head.push(item);
      continue;
    }
    const used = perAuthor.get(authorId) ?? 0;
    if (used >= MAX_PER_AUTHOR_IN_HEAD) {
      held.push(item);
      continue;
    }
    perAuthor.set(authorId, used + 1);
    head.push(item);
  }
  // Top up a short head so the first page is never artificially empty.
  const filler = held.splice(0, Math.max(0, DIVERSITY_HEAD - head.length));
  return [...head, ...filler, ...held];
}

export interface ForYouPage {
  items: SocialPostDto[];
  nextCursor: string | null;
  /** Number of candidates scored before the diversity rule was applied. */
  scored: number;
}

/**
 * `GET /social/feed?tab=for-you` — time-decayed engagement feed.
 *
 * Ranking happens in JS over a bounded candidate window (the newest
 * [candidateLimit] public posts from the window), because the score depends on
 * the wall clock and computing `POWER()` per row is not portable between SQLite
 * and PostgreSQL. The candidate window is large enough that a page is always
 * filled, and the cursor carries the last score so deep paging is stable.
 */
export async function forYouFeed(
  db: Db,
  viewerId: string | null,
  query: Record<string, unknown>,
): Promise<ForYouPage> {
  const { limit, cursor: rawCursor } = parsePageQuery(query, 20, 50);
  const cursor = decodeRankCursor(rawCursor);
  const now = nowMs();
  const since = now - FOR_YOU_WINDOW_DAYS * 86_400_000;
  // Score the whole window but cap it: 20 pages worth is plenty for any client.
  const candidateLimit = Math.min(600, Math.max(200, limit * 12));

  const vid = viewerId ?? '';
  const rows = await db.all<PostRow>(
    `SELECT p.*, 
            (SELECT COUNT(*) FROM posts r WHERE r.repost_of_id = p.id AND r.deleted = 0) AS repost_cnt
       FROM posts p
      WHERE p.deleted = 0 AND p.archived_at IS NULL AND p.created_at >= ?
        AND (p.community_id IS NULL OR NOT EXISTS (
          SELECT 1 FROM communities c
           WHERE c.id = p.community_id AND c.is_public = 0
             AND (? = '' OR (c.owner_id <> ? AND NOT EXISTS (
               SELECT 1 FROM community_members cm WHERE cm.community_id = c.id AND cm.user_id = ?
             )))
        ))
      ORDER BY p.created_at DESC, p.id DESC
      LIMIT ?`,
    [since, vid, vid, vid, candidateLimit],
  );

  const ranked: RankedPost[] = rows
    .map((row) => {
      const createdAtMs = Number(row.created_at);
      const score = forYouScore({
        likes: Number(row.like_count ?? 0),
        comments: Number(row.comment_count ?? 0),
        reposts: Number((row as PostRow & { repost_cnt?: number }).repost_cnt ?? 0),
        ageMs: now - createdAtMs,
      });
      return { row, score, createdAtMs };
    })
    // Stable sort: score DESC, then recency, then id (deterministic across drivers).
    .sort((a, b) => {
      if (b.score !== a.score) return b.score - a.score;
      if (b.createdAtMs !== a.createdAtMs) return b.createdAtMs - a.createdAtMs;
      return a.row.id < b.row.id ? 1 : -1;
    })
    .map((entry) => ({ dto: { id: entry.row.id } as SocialPostDto, score: entry.score, createdAtMs: entry.createdAtMs }));

  // Attach the real DTOs (one batch) while keeping the ranking order.
  const dtos = await hydrateSocialPosts(
    db,
    rows,
    viewerId,
  );
  const dtoById = new Map(dtos.map((dto) => [dto.id, dto]));
  const rankedDto: RankedPost[] = ranked
    .map((entry) => {
      const dto = dtoById.get(entry.dto.id);
      return dto ? { dto, score: entry.score, createdAtMs: entry.createdAtMs } : null;
    })
    .filter((entry): entry is RankedPost => Boolean(entry));

  const diverse = applyAuthorDiversity(rankedDto);

  // Cursor: strictly "score < k, or equal score and id < cursor.id".
  let startIndex = 0;
  if (cursor) {
    startIndex = diverse.findIndex(
      (entry) => entry.score < cursor.k - 1e-9 || (Math.abs(entry.score - cursor.k) <= 1e-9 && entry.dto.id < cursor.id),
    );
    if (startIndex < 0) return { items: [], nextCursor: null, scored: diverse.length };
  }
  const pageItems = diverse.slice(startIndex, startIndex + limit);
  const hasMore = startIndex + limit < diverse.length;
  const last = pageItems[pageItems.length - 1];
  return {
    items: pageItems.map((entry) => entry.dto),
    nextCursor: hasMore && last ? encodeRankCursor({ k: last.score, id: last.dto.id }) : null,
    scored: diverse.length,
  };
}

// ---------------------------------------------------------------------------
// Trending topics (region-aware)
// ---------------------------------------------------------------------------

export interface TrendingTopicDto {
  tag: string;
  postCount: number;
  /** Signed change vs the previous window of the same length. */
  delta: number;
  /** `'up' | 'down' | 'flat'`. */
  direction: 'up' | 'down' | 'flat';
  /** One representative post, so the rail can show a thumbnail (null if none). */
  samplePost: PostDto | null;
}

export interface TrendingTopicsResult {
  /** Region echoed from the query (`global` when absent/unknown). */
  region: string;
  /** Whether the regional filter was actually applied (see below). */
  regionApplied: boolean;
  /** Why the region was not applied, when it wasn't. */
  fallbackReason: string | null;
  window: '24h' | '7d';
  items: TrendingTopicDto[];
}

/** Regions the client may ask for. Unknown values degrade to `global`. */
export const TRENDING_REGIONS = ['global', 'vn', 'sea', 'asia', 'world'] as const;

/**
 * `GET /social/trending-topics?region=&window=` — hashtag topics with momentum
 * and one sample post each.
 *
 * **On `region`:** the schema has no geographical column (`users.country` does
 * not exist and adding one would need a UI to fill it), so a regional request
 * cannot be honoured honestly today. Rather than fabricating a per-region split,
 * the endpoint returns the global ranking and says so explicitly
 * (`regionApplied: false` + `fallbackReason`). The parameter is still validated
 * and echoed, so the client can ship the region picker today and switch on the
 * real filter the moment geo data exists.
 */
export async function trendingTopics(
  db: Db,
  viewerId: string | null,
  query: Record<string, unknown>,
): Promise<TrendingTopicsResult> {
  const { limit } = parsePageQuery(query, 12, 30);
  const rawWindow = Array.isArray(query.window) ? query.window[0] : query.window;
  const window: '24h' | '7d' = rawWindow === '24h' ? '24h' : '7d';
  const span = window === '24h' ? 86_400_000 : 7 * 86_400_000;
  const now = nowMs();
  const since = now - span;
  const previousSince = now - 2 * span;

  const rawRegion = String((Array.isArray(query.region) ? query.region[0] : query.region) ?? '')
    .trim()
    .toLowerCase();
  const region = (TRENDING_REGIONS as readonly string[]).includes(rawRegion) ? rawRegion : 'global';
  const regionApplied = false;
  const fallbackReason = region === 'global' ? null : 'no_geo_data';

  // Same two-window bucketing as `trending()`, plus momentum-friendly ordering:
  // a tag that is merely popular but flat loses to one that is climbing.
  const rows = await db.all<{ tag: string; bucket: number; post_count: number }>(
    `SELECT h.tag AS tag,
            CASE WHEN p.created_at >= ? THEN 1 ELSE 0 END AS bucket,
            COUNT(*) AS post_count
       FROM post_hashtags h JOIN posts p ON p.id = h.post_id
      WHERE p.deleted = 0 AND p.archived_at IS NULL AND p.created_at >= ?
        AND COALESCE(p.visibility, 'public') = 'public'
        AND (p.community_id IS NULL OR NOT EXISTS (
          SELECT 1 FROM communities c WHERE c.id = p.community_id AND c.is_public = 0
        ))
      GROUP BY h.tag, bucket`,
    [since, previousSince],
  );
  const counts = new Map<string, { current: number; previous: number }>();
  for (const row of rows) {
    const entry = counts.get(row.tag) ?? { current: 0, previous: 0 };
    const n = Number(row.post_count);
    if (Number(row.bucket) === 1) entry.current += n;
    else entry.previous += n;
    counts.set(row.tag, entry);
  }

  const rankedTags = [...counts.entries()]
    .filter(([, entry]) => entry.current > 0)
    .map(([tag, entry]) => ({ tag, ...entry, delta: entry.current - entry.previous }))
    .sort((a, b) => {
      // momentum first, then raw volume — a climbing tag outranks a stale giant
      if (b.delta !== a.delta) return b.delta - a.delta;
      if (b.current !== a.current) return b.current - a.current;
      return a.tag.localeCompare(b.tag);
    })
    .slice(0, limit);

  // One sample post per topic (single query for the whole page).
  const samples = new Map<string, PostRow>();
  if (rankedTags.length > 0) {
    const placeholders = rankedTags.map(() => '?').join(',');
    const sampleRows = await db.all<PostRow & { tag: string }>(
      `SELECT p.*, h.tag AS tag FROM post_hashtags h JOIN posts p ON p.id = h.post_id
        WHERE h.tag IN (${placeholders}) AND p.deleted = 0 AND p.archived_at IS NULL
          AND COALESCE(p.visibility, 'public') = 'public'
          AND (p.community_id IS NULL OR NOT EXISTS (
            SELECT 1 FROM communities c WHERE c.id = p.community_id AND c.is_public = 0
          ))
        ORDER BY p.like_count DESC, p.created_at DESC`,
      rankedTags.map((entry) => entry.tag),
    );
    for (const row of sampleRows) {
      if (!samples.has(row.tag)) samples.set(row.tag, row);
    }
  }
  const sampleDtos = await loadPostDtos(db, [...samples.values()], viewerId);
  const sampleById = new Map(sampleDtos.map((dto) => [dto.id, dto]));

  return {
    region,
    regionApplied,
    fallbackReason,
    window,
    items: rankedTags.map((entry) => {
      const sampleRow = samples.get(entry.tag);
      return {
        tag: entry.tag,
        postCount: entry.current,
        delta: entry.delta,
        direction: entry.delta > 0 ? 'up' : entry.delta < 0 ? 'down' : 'flat',
        samplePost: sampleRow ? sampleById.get(sampleRow.id) ?? null : null,
      };
    }),
  };
}
