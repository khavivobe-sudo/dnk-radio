/** Request validation helpers (zod) + cursor pagination codec. */
import { z } from 'zod';
import { badRequest } from './errors.ts';

export const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export const zUuid = z.string().regex(UUID_RE, 'ID không hợp lệ');
export const zNonEmpty = (max = 500) => z.string().trim().min(1, 'Không được để trống').max(max);

export function parse<T>(schema: z.ZodType<T>, data: unknown): T {
  const result = schema.safeParse(data);
  if (result.success) return result.data;
  const issues = result.error.issues.map((issue) => ({
    path: issue.path.map(String).join('.'),
    message: issue.message,
  }));
  const fields: Record<string, string> = {};
  for (const issue of issues) if (issue.path) fields[issue.path] = issue.message;
  throw badRequest(issues[0]?.message ?? 'Dữ liệu không hợp lệ', { fields, issues });
}

export interface PageQuery {
  limit: number;
  cursor: string | null;
}

export function parsePageQuery(
  query: Record<string, unknown>,
  defaultLimit = 20,
  maxLimit = 50,
): PageQuery {
  const rawLimit = query.limit;
  let limit = defaultLimit;
  if (rawLimit !== undefined && rawLimit !== '') {
    const n = Number(Array.isArray(rawLimit) ? rawLimit[0] : rawLimit);
    if (!Number.isFinite(n) || !Number.isInteger(n)) throw badRequest('limit phải là số nguyên');
    limit = Math.min(maxLimit, Math.max(1, n));
  }
  const rawCursor = query.cursor;
  const cursorValue = Array.isArray(rawCursor) ? rawCursor[0] : rawCursor;
  const cursor = typeof cursorValue === 'string' && cursorValue.length > 0 ? cursorValue : null;
  return { limit, cursor };
}

export interface Cursor {
  /** sort key (epoch ms or numeric score) */
  k: number;
  /** tie breaker id */
  id: string;
}

export function encodeCursor(c: Cursor): string {
  return Buffer.from(JSON.stringify({ k: c.k, id: c.id }), 'utf8').toString('base64url');
}

export function decodeCursor(raw: string | null): Cursor | null {
  if (!raw) return null;
  try {
    const parsed = JSON.parse(Buffer.from(raw, 'base64url').toString('utf8')) as Partial<Cursor>;
    if (typeof parsed.k !== 'number' || typeof parsed.id !== 'string' || !parsed.id) {
      throw new Error('bad cursor');
    }
    return { k: parsed.k, id: parsed.id };
  } catch {
    throw badRequest('cursor không hợp lệ');
  }
}

export function page<T>(items: T[], limit: number, cursorOf: (item: T) => Cursor): {
  items: T[];
  nextCursor: string | null;
} {
  if (items.length <= limit) return { items, nextCursor: null };
  const pageItems = items.slice(0, limit);
  const last = pageItems[pageItems.length - 1];
  return { items: pageItems, nextCursor: encodeCursor(cursorOf(last)) };
}

/** Replace `?` placeholders sequentially (for dynamic IN clauses we inline ids only when safe). */
export function placeholders(count: number): string {
  return Array.from({ length: count }, () => '?').join(',');
}
