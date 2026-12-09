/**
 * Rewrites legacy raw-Railway media URLs (`https://dnk-api-production.up.railway.app/uploads/...`
 * and `/gift-assets/...`) in API responses to the canonical Cloudflare Edge Fortress origin
 * (`config.publicBaseUrl`, e.g. `https://app.dunukha.store`) so existing database records keep
 * loading cleanly once `EDGE_ORIGIN_SECRET` locks down direct origin access.
 */

export const LEGACY_RAILWAY_ORIGIN = 'https://dnk-api-production.up.railway.app';

const LEGACY_MEDIA_PREFIXES = [
  `${LEGACY_RAILWAY_ORIGIN}/uploads/`,
  `${LEGACY_RAILWAY_ORIGIN}/gift-assets/`,
] as const;

export function shouldRewriteLegacyOrigin(publicBaseUrl: string): boolean {
  const clean = publicBaseUrl.trim().replace(/\/+$/, '');
  if (!clean.startsWith('https://')) return false;
  return clean.toLowerCase() !== LEGACY_RAILWAY_ORIGIN;
}

export function rewriteLegacyMediaUrlString(value: string, publicBaseUrl: string): string {
  if (!shouldRewriteLegacyOrigin(publicBaseUrl)) return value;
  const cleanBase = publicBaseUrl.trim().replace(/\/+$/, '');
  for (const prefix of LEGACY_MEDIA_PREFIXES) {
    if (value.startsWith(prefix)) {
      return `${cleanBase}${value.slice(LEGACY_RAILWAY_ORIGIN.length)}`;
    }
  }
  return value;
}

/**
 * Recursively rewrites legacy Railway media URL strings inside plain JSON DTO trees.
 * Bounded to depth 16 and cycle-safe via `WeakSet`.
 */
export function rewriteLegacyMediaUrlsDeep<T>(
  value: T,
  publicBaseUrl: string,
  depth = 0,
  seen?: WeakSet<object>,
): T {
  if (depth > 16 || value === null || value === undefined) return value;
  if (typeof value === 'string') {
    return rewriteLegacyMediaUrlString(value, publicBaseUrl) as unknown as T;
  }
  if (typeof value !== 'object') return value;

  const visited = seen ?? new WeakSet<object>();
  if (visited.has(value as object)) return value;
  visited.add(value as object);

  if (Array.isArray(value)) {
    let changed = false;
    const out = new Array(value.length);
    for (let i = 0; i < value.length; i += 1) {
      const next = rewriteLegacyMediaUrlsDeep(value[i], publicBaseUrl, depth + 1, visited);
      if (next !== value[i]) changed = true;
      out[i] = next;
    }
    return (changed ? out : value) as unknown as T;
  }

  // Leave non-plain objects (Date, Buffer, Uint8Array, etc.) untouched
  const proto = Object.getPrototypeOf(value);
  if (proto !== Object.prototype && proto !== null) return value;

  const rec = value as Record<string, unknown>;
  let changed = false;
  const out: Record<string, unknown> = {};
  for (const key of Object.keys(rec)) {
    const orig = rec[key];
    const next = rewriteLegacyMediaUrlsDeep(orig, publicBaseUrl, depth + 1, visited);
    if (next !== orig) changed = true;
    out[key] = next;
  }
  return (changed ? out : value) as unknown as T;
}
