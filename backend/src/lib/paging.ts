/** Cursor-pagination helpers shared by list endpoints (contract §0). */
import { encodeCursor, type Cursor } from './validate.ts';

export interface WithCreatedAt {
  id: string;
  created_at: number;
}

/** SQL fragment for a `created_at DESC, id DESC` cursor page. */
export function descCursorClause(cursor: Cursor | null, column = 'created_at'): { sql: string; params: Array<string | number> } {
  if (!cursor) return { sql: '', params: [] };
  return {
    sql: ` AND (${column} < ? OR (${column} = ? AND id < ?))`,
    params: [cursor.k, cursor.k, cursor.id],
  };
}

/** Given rows fetched DESC (limit+1), return the page + nextCursor. */
export function paginateDesc<T extends WithCreatedAt>(
  rows: T[],
  limit: number,
): { items: T[]; nextCursor: string | null } {
  if (rows.length <= limit) return { items: rows, nextCursor: null };
  const items = rows.slice(0, limit);
  const last = items[items.length - 1];
  return { items, nextCursor: encodeCursor({ k: last.created_at, id: last.id }) };
}

/** Given rows fetched DESC (limit+1) for chat, return ascending page + cursor for older messages. */
export function paginateChatDesc<T extends WithCreatedAt>(
  rows: T[],
  limit: number,
): { items: T[]; nextCursor: string | null } {
  const { items, nextCursor } = paginateDesc(rows, limit);
  return { items: [...items].reverse(), nextCursor };
}

/**
 * Score-based cursor (`k` = score, `id` = room id) used by leaderboards.
 * Score pages are stable enough without a per-row created_at.
 */
export function paginateScore<T extends { id: string; score: number }>(
  rows: T[],
  limit: number,
): { items: T[]; nextCursor: string | null } {
  if (rows.length <= limit) return { items: rows, nextCursor: null };
  const items = rows.slice(0, limit);
  const last = items[items.length - 1];
  return { items, nextCursor: encodeCursor({ k: last.score, id: last.id }) };
}
