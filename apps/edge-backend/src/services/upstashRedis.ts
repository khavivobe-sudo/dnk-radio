/**
 * Upstash Redis Edge State & Rate-Limit Client
 *
 * Responsibilities:
 *  1. Following Bar Live-Dot Presence (`dj:live:<djId> -> roomId`) with O(N) single-roundtrip
 *     `MGET` so the mobile Following Bar renders glowing live dots that deep-link directly
 *     into `/live/room` without intermediate profile fetches.
 *  2. Active Live Room Score Leaderboard (`ZADD rooms:live`).
 *  3. Sliding-Window / Fixed-Window Edge Rate Limiter (`INCR` + `PEXPIRE` via REST pipeline).
 */
import type { EdgeEnv } from '../types.ts';

export interface RedisCommandAdapter {
  pipeline(commands: Array<Array<string | number>>): Promise<Array<{ result: unknown }>>;
}

export class UpstashHttpAdapter implements RedisCommandAdapter {
  private readonly _url: string;
  private readonly _token: string;
  private readonly _fetch: typeof fetch;

  constructor(
    env: Pick<EdgeEnv, 'UPSTASH_REDIS_REST_URL' | 'UPSTASH_REDIS_REST_TOKEN'>,
    fetchImpl: typeof fetch = fetch,
  ) {
    this._url = env.UPSTASH_REDIS_REST_URL.replace(/\/+$/, '');
    this._token = env.UPSTASH_REDIS_REST_TOKEN;
    this._fetch = fetchImpl;
  }

  async pipeline(commands: Array<Array<string | number>>): Promise<Array<{ result: unknown }>> {
    const res = await this._fetch(`${this._url}/pipeline`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${this._token}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(commands),
      signal: AbortSignal.timeout(5_000),
    });
    if (!res.ok) {
      throw new Error(`UPSTASH_HTTP_${res.status}`);
    }
    return (await res.json()) as Array<{ result: unknown }>;
  }
}

/** In-memory deterministic adapter for local dev & automated unit tests. */
export class InMemoryRedisAdapter implements RedisCommandAdapter {
  private readonly _kv = new Map<string, { value: string; expiresAtMs: number | null }>();

  private _getValid(key: string, now = Date.now()): string | null {
    const entry = this._kv.get(key);
    if (!entry) return null;
    if (entry.expiresAtMs !== null && now >= entry.expiresAtMs) {
      this._kv.delete(key);
      return null;
    }
    return entry.value;
  }

  async pipeline(commands: Array<Array<string | number>>): Promise<Array<{ result: unknown }>> {
    const now = Date.now();
    return commands.map((cmd) => {
      const op = String(cmd[0] ?? '').toUpperCase();
      if (op === 'SET') {
        const key = String(cmd[1]);
        const val = String(cmd[2]);
        const exIdx = cmd.findIndex((x) => String(x).toUpperCase() === 'EX');
        const ttlSec = exIdx >= 0 ? Number(cmd[exIdx + 1]) : null;
        this._kv.set(key, {
          value: val,
          expiresAtMs: ttlSec ? now + ttlSec * 1000 : null,
        });
        return { result: 'OK' };
      }
      if (op === 'DEL') {
        const key = String(cmd[1]);
        const deleted = this._kv.delete(key) ? 1 : 0;
        return { result: deleted };
      }
      if (op === 'MGET') {
        const keys = cmd.slice(1).map(String);
        return { result: keys.map((k) => this._getValid(k, now)) };
      }
      if (op === 'INCR') {
        const key = String(cmd[1]);
        const cur = Number(this._getValid(key, now) ?? '0') + 1;
        const prev = this._kv.get(key);
        this._kv.set(key, { value: String(cur), expiresAtMs: prev?.expiresAtMs ?? null });
        return { result: cur };
      }
      if (op === 'PEXPIRE') {
        const key = String(cmd[1]);
        const ms = Number(cmd[2]);
        const entry = this._kv.get(key);
        if (entry && entry.expiresAtMs === null) {
          entry.expiresAtMs = now + ms;
          return { result: 1 };
        }
        return { result: 0 };
      }
      return { result: null };
    });
  }
}

export class EdgePresenceAndRateLimiter {
  private readonly _redis: RedisCommandAdapter;

  constructor(redis: RedisCommandAdapter) {
    this._redis = redis;
  }

  /** Marks a DJ/User as actively broadcasting so followers see the glowing Live Dot. */
  async setUserLiveRoom(userId: string, roomId: string, ttlSeconds = 90): Promise<void> {
    await this._redis.pipeline([['SET', `dj:live:${userId}`, roomId, 'EX', ttlSeconds]]);
  }

  async clearUserLiveRoom(userId: string): Promise<void> {
    await this._redis.pipeline([['DEL', `dj:live:${userId}`]]);
  }

  /** Resolves `{ [followedUserId]: activeRoomId }` in a single Redis MGET roundtrip. */
  async getLiveRoomsForFollowedUsers(userIds: string[]): Promise<Record<string, string>> {
    if (userIds.length === 0) return {};
    const keys = userIds.map((id) => `dj:live:${id}`);
    const [resp] = await this._redis.pipeline([['MGET', ...keys]]);
    const values = Array.isArray(resp?.result) ? resp.result : [];
    const active: Record<string, string> = {};
    for (let i = 0; i < userIds.length; i++) {
      const roomId = values[i];
      if (typeof roomId === 'string' && roomId.length > 0) {
        active[userIds[i]] = roomId;
      }
    }
    return active;
  }

  /** Enforces per-user or per-IP rate limits at the Cloudflare Edge. */
  async checkRateLimit(
    scope: string,
    subjectId: string,
    limit: number,
    windowMs: number,
  ): Promise<{ allowed: boolean; current: number; remaining: number }> {
    const bucket = Math.floor(Date.now() / windowMs);
    const key = `rl:${scope}:${subjectId}:${bucket}`;
    const [incrRes] = await this._redis.pipeline([
      ['INCR', key],
      ['PEXPIRE', key, windowMs],
    ]);
    const count = Number(incrRes?.result ?? 1);
    return {
      allowed: count <= limit,
      current: count,
      remaining: Math.max(0, limit - count),
    };
  }
}
