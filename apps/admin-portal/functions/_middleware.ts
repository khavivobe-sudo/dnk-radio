/**
 * Cloudflare Pages Zero-Trust Network Gate (`functions/_middleware.ts`)
 *
 * Cryptographically verifies the Cloudflare Access RS256 JWT assertion
 * (`Cf-Access-Jwt-Assertion`) against the team's JWKS endpoint
 * (`https://<CF_ACCESS_TEAM_DOMAIN>/cdn-cgi/access/certs`), checking
 * signature, `aud`, `exp`, and `nbf` BEFORE serving even static HTML/JS
 * of `apps/admin-portal`.
 */

interface CfAccessJwk extends JsonWebKey {
  kid?: string;
  alg?: string;
  kty?: string;
}

const jwksCache = new Map<string, { keys: CfAccessJwk[]; fetchedAt: number }>();
const JWKS_TTL_MS = 5 * 60 * 1000;
const JWKS_FORCE_REFRESH_COOLDOWN_MS = 30 * 1000;
const JWKS_FETCH_TIMEOUT_MS = 8_000;
const SAFE_HOSTNAME_RE = /^[a-z0-9-]+(?:\.[a-z0-9-]+)+$/i;

const FORBIDDEN_HEADERS: Record<string, string> = {
  'Content-Type': 'text/plain; charset=utf-8',
  'Cache-Control': 'no-store, no-cache, must-revalidate, max-age=0',
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'X-Robots-Tag': 'noindex, nofollow, noarchive',
  'Referrer-Policy': 'no-referrer',
};

function sanitizeTeamDomain(teamDomain: string): string | null {
  const cleanHost = teamDomain.replace(/^https?:\/\//i, '').replace(/\/.*$/, '').trim().toLowerCase();
  if (!cleanHost || !SAFE_HOSTNAME_RE.test(cleanHost)) return null;
  return cleanHost;
}

function base64UrlToBytes(input: string): Uint8Array<ArrayBuffer> {
  const pad = '='.repeat((4 - (input.length % 4)) % 4);
  const b64 = (input + pad).replace(/-/g, '+').replace(/_/g, '/');
  const bin = atob(b64);
  const buf = new ArrayBuffer(bin.length);
  const out = new Uint8Array(buf);
  for (let i = 0; i < bin.length; i += 1) out[i] = bin.charCodeAt(i);
  return out;
}

function decodeJsonSegment<T>(segment: string): T {
  return JSON.parse(new TextDecoder().decode(base64UrlToBytes(segment))) as T;
}

async function loadTeamJwks(teamDomain: string, forceRefresh = false): Promise<CfAccessJwk[]> {
  const cleanHost = sanitizeTeamDomain(teamDomain);
  if (!cleanHost) throw new Error('INVALID_TEAM_DOMAIN');
  const now = Date.now();
  const cached = jwksCache.get(cleanHost);
  if (cached) {
    const age = now - cached.fetchedAt;
    if (!forceRefresh && age < JWKS_TTL_MS) {
      return cached.keys;
    }
    if (forceRefresh && age < JWKS_FORCE_REFRESH_COOLDOWN_MS) {
      return cached.keys;
    }
  }
  const res = await fetch(`https://${cleanHost}/cdn-cgi/access/certs`, {
    headers: { Accept: 'application/json' },
    signal: AbortSignal.timeout(JWKS_FETCH_TIMEOUT_MS),
  });
  if (!res.ok) throw new Error('JWKS_FETCH_FAILED');
  const data = (await res.json()) as { keys?: CfAccessJwk[] };
  const keys = Array.isArray(data.keys) ? data.keys : [];
  if (keys.length === 0) throw new Error('JWKS_EMPTY');
  jwksCache.set(cleanHost, { keys, fetchedAt: now });
  return keys;
}

async function verifyCfAccessJwt(assertion: string, expectedAud: string, teamDomain: string): Promise<boolean> {
  const parts = assertion.split('.');
  if (parts.length !== 3) return false;
  const [hdrB64, payloadB64, sigB64] = parts;

  let header: { alg?: string; kid?: string };
  let payload: { aud?: string | string[]; exp?: number; nbf?: number; iss?: string };
  try {
    header = decodeJsonSegment(hdrB64);
    payload = decodeJsonSegment(payloadB64);
  } catch {
    return false;
  }
  if (header.alg !== 'RS256' || !header.kid) return false;

  const nowSec = Math.floor(Date.now() / 1000);
  if (typeof payload.exp !== 'number' || payload.exp <= nowSec) return false;
  if (typeof payload.nbf === 'number' && payload.nbf > nowSec + 30) return false;

  const audList = Array.isArray(payload.aud) ? payload.aud : [payload.aud];
  if (!audList.includes(expectedAud)) return false;

  const cleanHost = sanitizeTeamDomain(teamDomain);
  if (!cleanHost) return false;
  if (typeof payload.iss !== 'string' || payload.iss !== `https://${cleanHost}`) return false;

  let keys = await loadTeamJwks(cleanHost, false);
  let jwk = keys.find((k) => k.kid === header.kid && k.kty === 'RSA' && (!k.alg || k.alg === 'RS256'));
  if (!jwk) {
    keys = await loadTeamJwks(cleanHost, true);
    jwk = keys.find((k) => k.kid === header.kid && k.kty === 'RSA' && (!k.alg || k.alg === 'RS256'));
  }
  if (!jwk) return false;

  const cryptoKey = await crypto.subtle.importKey(
    'jwk',
    jwk,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['verify'],
  );
  const sigBytes = base64UrlToBytes(sigB64);
  const signedData = new TextEncoder().encode(`${hdrB64}.${payloadB64}`);
  return crypto.subtle.verify('RSASSA-PKCS1-v1_5', cryptoKey, sigBytes, signedData);
}

export async function onRequest(context: {
  request: Request;
  env: { CF_ACCESS_AUD?: string; CF_ACCESS_TEAM_DOMAIN?: string; ALLOW_LOCAL_DEV?: string };
  next: () => Promise<Response>;
}): Promise<Response> {
  const { request, env, next } = context;
  const url = new URL(request.url);

  if (env.ALLOW_LOCAL_DEV === 'true' && (url.hostname === 'localhost' || url.hostname === '127.0.0.1')) {
    return next();
  }

  const assertion = request.headers.get('cf-access-jwt-assertion')?.trim() ?? '';
  const expectedAud = env.CF_ACCESS_AUD?.trim() ?? '';
  const teamDomain = env.CF_ACCESS_TEAM_DOMAIN?.trim() ?? '';

  if (!assertion || !expectedAud || !teamDomain) {
    return new Response('403 Forbidden — Cloudflare Access Zero-Trust Required', {
      status: 403,
      headers: FORBIDDEN_HEADERS,
    });
  }

  let valid = false;
  try {
    valid = await verifyCfAccessJwt(assertion, expectedAud, teamDomain);
  } catch (err) {
    valid = false;
    void err;
  }

  if (!valid) {
    return new Response('403 Forbidden — Invalid Cloudflare Access Assertion', {
      status: 403,
      headers: FORBIDDEN_HEADERS,
    });
  }

  return next();
}
