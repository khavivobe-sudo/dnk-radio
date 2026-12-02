/**
 * Google ID-token verification with zero dependencies:
 * fetch the Google JWKS, pick the key by `kid`, verify RS256 via node:crypto.
 * Results (JWKS) are cached for 10 minutes.
 */
import { createPublicKey, verify as cryptoVerify } from 'node:crypto';
import { config } from '../config.ts';
import { unauthorized } from './errors.ts';
import { logger } from './logger.ts';

export interface GoogleIdTokenPayload {
  sub: string;
  email: string;
  emailVerified: boolean;
  name?: string;
  picture?: string;
  aud: string;
  iss: string;
  exp: number;
}

interface Jwk {
  kid?: string;
  kty: string;
  n?: string;
  e?: string;
  alg?: string;
  use?: string;
}

interface JwksCache {
  keys: Jwk[];
  fetchedAt: number;
}

const JWKS_URL = 'https://www.googleapis.com/oauth2/v3/certs';
const JWKS_TTL_MS = 10 * 60 * 1000;
let cache: JwksCache | null = null;

function decodeSegment<T>(segment: string): T {
  return JSON.parse(Buffer.from(segment, 'base64url').toString('utf8')) as T;
}

async function fetchJwks(force = false): Promise<Jwk[]> {
  if (!force && cache && Date.now() - cache.fetchedAt < JWKS_TTL_MS) return cache.keys;
  let response: Response;
  try {
    response = await fetch(JWKS_URL, { signal: AbortSignal.timeout(5000) });
  } catch (err) {
    logger.warn('google_jwks_fetch_failed', { error: (err as Error).message });
    if (cache) return cache.keys;
    throw unauthorized('Không thể xác thực Google ID token');
  }
  if (!response.ok) {
    if (cache) return cache.keys;
    throw unauthorized('Không thể xác thực Google ID token');
  }
  const body = (await response.json()) as { keys?: Jwk[] };
  const keys = Array.isArray(body.keys) ? body.keys.filter((k) => k.kty === 'RSA') : [];
  cache = { keys, fetchedAt: Date.now() };
  return keys;
}

function jwkToPem(jwk: Jwk): string {
  return createPublicKey({ key: jwk as unknown as Record<string, unknown>, format: 'jwk' }).export({
    type: 'spki',
    format: 'pem',
  }) as string;
}

/**
 * Verify a Google ID token (RS256). Throws ApiError(UNAUTHORIZED) on any failure.
 * When GOOGLE_CLIENT_ID is empty, Google sign-in is disabled and every token is rejected.
 */
export async function verifyGoogleIdToken(idToken: string): Promise<GoogleIdTokenPayload> {
  if (!idToken || typeof idToken !== 'string') throw unauthorized('Thiếu Google ID token');
  if (config.googleClientIds.length === 0) {
    throw unauthorized('Google sign-in chưa được cấu hình trên máy chủ (thiếu GOOGLE_CLIENT_ID)');
  }

  const parts = idToken.split('.');
  if (parts.length !== 3) throw unauthorized('Google ID token không hợp lệ');

  let header: { alg?: string; kid?: string };
  let claims: {
    sub?: string;
    email?: string;
    email_verified?: boolean | string;
    name?: string;
    picture?: string;
    aud?: string;
    azp?: string;
    iss?: string;
    exp?: number;
  };
  try {
    header = decodeSegment(parts[0]);
    claims = decodeSegment(parts[1]);
  } catch {
    throw unauthorized('Google ID token không hợp lệ');
  }
  if (header.alg !== 'RS256') throw unauthorized('Google ID token không hợp lệ');

  const validIssuers = ['accounts.google.com', 'https://accounts.google.com'];
  if (!claims.iss || !validIssuers.includes(claims.iss)) throw unauthorized('Google ID token không hợp lệ');
  const audMatches = Boolean(claims.aud && config.googleClientIds.includes(claims.aud));
  const azpMatches = Boolean(claims.azp && config.googleClientIds.includes(claims.azp));
  if (!audMatches && !azpMatches) {
    throw unauthorized('Google ID token không khớp Client ID được phép');
  }
  const nowSec = Math.floor(Date.now() / 1000);
  if (typeof claims.exp !== 'number' || claims.exp + 60 < nowSec) throw unauthorized('Google ID token đã hết hạn');
  if (!claims.sub || !claims.email) throw unauthorized('Google ID token không hợp lệ');

  const signature = Buffer.from(parts[2], 'base64url');
  const signedData = Buffer.from(`${parts[0]}.${parts[1]}`, 'utf8');

  const tryKeys = async (force: boolean): Promise<boolean> => {
    const keys = await fetchJwks(force);
    const candidates = header.kid ? keys.filter((k) => k.kid === header.kid) : keys;
    for (const jwk of candidates) {
      try {
        const key = jwkToPem(jwk);
        if (cryptoVerify('RSA-SHA256', signedData, key, signature)) return true;
      } catch {
        // try next key
      }
    }
    return false;
  };

  let ok = await tryKeys(false);
  if (!ok) ok = await tryKeys(true); // key rotation
  if (!ok) throw unauthorized('Google ID token không hợp lệ');

  return {
    sub: claims.sub,
    email: String(claims.email).toLowerCase(),
    emailVerified: claims.email_verified === true || claims.email_verified === 'true',
    name: claims.name,
    picture: claims.picture,
    aud: claims.aud,
    iss: claims.iss,
    exp: claims.exp,
  };
}

/** Test seam. */
export function resetGoogleJwksCache(): void {
  cache = null;
}
