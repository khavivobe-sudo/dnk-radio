/**
 * Named saved-post collections (v3.6.0, additive).
 *
 * The flat `post_saves` table answers "did I save this post?" — one implicit
 * bookmark list, which is what the feed's bookmark button toggles. What it
 * cannot answer is "file this post under *Công thức*": people want shelves, not
 * one shoebox.
 *
 * Design notes
 * ------------
 *  - **`post_saves` stays the source of truth for "saved".** Filing a post into
 *    a collection also inserts into `post_saves`, so the bookmark icon on the
 *    feed lights up for a post that only ever went into a collection, and
 *    `GET /me/saved` keeps returning every saved post regardless of shelf. A
 *    post removed from its last collection stays in `post_saves` (the user still
 *    saved it) — removing the *bookmark* is still done through
 *    `DELETE /posts/:id/save`.
 *  - **Everything is scoped to the caller.** A collection id from another user
 *    is reported as 404 (not 403) so ids cannot be probed. No endpoint here
 *    accepts a `userId` parameter.
 *  - **Bounded.** One user may hold at most [MAX_COLLECTIONS] collections and one
 *    collection at most [MAX_ITEMS] posts: a client that loops POST forever can
 *    never fill the database.
 *  - **No N+1.** Listing collections issues one query for the collections, one
 *    aggregate for the counts and one cover-image query, then batches the user
 *    load through `loadPostDtos`.
 */
import type { Db } from '../db/types.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { badRequest, forbidden, notFound } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { decodeCursor, encodeCursor, parsePageQuery } from '../lib/validate.ts';
import { loadPostDtos, type PostDto, type PostRow } from '../lib/shapes.ts';
import { attachPostMentions } from './mentions.ts';
import { canViewPost } from './posts.ts';

/** Hard cap per user; enough for a personal library, small enough to list. */
export const MAX_COLLECTIONS = 50;

/** Hard cap of posts inside one collection. */
export const MAX_ITEMS = 500;

/** Max characters in a collection name. */
export const MAX_NAME_LENGTH = 60;

export interface SavedCollectionDto {
  id: string;
  name: string;
  itemCount: number;
  /** Most recently filed post's image, for the 2×2 shelf preview. */
  coverUrls: string[];
  createdAt: string;
}

interface CollectionRow {
  id: string;
  user_id: string;
  name: string;
  created_at: number;
}

function normalizeName(raw: unknown): string {
  const name = typeof raw === 'string' ? raw.trim().replace(/\s+/g, ' ') : '';
  if (name.length < 1) throw badRequest('Tên bộ sưu tập không được để trống');
  if (name.length > MAX_NAME_LENGTH) {
    throw badRequest(`Tên bộ sưu tập tối đa ${MAX_NAME_LENGTH} ký tự`);
  }
  return name;
}

async function ownedCollection(db: Db, userId: string, collectionId: string): Promise<CollectionRow> {
  const row = await db.one<CollectionRow>('SELECT * FROM saved_collections WHERE id = ? AND user_id = ?', [
    collectionId,
    userId,
  ]);
  // 404 (not 403) on someone else's id: ids must not be probeable.
  if (!row) throw notFound('Không tìm thấy bộ sưu tập');
  return row;
}

/** Cover images for a set of collections, newest first, batched in one query. */
async function coversFor(db: Db, collectionIds: string[]): Promise<Map<string, string[]>> {
  const out = new Map<string, string[]>();
  if (collectionIds.length === 0) return out;
  const placeholders = collectionIds.map(() => '?').join(',');
  // `posts.image_urls` is a JSON TEXT column (`'["https://…"]'`); the cover is
  // the first image of the most recently filed posts in each shelf.
  const rows = await db.all<{ collection_id: string; image_urls: string }>(
    `SELECT i.collection_id AS collection_id, p.image_urls AS image_urls
       FROM saved_items i JOIN posts p ON p.id = i.post_id
      WHERE i.collection_id IN (${placeholders}) AND p.deleted = 0
      ORDER BY i.created_at DESC`,
    collectionIds,
  );
  for (const row of rows) {
    const list = out.get(row.collection_id) ?? [];
    if (list.length >= 4) continue;
    const first = firstImage(row.image_urls);
    if (first) list.push(first);
    out.set(row.collection_id, list);
  }
  return out;
}

/** `'["https://…"]'` → `'https://…'`; tolerant of legacy/empty values. */
function firstImage(raw: unknown): string | null {
  if (typeof raw !== 'string' || raw.trim().length === 0) return null;
  try {
    const parsed: unknown = JSON.parse(raw);
    if (Array.isArray(parsed)) {
      for (const item of parsed) {
        if (typeof item === 'string' && item.trim().length > 0) return item;
      }
      return null;
    }
    if (typeof parsed === 'string' && parsed.length > 0) return parsed;
  } catch {
    // Not JSON: a bare URL is still a usable cover.
    if (raw.startsWith('http') || raw.startsWith('/uploads/')) return raw;
  }
  return null;
}

/** GET /saved/collections — every shelf the caller owns, newest first. */
export async function listCollections(db: Db, userId: string): Promise<{ items: SavedCollectionDto[] }> {
  const rows = await db.all<CollectionRow>(
    'SELECT * FROM saved_collections WHERE user_id = ? ORDER BY created_at DESC, id DESC LIMIT ?',
    [userId, MAX_COLLECTIONS],
  );
  if (rows.length === 0) return { items: [] };

  const ids = rows.map((row) => row.id);
  const placeholders = ids.map(() => '?').join(',');
  const counts = await db.all<{ collection_id: string; c: number }>(
    `SELECT collection_id, COUNT(*) AS c FROM saved_items
      WHERE collection_id IN (${placeholders}) GROUP BY collection_id`,
    ids,
  );
  const countMap = new Map(counts.map((row) => [row.collection_id, Number(row.c)]));
  const covers = await coversFor(db, ids);

  return {
    items: rows.map((row) => ({
      id: row.id,
      name: row.name,
      itemCount: countMap.get(row.id) ?? 0,
      coverUrls: covers.get(row.id) ?? [],
      createdAt: iso(Number(row.created_at)),
    })),
  };
}

/** POST /saved/collections — create a shelf. `{name}`. */
export async function createCollection(
  db: Db,
  userId: string,
  input: { name?: unknown },
): Promise<{ collection: SavedCollectionDto }> {
  const name = normalizeName(input.name);
  const total = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM saved_collections WHERE user_id = ?', [userId]);
  if (Number(total?.c ?? 0) >= MAX_COLLECTIONS) {
    throw badRequest(`Bạn chỉ có thể tạo tối đa ${MAX_COLLECTIONS} bộ sưu tập`);
  }
  const id = uuid();
  const now = nowMs();
  await db.run('INSERT INTO saved_collections (id, user_id, name, created_at) VALUES (?, ?, ?, ?)', [
    id,
    userId,
    name,
    now,
  ]);
  return {
    collection: { id, name, itemCount: 0, coverUrls: [], createdAt: iso(now) },
  };
}

/** PATCH /saved/collections/:id — rename a shelf. */
export async function renameCollection(
  db: Db,
  userId: string,
  collectionId: string,
  input: { name?: unknown },
): Promise<{ collection: SavedCollectionDto }> {
  const row = await ownedCollection(db, userId, collectionId);
  const name = normalizeName(input.name);
  await db.run('UPDATE saved_collections SET name = ? WHERE id = ? AND user_id = ?', [name, collectionId, userId]);
  const count = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM saved_items WHERE collection_id = ?', [
    collectionId,
  ]);
  return {
    collection: {
      id: row.id,
      name,
      itemCount: Number(count?.c ?? 0),
      coverUrls: (await coversFor(db, [row.id])).get(row.id) ?? [],
      createdAt: iso(Number(row.created_at)),
    },
  };
}

/** DELETE /saved/collections/:id — drop the shelf and its items (post_saves stays). */
export async function deleteCollection(
  db: Db,
  userId: string,
  collectionId: string,
): Promise<{ ok: true; removedItems: number }> {
  await ownedCollection(db, userId, collectionId);
  const removed = await db.tx(async (tx) => {
    const result = await tx.run('DELETE FROM saved_items WHERE collection_id = ? AND user_id = ?', [
      collectionId,
      userId,
    ]);
    await tx.run('DELETE FROM saved_collections WHERE id = ? AND user_id = ?', [collectionId, userId]);
    return result.changes;
  });
  return { ok: true, removedItems: Number(removed ?? 0) };
}

/**
 * GET /saved/collections/:id — one shelf's posts, cursor paged.
 *
 * Also returns the shelf itself so the client can render the header without a
 * second request. A post that was deleted or archived is skipped by the join
 * conditions, so a shelf can never show a tombstone.
 */
export async function collectionItems(
  db: Db,
  userId: string,
  collectionId: string,
  query: Record<string, unknown>,
): Promise<{
  collection: { id: string; name: string; itemCount: number; createdAt: string };
  items: PostDto[];
  nextCursor: string | null;
}> {
  const row = await ownedCollection(db, userId, collectionId);
  const { limit, cursor: rawCursor } = parsePageQuery(query, 20, 50);
  const cursor = decodeCursor(rawCursor);
  const conditions = [
    'i.collection_id = ?',
    'p.deleted = 0',
    'p.archived_at IS NULL',
    `(p.community_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM communities c
         WHERE c.id = p.community_id AND c.is_public = 0
           AND c.owner_id <> ?
           AND NOT EXISTS (
             SELECT 1 FROM community_members cm WHERE cm.community_id = c.id AND cm.user_id = ?
           )
      ))`,
    `(COALESCE(p.visibility, 'public') = 'public'
        OR p.author_id = ?
        OR EXISTS (SELECT 1 FROM follows f WHERE f.follower_id = ? AND f.following_id = p.author_id))`,
  ];
  const params: Array<string | number> = [collectionId, userId, userId, userId, userId];
  if (cursor) {
    conditions.push('(i.created_at < ? OR (i.created_at = ? AND i.post_id < ?))');
    params.push(cursor.k, cursor.k, cursor.id);
  }
  const rows = await db.all<PostRow & { saved_at: number }>(
    `SELECT p.*, i.created_at AS saved_at FROM saved_items i JOIN posts p ON p.id = i.post_id
      WHERE ${conditions.join(' AND ')}
      ORDER BY i.created_at DESC, i.post_id DESC LIMIT ?`,
    [...params, limit + 1],
  );
  const page = rows.length > limit ? rows.slice(0, limit) : rows;
  let nextCursor: string | null = null;
  if (rows.length > limit) {
    const last = page[page.length - 1];
    nextCursor = encodeCursor({ k: Number(last.saved_at), id: last.id });
  }
  const count = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM saved_items WHERE collection_id = ?', [
    collectionId,
  ]);
  return {
    collection: {
      id: row.id,
      name: row.name,
      itemCount: Number(count?.c ?? 0),
      createdAt: iso(Number(row.created_at)),
    },
    items: await attachPostMentions(db, await loadPostDtos(db, page, userId)),
    nextCursor,
  };
}

/**
 * POST /saved/collections/:id/items — file a post into a shelf. `{postId}`.
 *
 * Idempotent (the PK is `(collection_id, post_id)`), and it also records the
 * implicit bookmark so the feed's bookmark icon agrees with the shelf.
 */
export async function addToCollection(
  db: Db,
  userId: string,
  collectionId: string,
  input: { postId?: unknown },
): Promise<{ ok: true; added: boolean; itemCount: number }> {
  await ownedCollection(db, userId, collectionId);
  const postId = typeof input.postId === 'string' ? input.postId.trim() : '';
  if (postId.length === 0) throw badRequest('Thiếu postId');
  const post = await db.one<PostRow>('SELECT * FROM posts WHERE id = ? AND deleted = 0', [postId]);
  if (!post || (Number(post.archived_at ?? 0) > 0 && post.author_id !== userId)) {
    throw notFound('Không tìm thấy bài viết');
  }
  if (!(await canViewPost(db, post, userId))) {
    throw forbidden('Bạn không có quyền lưu bài viết riêng tư này vào bộ sưu tập');
  }

  const count = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM saved_items WHERE collection_id = ?', [
    collectionId,
  ]);
  if (Number(count?.c ?? 0) >= MAX_ITEMS) {
    throw badRequest(`Mỗi bộ sưu tập chỉ chứa tối đa ${MAX_ITEMS} bài viết`);
  }

  const now = nowMs();
  const added = await db.tx(async (tx) => {
    const result = await tx.run(
      `INSERT INTO saved_items (collection_id, post_id, user_id, created_at) VALUES (?, ?, ?, ?)
       ON CONFLICT (collection_id, post_id) DO NOTHING`,
      [collectionId, postId, userId, now],
    );
    // Filing keeps the bookmark in sync, but never *un*saves a post.
    await tx.run(
      'INSERT INTO post_saves (post_id, user_id, created_at) VALUES (?, ?, ?) ON CONFLICT (post_id, user_id) DO NOTHING',
      [postId, userId, now],
    );
    const fresh = await tx.one<{ c: number }>('SELECT COUNT(*) AS c FROM saved_items WHERE collection_id = ?', [
      collectionId,
    ]);
    return { inserted: result.changes > 0, itemCount: Number(fresh?.c ?? 0) };
  });
  return { ok: true, added: added.inserted, itemCount: added.itemCount };
}

/** DELETE /saved/collections/:id/items/:postId — remove a post from a shelf. */
export async function removeFromCollection(
  db: Db,
  userId: string,
  collectionId: string,
  postId: string,
): Promise<{ ok: true; removed: boolean; itemCount: number }> {
  await ownedCollection(db, userId, collectionId);
  const result = await db.run('DELETE FROM saved_items WHERE collection_id = ? AND post_id = ? AND user_id = ?', [
    collectionId,
    postId,
    userId,
  ]);
  const fresh = await db.one<{ c: number }>('SELECT COUNT(*) AS c FROM saved_items WHERE collection_id = ?', [
    collectionId,
  ]);
  return { ok: true, removed: result.changes > 0, itemCount: Number(fresh?.c ?? 0) };
}
