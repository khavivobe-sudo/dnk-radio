/**
 * Cloudflare Edge Origin Lock (`X-DNK-Edge-Origin-Proof`) & Verified Edge IP Binding
 *
 * When `EDGE_ORIGIN_SECRET` is configured in production:
 *  - Blocks all direct-to-Railway HTTP & Socket.IO requests that bypass the
 *    Cloudflare Edge Shield (`app.dunukha.store`), except Railway's internal
 *    orchestrator health probes (`/health/*`, `/api/v1/health`).
 *  - Cryptographically authenticates `CF-Connecting-IP` ONLY after constant-time
 *    verification of `X-DNK-Edge-Origin-Proof`, preventing spoofed client IPs and
 *    preventing shared Cloudflare PoP egress IPs from triggering cross-user lockouts.
 */
import { createHash, timingSafeEqual } from 'node:crypto';
import type { IncomingHttpHeaders } from 'node:http';
import { isIP } from 'node:net';
import type { NextFunction, Request, Response } from 'express';
import type { Config } from '../config.ts';
import { attachClientIp, clientIp } from '../lib/http.ts';
import { recordSecurityStrike } from '../services/intrusionGuard.ts';

const HEALTH_ALLOW_PATHS = new Set([
  '/health/live',
  '/health/ready',
  '/health/deep',
  '/api/v1/health',
]);

function sha256Buf(value: string): Buffer {
  return createHash('sha256').update(value, 'utf8').digest();
}

function readSingleHeader(headers: IncomingHttpHeaders, name: string): string {
  const raw = headers[name];
  if (typeof raw === 'string') return raw.trim();
  if (Array.isArray(raw) && typeof raw[0] === 'string') return raw[0].trim();
  return '';
}

/** Constant-time verification of `X-DNK-Edge-Origin-Proof` against `expectedSecret`. */
export function verifyEdgeOriginProofHeader(
  headers: IncomingHttpHeaders,
  expectedSecret: string,
): { armed: boolean; valid: boolean } {
  const cleanSecret = expectedSecret.trim();
  if (!cleanSecret) return { armed: false, valid: true };
  const provided = readSingleHeader(headers, 'x-dnk-edge-origin-proof');
  if (!provided) return { armed: true, valid: false };
  const valid = timingSafeEqual(sha256Buf(provided), sha256Buf(cleanSecret));
  return { armed: true, valid };
}

/**
 * Extracts a validated Cloudflare Ray ID for forensic audit logs.
 * Fail-closed when `EDGE_ORIGIN_SECRET` is armed: if proof is invalid/missing,
 * NEVER trust a client-supplied `cf-ray` header.
 */
export function extractVerifiedCfRay(
  headers: IncomingHttpHeaders,
  expectedSecret: string,
): string | null {
  const proof = verifyEdgeOriginProofHeader(headers, expectedSecret);
  if (proof.armed && !proof.valid) return null;
  const candidate = proof.armed
    ? readSingleHeader(headers, 'x-dnk-cf-ray') || readSingleHeader(headers, 'cf-ray')
    : readSingleHeader(headers, 'cf-ray');
  return /^[a-zA-Z0-9-]{4,48}$/.test(candidate) ? candidate : null;
}

function normalizeEdgeIp(raw: string): string {
  const trimmed = raw.trim();
  if (!trimmed || trimmed.length > 64) return '';
  const stripped = trimmed.startsWith('::ffff:') ? trimmed.slice(7) : trimmed;
  return isIP(stripped) !== 0 ? stripped : '';
}

/**
 * Extracts and validates the true visitor IP ONLY when the request carries a
 * cryptographically valid `X-DNK-Edge-Origin-Proof` matching `expectedSecret`.
 *
 * Priority order:
 *  1. `X-DNK-Client-IP` — custom header injected by DNK Cloudflare Edge Shield
 *     (`apps/edge-shield`) from Cloudflare's edge `CF-Connecting-IP`. Unlike
 *     reserved `CF-*` headers (which Cloudflare Workers strips/rewrites on
 *     cross-zone outbound `fetch()` to Railway), this header arrives intact.
 *  2. `CF-Connecting-IP` — fallback when Cloudflare proxies directly to origin.
 */
export function extractVerifiedEdgeClientIp(
  headers: IncomingHttpHeaders,
  expectedSecret: string,
): string | null {
  const check = verifyEdgeOriginProofHeader(headers, expectedSecret);
  if (!check.armed || !check.valid) return null;
  const dnkIp = normalizeEdgeIp(readSingleHeader(headers, 'x-dnk-client-ip'));
  if (dnkIp) return dnkIp;
  const cfIp = normalizeEdgeIp(readSingleHeader(headers, 'cf-connecting-ip'));
  return cfIp || null;
}

export function createEdgeOriginGuard(config: Config) {
  const expectedSecret = config.edgeOriginSecret.trim();
  const expectedHash = expectedSecret.length > 0 ? sha256Buf(expectedSecret) : null;

  return (req: Request, res: Response, next: NextFunction): void => {
    if (expectedHash === null) {
      next();
      return;
    }

    if (HEALTH_ALLOW_PATHS.has(req.path)) {
      const verifiedIp = extractVerifiedEdgeClientIp(req.headers, expectedSecret);
      if (verifiedIp) attachClientIp(req, verifiedIp);
      next();
      return;
    }

    const provided = readSingleHeader(req.headers, 'x-dnk-edge-origin-proof');

    if (!provided || !timingSafeEqual(sha256Buf(provided), expectedHash)) {
      recordSecurityStrike(clientIp(req), 'origin_bypass_attempt', req.path, {
        threshold: config.intrusionQuarantineThreshold,
      });
      res.setHeader('Cache-Control', 'no-store');
      res.status(403).json({
        error: {
          code: 'ORIGIN_DIRECT_ACCESS_DENIED',
          message: 'Truy cập trực tiếp tới origin bị từ chối; vui lòng đi qua Cloudflare Edge Shield',
        },
      });
      return;
    }

    const verifiedIp =
      normalizeEdgeIp(readSingleHeader(req.headers, 'x-dnk-client-ip')) ||
      normalizeEdgeIp(readSingleHeader(req.headers, 'cf-connecting-ip'));
    if (verifiedIp) {
      attachClientIp(req, verifiedIp);
    }

    next();
  };
}
