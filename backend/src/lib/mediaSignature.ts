/**
 * Constant-time HMAC-SHA256 Signed Media URL Utility
 *
 * Generates and validates expiring HMAC signatures for protected media paths
 * (`/uploads/...`, `/gift-assets/...`) so scraped URLs cannot be replayed indefinitely.
 */
import { createHmac, timingSafeEqual } from 'node:crypto';

export interface SignedMediaResult {
  path: string;
  exp: number;
  sig: string;
  url: string;
}

export type MediaSignatureCheck =
  | { ok: true }
  | { ok: false; reason: 'missing' | 'malformed' | 'expired' | 'invalid_signature' };

function normalizeMediaPath(rawPath: string): string {
  const clean = rawPath.split('?')[0]?.trim() ?? '';
  return clean.startsWith('/') ? clean : `/${clean}`;
}

function computeSignature(mediaPath: string, exp: number, secret: string, viewerId?: string | null): string {
  const payload = viewerId ? `${mediaPath}|${exp}|${viewerId}` : `${mediaPath}|${exp}`;
  return createHmac('sha256', secret).update(payload).digest('base64url');
}

/** Signs a media path with an expiring HMAC-SHA256 token. */
export function signMediaPath(
  mediaPath: string,
  secret: string,
  opts?: { ttlSec?: number; nowSec?: number; viewerId?: string | null },
): SignedMediaResult {
  const normalized = normalizeMediaPath(mediaPath);
  const nowSec = typeof opts?.nowSec === 'number' ? Math.floor(opts.nowSec) : Math.floor(Date.now() / 1000);
  const ttlSec = Math.max(10, Math.min(86_400 * 7, Math.floor(opts?.ttlSec ?? 900)));
  const exp = nowSec + ttlSec;
  const viewerId = opts?.viewerId ? String(opts.viewerId).trim() : null;
  const sig = computeSignature(normalized, exp, secret, viewerId);
  const params = new URLSearchParams({ exp: String(exp), sig });
  if (viewerId) params.set('uid', viewerId);
  return {
    path: normalized,
    exp,
    sig,
    url: `${normalized}?${params.toString()}`,
  };
}

/** Verifies an expiring HMAC-SHA256 signature in constant time. */
export function verifyMediaSignature(
  mediaPath: string,
  params: { exp?: string | number | null; sig?: string | null; uid?: string | null },
  secret: string,
  nowSec?: number,
): MediaSignatureCheck {
  if (!secret) return { ok: false, reason: 'invalid_signature' };
  const expRaw = params.exp;
  const sigRaw = typeof params.sig === 'string' ? params.sig.trim() : '';
  if (expRaw === undefined || expRaw === null || expRaw === '' || !sigRaw) {
    return { ok: false, reason: 'missing' };
  }
  const exp = Number(expRaw);
  if (!Number.isInteger(exp) || exp <= 0) {
    return { ok: false, reason: 'malformed' };
  }
  const now = typeof nowSec === 'number' ? Math.floor(nowSec) : Math.floor(Date.now() / 1000);
  if (exp < now) {
    return { ok: false, reason: 'expired' };
  }
  const normalized = normalizeMediaPath(mediaPath);
  const viewerId = typeof params.uid === 'string' && params.uid.trim().length > 0 ? params.uid.trim() : null;
  const expected = computeSignature(normalized, exp, secret, viewerId);
  const a = Buffer.from(sigRaw, 'utf8');
  const b = Buffer.from(expected, 'utf8');
  if (a.length !== b.length || !timingSafeEqual(a, b)) {
    return { ok: false, reason: 'invalid_signature' };
  }
  return { ok: true };
}
