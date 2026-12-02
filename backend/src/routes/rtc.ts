/**
 * Server-driven ICE configuration (v3.2).
 *
 * The APK never embeds TURN credentials. Instead it asks this endpoint before
 * joining a room, so credentials can be rotated, rate-limited and revoked
 * without shipping a new build.
 *
 * Provider priority (first configured wins):
 *   1. Cloudflare Realtime TURN — 1.000 GB/month free, ephemeral credentials.
 *      CLOUDFLARE_TURN_KEY_ID + CLOUDFLARE_TURN_API_TOKEN
 *   2. Metered / Open Relay — 20 GB/month free (0,5 GB without a card).
 *      METERED_DOMAIN + METERED_API_KEY
 *   3. Static coturn — TURN_URLS (or TURN_URL) + TURN_USERNAME + TURN_CREDENTIAL
 *   4. STUN only (works on the same LAN; no relay on mobile/CGNAT)
 */
import { Router, type Request } from 'express';
import { currentUser } from '../lib/http.ts';
import { logger } from '../lib/logger.ts';
import { optionalAuth } from '../middleware/auth.ts';
import { h, type RouteDeps } from './helpers.ts';

/** `currentUser` throws for anonymous callers; ICE is safe to serve publicly. */
function userIdOrAnonymous(req: Request): string {
  try {
    return currentUser(req)?.id ?? 'anon';
  } catch {
    return 'anon';
  }
}

export interface IceServer {
  urls: string | string[];
  username?: string;
  credential?: string;
}

interface CachedIce {
  servers: IceServer[];
  provider: string;
  expiresAt: number;
  identity?: string;
}

const CACHE_MS = 30 * 60 * 1000;

let cache: CachedIce | null = null;

const STUN_SERVERS: IceServer[] = [
  { urls: 'stun:stun.cloudflare.com:3478' },
  { urls: 'stun:stun.l.google.com:19302' },
];

function envList(...names: string[]): string[] {
  for (const name of names) {
    const value = process.env[name];
    if (value && value.trim()) {
      return value
        .split(',')
        .map((item) => item.trim())
        .filter(Boolean);
    }
  }
  return [];
}

async function cloudflareTurn(identity: string): Promise<CachedIce | null> {
  const keyId = process.env.CLOUDFLARE_TURN_KEY_ID;
  const token = process.env.CLOUDFLARE_TURN_API_TOKEN;
  if (!keyId || !token) return null;
  try {
    // `generate-ice-servers` returns the full transport matrix (UDP/TCP 443/80,
    // TURNS 5349) which matters on restrictive mobile networks.
    const res = await fetch(
      `https://rtc.live.cloudflare.com/v1/turn/keys/${keyId}/credentials/generate-ice-servers`,
      {
        method: 'POST',
        headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
        body: JSON.stringify({ ttl: 86_400 }),
        signal: AbortSignal.timeout(6000),
      },
    );
    if (!res.ok) {
      logger.warn('rtc_cloudflare_turn_failed', { status: res.status, identity });
      return null;
    }
    const json = (await res.json()) as { iceServers?: IceServer | IceServer[] };
    const raw = json.iceServers;
    const list = Array.isArray(raw) ? raw : raw ? [raw] : [];
    const servers = list
      .map((item) => ({ urls: item.urls, username: item.username, credential: item.credential }))
      .filter((item) => item.urls && item.username && item.credential);
    if (servers.length === 0) return null;
    return { servers, provider: 'cloudflare', expiresAt: Date.now() + CACHE_MS };
  } catch (err) {
    logger.warn('rtc_cloudflare_turn_error', { identity, error: err instanceof Error ? err.message : 'unknown' });
    return null;
  }
}

async function meteredTurn(): Promise<CachedIce | null> {
  const domain = process.env.METERED_DOMAIN;
  const apiKey = process.env.METERED_API_KEY;
  if (!domain || !apiKey) return null;
  try {
    const res = await fetch(
      `https://${domain}.metered.live/api/v1/turn/credentials?apiKey=${encodeURIComponent(apiKey)}`,
      { signal: AbortSignal.timeout(6000) },
    );
    if (!res.ok) return null;
    const json = (await res.json()) as IceServer[];
    if (!Array.isArray(json) || json.length === 0) return null;
    return { servers: json, provider: 'metered', expiresAt: Date.now() + CACHE_MS };
  } catch {
    return null;
  }
}

function staticTurn(): CachedIce | null {
  const urls = envList('TURN_URLS', 'TURN_URL');
  const username = process.env.TURN_USERNAME;
  const credential = process.env.TURN_CREDENTIAL;
  if (urls.length === 0 || !username || !credential) return null;
  return {
    servers: urls.map((url) => ({ urls: url, username, credential })),
    provider: 'coturn',
    expiresAt: Date.now() + CACHE_MS,
  };
}

async function resolveIce(identity: string): Promise<CachedIce> {
  if (cache && cache.expiresAt > Date.now() && (!cache.identity || cache.identity === identity)) {
    return cache;
  }
  const turn = (await cloudflareTurn(identity)) ?? (await meteredTurn()) ?? staticTurn();
  const resolved: CachedIce = {
    servers: [...STUN_SERVERS, ...(turn?.servers ?? [])],
    provider: turn?.provider ?? 'stun-only',
    expiresAt: Date.now() + (turn ? CACHE_MS : 60_000),
    identity: turn?.provider === 'cloudflare' ? identity : undefined,
  };
  cache = resolved;
  return resolved;
}

export function createRtcRouter(deps: RouteDeps): Router {
  const router = Router();

  router.get(
    '/rtc/ice',
    optionalAuth(deps.db),
    h(async (req, res) => {
      const ice = await resolveIce(userIdOrAnonymous(req));
      res.set('cache-control', 'private, max-age=300');
      res.json({
        iceServers: ice.servers,
        provider: ice.provider,
        ttlMs: Math.max(0, ice.expiresAt - Date.now()),
        serverTimeMs: Date.now(),
      });
    }),
  );

  return router;
}
