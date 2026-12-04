/**
 * v5.1.0 — the **community** grid: a public discovery surface, Instagram-style.
 *
 * Why a separate module from `socialFeed.ts`
 * -----------------------------------------
 * "For you" answers *what should I read next*: a ranked, text-first stream the
 * reader scrolls card by card. The community grid answers *what is happening
 * out there*: a dense photo grid where the reader scans thumbnails and opens
 * one. They rank differently (a grid needs media and rewards shares), page
 * differently (a grid wants a fixed page size, not a diversity rule) and are
 * shaped differently on the client. Bending one into the other would mean a
 * pile of `if (grid)` branches in the hottest read path in the app.
 *
 * Ranking
 * -------
 *     score = (likes*w1 + comments*w2 + shares*w3) / (hours + 2)^gravity
 *
 * The weights live in `config` (COMMUNITY_RANK_*) so tuning is an env change
 * rather than a deploy. Only posts that carry media are eligible — a text-only
 * post has nothing to show in a grid — and only `public`, non-archived rows, so
 * a followers-only post can never leak into a discovery surface.
 *
 * Paging
 * ------
 * Cursor-based, never offset: the cursor carries `(score, id)` of the last row,
 * which is stable while people keep liking posts in front of the reader. An
 * offset cursor would skip or repeat rows every time the ranking shifted.
 */
import type { Db } from '../db/types.ts';
import type { Config } from '../config.ts';
import { nowMs } from '../lib/clock.ts';
import { badRequest } from '../lib/errors.ts';
import { loadPostDtos, type PostDto, type PostRow } from '../lib/shapes.ts';
import { parsePageQuery } from '../lib/validate.ts';
import { attachPostMentions } from './mentions.ts';
import { attachPolls } from './socialPolls.ts';

export interface CommunityGridItem extends PostDto {
  /** Exposed so the client can sort/label without recomputing the formula. */
  score: number;
}

export interface CommunityGridPage {
  items: CommunityGridItem[];
  nextCursor: string | null;
}

interface GridCursor {
  /** Last row's score. */
  k: number;
  /** Last row's `created_at` — the second tie-break, and the reason `k` alone
   *  is not enough: an unliked grid is all-zero scores, so `id` would be the
   *  only discriminator and would reorder the whole page. */
  t: number;
  id: string;
  /** Wall-clock anchor from page 1 so time decay does not shift scores across pages. */
  asOf?: number;
}

function encodeCursor(cursor: GridCursor): string {
  return Buffer.from(JSON.stringify(cursor), 'utf8').toString('base64url');
}

function decodeCursor(raw: string | null): GridCursor | null {
  if (!raw) return null;
  try {
    const parsed = JSON.parse(Buffer.from(raw, 'base64url').toString('utf8')) as Partial<GridCursor>;
    if (
      typeof parsed.k !== 'number' ||
      typeof parsed.t !== 'number' ||
      typeof parsed.id !== 'string' ||
      !parsed.id
    ) {
      throw new Error('bad');
    }
    return {
      k: parsed.k,
      t: parsed.t,
      id: parsed.id,
      ...(typeof parsed.asOf === 'number' && Number.isFinite(parsed.asOf) ? { asOf: parsed.asOf } : {}),
    };
  } catch {
    throw badRequest('cursor không hợp lệ');
  }
}

export interface RankWeights {
  likes: number;
  comments: number;
  shares: number;
  gravity: number;
}

/** Pure scoring function — exported so the test can pin the exact numbers. */
export function gridScore(
  input: { likes: number; comments: number; shares: number; ageMs: number },
  weights: RankWeights,
): number {
  const hours = Math.max(0, input.ageMs) / 3_600_000;
  const heat = input.likes * weights.likes + input.comments * weights.comments + input.shares * weights.shares;
  return heat / Math.pow(hours + 2, weights.gravity);
}

/** How far back the grid looks. Older posts stay reachable through a cursor. */
export const GRID_WINDOW_DAYS = 30;

/**
 * `GET /feed/community?cursor=&limit=`
 *
 * Scoring happens in JS over a bounded candidate window rather than in SQL:
 * the score depends on the wall clock, and `POWER()` is not portable between
 * SQLite and PostgreSQL. The window is one page's worth of extra work, capped
 * so a deep cursor cannot turn into a table scan.
 */
/**
 * Does this post's caption carry the given hashtag?
 *
 * Word-boundary aware, diacritic-insensitive and case-insensitive: `#Tết` must
 * match `#tet` and `#TẾT`, but `#tet` must NOT match `#tetris`. Done in JS rather
 * than SQL because the caption is free text and a `LIKE '%#x%'` would need a
 * per-dialect escape for no gain at this candidate-window size.
 */
function matchesHashtag(row: PostRow, tag: string): boolean {
  const folded = foldTag(tag);
  if (folded.length === 0) return true;
  const caption = String((row as unknown as { content?: string | null }).content ?? (row as unknown as { caption?: string | null }).caption ?? '');
  const hay = ` ${caption.toLowerCase()} `;
  // Match `#tag` where the next character is not a letter/digit.
  const re = new RegExp(`#\\s*${folded.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}(?![\\p{L}\\p{N}_])`, 'iu');
  if (re.test(hay)) return true;
  // Fall back to a diacritic-folded comparison for tags typed without accents.
  const foldedHay = hay
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd');
  return foldedHay.includes(`# ${folded}`) || foldedHay.includes(`#${folded}`);
}

/** Lowercase + strip Vietnamese diacritics, for hashtag comparison. */
function foldTag(tag: string): string {
  return tag
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd');
}
export async function communityGrid(
  db: Db,
  config: Pick<
    Config,
    'communityRankLikes' | 'communityRankComments' | 'communityRankShares' | 'communityRankGravity'
  >,
  viewerId: string | null,
  query: Record<string, unknown>,
): Promise<CommunityGridPage> {
  const { limit, cursor: rawCursor } = parsePageQuery(query, 24, 60);
  const cursor = decodeCursor(rawCursor);
  const weights: RankWeights = {
    likes: config.communityRankLikes,
    comments: config.communityRankComments,
    shares: config.communityRankShares,
    gravity: config.communityRankGravity,
  };
  const now = nowMs();
  const asOf =
    cursor?.asOf !== undefined && cursor.asOf <= now && now - cursor.asOf <= 86_400_000
      ? cursor.asOf
      : now;
  const since = now - GRID_WINDOW_DAYS * 86_400_000;
  const candidateLimit = Math.min(400, Math.max(120, limit * 8));

  // ---- v7.0 filters --------------------------------------------------------
  // `communitySlug` scopes the grid to one group; `hashtag` to a topic. Both are
  // opt-in: with neither, this is exactly the v5.1 public discovery grid.
  //
  // NOTE the media-only predicate below is relaxed when a community scopes the
  // grid: a group's feed is about what its members *said*, and a discussion post
  // with no photo is the normal case there. The public Discover grid keeps the
  // original media-only rule, because that surface is a photo wall by design.
  const scopeSlugRaw = typeof query.communitySlug === 'string' ? query.communitySlug.trim() : '';
  const hashtagRaw = typeof query.hashtag === 'string' ? query.hashtag.trim().replace(/^#/, '') : '';
  const mediaType = typeof query.mediaType === 'string' ? query.mediaType.trim().toLowerCase() : 'all';
  const filter = typeof query.filter === 'string' && query.filter.trim().toLowerCase() === 'following' ? 'following' : 'all';
  const scoped = scopeSlugRaw.length > 0;

  const conditions: string[] = [
    'p.deleted = 0',
    'p.archived_at IS NULL',
    'p.created_at >= ?',
    `NOT EXISTS (
       SELECT 1 FROM community_moderation_queue cmq
        WHERE cmq.post_id = p.id AND cmq.status IN ('pending', 'rejected')
     )`,
  ];
  const params: Array<string | number> = [since];

  if (filter === 'following' && viewerId) {
    conditions.push('(p.author_id = ? OR p.author_id IN (SELECT following_id FROM follows WHERE follower_id = ?))');
    params.push(viewerId, viewerId);
  } else {
    conditions.push("COALESCE(p.visibility, 'public') = 'public'");
  }

  if (viewerId) {
    conditions.push('p.author_id NOT IN (SELECT blocked_id FROM blocks WHERE blocker_id = ?)');
    conditions.push('p.author_id NOT IN (SELECT blocker_id FROM blocks WHERE blocked_id = ?)');
    params.push(viewerId, viewerId);
  }

  let communityId: string | null = null;
  if (scoped) {
    const community = await db.one<{ id: string; is_public: number; owner_id: string }>(
      'SELECT id, is_public, owner_id FROM communities WHERE slug = ? OR id = ?',
      [scopeSlugRaw.toLowerCase(), scopeSlugRaw],
    );
    if (!community) return { items: [], nextCursor: null };
    if (Number(community.is_public ?? 1) === 0) {
      const isMember =
        viewerId &&
        (community.owner_id === viewerId ||
          Boolean(
            await db.one('SELECT 1 AS x FROM community_members WHERE community_id = ? AND user_id = ?', [
              community.id,
              viewerId,
            ]),
          ));
      if (!isMember) return { items: [], nextCursor: null };
    }
    communityId = community.id;
    conditions.push('p.community_id = ?');
    params.push(communityId);
  } else {
    conditions.push(
      `(p.community_id IS NULL OR NOT EXISTS (
          SELECT 1 FROM communities c WHERE c.id = p.community_id AND c.is_public = 0
        ))`,
    );
  }

  if (!scoped) {
    // Public grid: media only, as before, unless the caller explicitly asks for
    // one media type (a video tab on Discover).
    if (mediaType === 'video') {
      conditions.push("p.image_urls IS NULL OR p.image_urls = '[]'");
    } else {
      conditions.push('p.image_urls IS NOT NULL');
      conditions.push("p.image_urls <> '[]'");
    }
  } else if (mediaType === 'image') {
    conditions.push('p.image_urls IS NOT NULL');
    conditions.push("p.image_urls <> '[]'");
  } else if (mediaType === 'video') {
    conditions.push("(p.image_urls IS NULL OR p.image_urls = '[]')");
  }

  // +1 row so `hasMore` is exact rather than inferred from a full page.
  const rows = await db.all<PostRow>(
    `SELECT p.* FROM posts p
      WHERE ${conditions.join(' AND ')}
      ORDER BY p.created_at DESC, p.id DESC
      LIMIT ?`,
    [...params, candidateLimit],
  );

  // Hashtag filter runs in JS: the caption is free text, and a SQL `LIKE` on it
  // would need a per-dialect escape for `%`/`_` for no measurable gain at the
  // candidate-window size this query already bounds.
  const hashtagFiltered = hashtagRaw
    ? rows.filter((row) => matchesHashtag(row, hashtagRaw))
    : rows;

  const scored = hashtagFiltered
    .map((row) => ({
      row,
      score: gridScore(
        {
          likes: Number(row.like_count ?? 0),
          comments: Number(row.comment_count ?? 0),
          shares: Number(row.share_count ?? 0),
          ageMs: asOf - Number(row.created_at),
        },
        weights,
      ),
    }))
    // Stable ordering: score, then recency, then id — identical across drivers.
    .sort((a, b) => {
      if (b.score !== a.score) return b.score - a.score;
      const at = Number(a.row.created_at);
      const bt = Number(b.row.created_at);
      if (bt !== at) return bt - at;
      return a.row.id < b.row.id ? 1 : -1;
    });

  let startIndex = 0;
  if (cursor) {
    // "Strictly after the cursor" under `(score DESC, created_at DESC, id DESC)`.
    // All three components must agree, in that order — comparing only the score
    // and the id silently drops every row that ties on score but is newer than
    // the cursor's row, which on a grid nobody has liked yet is *all of them*.
    const after = (entry: (typeof scored)[number]): boolean => {
      if (entry.row.id === cursor.id) return false;
      if (entry.score < cursor.k - 1e-9) return true;
      if (entry.score > cursor.k + 1e-9) return false;
      const at = Number(entry.row.created_at);
      if (at < cursor.t) return true;
      if (at > cursor.t) return false;
      return entry.row.id < cursor.id;
    };
    startIndex = scored.findIndex(after);
    if (startIndex < 0) return { items: [], nextCursor: null };
  }

  const page = scored.slice(startIndex, startIndex + limit);
  if (page.length === 0) return { items: [], nextCursor: null };

  // One batch hydrate for the whole page, then re-apply the ranking order.
  const dtos = await attachPostMentions(
    db,
    await loadPostDtos(
      db,
      page.map((entry) => entry.row),
      viewerId,
    ),
  );
  await attachPolls(db, dtos, viewerId);
  const byId = new Map(dtos.map((dto) => [dto.id, dto]));

  const items: CommunityGridItem[] = [];
  for (const entry of page) {
    const dto = byId.get(entry.row.id);
    if (dto && !dto.isLocked) items.push({ ...dto, score: entry.score });
  }

  const hasMore = startIndex + limit < scored.length;
  const last = page[page.length - 1];
  return {
    items,
    nextCursor:
      hasMore && last
        ? encodeCursor({ k: last.score, t: Number(last.row.created_at), id: last.row.id, asOf })
        : null,
  };
}
