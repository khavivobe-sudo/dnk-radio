/**
 * Express app factory (testable, never listens) + runtime bootstrap helper.
 */
import express, { type Express, type NextFunction, type Request, type Response } from 'express';
import { createServer as createHttpServer, type Server as HttpServer } from 'node:http';
import path from 'node:path';
import { existsSync } from 'node:fs';
import { loadConfig, reloadConfig, type Config } from './config.ts';
import { createDb, type Db } from './db/index.ts';
import { runMigrations } from './db/migrations.ts';
import { runSeed } from './db/seed.ts';
import { logger } from './lib/logger.ts';
import { clientIp } from './lib/http.ts';
import { rewriteLegacyMediaUrlsDeep, shouldRewriteLegacyOrigin } from './lib/legacyOriginRewrite.ts';
import { notFound, unauthorized } from './lib/errors.ts';
import { metricsEnabled, renderMetrics, resetMetrics, setGauge } from './lib/metrics.ts';
import { deepHealth, healthHttpStatus, liveness, readiness } from './lib/health.ts';
import { isDraining, lifecycleSnapshot, markReady } from './lib/lifecycle.ts';
import { createObservability } from './middleware/observability.ts';
import {
  createCommunityFeedRateLimit,
  createGlobalRateLimit,
  createScopedRateLimit,
  createWriteRateLimit,
} from './middleware/rateLimit.ts';
import { createCompression } from './middleware/compression.ts';
import { cacheRoute } from './middleware/cache.ts';
import { cacheInvalidationMiddleware } from './middleware/cacheInvalidation.ts';
import { cacheKeys, cacheTtl } from './lib/cache.ts';
import { errorHandler, notFoundHandler } from './middleware/errorHandler.ts';
import { createSecurityHeaders } from './middleware/securityHeaders.ts';
import { createAntiHotlinkGuard } from './middleware/antiHotlink.ts';
import { createEdgeOriginGuard } from './middleware/edgeOriginGuard.ts';
import { createAdminOriginGuard, createIntrusionFirewall, createJsonContentTypeGuard, createPrototypePollutionGuard } from './middleware/requestFirewall.ts';
import { createIo, closeIo } from './realtime/io.ts';
import { registerRealtimeHandlers, stopRealtimeTickers } from './realtime/handlers.ts';
import { presence } from './realtime/presence.ts';
import { drainJobs, registerJob, startScheduler, stopScheduler } from './jobs/scheduler.ts';
import { gracefulShutdown } from './lib/shutdown.ts';
import { createSystemRouter } from './routes/system.ts';
import { createAuthRouter } from './routes/auth.ts';
import { createAccountRouter } from './routes/account.ts';
import { createVipRouter } from './routes/vip.ts';
import { createRtcRouter } from './routes/rtc.ts';
import { createDmRouter } from './routes/dm.ts';
import { createDmGroupsRouter } from './routes/dmGroups.ts';
import { createInstagramRouter } from './routes/instagram.ts';
import { createSavedRouter } from './routes/saved.ts';
import { createSocialRouter } from './routes/social.ts';
import { createLiveExtrasRouter } from './routes/liveExtras.ts';
import { createUsersRouter } from './routes/users.ts';
import { createRoomsRouter } from './routes/rooms.ts';
import { createSeatsRouter } from './routes/seats.ts';
import { createGiftsRouter } from './routes/gifts.ts';
import { createStickersRouter } from './routes/stickers.ts';
import { hydrateUploadFromDb } from './services/media.ts';
import { createWalletRouter } from './routes/wallet.ts';
import { createMediaRouter } from './routes/media.ts';
import { createPostsRouter } from './routes/posts.ts';
import { createReportsRouter } from './routes/reports.ts';
import { createAdminRouter } from './routes/admin.ts';
import { createAdminIpBanMiddleware, createAdminPortalRouter } from './routes/adminPortal.ts';
import { getActiveIpBanCached } from './services/adminPortalService.ts';
import { createLedgerRouter } from './routes/ledger.ts';
import { createInsightsRouter } from './routes/insights.ts';
import { createV6SuperAppRouter } from './routes/v6SuperApp.ts';
import { LEDGER_AUDIT_INTERVAL_MS, runLedgerJobOnce, stopLedgerJob } from './jobs/ledger.ts';
import { REAPER_INTERVAL_MS, stopRoomReaper, sweepStaleRooms } from './jobs/roomReaper.ts';
import { CONTENT_REAPER_INTERVAL_MS, sweepExpired24hContent } from './jobs/contentReaper.ts';
import { OUTBOX_INTERVAL_MS, reconcileGiftOutbox } from './jobs/giftOutbox.ts';
import { clearGiftBroadcastTimers } from './services/gifts.ts';
import { backfillLedger } from './services/ledger.ts';
import { getSieuthiCodeConfig, syncMbBankTransactions } from './services/sieuthicodeMb.ts';
import type { RouteDeps } from './routes/helpers.ts';
import type { Server as SocketServer } from 'socket.io';

export interface BootState {
  /** Migrations finished for this process. */
  migrationsApplied: boolean;
  /** Seed finished for this process. */
  seedCompleted: boolean;
  /** Boot completed (migrations + seed) — the readiness gate. */
  ready: boolean;
  /** Directory whose disk space the deep health check reports. */
  dataDir: string | null;
  /** App version reported by `/health/deep`. */
  version: string;
}

export interface CreateAppDeps {
  db: Db;
  config: Config;
  /** Attach the public `/uploads` static handler (default true). */
  serveUploads?: boolean;
  /**
   * Boot facts for the health endpoints (v3.9.0). Defaults to "everything done"
   * so `createApp` called directly (tests, tooling) reports a ready process
   * instead of pretending it is still booting.
   */
  bootState?: BootState;
}

const DEFAULT_BOOT_STATE: BootState = {
  migrationsApplied: true,
  seedCompleted: true,
  ready: true,
  dataDir: null,
  version: '8.9.0',
};

const DEFAULT_JSON_LIMIT_MB = 2;

function normalizeStaticReqPath(rawPath: string): string | null {
  let decoded = rawPath || '';
  for (let pass = 0; pass < 3; pass += 1) {
    let next: string;
    try {
      next = decodeURIComponent(decoded);
    } catch {
      return null;
    }
    if (next === decoded) break;
    decoded = next;
  }
  const collapsed = decoded.replace(/\/{2,}/g, '/');
  return collapsed.length > 1 ? collapsed.replace(/\/+$/, '') : collapsed;
}

/**
 * Where the gift render assets (MP4/M4A) live on disk.
 *
 * Resolution order:
 *  1. `GIFT_ASSETS_DIR` env var (absolute, or relative to the process CWD);
 *  2. `<cwd>/../app/assets/gift-video` — the repo layout when the backend runs
 *     from `01-source/backend` (same convention as `serveWebDir`).
 *
 * The directory is allowed to be missing: `/gift-assets/*` then 404s and the
 * app keeps using the CustomPainter puppet tier. No error is thrown at boot.
 */
function resolveGiftAssetsDir(): string {
  const explicit = process.env.GIFT_ASSETS_DIR;
  if (typeof explicit === 'string' && explicit.trim().length > 0) return path.resolve(process.cwd(), explicit.trim());
  const v6Mobile = path.resolve(process.cwd(), '..', 'apps', 'mobile', 'assets', 'gift-video');
  if (existsSync(v6Mobile)) return v6Mobile;
  const repoGifts = path.resolve(process.cwd(), '..', 'gift-assets');
  if (existsSync(repoGifts)) return repoGifts;
  return path.resolve(process.cwd(), '..', 'app', 'assets', 'gift-video');
}

export function createApp(deps: CreateAppDeps): Express {
  const { db, config } = deps;
  const bootState: BootState = deps.bootState ?? DEFAULT_BOOT_STATE;
  const app = express();
  app.disable('x-powered-by');
  app.set('trust proxy', config.trustProxy);
  app.set('query parser', 'simple');

  // ---- security headers ---------------------------------------------------
  // Mounted FIRST, before CORS and before any handler that could throw: a
  // response produced by an error path must still carry these headers, otherwise
  // an error page becomes the one response a browser will happily frame.
  app.use(
    createSecurityHeaders({
      isProd: config.isProd,
      corsOrigin: config.corsOrigin,
    }),
  );

  // ---- observable + correlation id + in-flight accounting (v3.9.0) ----
  app.use(createObservability({ skipPaths: ['/metrics'] }));

  // ---- Cloudflare Edge Origin Lock & Active Intrusion Firewall ----
  // Mounted BEFORE CORS so direct-to-Railway `OPTIONS` preflights and quarantined
  // attackers can NEVER bypass Edge Origin Proof or IP Quarantine.
  app.use(createEdgeOriginGuard(config));
  app.use(createIntrusionFirewall(config.intrusionQuarantineThreshold));

  // ---- CORS (Zero-Wildcard Allowlist in Production; explicit wildcard only in non-prod dev/test) ----
  const rawCorsEntries = config.corsOrigin
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);
  const wildcardDevAllowed = !config.isProd && rawCorsEntries.includes('*');
  const allowedOriginSet = new Set(rawCorsEntries.filter((o) => o !== '*'));
  const allowedOrigins = allowedOriginSet.size > 0 ? [...allowedOriginSet] : null;
  const adminAllowedOrigins = (() => {
    if (!allowedOrigins || !config.isProd) return allowedOrigins;
    const dedicatedAdminOrigins = allowedOrigins.filter((o) => {
      try {
        return new URL(o).hostname.toLowerCase().startsWith('admin.');
      } catch {
        return false;
      }
    });
    return dedicatedAdminOrigins.length > 0 ? dedicatedAdminOrigins : allowedOrigins;
  })();
  const adminAllowedOriginSet = adminAllowedOrigins ? new Set(adminAllowedOrigins) : null;

  const ALLOWED_CORS_HEADERS = new Set([
    'authorization',
    'content-type',
    'idempotency-key',
    'x-request-id',
    'x-device-id',
    'x-app-version',
    'x-client-platform',
    'x-admin-token',
    'cf-access-jwt-assertion',
    'x-device-attestation',
    'x-webhook-signature',
    'x-signature',
    'accept',
    'cache-control',
    'x-test-moderation-verdict',
    'x-test-moderation-nsfw-score',
  ]);
  const DEFAULT_CORS_HEADERS =
    'Authorization, Content-Type, Idempotency-Key, X-Request-Id, X-Device-Id, X-App-Version, X-Client-Platform, X-Admin-Token, Cf-Access-Jwt-Assertion, X-Device-Attestation';

  app.use((req: Request, res: Response, next: NextFunction) => {
    const requestOrigin = typeof req.headers.origin === 'string' ? req.headers.origin.trim() : '';
    const normalizedCorsPath = (normalizeStaticReqPath(req.path || '') ?? req.path ?? '').toLowerCase();
    const isAdminPortalPath =
      normalizedCorsPath === '/api/v1/admin-portal' ||
      normalizedCorsPath.startsWith('/api/v1/admin-portal/') ||
      normalizedCorsPath === '/admin-portal' ||
      normalizedCorsPath.startsWith('/admin-portal/');
    const effectiveOriginSet =
      isAdminPortalPath && config.isProd && adminAllowedOriginSet ? adminAllowedOriginSet : allowedOriginSet;

    let allowOrigin = '';
    if (wildcardDevAllowed) {
      // Explicit `CORS_ORIGIN=*` in dev/test answers literal `*` (never allowed in production).
      allowOrigin = '*';
    } else if (requestOrigin && effectiveOriginSet.has(requestOrigin)) {
      allowOrigin = requestOrigin;
    }

    if (allowOrigin) {
      res.setHeader('Access-Control-Allow-Origin', allowOrigin);
    }
    res.setHeader('Vary', 'Origin');
    res.setHeader('Access-Control-Allow-Methods', 'GET,POST,PUT,PATCH,DELETE,OPTIONS');

    const requestedHeaders = req.headers['access-control-request-headers'];
    if (typeof requestedHeaders === 'string' && requestedHeaders.length > 0) {
      const safeRequested = requestedHeaders
        .split(',')
        .map((h) => h.trim())
        .filter((h) => h.length > 0 && ALLOWED_CORS_HEADERS.has(h.toLowerCase()));
      res.setHeader(
        'Access-Control-Allow-Headers',
        safeRequested.length > 0 ? safeRequested.join(', ') : DEFAULT_CORS_HEADERS,
      );
    } else {
      res.setHeader('Access-Control-Allow-Headers', DEFAULT_CORS_HEADERS);
    }
    res.setHeader('Access-Control-Expose-Headers', 'X-Request-Id, X-RateLimit-Limit, X-RateLimit-Remaining, Retry-After');
    res.setHeader('Access-Control-Max-Age', '86400');
    if (req.method === 'OPTIONS') {
      if (isAdminPortalPath && config.isProd && requestOrigin && !effectiveOriginSet.has(requestOrigin)) {
        res.status(403).json({
          error: { code: 'FORBIDDEN_ORIGIN', message: 'Nguồn truy cập Admin Portal không nằm trong danh sách cho phép' },
        });
        return;
      }
      res.status(204).end();
      return;
    }
    next();
  });

  // ---- body parsing ----
  // Tight 512kb global JSON cap stops OOM DoS across all regular endpoints;
  // only /api/v1/media receives the larger base64 upload ceiling.
  const mediaJsonLimitMb = Math.max(
    DEFAULT_JSON_LIMIT_MB,
    config.maxUploadMb + 2,
    Math.ceil((config.maxCoverUploadMb * 4) / 3) + 2,
    Math.ceil((config.maxMusicUploadMb * 4) / 3) + 2,
  );
  const defaultJsonParser = express.json({ limit: '512kb' });
  const adminPortalJsonParser = express.json({ limit: '128kb' });
  const mediaJsonParser = express.json({ limit: `${mediaJsonLimitMb}mb` });
  const livekitWebhookParser = express.text({
    type: ['application/webhook+json', 'application/json'],
    limit: '256kb',
  });
  app.use((req: Request, res: Response, next: NextFunction) => {
    const normalizedBodyPath = (normalizeStaticReqPath(req.path || '') ?? req.path ?? '').toLowerCase();
    if (normalizedBodyPath === '/api/v1/rtc/livekit/webhook') {
      livekitWebhookParser(req, res, next);
      return;
    }
    if (normalizedBodyPath === '/api/v1/media' || normalizedBodyPath.startsWith('/api/v1/media/')) {
      mediaJsonParser(req, res, next);
      return;
    }
    if (normalizedBodyPath === '/api/v1/admin-portal' || normalizedBodyPath.startsWith('/api/v1/admin-portal/')) {
      adminPortalJsonParser(req, res, next);
      return;
    }
    defaultJsonParser(req, res, next);
  });
  app.use(createPrototypePollutionGuard(config.intrusionQuarantineThreshold));
  // ---- response compression (gzip / brotli, node:zlib, no dependency) -----
  // Mounted right after CORS so it wraps EVERY response that follows, including
  // the static handlers further down.
  //
  // This placement is load-bearing. It used to sit below `express.static(...)` for
  // the web build, which meant the Flutter bundles were served raw: main.dart.js
  // went out as 6 MB and canvaskit.wasm as 7 MB, uncompressed. On a Vietnamese
  // mobile connection that is a multi-minute splash screen that never finishes
  // loading — the app looks hung while the server is perfectly healthy.
  //
  // skipPaths inside the middleware still exclude /uploads, /gift-assets and
  // /api/v1/media (video, already-compressed media), so moving it up does not pay
  // a compression cost for the gift MP4s.
  if (config.compressionEnabled) {
    app.use(createCompression());
  }


  const antiHotlink = createAntiHotlinkGuard(config);

  // ---- uploaded files: anti-hotlink + read-only + immutable cache ----
  if (deps.serveUploads !== false) {
    app.use('/uploads', antiHotlink);
    app.use('/uploads', (req: Request, res: Response, next: NextFunction) => {
      const p = normalizeStaticReqPath(req.path || '');
      if (p === null || p.includes('..') || p.includes('\\') || p.includes('\0') || p.includes('/.')) {
        res.status(403).json({ error: { code: 'WAF_BLOCKED', message: 'Đường dẫn tệp không hợp lệ' } });
        return;
      }
      next();
    });
    app.use(
      '/uploads',
      express.static(config.uploadDir, {
        fallthrough: true,
        maxAge: '365d',
        immutable: true,
        etag: true,
        dotfiles: 'deny',
        setHeaders: (res) => {
          res.setHeader('Cache-Control', 'public, max-age=31536000, immutable');
          res.setHeader('X-Content-Type-Options', 'nosniff');
          res.setHeader('Content-Security-Policy', "default-src 'none'; sandbox; frame-ancestors 'none'");
          res.setHeader('Cross-Origin-Resource-Policy', 'same-site');
          res.setHeader('X-Permitted-Cross-Domain-Policies', 'none');
        },
      }),
    );
    app.use('/uploads', (req: Request, res: Response, next: NextFunction) => {
      if (req.method !== 'GET' && req.method !== 'HEAD') {
        res.status(404).json({ error: { code: 'NOT_FOUND', message: 'Không tìm thấy tệp' } });
        return;
      }
      hydrateUploadFromDb(db, config, req.path)
        .then((hit) => {
          if (!hit) {
            res.status(404).json({ error: { code: 'NOT_FOUND', message: 'Không tìm thấy tệp' } });
            return;
          }
          res.setHeader('Content-Type', hit.mimeType);
          res.setHeader('Content-Length', String(hit.buffer.length));
          res.setHeader('Cache-Control', 'public, max-age=31536000, immutable');
          res.setHeader('X-Content-Type-Options', 'nosniff');
          res.setHeader('Content-Security-Policy', "default-src 'none'; sandbox; frame-ancestors 'none'");
          res.setHeader('Cross-Origin-Resource-Policy', 'same-site');
          res.setHeader('X-Permitted-Cross-Domain-Policies', 'none');
          if (req.method === 'HEAD') {
            res.status(200).end();
          } else {
            res.status(200).send(hit.buffer);
          }
        })
        .catch(next);
    });
  }

  // ---- gift render assets (additive): full-screen gift videos + audio ------
  // Served from `01-source/app/assets/gift-video/` (override with GIFT_ASSETS_DIR).
  // The catalog advertises absolute URLs under /gift-assets/<file>; a missing
  // file simply 404s and the app falls back to the CustomPainter puppet tier.
  // Range requests are enabled by express.static, which video players need.
  const giftAssetsDir = resolveGiftAssetsDir();
  const ALLOWED_GIFT_ASSET_EXT = /\.(mp4|m4a|webp|png|pag|svga|json)$/i;
  app.use('/gift-assets', antiHotlink);
  app.use('/gift-assets', (req: Request, res: Response, next: NextFunction) => {
    const p = normalizeStaticReqPath(req.path || '');
    if (p === null || p.includes('..') || p.includes('\\') || p.includes('\0') || p.includes('/.') || !ALLOWED_GIFT_ASSET_EXT.test(p)) {
      res.status(404).json({ error: { code: 'NOT_FOUND', message: 'Không tìm thấy tệp quà' } });
      return;
    }
    next();
  });
  app.use(
    '/gift-assets',
    express.static(giftAssetsDir, {
      fallthrough: true,
      maxAge: '7d',
      etag: true,
      dotfiles: 'deny',
      setHeaders: (res, filePath) => {
        // Long-lived but not immutable: assets are replaced when the artist
        // delivers a new cut under the same file name.
        res.setHeader('Cache-Control', 'public, max-age=604800');
        res.setHeader('X-Content-Type-Options', 'nosniff');
        res.setHeader('Cross-Origin-Resource-Policy', 'same-site');
        if (filePath.endsWith('.mp4')) res.setHeader('Content-Type', 'video/mp4');
        else if (filePath.endsWith('.m4a')) res.setHeader('Content-Type', 'audio/mp4');
      },
    }),
  );
  app.use('/gift-assets', (_req: Request, res: Response) => {
    res.status(404).json({ error: { code: 'NOT_FOUND', message: 'Không tìm thấy tệp quà' } });
  });


  // ---- global rate limit ----
  if (config.rateLimitRpm < 1_000_000) {
    app.use('/api/', createGlobalRateLimit(config));
  }

  // ---- REST API ----
  const routeDeps: RouteDeps = { db, config };
  const api = express.Router();
  if (shouldRewriteLegacyOrigin(config.publicBaseUrl)) {
    api.use((_req: Request, res: Response, next: NextFunction) => {
      const origJson = res.json.bind(res);
      res.json = ((body: unknown) => origJson(rewriteLegacyMediaUrlsDeep(body, config.publicBaseUrl))) as typeof res.json;
      next();
    });
  }
  api.use(createJsonContentTypeGuard());
  // Platform-wide permanent IP ban enforcement (blocks violator IPs across auth, live, posts, DM, etc.).
  // `/admin-portal/*` runs its own dedicated `createAdminIpBanMiddleware`.
  api.use((req: Request, res: Response, next: NextFunction) => {
    if (req.path === '/health' || req.path === '/admin-portal' || req.path.startsWith('/admin-portal/')) {
      next();
      return;
    }
    const ip = clientIp(req);
    if (!ip || ip === 'unknown') {
      next();
      return;
    }
    void getActiveIpBanCached(db, ip)
      .then((ban) => {
        if (ban) {
          res.setHeader('Cache-Control', 'no-store');
          res.status(403).json({
            error: {
              code: 'IP_PERMANENTLY_BANNED',
              message: 'Địa chỉ IP của bạn đã bị quản trị viên chặn truy cập hệ thống DNK Radio.',
            },
          });
          return;
        }
        next();
      })
      .catch(next);
  });
  api.use('/admin-portal', createAdminOriginGuard(adminAllowedOrigins));

  // ---- read caches (v3.6 perf) -------------------------------------------
  // These four paths are read by every client and change slowly: the catalog,
  // the app config, and the discovery shelves. Caching the finished JSON here
  // (rather than inside each service) keeps the services untouched and makes
  // the invalidation namespace a single documented prefix (`social:*`).
  //
  // Mounted BEFORE the routers they cover, so the inner handler only runs on a
  // miss. `perUser` is false everywhere here because all four payloads are
  // viewer-independent — the per-viewer flags (`likedByMe`, `savedByMe`) live on
  // the post feed, which is deliberately NOT cached.
  api.use(
    '/gifts/catalog',
    cacheRoute({ key: cacheKeys.giftCatalog, ttlMs: cacheTtl.giftCatalog }),
  );
  api.use('/config', cacheRoute({ key: cacheKeys.config, ttlMs: cacheTtl.config }));
  api.use(
    '/social/discover',
    cacheRoute({ key: cacheKeys.discover, ttlMs: cacheTtl.discover }),
  );
  api.use(
    '/social/trending',
    cacheRoute({ key: cacheKeys.trending, ttlMs: cacheTtl.trending }),
  );
  api.use(
    '/social/trending-posts',
    cacheRoute({ key: `${cacheKeys.trending}:posts`, ttlMs: cacheTtl.trending }),
  );
  api.use(
    '/social/leaderboard',
    cacheRoute({ key: cacheKeys.leaderboard, ttlMs: cacheTtl.leaderboard }),
  );

  // ---- per-account write limit (v3.6 perf) --------------------------------
  // Only the endpoints a script would hammer. Reads are intentionally excluded:
  // they come from the pooled DB and the caches above, and throttling them
  // would punish a user scrolling a feed far more than an attacker.
  const writeLimit = createWriteRateLimit(config);
  // Dedicated rapid-combo gift bucket (default 300/min = 5 gifts/sec sustained per
  // user/IP, alongside the 20/sec user + 5/10s fullscreen service-level guards) so
  // sustained combo tapping never hits HTTP 429 under the 60/min generic writeLimit.
  const giftSendLimit = createScopedRateLimit(config, {
    rpm: Math.max(300, config.rateLimitWriteRpm * 5),
    scope: 'gift_send',
    keyMode: 'user_or_ip',
    writesOnly: true,
  });
  // v5.1.0 — the public discovery grid is the one *read* that runs a ranked
  // scan, so it gets its own per-IP bucket. Mounted before the router so it
  // applies to the route itself and not to every `/feed` request.
  api.use('/feed/community', createCommunityFeedRateLimit(config));
  api.use('/rooms', (req: Request, res: Response, next: NextFunction) => {
    if (req.method === 'POST' && /^\/[^/]+\/gifts\/?$/i.test(req.path)) {
      giftSendLimit(req, res, next);
      return;
    }
    writeLimit(req, res, next);
  });
  api.use('/gifts/send', giftSendLimit);
  api.use('/wallet/topup', writeLimit);
  api.use('/wallet/mb-order', writeLimit);
  api.use('/wallet/diamond-cashout', writeLimit);
  api.use('/v6/wallet', writeLimit);
  api.use('/v6/gifts', giftSendLimit);
  api.use('/v6/gamification', writeLimit);
  api.use('/v6/teams', writeLimit);
  api.use('/v6/moments-24h', writeLimit);
  api.use('/v6/rooms', writeLimit);
  api.use('/v6/users', writeLimit);
  api.use('/posts', writeLimit);
  api.use('/stories', writeLimit);
  api.use('/conversations', writeLimit);
  api.use('/messages', writeLimit);
  api.use('/e2ee', writeLimit);
  api.use('/social', writeLimit);
  api.use('/users', writeLimit);
  api.use('/blocks', writeLimit);
  api.use('/saved', writeLimit);
  api.use('/comments', writeLimit);
  api.use('/reports', writeLimit);
  api.use('/feedback', writeLimit);
  api.use('/notifications', writeLimit);
  api.use('/me', writeLimit);
  api.use('/live', writeLimit);
  api.use('/rtc', writeLimit);
  api.use('/media', writeLimit);
  api.use('/admin', writeLimit);
  api.use('/admin-portal', writeLimit);

  // ---- cache invalidation on successful writes (v3.6 perf) ---------------
  // Mounted on the whole API router so no individual route has to remember it.
  // Only 2xx responses clear anything; a rejected write leaves the caches warm.
  api.use(cacheInvalidationMiddleware());

  api.use(createSystemRouter(routeDeps));
  api.use(createAuthRouter(routeDeps));
  api.use(createAccountRouter(routeDeps));
  api.use(createVipRouter(routeDeps));
  api.use(createRtcRouter(routeDeps));
  // Group routes mount BEFORE the DM router so `/conversations/groups` matches
  // literally instead of being captured by `/conversations/:id`.
  api.use(createDmGroupsRouter(routeDeps));
  api.use(createDmRouter(routeDeps));
  api.use(createLiveExtrasRouter(routeDeps));
  api.use(createUsersRouter(routeDeps));
  api.use(createRoomsRouter(routeDeps));
  api.use(createSeatsRouter(routeDeps));
  api.use(createGiftsRouter(routeDeps));
  api.use(createStickersRouter(routeDeps));
  api.use(createWalletRouter(routeDeps));
  api.use(createMediaRouter(routeDeps));
  api.use(createPostsRouter(routeDeps));
  api.use(createInstagramRouter(routeDeps));
  // v3.6.0 saved-post collections (`/saved/collections/*`): named shelves over
  // the existing bookmark table. Auth-only; mounted next to instagram.ts, whose
  // `/me/saved` remains the flat "everything I saved" list.
  api.use(createSavedRouter(routeDeps));
  // v3.5.0 community layer (`/social/*`): discovery, reactions, shares,
  // leaderboard. Mounted after posts/instagram so it only owns its own paths.
  api.use('/social', createSocialRouter(routeDeps));
  api.use(createReportsRouter(routeDeps));
  // Ledger routes mount BEFORE the admin router: that router applies
  // `router.use('/admin', requireAdmin)`, which would short-circuit
  // /admin/ledger/* with NOT_ADMIN before the super-admin guard could run.
  api.use(createLedgerRouter(routeDeps));
  api.use(createAdminRouter(routeDeps));
  // Hidden insights mount last; every route is behind requireSuperAdmin.
  api.use(createInsightsRouter(routeDeps));
  // v6.0 Live Radio Social Super-App + Standalone Zero-Trust Admin Portal
  api.use(createV6SuperAppRouter(routeDeps));
  api.use(createAdminPortalRouter(routeDeps));
  app.use('/api/v1', api);

  // ---- ops endpoints: layered health + Prometheus metrics (v3.9.0) --------
  //
  // Mounted OUTSIDE `/api/v1` on purpose: orchestrator probes and a Prometheus
  // scrape config point at `/health/*` and `/metrics`, and a scraper must not
  // depend on the API version path. `GET /api/v1/health` keeps its old meaning
  // (see routes/system.ts) so existing clients are unaffected.
  //
  // `/metrics` is OFF unless `METRICS_ENABLED=1`: the payload exposes internal
  // route structure and traffic volume, so a deployment that forgets to opt in
  // must not leak it. Health endpoints are always on (they reveal nothing beyond
  // process state and are what an orchestrator needs).
  const ops = express.Router();
  ops.get('/health/live', (_req: Request, res: Response) => {
    res.status(200).json(liveness());
  });
  ops.get('/health/ready', async (_req: Request, res: Response) => {
    // A draining process is NOT ready, even while its DB is perfectly fine: that
    // 503 is what removes this instance from the load balancer before the socket
    // closes. `GET /health/ready` also reflects the boot state below.
    if (isDraining() || !bootState.ready) {
      res.status(503).json({
        status: 'fail',
        at: new Date().toISOString(),
        checks: { draining: !isDraining(), booted: bootState.ready },
        reason: isDraining() ? 'draining' : 'booting',
      });
      return;
    }
    const report = await readiness({
      db: deps.db,
      migrationsApplied: bootState.migrationsApplied,
      seedCompleted: bootState.seedCompleted,
    });
    res.status(report.status === 'ok' ? 200 : 503).json(report);
  });
  ops.get('/health/deep', async (_req: Request, res: Response) => {
    const report = await deepHealth({
      db: deps.db,
      migrationsApplied: bootState.migrationsApplied,
      seedCompleted: bootState.seedCompleted,
      dataDir: bootState.dataDir,
      version: bootState.version,
    });
    const httpStatus = healthHttpStatus(report);
    if (config.isProd) {
      res.status(httpStatus).json({ status: report.status, at: report.at });
      return;
    }
    res.status(httpStatus).json({ ...report, lifecycle: lifecycleSnapshot() });
  });
  if (metricsEnabled()) {
    ops.get('/metrics', (_req: Request, res: Response) => {
      res.setHeader('Content-Type', 'text/plain; version=0.0.4; charset=utf-8');
      res.setHeader('Cache-Control', 'no-store');
      res.status(200).send(renderMetrics());
    });
  }
  ops.get('/.well-known/security.txt', (_req: Request, res: Response) => {
    res.setHeader('Content-Type', 'text/plain; charset=utf-8');
    res.setHeader('Cache-Control', 'public, max-age=3600');
    res.status(200).send(
      'Contact: mailto:dev@dunukha.store\n' +
        'Expires: 2027-12-31T23:59:59Z\n' +
        'Preferred-Languages: vi, en\n' +
        'Policy: https://dunukha.store/security\n',
    );
  });
  app.use(ops);

  // ---- isolated Zero-Trust Admin Portal static host (`/admin-portal/*`) ----
  // Completely separate from `apps/mobile` and `web-dist`. Protected FIRST by
  // the persistent permanent IP-ban firewall, strict no-index / no-store / DENY
  // headers, and zero client links from the consumer mobile/web app.
  const adminPortalDir = (() => {
    const envDir = process.env.ADMIN_PORTAL_DIR;
    if (typeof envDir === 'string' && envDir.trim().length > 0 && existsSync(path.join(envDir.trim(), 'index.html'))) {
      return path.resolve(envDir.trim());
    }
    for (const rel of [
      path.resolve(process.cwd(), 'admin-portal'),
      path.resolve(process.cwd(), '..', 'apps', 'admin-portal'),
      path.resolve(process.cwd(), 'apps', 'admin-portal'),
    ]) {
      if (existsSync(path.join(rel, 'index.html'))) return rel;
    }
    return null;
  })();
  if (config.serveAdminPortal && adminPortalDir) {
    const portalFirewall = createAdminIpBanMiddleware(db, true);
    const adminConnectSrc = config.isProd
      ? `'self' ${config.publicBaseUrl}`
      : "'self' https: http://localhost:* http://127.0.0.1:*";
    const BLOCKED_ADMIN_PORTAL_STATIC_RE =
      /(?:^|\/)(?:functions|worker|test|node_modules)(?:\/|$)|(?:^|\/)(?:package(?:-lock)?\.json|_headers|_redirects|wrangler\.(?:toml|jsonc?)|cloudflare\.config\.[a-z]+|vite\.config\.[a-z]+|tsconfig\.json|\.env.*)$|\.(?:ts|mjs|cjs|map|sql|sqlite|db|pem|key|bak|log)$/i;
    app.use('/admin-portal', portalFirewall, (req: Request, res: Response, next: NextFunction) => {
      const p = normalizeStaticReqPath(req.path || '');
      if (p === null || p.includes('..') || p.includes('\\') || p.includes('\0') || p.includes('/.') || BLOCKED_ADMIN_PORTAL_STATIC_RE.test(p)) {
        res.status(404).json({ error: { code: 'NOT_FOUND', message: 'Không tìm thấy tài nguyên' } });
        return;
      }
      res.setHeader('X-Frame-Options', 'DENY');
      res.setHeader('X-Robots-Tag', 'noindex, nofollow, noarchive');
      res.setHeader('Cache-Control', 'no-store, no-cache, must-revalidate');
      res.setHeader('Referrer-Policy', 'no-referrer');
      res.setHeader('Cross-Origin-Opener-Policy', 'same-origin');
      res.setHeader('Cross-Origin-Resource-Policy', 'same-origin');
      res.setHeader(
        'Content-Security-Policy',
        `default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data: https:; connect-src ${adminConnectSrc}; object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'`,
      );
      next();
    });
    app.use(
      '/admin-portal',
      express.static(adminPortalDir, {
        index: 'index.html',
        dotfiles: 'deny',
        fallthrough: true,
        setHeaders: (res) => {
          res.setHeader('Cache-Control', 'no-store, no-cache, must-revalidate');
        },
      }),
    );
    app.get('/admin-portal', (_req: Request, res: Response) => {
      res.redirect(302, '/admin-portal/');
    });
    app.get(/^\/admin-portal\/.*$/, (_req: Request, res: Response) => {
      res.sendFile(path.join(adminPortalDir, 'index.html'));
    });
    logger.info('admin_portal_served', { dir: adminPortalDir });
  }
  // ---- optional: serve the Flutter web build from the same origin ---------
  // When `SERVE_WEB=true` (or a build/web folder is present) the API also hosts
  // the web app. One public URL then serves UI + REST + WebSocket, which means
  // no CORS, and the microphone works because the page is same-origin HTTPS.
  const webDir = config.serveWebDir;
  if (webDir && existsSync(path.join(webDir, 'index.html'))) {
    const BLOCKED_STATIC_EXT = /\.(zip|tar|gz|tgz|7z|rar|map|env|sql|sqlite|db|pem|key|jks|keystore|p12|bak|log|ts|tsx|mjs|cjs|sh|ps1|py|php|ini|conf|toml|yaml|yml|lock)$/i;
    const BLOCKED_STATIC_NAMES = /(?:^|\/)(?:package(?:-lock)?\.json|tsconfig\.json|composer\.json|dockerfile|makefile|_headers|_redirects)$/i;
    app.use((req: Request, res: Response, next: NextFunction) => {
      const reqPath = normalizeStaticReqPath(req.path || '');
      if (
        reqPath === null ||
        reqPath.includes('..') ||
        reqPath.includes('\\') ||
        reqPath.includes('\0') ||
        reqPath.includes('/.') ||
        BLOCKED_STATIC_EXT.test(reqPath) ||
        BLOCKED_STATIC_NAMES.test(reqPath)
      ) {
        res.status(404).json({ error: { code: 'NOT_FOUND', message: 'Không tìm thấy tài nguyên' } });
        return;
      }
      next();
    });
    app.use(
      express.static(webDir, {
        index: 'index.html',
        dotfiles: 'deny',
        fallthrough: true,
        setHeaders: (res, filePath) => {
          // Never cache unhashed entry bundles so deploys take effect immediately.
          const baseName = path.basename(filePath).toLowerCase();
          if (
            baseName === 'download.html' ||
            baseName === 'index.html' ||
            baseName === 'version.json' ||
            baseName === 'manifest.json' ||
            baseName === 'main.dart.js' ||
            baseName.endsWith('.part.js') ||
            (baseName.startsWith('flutter') && baseName.endsWith('.js')) ||
            baseName === 'boot-config.js' ||
            baseName === 'web-platform.js' ||
            baseName === 'splash-hide.js'
          ) {
            res.setHeader('Cache-Control', 'no-cache');
          } else {
            res.setHeader('Cache-Control', 'public, max-age=3600');
          }
        },
      }),
    );
    // SPA fallback: unknown non-API paths return index.html.
    // `/health/*` and `/metrics` are explicitly excluded: those must 404 (or be
    // served by the ops router above) rather than returning an HTML app shell —
    // a Prometheus scraper parsing `index.html` is a silent monitoring outage.
    app.get(/^\/(?!api\/|uploads\/|socket\.io\/|rt\/|health\/|metrics$|metrics\/|admin-portal(?:$|\/)).*/, (_req: Request, res: Response) => {
      res.setHeader('Cache-Control', 'no-cache');
      res.sendFile(path.join(webDir, 'index.html'));
    });
    logger.info('web_app_served', { dir: webDir });
  }

  app.use(notFoundHandler);
  app.use(errorHandler(config) as unknown as express.ErrorRequestHandler);
  return app;
}

export interface Runtime {
  app: Express;
  server: HttpServer;
  io: SocketServer;
  db: Db;
  config: Config;
  /**
   * Shut the runtime down.
   *
   * `opts.force` closes the DB even if it was already closed (used by a second
   * signal); the default path is idempotent. `opts.drainTimeoutMs` shortens the
   * in-flight drain for tests.
   */
  shutdown: (opts?: { drainTimeoutMs?: number; readinessDelayMs?: number; forceExitMs?: number }) => Promise<void>;
  /** Boot facts, exposed so tests can assert readiness transitions. */
  bootState: BootState;
}

export interface RuntimeOptions {
  config?: Config;
  db?: Db;
  migrate?: boolean;
  seed?: boolean;
  /** Start background jobs (ledger reconciliation). Tests usually disable this. */
  startJobs?: boolean;
  /** Run the one-off ledger backfill at boot (default true). */
  backfillLedger?: boolean;
}

/**
 * Full runtime bootstrap: DB → migrations → seed → express → Socket.IO.
 * Does NOT listen; callers (main.ts / tests) own the port.
 */
export async function createRuntime(options: RuntimeOptions = {}): Promise<Runtime> {
  // Resolve the config HERE, not from the module-level singleton.
  //
  // `config.ts` exports `const config = loadConfig()` which freezes the
  // environment at *import* time. That is fine for a long-running server, but it
  // silently broke the test harness: any test file with a static import of a
  // module that pulls in `config.ts` (e.g. `import { luckyRoll } from
  // '../src/services/gifts.ts'`) evaluated the singleton before `before()` had a
  // chance to set `SQLITE_PATH`, so the test runtime opened the REAL
  // `data/dnk.db` and wrote its fixtures into the developer's database.
  //
  // Calling `loadConfig()` per runtime makes the resolution explicit: an
  // explicitly passed config still wins, otherwise we read the current process
  // environment. `loadConfig()` is idempotent and cheap.
  const cfg = options.config ?? reloadConfig();
  const db = options.db ?? createDb(cfg);

  // ---- boot facts for the health endpoints --------------------------------
  // `ready` stays false until the seed + backfill below have finished, so a
  // `/health/ready` probe during boot correctly answers 503.
  const bootState: BootState = {
    migrationsApplied: false,
    seedCompleted: false,
    ready: false,
    dataDir: (() => {
      // The directory whose free space matters: the SQLite file's folder when the
      // driver is file-backed, otherwise the upload directory.
      if (cfg.dbDriver === 'sqlite' && typeof cfg.sqlitePath === 'string' && cfg.sqlitePath.length > 0) {
        return path.dirname(cfg.sqlitePath);
      }
      return cfg.uploadDir ?? null;
    })(),
    version: '8.9.0',
  };

  if (options.migrate !== false) {
    const migration = await runMigrations(db);
    logger.info('migrations_ready', { version: migration.version, alreadyApplied: migration.alreadyApplied, driver: db.driver });
  }
  // Either the migration just ran or the caller supplied an already-migrated DB.
  bootState.migrationsApplied = true;
  if (options.seed !== false) {
    await runSeed(db, cfg);
  }
  bootState.seedCompleted = true;

  // Ledger backfill MUST finish before any traffic can move money: it derives
  // journal rows for pre-existing transactions, and running it concurrently
  // with live topups/gifts would double-post them. No-op once populated.
  if (options.backfillLedger !== false) {
    try {
      const backfill = await backfillLedger(db);
      if (!backfill.skipped) logger.info('ledger_backfill_completed', { rows: backfill.inserted });
    } catch (error) {
      logger.error('ledger_backfill_failed', {
        error: error instanceof Error ? error.message : String(error),
      });
    }
  }

  const app = createApp({ db, config: cfg, bootState });
  const server = createHttpServer(app);

  // ---- HTTP keep-alive tuning (v3.6 perf) --------------------------------
  // Node's defaults (5 s keep-alive, 60 s headers) force a new TCP+TLS handshake
  // for almost every API call from a mobile client, which is several hundred ms
  // of latency that has nothing to do with the query. A longer keep-alive lets
  // one connection carry a burst of requests, and `requestTimeout` bounds a
  // stuck request so a slow client cannot pin a socket forever.
  server.keepAliveTimeout = cfg.keepAliveTimeoutMs;
  server.headersTimeout = Math.max(cfg.headersTimeoutMs, cfg.keepAliveTimeoutMs + 1_000);
  server.requestTimeout = 90_000;
  // `maxRequestsPerSocket` is deliberately left unset: a long-lived socket
  // serving a chatty client is cheaper than repeatedly reconnecting it.

  const io = createIo(server, cfg, {
    isIpBanned: async (ip) => (await getActiveIpBanCached(db, ip)) !== null,
  });
  registerRealtimeHandlers(io, { db, config: cfg });

  // ---- background jobs (v3.9.0) -------------------------------------------
  // Everything periodic goes through one scheduler so the rules that used to be
  // copy-pasted per job (no self-overlap, per-run timeout, stable jitter, kill
  // switch) exist exactly once. `NODE_ENV=test` and `JOBS_ENABLED=0` keep the
  // whole registry idle.
  if (options.startJobs !== false) {
    registerJob({
      name: 'ledger_audit',
      intervalMs: LEDGER_AUDIT_INTERVAL_MS,
      timeoutMs: 60_000,
      run: () => runLedgerJobOnce(db),
    });
    registerJob({
      name: 'room_reaper',
      intervalMs: REAPER_INTERVAL_MS,
      timeoutMs: 30_000,
      run: async () => {
        await sweepStaleRooms(db);
      },
    });
    // 24h ephemeral content reaper ("Thả trôi 24h" moments + 24h stories)
    registerJob({
      name: 'content_reaper_24h',
      intervalMs: CONTENT_REAPER_INTERVAL_MS,
      timeoutMs: 30_000,
      run: async () => {
        await sweepExpired24hContent(db);
      },
    });
    // Gift outbox reconciliation: republishes every gift whose money committed
    // but whose event never reached the room. Bounded, idempotent, and it skips
    // rows older than STALE_AFTER_MS — see jobs/giftOutbox.ts.
    registerJob({
      name: 'gift_outbox',
      intervalMs: OUTBOX_INTERVAL_MS,
      timeoutMs: 20_000,
      run: async () => {
        await reconcileGiftOutbox(db);
      },
    });
    // v8.0.0 — Automated MB Bank polling via api.sieuthicode.vn (no-op when unconfigured).
    const mbPollMs = Math.max(8_000, Number(process.env.MB_POLL_INTERVAL_MS || 15_000));
    registerJob({
      name: 'mb_bank_sync',
      intervalMs: mbPollMs,
      timeoutMs: 20_000,
      run: async () => {
        if (!getSieuthiCodeConfig().configured) return;
        await syncMbBankTransactions(db, { minIntervalMs: mbPollMs - 2_000 });
      },
    });
    // v3.4.0 — the boot sweep is the important half: presence is in-memory, so a
    // restart forgets every DJ and any room that was live when the process died
    // would otherwise stay "live" forever.
    try {
      const reaped = await sweepStaleRooms(db);
      if (reaped.length > 0) logger.info('room_reaper_boot_sweep', { count: reaped.length });
      await sweepExpired24hContent(db);
    } catch (error) {
      logger.warn('room_reaper_boot_sweep_failed', {
        error: error instanceof Error ? error.message : String(error),
      });
    }
    startScheduler();
  }

  // Boot is complete: readiness can now answer 200.
  bootState.ready = true;
  markReady();
  logger.info('boot_complete', { ready: true, driver: db.driver });

  let shuttingDown = false;
  const shutdown = async (
    opts: { drainTimeoutMs?: number; readinessDelayMs?: number; forceExitMs?: number } = {},
  ): Promise<void> => {
    if (shuttingDown) return;
    shuttingDown = true;
    const result = await gracefulShutdown({
      signal: 'runtime',
      server,
      drainTimeoutMs: opts.drainTimeoutMs,
      // No load balancer to notify for an in-process shutdown.
      readinessDelayMs: opts.readinessDelayMs ?? 0,
      forceExitMs: opts.forceExitMs ?? 0,
      steps: {
        closeServer: () => undefined, // gracefulShutdown owns `server.close()`
        closeIo: async () => {
          clearGiftBroadcastTimers();
          stopRealtimeTickers();
          await closeIo();
        },
        stopJobs: async () => {
          stopScheduler();
          stopLedgerJob();
          stopRoomReaper();
          await drainJobs(5_000);
        },
        closeDb: () => db.close(),
        extra: [{ name: 'presence_dispose', run: () => presence.dispose() }],
      },
    });
    if (!result.ok) {
      logger.error('runtime_shutdown_incomplete', {
        steps: result.steps,
        remainingInflight: result.remainingInflight,
      });
    }
  };

  return { app, server, io, db, config: cfg, shutdown, bootState };
}

export { unauthorized, path };
