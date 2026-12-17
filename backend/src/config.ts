/**
 * Configuration loading + validation.
 *
 * Reads `.env` (if present) from the process working directory, then the
 * process environment. All contract §5 variables are supported; a handful of
 * additive operational knobs are documented in README.md.
 *
 * Returns a frozen typed object; throws a single aggregated Error listing every
 * invalid value when the environment is unusable.
 */
import { createHash } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';

export type LogLevel = 'debug' | 'info' | 'warn' | 'error' | 'silent';
export type DbDriver = 'sqlite' | 'postgres';

export interface Config {
  env: string;
  isProd: boolean;
  port: number;
  host: string;
  publicBaseUrl: string;
  dbDriver: DbDriver;
  sqlitePath: string;
  databaseUrl: string;
  jwtAccessSecret: string;
  jwtRefreshSecret: string;
  accessTtlSec: number;
  refreshTtlDays: number;
  googleClientIds: string[];
  /**
   * The Google *server* (web) client id handed to the app through `/config`.
   *
   * This is a public OAuth client identifier, not a secret — it ships inside
   * every APK built with it. Serving it at runtime means an already-installed
   * build can offer Google sign-in without a rebuild, which is the difference
   * between "Google login works" and "every test device has a stale APK".
   *
   * Empty means the server does not publish one; the app then falls back to its
   * compile-time `--dart-define` value, or hides Google and offers passwords.
   */
  googleServerClientId: string;
  enableDevLogin: boolean;
  adminPasswordThuyDuy: string;
  adminPasswordChuBoSua: string;
  adminPortalJwtSecret: string;
  adminPortalTotpSecret: string;
  adminTotpSecretThuyDuy: string;
  adminTotpSecretChuBoSua: string;
  uploadDir: string;
  maxUploadMb: number;
  /** Ceiling for Ultra-HD 2:3 live & profile cover uploads (`cover`/`room`/`live`), in MB. */
  maxCoverUploadMb: number;
  /**
   * Ceiling for one room-background-music upload (`purpose:'music'`), in MB.
   *
   * Separate from [maxUploadMb] on purpose: an avatar has no business being
   * 15 MB, while a 5-minute mp3 legitimately is. `services/media.ts` picks the
   * limit from the upload purpose (falling back to the mime family when the
   * caller does not send one), so images keep the tight cap while audio for the
   * live room gets room to breathe.
   */
  maxMusicUploadMb: number;
  rateLimitRpm: number;
  rateLimitAuthRpm: number;
  /**
   * Per-user (per-account) limit for **write** endpoints, requests/minute.
   *
   * Keyed on the authenticated user id with an IP fallback, so a busy household
   * behind one NAT does not throttle itself, and a client rotating IPs cannot
   * escape its own bucket. See `middleware/rateLimit.ts`.
   */
  rateLimitWriteRpm: number;
  /** Rate limit for the public email/password form (/auth/login, /auth/register). */
  rateLimitLoginRpm: number;
  /** Emit gzip/brotli responses (default true). */
  compressionEnabled: boolean;
  /** HTTP `keepAliveTimeout` for the Node server, ms. */
  keepAliveTimeoutMs: number;
  /** HTTP `headersTimeout` for the Node server, ms. */
  headersTimeoutMs: number;
  /** How often `presence:update` is broadcast to connected clients (ms). */
  presenceUpdateIntervalMs: number;
  /** Return `devCode` in OTP responses (dev/test only; false in production). */
  otpDevMode: boolean;
  /** Enforce at most one active session per account (new login replaces previous sessions). */
  singleActiveSession: boolean;
  /** Per-IP limit for POST /auth/2fa/request (codes/minute). */
  otpRateLimitRpm: number;
  /**
   * Sustained `chat:send` budget per account, messages/minute.
   *
   * Complements the burst limiter in `realtime/handlers.ts` (20 messages per
   * 10 s). A flood is caught by whichever bucket fills first.
   */
  rateLimitChatRpm: number;
  /** How often upcoming-schedule reminders are scanned (ms). */
  scheduleTickerIntervalMs: number;
  logLevel: LogLevel;
  trustProxy: boolean | number;
  minAppVersion: string;
  corsOrigin: string;
  /** Directory of the Flutter web build to serve at / (null = API only). */
  serveWebDir: string | null;
  /**
   * v5.1.0 — weights of the community-grid ranking score.
   *
   * `score = likes*w1 + comments*w2 + shares*w3`, then decayed by age. Kept in
   * config (not baked into the SQL) so tuning is an env change, not a deploy.
   */
  communityRankLikes: number;
  communityRankComments: number;
  communityRankShares: number;
  /** Decay gravity: `score / (hours + 2)^gravity`. Higher = recency-biased. */
  communityRankGravity: number;
  /** Per-IP budget for the community grid, requests/minute. */
  rateLimitCommunityFeedRpm: number;
  /** v7.2: allow free "demo" wallet top-ups (default !isProd; never free in prod). */
  enableDemoTopup: boolean;
  /** v7.2: allow unverified dev IAP receipts (default !isProd; prod requires store credentials). */
  enableDevIap: boolean;
  /** v7.2: enforce Decree 147 phone OTP on core UGC routes (createRoom/seat/chat/post/comment/story). */
  decree147Enforce: boolean;
  /** v8.6: require email verification before login/register (default false). */
  requireEmailVerify: boolean;
  /** v7.2: whether production booted without an SMS provider and downgraded decree147Enforce. */
  decree147DowngradedWarning: boolean;
  /** v7.2: SMS OTP provider ('none' | 'twilio' | 'esms'). */
  smsProvider: 'none' | 'twilio' | 'esms';
  /** v7.2: image upload moderation provider ('none' | 'cloudflare'). */
  moderationProvider: 'none' | 'cloudflare';
  /** v7.2: optional Cloudflare R2 public base URL accepted alongside /uploads/. */
  r2PublicBaseUrl: string;
  /** Separated 256-bit runtime key for AES-256-GCM PII envelope encryption (never stored in DB). */
  dataEncryptionKey: string;
  /** Whether this API/DB server also serves static Admin Portal UI (false when decoupled to Cloudflare). */
  serveAdminPortal: boolean;
  /** Max single upload size mirrored into PostgreSQL `media_blobs` (bytes) to protect DB from bloat/DoS. */
  maxDbMediaBlobBytes: number;
  /** Per-user rolling 24h media upload quota (bytes) to prevent disk/DB exhaustion. */
  maxDailyUploadBytesPerUser: number;
  /** Shared secret injected by Cloudflare Edge Shield (`X-DNK-Edge-Origin-Proof`) to lock direct origin bypass. */
  edgeOriginSecret: string;
  /** Cloudflare Turnstile secret key (enables fail-closed server-side verification when non-empty). */
  turnstileSecret: string;
  /** Cloudflare Turnstile public sitekey returned by GET /api/v1/auth/security-config. */
  turnstileSiteKey: string;
  /** HMAC-SHA256 key for expiring signed media URLs. */
  mediaSigningSecret: string;
  /** Max new account registrations per IP per rolling 24h window. */
  signupIpDailyLimit: number;
  /** Regular user 24h rolling upload limits (MB & count). */
  uploadQuotaRegularMb: number;
  uploadQuotaRegularCount: number;
  /** VIP 3+ / DJ 24h rolling upload limits (MB & count). */
  uploadQuotaVipMb: number;
  uploadQuotaVipCount: number;
  /** Weighted intrusion strike threshold before progressive IP quarantine. */
  intrusionQuarantineThreshold: number;
  /** Optional LiveKit Cloud SFU config (audio-only rooms; secrets live server-side only). */
  livekitUrl: string;
  livekitApiKey: string;
  livekitApiSecret: string;
}

const LOG_LEVELS: LogLevel[] = ['debug', 'info', 'warn', 'error', 'silent'];
const APP_VERSION = '1.0.0';

/** Minimal dotenv reader (no dependency). Existing process.env values always win. */
export function loadDotEnv(): void {
  const candidates = [process.env.ENV_FILE, path.resolve(process.cwd(), '.env')].filter(
    (p): p is string => typeof p === 'string' && p.length > 0,
  );
  for (const file of candidates) {
    try {
      if (!existsSync(file)) continue;
      const text = readFileSync(file, 'utf8');
      for (const rawLine of text.split(/\r?\n/)) {
        const line = rawLine.trim();
        if (!line || line.startsWith('#')) continue;
        const eq = line.indexOf('=');
        if (eq <= 0) continue;
        const key = line.slice(0, eq).trim();
        let value = line.slice(eq + 1).trim();
        if (
          (value.startsWith('"') && value.endsWith('"') && value.length >= 2) ||
          (value.startsWith("'") && value.endsWith("'") && value.length >= 2)
        ) {
          value = value.slice(1, -1);
        }
        if (process.env[key] === undefined) process.env[key] = value;
      }
      return;
    } catch {
      // Ignore unreadable .env — real env may still be complete.
    }
  }
}

class EnvReader {
  readonly problems: string[] = [];
  private readonly source: NodeJS.ProcessEnv;

  constructor(source: NodeJS.ProcessEnv) {
    this.source = source;
  }

  str(name: string, fallback: string | undefined, opts: { min?: number } = {}): string {
    const raw = this.source[name];
    const value = raw === undefined || raw === '' ? fallback : raw;
    if (value === undefined) {
      this.problems.push(`${name} is required`);
      return '';
    }
    if (opts.min !== undefined && value.length < opts.min) {
      this.problems.push(`${name} must be at least ${opts.min} characters long`);
    }
    return value.trim();
  }

  int(name: string, fallback: number | undefined, min: number, max: number): number {
    const raw = this.source[name];
    if (raw === undefined || raw.trim() === '') {
      if (fallback === undefined) {
        this.problems.push(`${name} is required`);
        return min;
      }
      return fallback;
    }
    const n = Number(raw);
    if (!Number.isInteger(n) || n < min || n > max) {
      this.problems.push(`${name} must be an integer between ${min} and ${max} (got "${raw}")`);
      return min;
    }
    return n;
  }

  bool(name: string, fallback: boolean): boolean {
    const raw = this.source[name];
    if (raw === undefined || raw.trim() === '') return fallback;
    const v = raw.trim().toLowerCase();
    if (['1', 'true', 'yes', 'on'].includes(v)) return true;
    if (['0', 'false', 'no', 'off'].includes(v)) return false;
    this.problems.push(`${name} must be a boolean (true/false, got "${raw}")`);
    return fallback;
  }
}

export function loadConfig(env: NodeJS.ProcessEnv = process.env): Config {
  loadDotEnv();
  const e = new EnvReader(env);

  const nodeEnv = e.str('NODE_ENV', 'development');
  const isProd = nodeEnv === 'production';
  const dbDriverRaw = e.str('DB_DRIVER', 'sqlite').toLowerCase();
  if (dbDriverRaw !== 'sqlite' && dbDriverRaw !== 'postgres') {
    e.problems.push(`DB_DRIVER must be "sqlite" or "postgres" (got "${dbDriverRaw}")`);
  }

  const logLevelRaw = e.str('LOG_LEVEL', 'info').toLowerCase();
  if (!LOG_LEVELS.includes(logLevelRaw as LogLevel)) {
    e.problems.push(`LOG_LEVEL must be one of ${LOG_LEVELS.join('|')}`);
  }

  // Railway injects RAILWAY_PUBLIC_DOMAIN automatically; use it so uploads never
  // resolve to http://localhost:8080 in production when PUBLIC_BASE_URL is unset.
  const railwayDomain = (process.env.RAILWAY_PUBLIC_DOMAIN ?? '').trim();
  const publicBaseDefault = isProd && railwayDomain ? `https://${railwayDomain}` : 'http://localhost:8080';
  const publicBaseUrl = e.str('PUBLIC_BASE_URL', publicBaseDefault).replace(/\/+$/, '');
  if (!/^https?:\/\//.test(publicBaseUrl)) {
    e.problems.push('PUBLIC_BASE_URL must start with http:// or https://');
  }
  if (isProd && /^https?:\/\/(localhost|127\.0\.0\.1)/.test(publicBaseUrl)) {
    e.problems.push('PUBLIC_BASE_URL must be the public https domain in production (not localhost)');
  }

  const jwtAccessSecret = e.str(
    'JWT_ACCESS_SECRET',
    isProd ? undefined : 'dev-only-access-secret-0123456789abcdef0123456789abcdef',
    { min: 32 },
  );
  const jwtRefreshSecret = e.str(
    'JWT_REFRESH_SECRET',
    isProd ? undefined : 'dev-only-refresh-secret-0123456789abcdef0123456789abcdef',
    { min: 32 },
  );
  if (isProd) {
    const isPlaceholderSecret = (v: string): boolean => {
      const t = v.trim();
      return /^(?:replace-me-|changeme|dev-only-|<.*>$)/i.test(t) || new Set(t).size < 6;
    };
    if (isPlaceholderSecret(jwtAccessSecret)) e.problems.push('JWT_ACCESS_SECRET must be set to a strong unique secret in production');
    if (isPlaceholderSecret(jwtRefreshSecret)) e.problems.push('JWT_REFRESH_SECRET must be set to a strong unique secret in production');
    if (jwtAccessSecret && jwtAccessSecret === jwtRefreshSecret) {
      e.problems.push('JWT_ACCESS_SECRET and JWT_REFRESH_SECRET must be distinct in production');
    }
  }

  const enableDevLogin = e.bool('ENABLE_DEV_LOGIN', !isProd);
  if (isProd && enableDevLogin) {
    e.problems.push('ENABLE_DEV_LOGIN must be false in production');
  }

  const adminPasswordThuyDuy = e.str(
    'ADMIN_THUYDUY_PASSWORD',
    isProd ? undefined : 'dev-only-admin-pw-not-for-prod-1',
    { min: 10 },
  );
  const adminPasswordChuBoSua = e.str(
    'ADMIN_CHUBOSUA_PASSWORD',
    isProd ? undefined : 'dev-only-admin-pw-not-for-prod-2',
    { min: 10 },
  );
  const adminPortalJwtSecret = e.str(
    'JWT_ADMIN_PORTAL_SECRET',
    isProd ? undefined : 'dev-only-admin-portal-jwt-secret-0123456789abcdef',
    { min: 32 },
  );
  const adminPortalTotpSecret = e.str(
    'ADMIN_PORTAL_TOTP_SECRET',
    isProd ? undefined : 'JBSWY3DPEHPK3PXP',
    { min: 16 },
  );
  const adminTotpSecretThuyDuy = e.str('ADMIN_THUYDUY_TOTP_SECRET', adminPortalTotpSecret, { min: 16 });
  const adminTotpSecretChuBoSua = e.str('ADMIN_CHUBOSUA_TOTP_SECRET', adminPortalTotpSecret, { min: 16 });
  if (isProd) {
    // Reject known historical dev/test default passwords (compared by SHA-256 digest so zero
    // plaintext password literals live in source) so nobody can deploy them to production.
    const sha256 = (v: string): string => createHash('sha256').update(v).digest('hex');
    const KNOWN_INSECURE_PASSWORD_SHA256 = new Set([
      '9a9c36583d4fd715758baee86cea670afae7561295afea1483b921eedcdbd650',
      '74ac45d445f80b7d8acc420eb8ab57159379a46044528207ec33377a205dba88',
      '31090f377481084d1040feb3e1c28bf1eac0c9c857ad3b6ada6defa7d54879b0',
      '057ba03d6c44104863dc7361fe4578965d1887360f90a0895882e58a6248fc86',
      'b9c950640e1b3740e98acb93e669c65766f6670dd1609ba91ff41052ba48c6f3',
    ]);
    const isBannedProdSecret = (v: string): boolean => {
      const t = v.trim();
      return (
        /^(?:dev-only-|replace-me-|changeme|<.*>$)/i.test(t) ||
        new Set(t).size < 6 ||
        KNOWN_INSECURE_PASSWORD_SHA256.has(sha256(v))
      );
    };
    if (isBannedProdSecret(adminPasswordThuyDuy)) {
      e.problems.push('ADMIN_THUYDUY_PASSWORD must be explicitly set to a strong unique secret in production');
    }
    if (isBannedProdSecret(adminPasswordChuBoSua)) {
      e.problems.push('ADMIN_CHUBOSUA_PASSWORD must be explicitly set to a strong unique secret in production');
    }
    if (adminPasswordThuyDuy && adminPasswordThuyDuy === adminPasswordChuBoSua) {
      e.problems.push('ADMIN_THUYDUY_PASSWORD and ADMIN_CHUBOSUA_PASSWORD must be distinct in production');
    }
    if (isBannedProdSecret(adminPortalJwtSecret)) {
      e.problems.push('JWT_ADMIN_PORTAL_SECRET must be explicitly set in production');
    }
    if (
      adminPortalJwtSecret &&
      (adminPortalJwtSecret === jwtAccessSecret || adminPortalJwtSecret === jwtRefreshSecret)
    ) {
      e.problems.push('JWT_ADMIN_PORTAL_SECRET must be isolated from mobile JWT secrets in production');
    }
    if (adminPortalTotpSecret === 'JBSWY3DPEHPK3PXP' || isBannedProdSecret(adminPortalTotpSecret)) {
      e.problems.push('ADMIN_PORTAL_TOTP_SECRET must not use the default dev RFC secret in production');
    }
    if (
      adminTotpSecretThuyDuy === 'JBSWY3DPEHPK3PXP' ||
      adminTotpSecretChuBoSua === 'JBSWY3DPEHPK3PXP' ||
      isBannedProdSecret(adminTotpSecretThuyDuy) ||
      isBannedProdSecret(adminTotpSecretChuBoSua)
    ) {
      e.problems.push('Per-admin TOTP secrets must not use the default dev RFC secret in production');
    }
    const vfxEnabledRaw = (env.VFX_TEST_ACCOUNT_ENABLED ?? '').trim().toLowerCase();
    if (vfxEnabledRaw === 'true' || vfxEnabledRaw === '1') {
      const vfxPw = (env.VFX_TEST_ACCOUNT_PASSWORD ?? '').trim();
      if (vfxPw.length < 10 || isBannedProdSecret(vfxPw)) {
        e.problems.push('VFX_TEST_ACCOUNT_PASSWORD must be explicitly set (>= 10 chars, non-default) when VFX_TEST_ACCOUNT_ENABLED=true in production');
      }
    }
    const webhookSecret = (env.PAYMENT_WEBHOOK_SECRET ?? '').trim();
    if (webhookSecret && (webhookSecret.length < 16 || /^dnk-test-|^dev-only-|^replace-me-|^changeme$/i.test(webhookSecret))) {
      e.problems.push('PAYMENT_WEBHOOK_SECRET must be at least 16 random characters (non-test) in production');
    }
    if (dbDriverRaw === 'postgres') {
      const rawDbUrl = (env.DATABASE_URL ?? '').trim();
      if (
        !rawDbUrl ||
        rawDbUrl === 'postgres://dnk:dnk@localhost:5432/dnk' ||
        /^postgres(?:ql)?:\/\/user:password@host/i.test(rawDbUrl)
      ) {
        e.problems.push('DATABASE_URL must be explicitly configured with real PostgreSQL credentials in production');
      }
    }
  }

  // Never default to boolean `true` in production: Express `trust proxy: true`
  // trusts arbitrary client-supplied `X-Forwarded-For` headers, which would let
  // an attacker spoof IPs to bypass rate limiters and the Admin IP-ban firewall.
  // Railway/Cloudflare terminates 1 proxy hop -> default numeric `1`.
  const trustProxyRaw = e.str('TRUST_PROXY', isProd ? '1' : 'false').toLowerCase();
  let trustProxy: boolean | number = false;
  if (['1', 'true', 'yes'].includes(trustProxyRaw)) trustProxy = isProd ? 1 : true;
  else if (/^\d+$/.test(trustProxyRaw)) trustProxy = Number(trustProxyRaw);
  else if (['0', 'false', 'no'].includes(trustProxyRaw)) trustProxy = false;
  else {
    // comma separated subnet list, e.g. "loopback, linklocal"
    trustProxy = trustProxyRaw as unknown as boolean;
  }

  const config: Config = {
    env: nodeEnv,
    isProd,
    port: e.int('PORT', 8080, 0, 65535),
    host: e.str('HOST', '0.0.0.0'),
    publicBaseUrl,
    dbDriver: (dbDriverRaw === 'postgres' ? 'postgres' : 'sqlite') as DbDriver,
    sqlitePath: path.resolve(process.cwd(), e.str('SQLITE_PATH', './data/dnk.db')),
    databaseUrl: e.str('DATABASE_URL', 'postgres://dnk:dnk@localhost:5432/dnk'),
    jwtAccessSecret,
    jwtRefreshSecret,
    accessTtlSec: e.int('ACCESS_TTL_SEC', 900, 30, 86400),
    refreshTtlDays: e.int('REFRESH_TTL_DAYS', 30, 1, 365),
    googleClientIds: e
      .str('GOOGLE_CLIENT_ID', '')
      .split(',')
      .map((s) => s.trim())
      .filter(Boolean),
    googleServerClientId: e.str('GOOGLE_SERVER_CLIENT_ID', '').trim(),
    enableDevLogin,
    adminPasswordThuyDuy,
    adminPasswordChuBoSua,
    adminPortalJwtSecret,
    adminPortalTotpSecret,
    adminTotpSecretThuyDuy,
    adminTotpSecretChuBoSua,
    uploadDir: path.resolve(process.cwd(), e.str('UPLOAD_DIR', './data/uploads')),
    maxUploadMb: e.int('MAX_UPLOAD_MB', 6, 1, 50),
    maxCoverUploadMb: e.int('MAX_COVER_UPLOAD_MB', 12, 1, 50),
    // v3.5.0 — room background music. 15 MB is roughly a 320 kbps track of
    // ~6 minutes, which is what a DJ actually picks from their phone.
    maxMusicUploadMb: e.int('MAX_MUSIC_UPLOAD_MB', 15, 1, 100),
    rateLimitRpm: e.int('RATE_LIMIT_RPM', 120, 1, 1_000_000),
    rateLimitAuthRpm: e.int('RATE_LIMIT_AUTH_RPM', 10, 1, 1_000_000),
    rateLimitLoginRpm: e.int('RATE_LIMIT_LOGIN_RPM', 30, 1, 1_000_000),
    // v3.6 perf: per-account write budget. 60/min is 1 write/second sustained —
    // far above human interaction, far below what a loop needs to cause damage.
    rateLimitWriteRpm: e.int('RATE_LIMIT_WRITE_RPM', 60, 1, 100_000),
    rateLimitChatRpm: e.int('RATE_LIMIT_CHAT_RPM', 120, 5, 100_000),
    compressionEnabled: e.bool('COMPRESSION_ENABLED', true),
    // Node's defaults are 5 s keep-alive and 60 s headers timeout. A slightly
    // longer keep-alive lets a mobile client reuse one TCP+TLS connection for a
    // burst of API calls; headers must stay above keep-alive or Node warns.
    keepAliveTimeoutMs: e.int('KEEP_ALIVE_TIMEOUT_MS', 65_000, 1_000, 300_000),
    headersTimeoutMs: e.int('HEADERS_TIMEOUT_MS', 70_000, 1_000, 300_000),
    presenceUpdateIntervalMs: e.int('PRESENCE_UPDATE_INTERVAL_MS', 10_000, 250, 600_000),
    otpDevMode: e.bool('OTP_DEV_MODE', !isProd),
    singleActiveSession: e.bool('SINGLE_ACTIVE_SESSION', true),
    otpRateLimitRpm: e.int('RATE_LIMIT_OTP_RPM', 5, 1, 100_000),
    scheduleTickerIntervalMs: e.int('SCHEDULE_TICKER_INTERVAL_MS', 60_000, 250, 600_000),
    logLevel: (LOG_LEVELS.includes(logLevelRaw as LogLevel) ? logLevelRaw : 'info') as LogLevel,
    trustProxy,
    minAppVersion: e.str('MIN_APP_VERSION', APP_VERSION),
    corsOrigin: (() => {
      const defaultOrigins = new Set<string>([
        publicBaseUrl,
        'https://app.dunukha.store',
        'https://api.dunukha.store',
        'https://dunukha.store',
        'https://www.dunukha.store',
        'https://admin.dunukha.store',
      ]);
      if (!isProd) {
        for (const devOrigin of [
          'http://localhost:5173',
          'http://127.0.0.1:5173',
          'http://localhost:5599',
          'http://127.0.0.1:5599',
          'http://localhost:3000',
          'http://127.0.0.1:3000',
          'http://localhost:8080',
          'http://127.0.0.1:8080',
        ]) {
          defaultOrigins.add(devOrigin);
        }
      }
      const rawCors = e.str('CORS_ORIGIN', [...defaultOrigins].join(','));
      if (isProd && rawCors.split(',').some((o) => o.trim() === '*')) {
        e.problems.push('CORS_ORIGIN must not contain "*" in production; specify explicit trusted origins');
      }
      return rawCors;
    })(),
    // v5.1.0 — community grid ranking. Defaults mirror the "for you" feed's
    // intent (engagement first, recency second) with a extra weight on shares,
    // which is the strongest signal a discovery grid has.
    communityRankLikes: e.int('COMMUNITY_RANK_LIKES', 3, 0, 100),
    communityRankComments: e.int('COMMUNITY_RANK_COMMENTS', 2, 0, 100),
    communityRankShares: e.int('COMMUNITY_RANK_SHARES', 4, 0, 100),
    communityRankGravity: e.int('COMMUNITY_RANK_GRAVITY', 150, 100, 400) / 100,
    rateLimitCommunityFeedRpm: e.int('RATE_LIMIT_COMMUNITY_FEED_RPM', 60, 1, 100_000),
    enableDemoTopup: (() => {
      const enabled = e.bool('ENABLE_DEMO_TOPUP', !isProd);
      if (isProd && enabled) {
        e.problems.push('ENABLE_DEMO_TOPUP must be false in production');
      }
      return enabled;
    })(),
    enableDevIap: (() => {
      const enabled = e.bool('ENABLE_DEV_IAP', !isProd);
      if (isProd && enabled) {
        e.problems.push('ENABLE_DEV_IAP must be false in production');
      }
      return enabled;
    })(),
    ...(() => {
      const smsRaw = e.str('SMS_PROVIDER', 'none').toLowerCase();
      const smsProvider: 'none' | 'twilio' | 'esms' =
        smsRaw === 'twilio' || smsRaw === 'esms' ? smsRaw : 'none';
      if (!['none', 'twilio', 'esms'].includes(smsRaw)) {
        e.problems.push(`SMS_PROVIDER must be none|twilio|esms (got "${smsRaw}")`);
      }
      const modRaw = e.str('MODERATION_PROVIDER', 'none').toLowerCase();
      const moderationProvider: 'none' | 'cloudflare' =
        modRaw === 'cloudflare' ? 'cloudflare' : 'none';
      if (!['none', 'cloudflare'].includes(modRaw)) {
        e.problems.push(`MODERATION_PROVIDER must be none|cloudflare (got "${modRaw}")`);
      }
      const explicitDecree = env.DECREE147_ENFORCE;
      let decree147Enforce: boolean;
      let decree147DowngradedWarning = false;
      if (explicitDecree !== undefined && explicitDecree.trim() !== '') {
        decree147Enforce = e.bool('DECREE147_ENFORCE', false);
      } else {
        decree147Enforce = false;
        if (isProd && smsProvider === 'none') {
          decree147DowngradedWarning = true;
        }
      }
      const requireEmailVerify = e.bool('REQUIRE_EMAIL_VERIFY', false);
      const r2PublicBaseUrl = e.str('R2_PUBLIC_BASE_URL', '').replace(/\/+$/, '');
      const dataEncryptionKey = e.str('DATA_ENCRYPTION_KEY', '').trim();
      if (dataEncryptionKey && (dataEncryptionKey.length < 32 || (isProd && /^(?:dev-only-|replace-me-|changeme)/i.test(dataEncryptionKey)))) {
        e.problems.push('DATA_ENCRYPTION_KEY must be at least 32 characters (64 hex chars recommended, non-dev)');
      }
      const serveAdminPortal = e.bool('SERVE_ADMIN_PORTAL', true);
      const maxDbMediaBlobBytes = e.int('MAX_DB_MEDIA_BLOB_MB', 12, 0, 20) * 1024 * 1024;
      const maxDailyUploadBytesPerUser = e.int('MAX_DAILY_UPLOAD_MB_PER_USER', 50, 5, 500) * 1024 * 1024;
      const edgeOriginSecret = e.str('EDGE_ORIGIN_SECRET', '').trim();
      if (isProd && edgeOriginSecret && (edgeOriginSecret.length < 24 || /^(?:dev-only-|replace-me-|changeme)/i.test(edgeOriginSecret))) {
        e.problems.push('EDGE_ORIGIN_SECRET must be at least 24 random characters (non-placeholder) in production');
      }
      const turnstileSecret = e.str('TURNSTILE_SECRET', '').trim();
      if (isProd && turnstileSecret && /^(?:dev-only-|replace-me-|changeme)/i.test(turnstileSecret)) {
        e.problems.push('TURNSTILE_SECRET must not be a placeholder in production');
      }
      const turnstileSiteKey = e.str('TURNSTILE_SITE_KEY', '0x4AAAAAAGnaO2AjqL0GizQG').trim();
      const mediaSigningSecretRaw = e.str('MEDIA_SIGNING_SECRET', '').trim();
      if (isProd && mediaSigningSecretRaw && (mediaSigningSecretRaw.length < 32 || /^(?:dev-only-|replace-me-|changeme)/i.test(mediaSigningSecretRaw))) {
        e.problems.push('MEDIA_SIGNING_SECRET must be at least 32 random characters (non-placeholder) in production');
      }
      const mediaSigningSecret =
        mediaSigningSecretRaw ||
        createHash('sha256').update(`dnk-media-sig-v1:${jwtAccessSecret}`).digest('hex');
      const signupIpDailyLimit = e.int(
        'SIGNUP_IP_DAILY_LIMIT',
        isProd ? 3 : nodeEnv === 'test' ? 1000 : 3,
        0,
        10_000,
      );
      const uploadQuotaRegularMb = e.int('UPLOAD_QUOTA_REGULAR_MB', 60, 1, 1000);
      const uploadQuotaRegularCount = e.int('UPLOAD_QUOTA_REGULAR_COUNT', 50, 1, 10_000);
      const uploadQuotaVipMb = e.int('UPLOAD_QUOTA_VIP_MB', 80, 1, 5000);
      const uploadQuotaVipCount = e.int('UPLOAD_QUOTA_VIP_COUNT', 60, 1, 10_000);
      const intrusionQuarantineThreshold = e.int('INTRUSION_QUARANTINE_THRESHOLD', 8, 2, 100);
      const livekitUrl = e.str('LIVEKIT_URL', '').trim();
      const livekitApiKey = e.str('LIVEKIT_API_KEY', '').trim();
      const livekitApiSecret = e.str('LIVEKIT_API_SECRET', '').trim();
      const livekitAny = Boolean(livekitUrl || livekitApiKey || livekitApiSecret);
      if (livekitAny) {
        if (!livekitUrl || !livekitApiKey || !livekitApiSecret) {
          e.problems.push('LIVEKIT_URL, LIVEKIT_API_KEY, and LIVEKIT_API_SECRET must all be set together');
        } else {
          try {
            const parsed = new URL(livekitUrl);
            if (parsed.protocol !== 'wss:' && (isProd || parsed.protocol !== 'ws:')) {
              e.problems.push(`LIVEKIT_URL must use wss:// (got "${parsed.protocol}")`);
            }
          } catch {
            e.problems.push('LIVEKIT_URL must be a valid WebSocket URL');
          }
        }
      }
      return {
        smsProvider,
        moderationProvider,
        decree147Enforce,
        requireEmailVerify,
        decree147DowngradedWarning,
        r2PublicBaseUrl,
        dataEncryptionKey,
        serveAdminPortal,
        maxDbMediaBlobBytes,
        maxDailyUploadBytesPerUser,
        edgeOriginSecret,
        turnstileSecret,
        turnstileSiteKey,
        mediaSigningSecret,
        signupIpDailyLimit,
        uploadQuotaRegularMb,
        uploadQuotaRegularCount,
        uploadQuotaVipMb,
        uploadQuotaVipCount,
        intrusionQuarantineThreshold,
        livekitUrl,
        livekitApiKey,
        livekitApiSecret,
      };
    })(),
    serveWebDir: (() => {
      // Explicit override wins; otherwise auto-detect the Flutter web build in apps/mobile/build/web.
      const explicit = e.str('SERVE_WEB_DIR', '');
      if (explicit) return path.resolve(process.cwd(), explicit);
      const v6Web = path.resolve(process.cwd(), '..', 'apps', 'mobile', 'build', 'web');
      if (existsSync(path.join(v6Web, 'index.html'))) return v6Web;
      const legacyWeb = path.resolve(process.cwd(), '..', 'app', 'build', 'web');
      return existsSync(path.join(legacyWeb, 'index.html')) ? legacyWeb : null;
    })(),
  };

  if (e.problems.length > 0) {
    throw new Error(`Invalid configuration:\n${e.problems.map((p) => `  - ${p}`).join('\n')}`);
  }
  return Object.freeze(config);
}

export const APP_VERSION_CONST = APP_VERSION;

/**
 * Reports non-fatal production hardening warnings when optional-in-test defense
 * controls are unset in `NODE_ENV=production`.
 */
export function getProdSecurityWarnings(cfg: Config, env: NodeJS.ProcessEnv = process.env): string[] {
  if (!cfg.isProd) return [];
  const warnings: string[] = [];
  if (!cfg.edgeOriginSecret) {
    warnings.push('EDGE_ORIGIN_SECRET is unset — direct origin requests bypass Cloudflare Edge Shield lock.');
  }
  if (!cfg.dataEncryptionKey) {
    warnings.push('DATA_ENCRYPTION_KEY is unset — PII encryption derives from JWT secret instead of an isolated key.');
  }
  if (!cfg.turnstileSecret) {
    warnings.push('TURNSTILE_SECRET is unset — auth bot protection (Cloudflare Turnstile) is not enforced server-side.');
  }
  if (!(env.MEDIA_SIGNING_SECRET ?? '').trim()) {
    warnings.push('MEDIA_SIGNING_SECRET is unset — signed media URLs derive from JWT_ACCESS_SECRET.');
  }
  if (cfg.dbDriver === 'sqlite') {
    warnings.push('DB_DRIVER=sqlite in production — prefer managed PostgreSQL with TLS and RLS in multi-instance deployments.');
  }
  return warnings;
}

/**
 * Lazily-resolved configuration singleton.
 *
 * **Why lazy, and why this matters.** The line used to be
 * `export const config: Config = loadConfig();`, which evaluates the whole
 * environment the moment this module is first imported. That is fine for a
 * long-running server, but it broke the test suite in a way that was hard to see:
 *
 *  * A test file with a *static* import of any module that reads `config`
 *    (`jwt.ts`, `logger.ts`, `legal.ts`, `twoFactor.ts`, `googleIdToken.ts`…)
 *    causes `config.ts` to be evaluated during the import phase — before
 *    `before()` has had a chance to set `SQLITE_PATH`, `NODE_ENV=test` and the
 *    rest of the hermetic test environment.
 *  * If a developer followed the README ("copy .env.example to .env"), that early
 *    evaluation read the `.env` file, saw `NODE_ENV=production`, and threw
 *    `Invalid configuration` — so the suite failed for reasons unrelated to the
 *    code being tested.
 *
 * Resolving on the first *property access* fixes both: by the time any code
 * actually asks for a config value, the process environment is whatever the
 * caller (server bootstrap or test harness) has settled on.
 *
 * The `Proxy` keeps the existing `import { config } from './config.ts';`
 * call-sites working unchanged — no call-site needs to know about this.
 */
let _resolvedConfig: Config | null = null;

/** Force a fresh read from `process.env` (tests / `--env-file` reloads). */
export function reloadConfig(): Config {
  _resolvedConfig = loadConfig();
  return _resolvedConfig;
}

/** The resolved config, loading it on first use. */
export function getConfig(): Config {
  if (_resolvedConfig === null) _resolvedConfig = loadConfig();
  return _resolvedConfig;
}

export const config: Config = new Proxy({} as Config, {
  get(_target, property) {
    return (getConfig() as unknown as Record<PropertyKey, unknown>)[property as string];
  },
  has(_target, property) {
    return property in (getConfig() as unknown as Record<PropertyKey, unknown>);
  },
  ownKeys() {
    return Reflect.ownKeys(getConfig() as unknown as object);
  },
  getOwnPropertyDescriptor(_target, property) {
    const descriptor = Reflect.getOwnPropertyDescriptor(getConfig() as unknown as object, property);
    // A Proxy invariant requires configurable: true for keys reported by a
    // different target. loadConfig() returns a frozen object, so re-report it.
    return descriptor ? { ...descriptor, configurable: true } : undefined;
  },
});
