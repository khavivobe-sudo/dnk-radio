/**
 * HS256 JWT implementation using only node:crypto (no dependency).
 * Access tokens only. Refresh tokens are opaque random strings stored hashed.
 */
import { createHmac, randomBytes, timingSafeEqual } from 'node:crypto';
import { config } from '../config.ts';
import { ErrorCodes, ApiError, tokenExpired, unauthorized } from './errors.ts';

export interface AccessClaims {
  sub: string;
  role: string;
  username?: string;
  deviceId?: string;
  /** Session id (refresh-token family) — used by /auth/sessions. */
  sid?: string;
  type: 'access';
  iss?: string;
  aud?: string;
  iat: number;
  exp: number;
  jti: string;
}

const HEADER = { alg: 'HS256', typ: 'JWT' } as const;
const ISSUER = 'dnk-radio';
const AUDIENCE = 'dnk-radio-app';

function b64url(input: Buffer | string): string {
  return Buffer.from(input).toString('base64url');
}

function sign(data: string, secret: string): string {
  return createHmac('sha256', secret).update(data).digest('base64url');
}

export function signAccessToken(
  user: { id: string; role: string; username: string },
  opts: { deviceId?: string; sessionId?: string; ttlSec?: number; secret?: string } = {},
): { token: string; expiresIn: number } {
  const ttl = opts.ttlSec ?? config.accessTtlSec;
  const now = Math.floor(Date.now() / 1000);
  const claims: AccessClaims = {
    sub: user.id,
    role: user.role,
    username: user.username,
    deviceId: opts.deviceId,
    sid: opts.sessionId,
    type: 'access',
    iss: ISSUER,
    aud: AUDIENCE,
    iat: now,
    exp: now + ttl,
    jti: `${now}.${randomBytes(12).toString('hex')}`,
  };
  const header = b64url(JSON.stringify(HEADER));
  const payload = b64url(JSON.stringify(claims));
  const signature = sign(`${header}.${payload}`, opts.secret ?? config.jwtAccessSecret);
  return { token: `${header}.${payload}.${signature}`, expiresIn: ttl };
}

export function verifyAccessToken(token: string, secret: string = config.jwtAccessSecret): AccessClaims {
  if (typeof token !== 'string' || token.length === 0) throw unauthorized();
  const parts = token.split('.');
  if (parts.length !== 3) throw unauthorized('Malformed token');
  const [headerB64, payloadB64, signature] = parts;
  let header: { alg?: string; typ?: string };
  let payload: AccessClaims;
  try {
    header = JSON.parse(Buffer.from(headerB64, 'base64url').toString('utf8'));
    payload = JSON.parse(Buffer.from(payloadB64, 'base64url').toString('utf8'));
  } catch {
    throw unauthorized('Malformed token');
  }
  if (header.alg !== 'HS256') throw unauthorized('Unsupported token algorithm');
  const expected = sign(`${headerB64}.${payloadB64}`, secret);
  const a = Buffer.from(expected);
  const b = Buffer.from(signature);
  if (a.length !== b.length || !timingSafeEqual(a, b)) throw unauthorized('Invalid token signature');
  if (payload.type !== 'access') throw unauthorized('Invalid token type');
  // Prevent cross-audience token confusion (e.g., admin-portal JWT replayed as mobile token)
  if (payload.aud !== undefined && payload.aud !== AUDIENCE) {
    throw unauthorized('Invalid token audience');
  }
  if (payload.iss !== undefined && payload.iss !== ISSUER) {
    throw unauthorized('Invalid token issuer');
  }
  const nowSec = Math.floor(Date.now() / 1000);
  if (typeof payload.exp !== 'number' || payload.exp <= nowSec) throw tokenExpired();
  if (typeof payload.sub !== 'string' || payload.sub.length === 0) throw unauthorized('Invalid token subject');
  return { ...payload, iss: ISSUER, aud: AUDIENCE } as AccessClaims;
}

/** Best-effort claim extraction without verification (used for dev diagnostics only). */
export function decodeTokenUnsafe(token: string): Record<string, unknown> | null {
  try {
    const payload = token.split('.')[1];
    return JSON.parse(Buffer.from(payload, 'base64url').toString('utf8'));
  } catch {
    return null;
  }
}

export { ErrorCodes, ApiError };
