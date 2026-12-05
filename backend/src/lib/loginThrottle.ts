/**
 * Brute-force protection for login endpoints.
 *
 *  - at most `perMinute` attempts per minute per (IP) and per (username);
 *  - after `lockAfter` failed attempts inside `failWindowMs`, the key is locked
 *    for `lockMs` (default 15 min) and every attempt is refused with Retry-After;
 *  - a successful login clears that username's failures only (never the IP's).
 *
 * In-memory, bounded; fine for a single Railway instance. Move to Redis if the
 * API is ever scaled horizontally.
 */
import { RateLimiter } from './rateLimit.ts';

interface FailState {
  fails: number[];
  lockedUntil: number;
}

export interface ThrottleVerdict {
  allowed: boolean;
  retryAfterSec: number;
  reason?: 'rate' | 'locked';
}

export class LoginThrottle {
  private readonly rate: RateLimiter;
  private readonly state = new Map<string, FailState>();
  private readonly lockAfter: number;
  private readonly failWindowMs: number;
  private readonly lockMs: number;
  private readonly maxKeys: number;

  constructor(perMinute = 5, lockAfter = 10, failWindowMs = 10 * 60_000, lockMs = 15 * 60_000, maxKeys = 50_000) {
    this.lockAfter = lockAfter;
    this.failWindowMs = failWindowMs;
    this.lockMs = lockMs;
    this.maxKeys = maxKeys;
    this.rate = new RateLimiter(perMinute, 60_000);
  }

  private keys(ip: string, username: string): string[] {
    return [`ip:${ip}`, `u:${username.toLowerCase().slice(0, 64)}`];
  }

  /** Call before verifying credentials. */
  check(ip: string, username: string): ThrottleVerdict {
    const now = Date.now();
    for (const k of this.keys(ip, username)) {
      const st = this.state.get(k);
      if (st && st.lockedUntil > now) {
        return { allowed: false, retryAfterSec: Math.ceil((st.lockedUntil - now) / 1000), reason: 'locked' };
      }
    }
    for (const k of this.keys(ip, username)) {
      const r = this.rate.check(k);
      if (!r.allowed) return { allowed: false, retryAfterSec: r.retryAfterSec, reason: 'rate' };
    }
    return { allowed: true, retryAfterSec: 0 };
  }

  /** Records a failure; returns number of recent failures for the username key. */
  fail(ip: string, username: string): number {
    const now = Date.now();
    let userFails = 0;
    for (const k of this.keys(ip, username)) {
      const st = this.state.get(k) ?? { fails: [], lockedUntil: 0 };
      st.fails = st.fails.filter((t) => t > now - this.failWindowMs);
      st.fails.push(now);
      if (st.fails.length >= this.lockAfter) {
        st.lockedUntil = now + this.lockMs;
        st.fails = [];
      }
      this.state.set(k, st);
      if (k.startsWith('u:')) userFails = st.fails.length;
    }
    if (this.state.size > this.maxKeys) {
      for (const k of this.state.keys()) {
        if (this.state.size <= this.maxKeys) break;
        this.state.delete(k);
      }
    }
    return userFails;
  }

  success(username: string): void {
    this.state.delete(`u:${username.toLowerCase().slice(0, 64)}`);
  }

  reset(): void {
    this.state.clear();
    this.rate.reset();
  }
}
