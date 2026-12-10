/** Socket.IO server factory + process-wide handle. */
import type { IncomingMessage, Server as HttpServer } from 'node:http';
import { Server } from 'socket.io';
import type { Config } from '../config.ts';
import { logger } from '../lib/logger.ts';
import {
  extractVerifiedEdgeClientIp,
  verifyEdgeOriginProofHeader,
} from '../middleware/edgeOriginGuard.ts';
import { checkIpQuarantine, recordSecurityStrike } from '../services/intrusionGuard.ts';

let instance: Server | null = null;

/**
 * Socket payload compression (v3.6 perf) — **default OFF, on measured grounds**.
 *
 * Chat fans out to every viewer in a room, so at 120 concurrent users one
 * message is 120 writes in the same tick. Compressing each one competes for the
 * *same* single event-loop thread that has to perform those writes, and it
 * loses. A/B on this machine (`scripts/loadtest.mjs`, 120 users, same room,
 * identical load):
 *
 *   perMessageDeflate ON   → 57 req/s, socket p95 5 854 ms, http p95    82 ms
 *   perMessageDeflate OFF  → 84 req/s, socket p95   604 ms, http p95 1 160 ms
 *
 * Turning it **off** is ~10x better on socket latency and +47 % throughput.
 * The HTTP p95 in the OFF row is worse only because that run completed far more
 * work in the same wall time (41 714 vs 7 157 delivered messages), i.e. it
 * pushed more traffic through, not less.
 *
 * The reasoning generalises: on a fan-out server the scarce resource is the
 * event loop, not the wire. zlib on the hot path is negative-sum here. It
 * remains available via `SOCKET_DEFLATE=true` for a deployment where bandwidth
 * really is the constraint (e.g. a metered mobile audience), with a large
 * threshold so small presence pings are never touched.
 */
function socketDeflateOption(): false | Record<string, unknown> {
  const raw = process.env.SOCKET_DEFLATE;
  if (raw !== 'true' && raw !== '1') return false;
  return {
    threshold: 4096,
    zlibDeflateOptions: { level: 1, memLevel: 8 },
    zlibInflateOptions: { chunkSize: 10 * 1024 },
    serverNoContextTakeover: true,
    clientNoContextTakeover: true,
  };
}

export interface CreateIoOptions {
  /** Async predicate checked during Engine.IO handshake for platform-wide permanent IP bans. */
  isIpBanned?: (ip: string) => Promise<boolean>;
}

export function createIo(httpServer: HttpServer, config: Config, opts?: CreateIoOptions): Server {
  const rawCors = config.corsOrigin.split(',').map((s) => s.trim()).filter(Boolean);
  const allowSet = new Set(rawCors.filter((o) => o !== '*'));
  const origin = (
    reqOrigin: string | undefined,
    callback: (err: Error | null, allow?: boolean) => void,
  ): void => {
    // Native mobile clients / server tests send no browser Origin header.
    if (!reqOrigin) {
      callback(null, true);
      return;
    }
    if (allowSet.has(reqOrigin)) {
      callback(null, true);
      return;
    }
    if (!config.isProd && /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/i.test(reqOrigin)) {
      callback(null, true);
      return;
    }
    callback(null, false);
  };
  const resolveSocketClientIp = (req: IncomingMessage): string => {
    const verifiedCfIp = extractVerifiedEdgeClientIp(req.headers, config.edgeOriginSecret);
    if (verifiedCfIp) return verifiedCfIp;
    if (config.trustProxy && typeof req.headers['x-forwarded-for'] === 'string') {
      const parts = req.headers['x-forwarded-for'].split(',').map((p) => p.trim()).filter(Boolean);
      if (parts.length > 0) return parts[parts.length - 1]!;
    }
    return req.socket?.remoteAddress ?? 'unknown';
  };

  const io = new Server(httpServer, {
    path: '/rt',
    serveClient: false,
    allowRequest: (req, callback) => {
      // Enforce Cloudflare Edge Origin Lock on Engine.IO HTTP polling & WebSocket upgrades
      // (Engine.IO intercepts /rt before Express middlewares can run).
      const proof = verifyEdgeOriginProofHeader(req.headers, config.edgeOriginSecret);
      if (proof.armed && !proof.valid) {
        const attackerIp = resolveSocketClientIp(req);
        recordSecurityStrike(attackerIp, 'origin_bypass_attempt', '/rt', {
          threshold: config.intrusionQuarantineThreshold,
        });
        callback('ORIGIN_DIRECT_ACCESS_DENIED', false);
        return;
      }

      const ip = resolveSocketClientIp(req);
      const q = checkIpQuarantine(ip);
      if (q.quarantined) {
        callback('IP_QUARANTINED', false);
        return;
      }
      if (!opts?.isIpBanned) {
        callback(null, true);
        return;
      }
      void opts
        .isIpBanned(ip)
        .then((banned) => {
          if (banned) {
            callback('IP_PERMANENTLY_BANNED', false);
            return;
          }
          callback(null, true);
        })
        .catch(() => {
          callback(null, true);
        });
    },
    cors: {
      origin,
      methods: ['GET', 'POST'],
      allowedHeaders: ['Authorization', 'Content-Type', 'Idempotency-Key', 'X-Request-Id', 'X-Client-Platform'],
      credentials: false,
    },
    pingInterval: 25_000,
    pingTimeout: 20_000,
    maxHttpBufferSize: 1_000_000,
    connectTimeout: 15_000,
    perMessageDeflate: socketDeflateOption(),
  });
  instance = io;
  io.engine.on('connection_error', (err: { message?: string; code?: string }) => {
    logger.warn('socket_connection_error', { message: err.message, code: err.code });
  });
  return io;
}

export function getIo(): Server | null {
  return instance;
}

export function requireIo(): Server {
  if (!instance) throw new Error('Realtime server is not initialised');
  return instance;
}

export async function closeIo(): Promise<void> {
  if (!instance) return;
  const io = instance;
  instance = null;
  await new Promise<void>((resolve) => {
    io.close(() => resolve());
  });
}

/** Test seam. */
export function resetIo(): void {
  instance = null;
}
