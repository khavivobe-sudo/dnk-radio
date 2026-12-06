/**
 * Decree 147/2024/ND-CP & Mobile JWT Edge Gate
 *
 * Enforces:
 *  1. Cryptographic HMAC-SHA256 JWT verification strictly bound to `aud: 'dnk-mobile-app'`
 *     (rejects any admin portal token or tampered token).
 *  2. Vietnam Mobile Phone OTP verification (`phoneVerified === true`) — or Citizen ID /
 *     Foreign Passport verification in legally defined cases — BEFORE allowing livestream
 *     creation, mic seat requests, chat/image comments, Community posts, or 24h Moments.
 *  3. Under-16 Minor Protection (`isMinorUnder16 === true` requires `guardianVerified === true`).
 *  4. Upstash Redis per-account sliding-window rate limiting (`rateLimit`).
 */
import type { EdgePresenceAndRateLimiter } from '../services/upstashRedis.ts';
import type { MobileUserClaims } from '../types.ts';

function base64UrlToBytes(input: string): Uint8Array {
  const pad = '='.repeat((4 - (input.length % 4)) % 4);
  const b64 = (input + pad).replace(/-/g, '+').replace(/_/g, '/');
  return Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
}

function bytesToBase64Url(bytes: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < bytes.length; i++) binary += String.fromCharCode(bytes[i]);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

export async function signHs256Jwt(
  payload: Record<string, unknown>,
  secret: string,
): Promise<string> {
  const headerB64 = bytesToBase64Url(
    new TextEncoder().encode(JSON.stringify({ alg: 'HS256', typ: 'JWT' })),
  );
  const payloadB64 = bytesToBase64Url(new TextEncoder().encode(JSON.stringify(payload)));
  const signingInput = `${headerB64}.${payloadB64}`;

  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const sig = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(signingInput));
  return `${signingInput}.${bytesToBase64Url(new Uint8Array(sig))}`;
}

export async function verifyHs256Jwt<T extends { exp: number; aud: string }>(
  token: string,
  secret: string,
  expectedAudience: string,
  nowSec = Math.floor(Date.now() / 1000),
): Promise<T> {
  const parts = token.split('.');
  if (parts.length !== 3) throw new Error('MALFORMED_JWT');

  const [headerB64, payloadB64, sigB64] = parts;
  let header: { alg?: string };
  try {
    header = JSON.parse(new TextDecoder().decode(base64UrlToBytes(headerB64))) as { alg?: string };
  } catch {
    throw new Error('MALFORMED_JWT');
  }
  if (header.alg !== 'HS256') throw new Error('UNSUPPORTED_JWT_ALG');
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['verify'],
  );

  const valid = await crypto.subtle.verify(
    'HMAC',
    key,
    base64UrlToBytes(sigB64),
    new TextEncoder().encode(`${headerB64}.${payloadB64}`),
  );
  if (!valid) throw new Error('INVALID_JWT_SIGNATURE');

  const claims = JSON.parse(new TextDecoder().decode(base64UrlToBytes(payloadB64))) as T;
  if (claims.aud !== expectedAudience) {
    throw new Error('JWT_AUDIENCE_MISMATCH');
  }
  if (typeof claims.exp !== 'number' || claims.exp <= nowSec) {
    throw new Error('JWT_EXPIRED');
  }
  return claims;
}

export function normalizeVietnamPhoneE164(raw: string): string {
  const digits = raw.replace(/[\s().-]/g, '');
  if (/^\+84[35789]\d{8}$/.test(digits)) return digits;
  if (/^0[35789]\d{8}$/.test(digits)) return `+84${digits.slice(1)}`;
  throw new Error('INVALID_VN_MOBILE_NUMBER');
}

export interface Decree147GateOptions {
  scope: 'go_live' | 'request_seat' | 'chat_or_image_comment' | 'community_post' | 'moment_24h' | 'diamond_purchase';
  rateLimitMax: number;
  rateLimitWindowMs: number;
}

export async function enforceDecree147Gate(
  request: Request,
  jwtSecret: string,
  limiter: EdgePresenceAndRateLimiter,
  options: Decree147GateOptions,
): Promise<MobileUserClaims> {
  const authHeader = request.headers.get('authorization') ?? '';
  if (!authHeader.toLowerCase().startsWith('bearer ')) {
    throw new Error('MISSING_BEARER_TOKEN');
  }
  const token = authHeader.slice(7).trim();
  const claims = await verifyHs256Jwt<MobileUserClaims>(token, jwtSecret, 'dnk-mobile-app');

  // Decree 147/2024/ND-CP Art. 24: Only accounts verified by VN mobile phone OTP
  // (or verified Citizen ID / Passport where legally applicable) may livestream, post, or comment.
  if (!claims.phoneVerified || claims.verificationMethod === 'unverified') {
    throw new Error('DECREE147_PHONE_OTP_REQUIRED');
  }

  // Decree 147/2024/ND-CP Child Protection: Under-16 accounts require parent/guardian verification.
  if (claims.isMinorUnder16 && !claims.guardianVerified) {
    throw new Error('DECREE147_GUARDIAN_CONSENT_REQUIRED');
  }

  const rateLimit = await limiter.checkRateLimit(
    options.scope,
    claims.sub,
    options.rateLimitMax,
    options.rateLimitWindowMs,
  );
  if (!rateLimit.allowed) {
    throw new Error(`RATE_LIMIT_EXCEEDED_${options.scope.toUpperCase()}`);
  }

  return claims;
}
