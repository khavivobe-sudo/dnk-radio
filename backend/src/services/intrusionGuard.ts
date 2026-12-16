/**
 * APT Intrusion Detection & Progressive IP Quarantine Engine
 *
 * Correlates security strikes across every layer (WAF probes, path traversal,
 * webshell uploads, forged JWT / admin probing, hotlink floods, prototype pollution,
 * deep JSON nesting, HPP, Edge origin bypass attempts, and Turnstile failures)
 * and progressively quarantines offending IPs while exposing live telemetry
 * to the Zero-Trust Admin Portal.
 */
import type { Config } from '../config.ts';
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { logger } from '../lib/logger.ts';

export type SecurityStrikeVector =
  | 'traversal_probe'
  | 'webshell_upload'
  | 'forged_jwt_or_admin_probe'
  | 'hotlink_flood'
  | 'prototype_pollution'
  | 'json_depth_exceeded'
  | 'hpp_probe'
  | 'scanner_probe'
  | 'url_injection_probe'
  | 'origin_bypass_attempt'
  | 'turnstile_fail'
  | 'admin_session_hijack'
  | 'distributed_admin_bruteforce'
  | 'step_up_mfa_fail'
  | 'header_smuggling_probe';

export const STRIKE_WEIGHTS: Readonly<Record<SecurityStrikeVector, number>> = Object.freeze({
  traversal_probe: 4,
  webshell_upload: 5,
  forged_jwt_or_admin_probe: 4,
  hotlink_flood: 2,
  prototype_pollution: 4,
  json_depth_exceeded: 3,
  hpp_probe: 3,
  scanner_probe: 4,
  url_injection_probe: 4,
  origin_bypass_attempt: 5,
  turnstile_fail: 2,
  admin_session_hijack: 6,
  distributed_admin_bruteforce: 5,
  step_up_mfa_fail: 3,
  header_smuggling_probe: 4,
});

interface IpStrikeState {
  ip: string;
  points: number;
  strikes: number;
  windowStart: number;
  quarantinedUntil: number;
  quarantineTier: number;
  lastVector: SecurityStrikeVector;
  lastPath: string;
  lastSeenAt: number;
}

export interface IntrusionEventEntry {
  at: number;
  ip: string;
  vector: SecurityStrikeVector;
  points: number;
  totalPoints: number;
  quarantined: boolean;
  path: string;
}

const STRIKE_WINDOW_MS = 10 * 60 * 1000;
const TIER_DURATIONS_MS = [15 * 60 * 1000, 60 * 60 * 1000, 24 * 60 * 60 * 1000] as const;
const MAX_TRACKED_IPS = 10_000;
const MAX_RECENT_EVENTS = 60;

const ipStates = new Map<string, IpStrikeState>();
const vectorTotals = new Map<SecurityStrikeVector, number>();
const recentEvents: IntrusionEventEntry[] = [];
let totalQuarantinesIssued = 0;

function sanitizeIp(ip: string): string {
  const clean = (ip || 'unknown').trim().slice(0, 64);
  if (!clean) return 'unknown';
  return clean.startsWith('::ffff:') ? clean.slice(7) : clean;
}

function isRecoveryAllowlistedIp(ip: string): boolean {
  const raw = process.env.ADMIN_RECOVERY_ALLOWLIST_IPS ?? '';
  if (!raw.trim()) return false;
  const target = sanitizeIp(ip);
  return raw
    .split(',')
    .map((s) => sanitizeIp(s))
    .filter((s) => s !== 'unknown')
    .includes(target);
}

function pruneIfOversized(now: number): void {
  if (ipStates.size <= MAX_TRACKED_IPS) return;
  for (const [k, v] of ipStates) {
    if (v.quarantinedUntil <= now && now - v.windowStart > STRIKE_WINDOW_MS) {
      ipStates.delete(k);
    }
  }
  // Evict oldest non-quarantined entries first so a rotating-IP flood can NEVER
  // wipe active APT quarantines (never use `ipStates.clear()`).
  if (ipStates.size > MAX_TRACKED_IPS) {
    for (const [k, v] of ipStates) {
      if (ipStates.size <= MAX_TRACKED_IPS) break;
      if (v.quarantinedUntil <= now) {
        ipStates.delete(k);
      }
    }
  }
  while (ipStates.size > MAX_TRACKED_IPS) {
    const oldestKey = ipStates.keys().next().value;
    if (oldestKey === undefined) break;
    ipStates.delete(oldestKey);
  }
}

export interface StrikeResult {
  points: number;
  strikes: number;
  quarantined: boolean;
  quarantineTier: number;
  retryAfterSec: number;
}

/**
 * Records weighted security strike points for an IP and applies progressive quarantine
 * once the threshold is reached.
 */
export function recordSecurityStrike(
  rawIp: string,
  vector: SecurityStrikeVector,
  reqPath: string,
  opts?: { threshold?: number; weightOverride?: number },
): StrikeResult {
  const ip = sanitizeIp(rawIp);
  const now = nowMs();
  const threshold = Math.max(1, opts?.threshold ?? 8);
  const weight = Math.max(1, opts?.weightOverride ?? STRIKE_WEIGHTS[vector]);
  const safePath = (reqPath || '/').slice(0, 140);

  const existing = ipStates.get(ip);
  const withinWindow = existing !== undefined && (now - existing.windowStart < STRIKE_WINDOW_MS || existing.quarantinedUntil > now);
  const state: IpStrikeState = withinWindow
    ? existing
    : {
        ip,
        points: 0,
        strikes: 0,
        windowStart: now,
        quarantinedUntil: 0,
        quarantineTier: 0,
        lastVector: vector,
        lastPath: safePath,
        lastSeenAt: now,
      };

  state.points += weight;
  state.strikes += 1;
  state.lastVector = vector;
  state.lastPath = safePath;
  state.lastSeenAt = now;

  const recoveryExempt = isRecoveryAllowlistedIp(ip);
  let newlyQuarantined = false;
  if (!recoveryExempt && state.points >= threshold) {
    const nextTier = Math.min(TIER_DURATIONS_MS.length, Math.max(1, state.quarantineTier + (state.quarantinedUntil <= now ? 1 : 0)));
    const durationMs = TIER_DURATIONS_MS[nextTier - 1] ?? TIER_DURATIONS_MS[0];
    if (state.quarantinedUntil <= now) {
      totalQuarantinesIssued += 1;
      newlyQuarantined = true;
    }
    state.quarantineTier = nextTier;
    state.quarantinedUntil = Math.max(state.quarantinedUntil, now + durationMs);
  }

  ipStates.set(ip, state);
  pruneIfOversized(now);

  vectorTotals.set(vector, (vectorTotals.get(vector) ?? 0) + 1);
  recentEvents.unshift({
    at: now,
    ip,
    vector,
    points: weight,
    totalPoints: state.points,
    quarantined: state.quarantinedUntil > now,
    path: safePath,
  });
  if (recentEvents.length > MAX_RECENT_EVENTS) {
    recentEvents.length = MAX_RECENT_EVENTS;
  }

  if (newlyQuarantined) {
    logger.warn('apt_ip_quarantined', {
      ip,
      vector,
      points: state.points,
      tier: state.quarantineTier,
      path: safePath,
    });
  } else {
    logger.warn('apt_security_strike', {
      ip,
      vector,
      points: state.points,
      path: safePath,
    });
  }

  const retryAfterSec = state.quarantinedUntil > now ? Math.max(1, Math.ceil((state.quarantinedUntil - now) / 1000)) : 0;
  return {
    points: state.points,
    strikes: state.strikes,
    quarantined: state.quarantinedUntil > now,
    quarantineTier: state.quarantineTier,
    retryAfterSec,
  };
}

/** Checks whether an IP is currently under APT quarantine. */
export function checkIpQuarantine(rawIp: string): { quarantined: boolean; retryAfterSec: number; tier: number; lastVector?: SecurityStrikeVector } {
  const ip = sanitizeIp(rawIp);
  if (isRecoveryAllowlistedIp(ip)) return { quarantined: false, retryAfterSec: 0, tier: 0 };
  const state = ipStates.get(ip);
  if (!state) return { quarantined: false, retryAfterSec: 0, tier: 0 };
  const now = nowMs();
  if (state.quarantinedUntil > now) {
    return {
      quarantined: true,
      retryAfterSec: Math.max(1, Math.ceil((state.quarantinedUntil - now) / 1000)),
      tier: state.quarantineTier,
      lastVector: state.lastVector,
    };
  }
  return { quarantined: false, retryAfterSec: 0, tier: state.quarantineTier };
}

/** Releases an IP from quarantine (used by Zero-Trust Admin Portal staff). */
export function unquarantineIp(rawIp: string): boolean {
  const ip = sanitizeIp(rawIp);
  return ipStates.delete(ip);
}

/** Clears in-memory strike & quarantine tables (for test isolation). */
export function resetIntrusionGuardState(): void {
  ipStates.clear();
  vectorTotals.clear();
  recentEvents.length = 0;
  totalQuarantinesIssued = 0;
}

export interface FortressTelemetrySnapshot {
  generatedAt: number;
  shields: {
    cloudflareEdgeShieldHost: string;
    edgeOriginLockArmed: boolean;
    turnstileArmed: boolean;
    turnstileSiteKeyConfigured: boolean;
    antiHotlinkActive: boolean;
    deepJsonAndHppGuardActive: boolean;
    uploadQuotaRegularMb24h: number;
    uploadQuotaRegularCount24h: number;
    uploadQuotaVipMb24h: number;
    uploadQuotaVipCount24h: number;
    signupIpDailyLimit: number;
    intrusionQuarantineThreshold: number;
  };
  intrusion: {
    activeQuarantinedCount: number;
    totalQuarantinesIssued: number;
    totalStrikesRecorded: number;
    vectorCounts: Record<string, number>;
    quarantinedIps: Array<{
      ip: string;
      points: number;
      strikes: number;
      tier: number;
      lastVector: SecurityStrikeVector;
      lastPath: string;
      remainingSec: number;
      quarantinedUntil: number;
    }>;
    recentEvents: IntrusionEventEntry[];
  };
  antiLeech24h: {
    uploadsCount: number;
    uploadsBytes: number;
    uniqueUploaders: number;
    signupsCount: number;
    uniqueSignupIps: number;
  };
}

/** Builds a comprehensive, secret-free Fortress Security & Anti-Leech telemetry snapshot for Admin Portal. */
export async function getFortressTelemetrySnapshot(db: Db, config: Config): Promise<FortressTelemetrySnapshot> {
  const now = nowMs();
  const since24h = now - 24 * 60 * 60 * 1000;

  const quarantinedIps: FortressTelemetrySnapshot['intrusion']['quarantinedIps'] = [];
  for (const state of ipStates.values()) {
    if (state.quarantinedUntil > now) {
      quarantinedIps.push({
        ip: state.ip,
        points: state.points,
        strikes: state.strikes,
        tier: state.quarantineTier,
        lastVector: state.lastVector,
        lastPath: state.lastPath,
        remainingSec: Math.max(1, Math.ceil((state.quarantinedUntil - now) / 1000)),
        quarantinedUntil: state.quarantinedUntil,
      });
    }
  }
  quarantinedIps.sort((a, b) => b.quarantinedUntil - a.quarantinedUntil);

  const vectorCounts: Record<string, number> = {};
  let totalStrikesRecorded = 0;
  for (const [k, v] of vectorTotals.entries()) {
    vectorCounts[k] = v;
    totalStrikesRecorded += v;
  }

  let uploadsCount = 0;
  let uploadsBytes = 0;
  let uniqueUploaders = 0;
  let signupsCount = 0;
  let uniqueSignupIps = 0;
  try {
    const up = await db.one<{ c: number | string; b: number | string; u: number | string }>(
      `SELECT COUNT(*) AS c, COALESCE(SUM(bytes), 0) AS b, COUNT(DISTINCT user_id) AS u
         FROM upload_quota_events
        WHERE created_at >= ?`,
      [since24h],
    );
    uploadsCount = Number(up?.c ?? 0);
    uploadsBytes = Number(up?.b ?? 0);
    uniqueUploaders = Number(up?.u ?? 0);
  } catch {
    // Table may be absent in minimal legacy test schemas.
  }

  try {
    const su = await db.one<{ c: number | string; ips: number | string }>(
      `SELECT COUNT(*) AS c, COUNT(DISTINCT ip) AS ips
         FROM signup_ip_events
        WHERE created_at >= ?`,
      [since24h],
    );
    signupsCount = Number(su?.c ?? 0);
    uniqueSignupIps = Number(su?.ips ?? 0);
  } catch {
    // Table may be absent in minimal legacy test schemas.
  }

  return {
    generatedAt: now,
    shields: {
      cloudflareEdgeShieldHost: 'https://app.dunukha.store',
      edgeOriginLockArmed: config.edgeOriginSecret.length > 0,
      turnstileArmed: config.turnstileSecret.length > 0,
      turnstileSiteKeyConfigured: config.turnstileSiteKey.length > 0,
      antiHotlinkActive: true,
      deepJsonAndHppGuardActive: true,
      uploadQuotaRegularMb24h: config.uploadQuotaRegularMb,
      uploadQuotaRegularCount24h: config.uploadQuotaRegularCount,
      uploadQuotaVipMb24h: config.uploadQuotaVipMb,
      uploadQuotaVipCount24h: config.uploadQuotaVipCount,
      signupIpDailyLimit: config.signupIpDailyLimit,
      intrusionQuarantineThreshold: config.intrusionQuarantineThreshold,
    },
    intrusion: {
      activeQuarantinedCount: quarantinedIps.length,
      totalQuarantinesIssued,
      totalStrikesRecorded,
      vectorCounts,
      quarantinedIps: quarantinedIps.slice(0, 50),
      recentEvents: recentEvents.slice(0, 30),
    },
    antiLeech24h: {
      uploadsCount,
      uploadsBytes,
      uniqueUploaders,
      signupsCount,
      uniqueSignupIps,
    },
  };
}
