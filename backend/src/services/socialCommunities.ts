/**
 * Community groups (v3.9.0, additive) — "nhóm cộng đồng".
 *
 * A community is a public space with its own post feed, the biggest social
 * primitive that was still missing. Tables (`communities`, `community_members`)
 * already exist in the migration; this service adds the behaviour on top.
 *
 * Design notes
 * ------------
 *  - **Slug is the public key.** `/communities/:slug` stays stable across a
 *    rename; the id stays internal.
 *  - **Membership is a row, the counter is denormalised.** `communities.member_count`
 *    is always updated in the same transaction as `community_members`, so the
 *    list page is one query.
 *  - **Ownership is explicit.** The creator is inserted as `role='owner'`; the
 *    owner cannot leave without transferring (409) and an admin may still
 *    delete the community.
 *  - **Posting is member-only** and only for `is_public = 1`. Posts carry
 *    `community_id`, so the group's feed is a plain indexed filter.
 *  - Everything is bounded (name ≤ 60, description ≤ 500, max 200 communities
 *    per owner) and no query is N+1: list pages batch the owner + membership
 *    lookups.
 */
import type { Db } from '../db/types.ts';
import { getConfig } from '../config.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { badRequest, conflict, forbidden, notFound } from '../lib/errors.ts';
import { slug as slugify, uuid } from '../lib/ids.ts';
import { isAdmin } from '../lib/roles.ts';
import { sanitizeText } from '../lib/sanitize.ts';
import { isSafeMediaUrlString } from '../lib/ssrf.ts';
import { decodeCursor, encodeCursor, parsePageQuery } from '../lib/validate.ts';
import {
  decodeCommunityCursor,
  encodeCommunityCursor,
  likePattern,
  normalizeSearchTerm,
} from './communitySafety.ts';
import { loadPostDtos, loadUserPublics, type PostDto, type PostRow, type UserPublicDto, type UserRow } from '../lib/shapes.ts';
import { attachPostMentions } from './mentions.ts';

export const MAX_NAME_LENGTH = 60;
export const MAX_DESCRIPTION_LENGTH = 500;
export const MAX_COMMUNITIES_PER_OWNER = 200;
export const MAX_SLUG_LENGTH = 60;
/** v7.0 — group rules: at most this many entries, each at most this long. */
export const MAX_RULES = 10;
export const MAX_RULE_LENGTH = 200;

/**
 * The closed category vocabulary the hub's filter chips map onto.
 *
 * A closed list (instead of free text) is what makes "filter by category" a real
 * indexed query rather than a fuzzy `LIKE`, and it stops the chip row from
 * growing an entry per typo. `general` is the default so every pre-v7 group falls
 * in a real bucket.
 */
export const COMMUNITY_CATEGORIES = [
  'general',
  'music',
  'talk',
  'game',
  'study',
  'art',
  'sport',
  'food',
  'travel',
  'film',
] as const;
export type CommunityCategory = (typeof COMMUNITY_CATEGORIES)[number];

/** The four hub sorts, each with its own stable keyset order (see communitySafety). */
export const COMMUNITY_SORTS = ['hot', 'new', 'active', 'members'] as const;
export type CommunitySort = (typeof COMMUNITY_SORTS)[number];

export interface CommunityDto {
  id: string;
  slug: string;
  name: string;
  description: string;
  coverUrl: string | null;
  owner: UserPublicDto | null;
  memberCount: number;
  postCount: number;
  isPublic: boolean;
  /** True when the caller is a member (always false for anonymous viewers). */
  isMember: boolean;
  /** `owner` | `moderator` | `member` | null. */
  myRole: string | null;
  createdAt: string;

  // ---- v7.0 additive fields (every one optional on the wire for old clients) --
  /** Group rules, already parsed. Empty array for a group that has none. */
  rules?: string[];
  /** Square avatar; `coverUrl` stays the wide banner. */
  avatarUrl?: string | null;
  /** Currently pinned post, or null. */
  pinnedPostId?: string | null;
  /** One of [COMMUNITY_CATEGORIES]. */
  category?: CommunityCategory;
  /** Unix-ms of the newest post (the `hot`/`active` sort key). */
  lastActivityAtMs?: number | null;
  /** Unread posts since this member last opened the group (0 for non-members). */
  unreadCount?: number;
  /** Cheap 0..100 activity index, so the client can draw a heat bar. */
  trendingScore?: number;
}

interface CommunityRow {
  id: string;
  slug: string;
  name: string;
  description: string;
  cover_url: string | null;
  owner_id: string;
  member_count: number;
  post_count: number;
  is_public: number;
  created_at: number;
  // v7 additive columns — absent on a pre-v7 database, hence optional.
  rules?: string | null;
  avatar_url?: string | null;
  pinned_post_id?: string | null;
  category?: string | null;
  last_activity_at?: number | null;
}

interface MembershipRow {
  community_id: string;
  user_id: string;
  role: string;
  joined_at: number;
  last_seen_at?: number | null;
  muted?: number | null;
}

/** Parse the `rules` JSON column defensively (a corrupt row must not 500). */
function parseRules(raw: string | null | undefined): string[] {
  if (!raw) return [];
  try {
    const parsed = JSON.parse(raw) as unknown;
    if (!Array.isArray(parsed)) return [];
    return parsed.filter((item): item is string => typeof item === 'string' && item.length > 0).slice(0, MAX_RULES);
  } catch {
    return [];
  }
}

/** Validate and normalise a rules array from the API. */
export function normalizeRules(raw: unknown): string[] {
  if (raw === undefined) return [];
  if (raw === null) return [];
  if (!Array.isArray(raw)) throw badRequest('rules phải là một mảng chuỗi');
  const out: string[] = [];
  for (const item of raw) {
    if (typeof item !== 'string') throw badRequest('Mỗi điều luật phải là chuỗi');
    const text = sanitizeText(item.trim().replace(/\s+/g, ' '));
    if (text.length === 0) continue;
    if (text.length > MAX_RULE_LENGTH) {
      throw badRequest(`Mỗi điều luật tối đa ${MAX_RULE_LENGTH} ký tự`);
    }
    out.push(text);
    if (out.length > MAX_RULES) throw badRequest(`Nhóm chỉ được có tối đa ${MAX_RULES} điều luật`);
  }
  return out;
}

function normalizeCategory(raw: unknown): CommunityCategory {
  const value = typeof raw === 'string' ? raw.trim().toLowerCase() : '';
  if (value.length === 0) return 'general';
  if ((COMMUNITY_CATEGORIES as readonly string[]).includes(value)) {
    return value as CommunityCategory;
  }
  throw badRequest(`Danh mục không hợp lệ. Chọn một trong: ${COMMUNITY_CATEGORIES.join(', ')}`);
}

function normalizeName(raw: unknown): string {
  const name = typeof raw === 'string' ? sanitizeText(raw).replace(/\s+/g, ' ') : '';
  if (name.length < 2) throw badRequest('Tên nhóm phải có ít nhất 2 ký tự');
  if (name.length > MAX_NAME_LENGTH) throw badRequest(`Tên nhóm tối đa ${MAX_NAME_LENGTH} ký tự`);
  return name;
}

function normalizeDescription(raw: unknown): string {
  if (raw === undefined || raw === null) return '';
  const text = typeof raw === 'string' ? sanitizeText(raw, { multiline: true }) : '';
  if (text.length > MAX_DESCRIPTION_LENGTH) {
    throw badRequest(`Mô tả nhóm tối đa ${MAX_DESCRIPTION_LENGTH} ký tự`);
  }
  return text;
}

function normalizeCommunityImageUrl(raw: unknown, field: 'coverUrl' | 'avatarUrl'): string | null {
  if (raw === undefined || raw === null) return null;
  const trimmed = typeof raw === 'string' ? raw.trim() : '';
  if (!trimmed) return null;
  const ownOrigin = (() => {
    try {
      return getConfig().publicBaseUrl;
    } catch {
      return undefined;
    }
  })();
  if (!isSafeMediaUrlString(trimmed, { allowRelativeUploads: true, allowHttpInDev: true, ownOrigin })) {
    throw badRequest(`${field} phải là URL http(s) công khai hợp lệ hoặc đường dẫn /uploads/`);
  }
  return trimmed;
}

/** Derive a URL-safe slug from the name, falling back to a random suffix. */
function normalizeSlug(raw: unknown, name: string): string {
  const explicit = typeof raw === 'string' ? raw.trim().toLowerCase() : '';
  const base = slugify(explicit.length > 0 ? explicit : name).slice(0, MAX_SLUG_LENGTH);
  return base.length >= 2 ? base : `nhom-${uuid().slice(0, 8)}`;
}

async function resolveUniqueSlug(db: Db, wanted: string): Promise<string> {
  let candidate = wanted;
  for (let attempt = 0; attempt < 20; attempt += 1) {
    const existing = await db.one('SELECT 1 AS x FROM communities WHERE slug = ?', [candidate]);
    if (!existing) return candidate;
    candidate = `${wanted.slice(0, MAX_SLUG_LENGTH - 5)}-${uuid().slice(0, 4)}`;
  }
  return `${wanted.slice(0, MAX_SLUG_LENGTH - 9)}-${uuid().slice(0, 8)}`;
}

/**
 * A 0..100 "how alive is this group" index.
 *
 * Not a ranking function — the SQL sorts are authoritative — but an honest
 * single number the hub can draw a heat bar from without shipping four counters
 * to every row. Tuned so a group with a few posts this week reads clearly hotter
 * than a large but dormant one.
 */
function trendingScoreOf(row: CommunityRow, nowMsValue: number): number {
  const members = Number(row.member_count ?? 0);
  const posts = Number(row.post_count ?? 0);
  const lastAt = Number(row.last_activity_at ?? 0);
  // Recency: full credit within a day, decaying over two weeks.
  const ageHours = lastAt > 0 ? Math.max(0, (nowMsValue - lastAt) / 3_600_000) : 240;
  const recency = Math.max(0, 1 - ageHours / (24 * 14));
  // Size, on a log curve so a 10k group is not 100× a 100 group.
  const size = Math.min(1, Math.log10(1 + Math.max(members, posts * 2)) / 4);
  return Math.round(Math.max(0, Math.min(100, (recency * 0.62 + size * 0.38) * 100)));
}

function mapCommunity(
  row: CommunityRow,
  owner: UserPublicDto | null,
  membership: MembershipRow | null,
  options: { unreadCount?: number; nowMsValue?: number } = {},
): CommunityDto {
  const nowValue = options.nowMsValue ?? nowMs();
  const dto: CommunityDto = {
    id: row.id,
    slug: row.slug,
    name: row.name,
    description: row.description ?? '',
    coverUrl: row.cover_url ?? null,
    owner,
    memberCount: Number(row.member_count ?? 0),
    postCount: Number(row.post_count ?? 0),
    isPublic: Number(row.is_public ?? 1) !== 0,
    isMember: Boolean(membership),
    myRole: membership?.role ?? null,
    createdAt: iso(row.created_at) as string,
    // v7 additive block.
    rules: parseRules(row.rules),
    avatarUrl: row.avatar_url ?? null,
    pinnedPostId: row.pinned_post_id ?? null,
    category: (row.category as CommunityCategory | null) ?? 'general',
    lastActivityAtMs: row.last_activity_at === null || row.last_activity_at === undefined ? null : Number(row.last_activity_at),
    unreadCount: options.unreadCount ?? 0,
    trendingScore: trendingScoreOf(row, nowValue),
  };
  return dto;
}

/**
 * Batch-hydrate communities for one viewer (3 queries total, no N+1).
 *
 * `withUnread` additionally computes `unreadCount` for the viewer's memberships —
 * one grouped `COUNT(*)` over `posts`, not one query per group. It is opt-in
 * because the public hub does not need it and it is the only part that touches
 * the posts table.
 */
async function hydrate(
  db: Db,
  rows: CommunityRow[],
  viewerId?: string | null,
  options: { withUnread?: boolean } = {},
): Promise<CommunityDto[]> {
  if (rows.length === 0) return [];
  const owners = await loadUserPublics(db, rows.map((row) => row.owner_id), viewerId);
  let memberships = new Map<string, MembershipRow>();
  if (viewerId) {
    const ids = rows.map((row) => row.id);
    const placeholders = ids.map(() => '?').join(',');
    const mine = await db.all<MembershipRow>(
      `SELECT * FROM community_members WHERE user_id = ? AND community_id IN (${placeholders})`,
      [viewerId, ...ids],
    );
    memberships = new Map(mine.map((row) => [row.community_id, row]));
  }

  // One grouped count for unread posts across every membership on this page.
  let unread = new Map<string, number>();
  if (options.withUnread && viewerId && memberships.size > 0) {
    const ids = [...memberships.keys()];
    const placeholders = ids.map(() => '?').join(',');
    try {
      const counts = await db.all<{ community_id: string; c: number }>(
        `SELECT p.community_id AS community_id, COUNT(*) AS c
           FROM posts p
           JOIN community_members m
             ON m.community_id = p.community_id AND m.user_id = ?
          WHERE p.community_id IN (${placeholders})
            AND p.deleted = 0
            AND p.author_id <> ?
            AND p.created_at > COALESCE(m.last_seen_at, 0)
          GROUP BY p.community_id`,
        [viewerId, ...ids, viewerId],
      );
      unread = new Map(counts.map((row) => [row.community_id, Number(row.c ?? 0)]));
    } catch {
      // `last_seen_at` absent on an un-migrated DB: every group reads as read.
      unread = new Map();
    }
  }

  const nowValue = nowMs();
  return rows.map((row) =>
    mapCommunity(row, owners.get(row.owner_id) ?? null, memberships.get(row.id) ?? null, {
      unreadCount: unread.get(row.id) ?? 0,
      nowMsValue: nowValue,
    }),
  );
}

/**
 * `GET /social/communities` — the hub.
 *
 * Four stable keyset orders (see [COMMUNITY_SORTS]). Every one of them has a
 * matching index in the migration, and every cursor carries the sort tag it was
 * issued for, so a client that keeps its cursor while the user switches tab gets
 * a 400 instead of a wrong page.
 *
 * Filters: `q` (name + description, LIKE-escaped), `category`, `sort`.
 */
export async function listCommunities(
  db: Db,
  viewerId: string | null,
  query: Record<string, unknown>,
): Promise<{ items: CommunityDto[]; nextCursor: string | null; hasMore: boolean; sort: CommunitySort }> {
  const { limit } = parsePageQuery(query, 20, 50);
  const sort: CommunitySort = (() => {
    const raw = typeof query.sort === 'string' ? query.sort.trim().toLowerCase() : '';
    if (raw.length === 0) return 'hot';
    if ((COMMUNITY_SORTS as readonly string[]).includes(raw)) return raw as CommunitySort;
    throw badRequest(`sort không hợp lệ. Chọn một trong: ${COMMUNITY_SORTS.join(', ')}`);
  })();
  const cursor = decodeCommunityCursor(typeof query.cursor === 'string' ? query.cursor : null, sort);
  const q = normalizeSearchTerm(query.q);
  const categoryRaw = normalizeSearchTerm(query.category, 24).toLowerCase();

  const conditions: string[] = ['is_public = 1'];
  const params: Array<string | number> = [];
  if (q.length > 0) {
    // Description search was missing before v7 — a group whose *purpose* only
    // appears in the description was unfindable.
    conditions.push("(name LIKE ? ESCAPE '\\' OR description LIKE ? ESCAPE '\\' OR slug LIKE ? ESCAPE '\\')");
    const needle = likePattern(q);
    params.push(needle, needle, needle);
  }
  if (categoryRaw.length > 0 && categoryRaw !== 'all') {
    if (!(COMMUNITY_CATEGORIES as readonly string[]).includes(categoryRaw)) {
      throw badRequest(`category không hợp lệ. Chọn một trong: ${COMMUNITY_CATEGORIES.join(', ')}`);
    }
    conditions.push('category = ?');
    params.push(categoryRaw);
  }

  // Each order has a total key plus `id` as the tie-breaker, so the keyset
  // predicate is exact: no duplicate row, no skipped row, even under inserts.
  let orderBy: string;
  if (sort === 'new') {
    orderBy = 'created_at DESC, id DESC';
    if (cursor) {
      conditions.push('(created_at < ? OR (created_at = ? AND id < ?))');
      params.push(cursor.k, cursor.k, cursor.id);
    }
  } else if (sort === 'members') {
    orderBy = 'member_count DESC, id DESC';
    if (cursor) {
      conditions.push('(member_count < ? OR (member_count = ? AND id < ?))');
      params.push(cursor.k, cursor.k, cursor.id);
    }
  } else if (sort === 'active') {
    orderBy = 'COALESCE(last_activity_at, created_at) DESC, id DESC';
    if (cursor) {
      conditions.push(
        '(COALESCE(last_activity_at, created_at) < ? OR (COALESCE(last_activity_at, created_at) = ? AND id < ?))',
      );
      params.push(cursor.k, cursor.k, cursor.id);
    }
  } else {
    // `hot`: activity recency weighted by size. Computed in SQL so the index can
    // do the ordering — a JS post-sort would only rank the current page.
    orderBy = 'hot_score DESC, id DESC';
    if (cursor) {
      conditions.push('(hot_score < ? OR (hot_score = ? AND id < ?))');
      params.push(cursor.k, cursor.k, cursor.id);
    }
  }

  const selectScore =
    sort === 'hot'
      ? `, (
          CAST(member_count AS REAL) * 1.0
          + CAST(post_count AS REAL) * 4.0
          + (CASE WHEN COALESCE(last_activity_at, created_at) > ? THEN 900.0 ELSE 0.0 END)
        ) AS hot_score`
      : '';
  const scoreParams: Array<string | number> = sort === 'hot' ? [nowMs() - 7 * 86_400_000] : [];

  const rows = await db.all<CommunityRow & { hot_score?: number }>(
    `SELECT *${selectScore} FROM communities WHERE ${conditions.join(' AND ')}
      ORDER BY ${orderBy} LIMIT ?`,
    [...scoreParams, ...params, limit + 1],
  );
  const hasMore = rows.length > limit;
  const page = hasMore ? rows.slice(0, limit) : rows;
  let nextCursor: string | null = null;
  if (hasMore && page.length > 0) {
    const last = page[page.length - 1]!;
    let k: number;
    if (sort === 'new') k = Number(last.created_at);
    else if (sort === 'members') k = Number(last.member_count);
    else if (sort === 'active') k = Number(last.last_activity_at ?? last.created_at);
    else k = Number(last.hot_score ?? 0);
    nextCursor = encodeCommunityCursor({ s: sort, k, id: last.id });
  }
  return { items: await hydrate(db, page, viewerId), nextCursor, hasMore, sort };
}

async function loadCommunityRow(db: Db, rawIdOrSlug: string): Promise<CommunityRow> {
  const key = String(rawIdOrSlug ?? '').trim();
  if (key.length === 0) throw notFound('Không tìm thấy nhóm');
  const row = await db.one<CommunityRow>('SELECT * FROM communities WHERE id = ? OR slug = ?', [key, key.toLowerCase()]);
  if (!row) throw notFound('Không tìm thấy nhóm');
  return row;
}

/** `GET /social/communities/:slug` — one group, with the viewer's membership. */
export async function getCommunity(
  db: Db,
  viewerId: string | null,
  rawIdOrSlug: string,
): Promise<CommunityDto> {
  const row = await loadCommunityRow(db, rawIdOrSlug);
  if (Number(row.is_public ?? 1) === 0 && !isAdminViewer(db, viewerId, row.owner_id)) {
    // Private groups are visible only to members/owners.
    const member = viewerId
      ? await db.one('SELECT 1 AS x FROM community_members WHERE community_id = ? AND user_id = ?', [row.id, viewerId])
      : null;
    if (!member) throw notFound('Không tìm thấy nhóm');
  }
  const [dto] = await hydrate(db, [row], viewerId);
  return dto!;
}

/** Cheap owner check used by the private-group guard (no extra query for owners). */
function isAdminViewer(_db: Db, viewerId: string | null, ownerId: string): boolean {
  return viewerId !== null && viewerId === ownerId;
}

/**
 * `POST /social/communities` — create a group. The creator becomes the owner
 * and the first member in the same transaction, so the counters start at 1.
 */
export async function createCommunity(
  db: Db,
  actor: UserRow,
  input: Record<string, unknown>,
): Promise<CommunityDto> {
  const name = normalizeName(input.name);
  const description = normalizeDescription(input.description);
  const wantedSlug = normalizeSlug(input.slug, name);
  const coverUrl = normalizeCommunityImageUrl(input.coverUrl, 'coverUrl');
  const avatarUrl = normalizeCommunityImageUrl(input.avatarUrl, 'avatarUrl');
  const category = normalizeCategory(input.category);
  const rules = normalizeRules(input.rules);
  const isPublic = input.isPublic === false ? 0 : 1;

  const owned = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM communities WHERE owner_id = ?', [actor.id]);
  if (Number(owned?.c ?? 0) >= MAX_COMMUNITIES_PER_OWNER) {
    throw badRequest(`Mỗi người chỉ được tạo tối đa ${MAX_COMMUNITIES_PER_OWNER} nhóm`);
  }

  const slug = await resolveUniqueSlug(db, wantedSlug);
  const id = uuid();
  const now = nowMs();
  await db.tx(async (tx) => {
    await tx.run(
      `INSERT INTO communities (
         id, slug, name, description, cover_url, avatar_url, category, rules,
         owner_id, member_count, post_count, is_public, created_at, last_activity_at
       ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1, 0, ?, ?, ?)`,
      [id, slug, name, description, coverUrl, avatarUrl, category, JSON.stringify(rules), actor.id, isPublic, now, now],
    );
    await tx.run("INSERT INTO community_members (community_id, user_id, role, joined_at) VALUES (?, ?, 'owner', ?)", [
      id,
      actor.id,
      now,
    ]);
  }, { immediate: true });

  const row = await db.one<CommunityRow>('SELECT * FROM communities WHERE id = ?', [id]);
  const [dto] = await hydrate(db, [row!], actor.id);
  return dto!;
}

/**
 * `PATCH /social/communities/:slug` — owner (or moderator) edits the group.
 * Only the supplied fields change; `slug` is immutable so links never break.
 */
export async function updateCommunity(
  db: Db,
  actor: UserRow,
  rawIdOrSlug: string,
  input: Record<string, unknown>,
): Promise<CommunityDto> {
  const row = await loadCommunityRow(db, rawIdOrSlug);
  const membership = await db.one<MembershipRow>(
    'SELECT * FROM community_members WHERE community_id = ? AND user_id = ?',
    [row.id, actor.id],
  );
  const allowed = row.owner_id === actor.id || membership?.role === 'owner' || membership?.role === 'moderator' || isAdmin(actor);
  if (!allowed) throw forbidden('Chỉ chủ nhóm hoặc quản trị viên nhóm mới được sửa');

  const updates: string[] = [];
  const params: Array<string | number | null> = [];
  if (input.name !== undefined && input.name !== null) {
    updates.push('name = ?');
    params.push(normalizeName(input.name));
  }
  if (input.description !== undefined && input.description !== null) {
    updates.push('description = ?');
    params.push(normalizeDescription(input.description));
  }
  if (input.coverUrl !== undefined) {
    updates.push('cover_url = ?');
    params.push(normalizeCommunityImageUrl(input.coverUrl, 'coverUrl'));
  }
  if (input.isPublic !== undefined && input.isPublic !== null) {
    updates.push('is_public = ?');
    params.push(input.isPublic === false ? 0 : 1);
  }
  // ---- v7.0 additive fields ------------------------------------------------
  if (input.avatarUrl !== undefined) {
    updates.push('avatar_url = ?');
    params.push(normalizeCommunityImageUrl(input.avatarUrl, 'avatarUrl'));
  }
  if (input.category !== undefined && input.category !== null) {
    updates.push('category = ?');
    params.push(normalizeCategory(input.category));
  }
  if (input.rules !== undefined && input.rules !== null) {
    // Normalising here (rather than trusting the schema cap alone) is what turns
    // "10 rules of 500 chars" into a 400 with a readable message instead of a
    // silent truncation the owner would not notice until later.
    updates.push('rules = ?');
    params.push(JSON.stringify(normalizeRules(input.rules)));
  }
  if (input.pinnedPostId !== undefined) {
    const pin = typeof input.pinnedPostId === 'string' && input.pinnedPostId.trim() ? input.pinnedPostId.trim() : null;
    // A pinned id must point at a post that is actually in this group, otherwise
    // the About tab would render a dead card forever.
    if (pin) {
      const exists = await db.one('SELECT 1 AS x FROM posts WHERE id = ? AND community_id = ? AND deleted = 0', [
        pin,
        row.id,
      ]);
      if (!exists) throw badRequest('Bài được ghim phải thuộc nhóm này');
    }
    updates.push('pinned_post_id = ?');
    params.push(pin);
  }
  if (updates.length === 0) {
    const [dto] = await hydrate(db, [row], actor.id);
    return dto!;
  }
  await db.run(`UPDATE communities SET ${updates.join(', ')} WHERE id = ?`, [...params, row.id]);
  const fresh = await db.one<CommunityRow>('SELECT * FROM communities WHERE id = ?', [row.id]);
  const [dto] = await hydrate(db, [fresh!], actor.id);
  return dto!;
}

/** `POST /social/communities/:slug/join` — idempotent join. */
export async function joinCommunity(
  db: Db,
  actor: UserRow,
  rawIdOrSlug: string,
): Promise<{ community: CommunityDto; joined: boolean }> {
  const row = await loadCommunityRow(db, rawIdOrSlug);
  if (Number(row.is_public ?? 1) === 0 && row.owner_id !== actor.id) {
    throw forbidden('Nhóm này ở chế độ riêng tư');
  }
  const joined = await db.tx(async (tx) => {
    const inserted = await tx.run(
      "INSERT INTO community_members (community_id, user_id, role, joined_at) VALUES (?, ?, 'member', ?) ON CONFLICT (community_id, user_id) DO NOTHING",
      [row.id, actor.id, nowMs()],
    );
    if (inserted.changes > 0) {
      await tx.run('UPDATE communities SET member_count = member_count + 1 WHERE id = ?', [row.id]);
      return true;
    }
    return false;
  }, { immediate: true });
  const fresh = await db.one<CommunityRow>('SELECT * FROM communities WHERE id = ?', [row.id]);
  const [dto] = await hydrate(db, [fresh!], actor.id);
  return { community: dto!, joined };
}

/** `DELETE /social/communities/:slug/join` — leave (owner must transfer first). */
export async function leaveCommunity(
  db: Db,
  actor: UserRow,
  rawIdOrSlug: string,
): Promise<{ community: CommunityDto; left: boolean }> {
  const row = await loadCommunityRow(db, rawIdOrSlug);
  const membership = await db.one<MembershipRow>(
    'SELECT * FROM community_members WHERE community_id = ? AND user_id = ?',
    [row.id, actor.id],
  );
  if (row.owner_id === actor.id || membership?.role === 'owner') {
    throw conflict('Chủ nhóm không thể rời nhóm — hãy chuyển quyền chủ nhóm trước');
  }
  const left = await db.tx(async (tx) => {
    const removed = await tx.run('DELETE FROM community_members WHERE community_id = ? AND user_id = ?', [
      row.id,
      actor.id,
    ]);
    if (removed.changes > 0) {
      await tx.run(
        'UPDATE communities SET member_count = CASE WHEN member_count > 0 THEN member_count - 1 ELSE 0 END WHERE id = ?',
        [row.id],
      );
      return true;
    }
    return false;
  }, { immediate: true });
  const fresh = await db.one<CommunityRow>('SELECT * FROM communities WHERE id = ?', [row.id]);
  const [dto] = await hydrate(db, [fresh!], actor.id);
  return { community: dto!, left };
}

/**
 * `GET /social/communities/:slug/posts` — the group's own feed.
 *
 * Members-only for private groups; any authenticated viewer for public ones.
 * Ordered newest first with a `(created_at, id)` cursor.
 */
export async function communityFeed(
  db: Db,
  viewerId: string | null,
  rawIdOrSlug: string,
  query: Record<string, unknown>,
): Promise<{ community: CommunityDto; items: PostDto[]; nextCursor: string | null }> {
  const community = await getCommunity(db, viewerId, rawIdOrSlug);
  const { limit, cursor: rawCursor } = parsePageQuery(query, 20, 50);
  const cursor = decodeCursor(rawCursor);
  const conditions = ['p.community_id = ?', 'p.deleted = 0', 'p.archived_at IS NULL'];
  const params: Array<string | number> = [community.id];
  if (cursor) {
    conditions.push('(p.created_at < ? OR (p.created_at = ? AND p.id < ?))');
    params.push(cursor.k, cursor.k, cursor.id);
  }
  const rows = await db.all<PostRow>(
    `SELECT p.* FROM posts p WHERE ${conditions.join(' AND ')} ORDER BY p.created_at DESC, p.id DESC LIMIT ?`,
    [...params, limit + 1],
  );
  const page = rows.length > limit ? rows.slice(0, limit) : rows;
  let nextCursor: string | null = null;
  if (rows.length > limit) {
    const last = page[page.length - 1]!;
    nextCursor = encodeCursor({ k: Number(last.created_at), id: last.id });
  }
  return {
    community,
    items: await attachPostMentions(db, await loadPostDtos(db, page, viewerId)),
    nextCursor,
  };
}

/**
 * Publish a post into a community. Keeps the `communities.post_count` counter
 * honest and enforces "members only", so a group feed cannot be spammed by a
 * non-member (the one thing a group must guarantee).
 */
export async function assertCanPostInCommunity(
  db: Db,
  actor: UserRow,
  communityId: string,
): Promise<CommunityRow> {
  const row = await db.one<CommunityRow>('SELECT * FROM communities WHERE id = ?', [communityId]);
  if (!row) throw notFound('Không tìm thấy nhóm');
  const member = await db.one('SELECT 1 AS x FROM community_members WHERE community_id = ? AND user_id = ?', [
    communityId,
    actor.id,
  ]);
  if (!member) throw forbidden('Bạn cần tham gia nhóm trước khi đăng bài');
  return row;
}

/** Bump the group's post counter (called from the post-creation path). */
export async function incrementCommunityPostCount(db: Db, communityId: string): Promise<void> {
  await db.run('UPDATE communities SET post_count = post_count + 1 WHERE id = ?', [communityId]);
}

/** `GET /social/communities/mine` — groups the viewer belongs to. */
export async function myCommunities(
  db: Db,
  viewerId: string,
  query: Record<string, unknown>,
): Promise<{ items: CommunityDto[]; nextCursor: string | null }> {
  const { limit } = parsePageQuery(query, 20, 50);
  const rows = await db.all<CommunityRow>(
    `SELECT c.* FROM community_members m JOIN communities c ON c.id = m.community_id
      WHERE m.user_id = ? ORDER BY m.joined_at DESC LIMIT ?`,
    [viewerId, limit],
  );
  // v7.0: `withUnread` adds the per-group unread badge in one grouped query.
  return { items: await hydrate(db, rows, viewerId, { withUnread: true }), nextCursor: null };
}

// ===========================================================================
// v7.0.0 — hub detail, members, roles, read state and the moderation queue.
// All additive: nothing above changed shape.
// ===========================================================================

/** One member of a community, as the members sheet needs it. */
export interface CommunityMemberDto {
  user: UserPublicDto | null;
  role: string;
  joinedAt: string;
  /** True for the caller's own row, so the UI can hide "kick yourself". */
  isSelf: boolean;
}

/** The group's admin surface: moderators, recent posters and queue depth. */
export interface CommunityAdminDto {
  /** How many flagged posts are waiting for a moderator. */
  pendingCount: number;
  /** Members with role `moderator` or `owner`. */
  moderators: CommunityMemberDto[];
}

/**
 * `GET /social/communities/:slug` — v7 detail payload.
 *
 * Deliberately a superset of [getCommunity]: the existing single-community
 * response stays exactly as it was, and this one adds the pieces the new detail
 * screen needs. Keeping them separate avoids a breaking change for any client
 * still on the v6 shape.
 */
export async function getCommunityDetail(
  db: Db,
  viewerId: string | null,
  rawIdOrSlug: string,
): Promise<{
  community: CommunityDto;
  members: CommunityMemberDto[];
  memberCount: number;
  moderators: CommunityMemberDto[];
  recentPosters: UserPublicDto[];
  stats: { memberCount: number; postCount: number; activeToday: number; growth7d: number };
  admin: CommunityAdminDto | null;
}> {
  const base = await getCommunity(db, viewerId, rawIdOrSlug);
  const row = await loadCommunityRow(db, rawIdOrSlug);
  const now = nowMs();

  // Top 12 members by role rank then recency — one query, no N+1.
  // `CASE` keeps owners above moderators above members without a second lookup.
  const memberRows = await db.all<MembershipRow & { display_name?: string | null }>(
    `SELECT m.*, u.display_name
       FROM community_members m
       LEFT JOIN users u ON u.id = m.user_id
      WHERE m.community_id = ?
      ORDER BY
        CASE m.role WHEN 'owner' THEN 0 WHEN 'moderator' THEN 1 ELSE 2 END,
        m.joined_at ASC
      LIMIT 12`,
    [row.id],
  );
  const memberIds = memberRows.map((m) => m.user_id);
  const memberUsers = await loadUserPublics(db, memberIds, viewerId);
  const members: CommunityMemberDto[] = memberRows.map((m) => ({
    user: memberUsers.get(m.user_id) ?? null,
    role: m.role,
    joinedAt: iso(m.joined_at) as string,
    isSelf: viewerId !== null && m.user_id === viewerId,
  }));
  const moderators = members.filter((m) => m.role === 'owner' || m.role === 'moderator');

  // Activity stats. Each is a bounded aggregate over indexed columns; the join
  // is scoped to this one community so the cost does not grow with the site.
  let activeToday = 0;
  let growth7d = 0;
  try {
    const dayAgo = now - 86_400_000;
    const weekAgo = now - 7 * 86_400_000;
    const activeRow = await db.one<{ c: number }>(
      'SELECT COUNT(DISTINCT author_id) AS c FROM posts WHERE community_id = ? AND deleted = 0 AND created_at >= ?',
      [row.id, dayAgo],
    );
    activeToday = Number(activeRow?.c ?? 0);
    const growthRow = await db.one<{ c: number }>(
      'SELECT COUNT(*) AS c FROM community_members WHERE community_id = ? AND joined_at >= ?',
      [row.id, weekAgo],
    );
    growth7d = Number(growthRow?.c ?? 0);
  } catch {
    // A pre-v7 posts table without `deleted`/`community_id` indexes still answers
    // the detail; the stats just read as zero rather than 500.
  }

  // Who posts here most — the "người đóng góp" row on the About tab.
  let recentPosters: UserPublicDto[] = [];
  try {
    const posterRows = await db.all<{ author_id: string; c: number }>(
      `SELECT author_id, COUNT(*) AS c FROM posts
        WHERE community_id = ? AND deleted = 0 AND created_at >= ?
        GROUP BY author_id ORDER BY c DESC LIMIT 5`,
      [row.id, now - 30 * 86_400_000],
    );
    const posterUsers = await loadUserPublics(db, posterRows.map((p) => p.author_id), viewerId);
    recentPosters = posterRows.map((p) => posterUsers.get(p.author_id)).filter((u): u is UserPublicDto => Boolean(u));
  } catch {
    recentPosters = [];
  }

  // The admin block is only built for someone who may act on it.
  const canModerate =
    base.myRole === 'owner' ||
    base.myRole === 'moderator' ||
    (viewerId !== null && row.owner_id === viewerId);
  let admin: CommunityAdminDto | null = null;
  if (canModerate) {
    let pendingCount = 0;
    try {
      const pendingRow = await db.one<{ c: number }>(
        "SELECT COUNT(*) AS c FROM community_moderation_queue WHERE community_id = ? AND status = 'pending'",
        [row.id],
      );
      pendingCount = Number(pendingRow?.c ?? 0);
    } catch {
      pendingCount = 0;
    }
    admin = { pendingCount, moderators };
  }

  return {
    community: base,
    members,
    memberCount: base.memberCount,
    moderators,
    recentPosters,
    stats: { memberCount: base.memberCount, postCount: base.postCount, activeToday, growth7d },
    admin,
  };
}

/** `GET /social/communities/:slug/members` — paged member list. */
export async function listCommunityMembers(
  db: Db,
  viewerId: string | null,
  rawIdOrSlug: string,
  query: Record<string, unknown>,
): Promise<{ items: CommunityMemberDto[]; nextCursor: string | null; hasMore: boolean }> {
  const base = await getCommunity(db, viewerId, rawIdOrSlug);
  const { limit } = parsePageQuery(query, 20, 50);
  const sort = typeof query.sort === 'string' ? query.sort.toLowerCase() : 'role';
  const cursor = decodeCommunityCursor(typeof query.cursor === 'string' ? query.cursor : null, sort);
  const conditions = ['m.community_id = ?'];
  const params: Array<string | number> = [base.id];
  let orderBy: string;
  if (sort === 'new' || sort === 'joined') {
    orderBy = 'm.joined_at DESC, m.user_id DESC';
    if (cursor) {
      conditions.push('(m.joined_at < ? OR (m.joined_at = ? AND m.user_id < ?))');
      params.push(cursor.k, cursor.k, cursor.id);
    }
  } else {
    // Default: owners and moderators first, then earliest members.
    orderBy =
      "CASE m.role WHEN 'owner' THEN 0 WHEN 'moderator' THEN 1 ELSE 2 END ASC, m.joined_at ASC, m.user_id ASC";
    if (cursor) {
      conditions.push(
        "(CASE m.role WHEN 'owner' THEN 0 WHEN 'moderator' THEN 1 ELSE 2 END > ? OR " +
          "(CASE m.role WHEN 'owner' THEN 0 WHEN 'moderator' THEN 1 ELSE 2 END = ? AND " +
          '(m.joined_at > ? OR (m.joined_at = ? AND m.user_id > ?))))',
      );
      // The cursor's `k` is the role rank for this sort; `k2` carries joined_at.
      const joined = cursor.k2 ?? 0;
      params.push(cursor.k, cursor.k, joined, joined, cursor.id);
    }
  }
  const rows = await db.all<MembershipRow>(
    `SELECT m.* FROM community_members m WHERE ${conditions.join(' AND ')} ORDER BY ${orderBy} LIMIT ?`,
    [...params, limit + 1],
  );
  const hasMore = rows.length > limit;
  const page = hasMore ? rows.slice(0, limit) : rows;
  const users = await loadUserPublics(db, page.map((m) => m.user_id), viewerId);
  const items: CommunityMemberDto[] = page.map((m) => ({
    user: users.get(m.user_id) ?? null,
    role: m.role,
    joinedAt: iso(m.joined_at) as string,
    isSelf: viewerId !== null && m.user_id === viewerId,
  }));
  let nextCursor: string | null = null;
  if (hasMore && page.length > 0) {
    const last = page[page.length - 1]!;
    if (sort === 'new' || sort === 'joined') {
      nextCursor = encodeCommunityCursor({ s: sort, k: Number(last.joined_at), id: last.user_id });
    } else {
      const rank = last.role === 'owner' ? 0 : last.role === 'moderator' ? 1 : 2;
      nextCursor = encodeCommunityCursor({
        s: sort,
        k: rank,
        k2: Number(last.joined_at),
        id: last.user_id,
      });
    }
  }
  return { items, nextCursor, hasMore };
}

/**
 * Load a community and the caller's membership, throwing the right error when
 * the caller may not administer it.
 *
 * Two tiers, because they are genuinely different powers:
 *   * `owner`  — change roles, edit anything, transfer nothing (slug is stable);
 *   * `mod`    — review the queue, kick ordinary members.
 * An admin of the whole app can do both.
 */
async function requireCommunityRole(
  db: Db,
  actor: UserRow,
  rawIdOrSlug: string,
  minimum: 'moderator' | 'owner',
): Promise<{ row: CommunityRow; role: string }> {
  const row = await loadCommunityRow(db, rawIdOrSlug);
  if (isAdmin(actor)) return { row, role: 'owner' };
  const membership = await db.one<MembershipRow>(
    'SELECT * FROM community_members WHERE community_id = ? AND user_id = ?',
    [row.id, actor.id],
  );
  const role = membership?.role ?? (row.owner_id === actor.id ? 'owner' : '');
  if (minimum === 'owner') {
    if (role !== 'owner') throw forbidden('Chỉ chủ nhóm mới được thực hiện thao tác này');
  } else if (role !== 'owner' && role !== 'moderator') {
    throw forbidden('Chỉ chủ nhóm hoặc quản trị viên nhóm mới được thực hiện thao tác này');
  }
  return { row, role };
}

/** `POST /social/communities/:slug/members/:userId/role` — promote/demote. */
export async function setCommunityMemberRole(
  db: Db,
  actor: UserRow,
  rawIdOrSlug: string,
  targetUserId: string,
  role: unknown,
): Promise<{ ok: true; role: string }> {
  const want = typeof role === 'string' ? role.trim().toLowerCase() : '';
  if (want !== 'moderator' && want !== 'member') {
    throw badRequest("role phải là 'moderator' hoặc 'member'");
  }
  const { row } = await requireCommunityRole(db, actor, rawIdOrSlug, 'owner');
  if (targetUserId === row.owner_id) throw badRequest('Không thể đổi vai trò của chủ nhóm');
  const target = await db.one<MembershipRow>(
    'SELECT * FROM community_members WHERE community_id = ? AND user_id = ?',
    [row.id, targetUserId],
  );
  if (!target) throw notFound('Người này không phải thành viên nhóm');
  await db.run('UPDATE community_members SET role = ? WHERE community_id = ? AND user_id = ?', [
    want,
    row.id,
    targetUserId,
  ]);
  return { ok: true, role: want };
}

/** `DELETE /social/communities/:slug/members/:userId` — kick (or leave self). */
export async function removeCommunityMember(
  db: Db,
  actor: UserRow,
  rawIdOrSlug: string,
  targetUserId: string,
): Promise<{ ok: true; left: boolean }> {
  const row = await loadCommunityRow(db, rawIdOrSlug);
  const leavingSelf = targetUserId === actor.id;
  if (leavingSelf) {
    // Leaving is always allowed, and the owner cannot abandon the group.
    if (row.owner_id === actor.id) {
      throw conflict('Chủ nhóm không thể rời nhóm. Hãy chuyển quyền hoặc xoá nhóm.');
    }
  } else {
    const { role } = await requireCommunityRole(db, actor, rawIdOrSlug, 'moderator');
    if (targetUserId === row.owner_id) throw forbidden('Không thể mời chủ nhóm ra khỏi nhóm');
    // A moderator may not remove another moderator — only the owner decides that.
    const target = await db.one<MembershipRow>(
      'SELECT * FROM community_members WHERE community_id = ? AND user_id = ?',
      [row.id, targetUserId],
    );
    if (!target) return { ok: true, left: false };
    if (target.role === 'moderator' && role !== 'owner') {
      throw forbidden('Chỉ chủ nhóm mới có thể mời quản trị viên khác ra khỏi nhóm');
    }
  }
  await db.tx(async (tx) => {
    const result = await tx.run('DELETE FROM community_members WHERE community_id = ? AND user_id = ?', [
      row.id,
      targetUserId,
    ]);
    if (Number(result.changes) > 0) {
      await tx.run(
        'UPDATE communities SET member_count = CASE WHEN member_count > 0 THEN member_count - 1 ELSE 0 END WHERE id = ?',
        [row.id],
      );
    }
  }, { immediate: true });
  return { ok: true, left: leavingSelf };
}

/**
 * `POST /social/communities/:slug/seen` — mark the group read.
 *
 * This is what makes `unreadCount` work: it writes the member's `last_seen_at`
 * and the next `/mine` call counts only posts newer than it. Idempotent, and a
 * no-op for a non-member (a viewer who never joined has nothing to mark).
 */
export async function markCommunitySeen(
  db: Db,
  actor: UserRow,
  rawIdOrSlug: string,
): Promise<{ ok: true; unreadCount: number }> {
  const row = await loadCommunityRow(db, rawIdOrSlug);
  const now = nowMs();
  try {
    await db.run('UPDATE community_members SET last_seen_at = ? WHERE community_id = ? AND user_id = ?', [
      now,
      row.id,
      actor.id,
    ]);
  } catch {
    // Un-migrated DB: there is no read state, so everything reads as read.
  }
  return { ok: true, unreadCount: 0 };
}
