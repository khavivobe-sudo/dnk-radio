/**
 * Cloudflare Edge Origin Lock (`X-DNK-Edge-Origin-Proof`)
 *
 * When `EDGE_ORIGIN_SECRET` is configured in production, blocks all direct-to-Railway
 * requests that bypass the Cloudflare Edge Shield (`app.dunukha.store`), except
 * Railway's internal orchestrator health probes (`/health/*`, `/api/v1/health`).
 */
import { createHash, timingSafeEqual } from 'node:crypto';
import type { NextFunction, Request, Response } from 'express';
import type { Config } from '../config.ts';
import { clientIp } from '../lib/http.ts';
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

export function createEdgeOriginGuard(config: Config) {
  const expectedSecret = config.edgeOriginSecret.trim();
  const expectedHash = expectedSecret.length > 0 ? sha256Buf(expectedSecret) : null;

  return (req: Request, res: Response, next: NextFunction): void => {
    if (expectedHash === null) {
      next();
      return;
    }

    if (HEALTH_ALLOW_PATHS.has(req.path)) {
      next();
      return;
    }

    const provided = typeof req.headers['x-dnk-edge-origin-proof'] === 'string'
      ? req.headers['x-dnk-edge-origin-proof'].trim()
      : '';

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

    next();
  };
}
