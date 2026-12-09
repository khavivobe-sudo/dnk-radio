/**
 * Integration-test harness: boots the real server on an ephemeral port against
 * a throw-away SQLite database and exposes small HTTP helpers.
 *
 * `node --test` runs every test FILE in its own child process, so each file gets
 * a fresh module graph + a fresh/empty database (migrate → seed → listen).
 */
import { mkdtempSync, rmSync } from 'node:fs';
import { createServer as createNetServer } from 'node:net';
import { tmpdir } from 'node:os';
import path from 'node:path';
import type { AddressInfo } from 'node:net';
import assert from 'node:assert/strict';
import type { Runtime } from '../src/app.ts';

// Gift luck is random in production; force deterministic payouts in every test process.
process.env.GIFT_LUCK_MODE ??= 'off';

export interface Session {
  user: Record<string, any>;
  accessToken: string;
  refreshToken: string;
  expiresIn: number;
}

export interface ApiResponse<T = any> {
  status: number;
  body: T;
  headers: Headers;
  text: string;
}

export interface TestServer {
  baseUrl: string;
  runtime: Runtime;
  close: () => Promise<void>;
  api: <T = any>(
    method: string,
    apiPath: string,
    options?: { token?: string | null; body?: unknown; headers?: Record<string, string>; rawBody?: BodyInit },
  ) => Promise<ApiResponse<T>>;
  fetchRaw: (urlPath: string, init?: RequestInit) => Promise<Response>;
  devLogin: (email: string, extra?: Record<string, unknown>) => Promise<Session>;
  adminLogin: (username: string, password: string) => Promise<Session>;
}

/**
 * Reserve an ephemeral port and KEEP the socket open until the caller releases it.
 *
 * ## The two failure modes this has to avoid simultaneously
 *
 * 1. **Race.** The original `freePort()` bound port 0, read the number, then
 *    CLOSED the socket and returned the number. The caller bound the real server
 *    to that port a few milliseconds later, and the OS was free to hand the port
 *    to anything else in between. That produced intermittent `EADDRINUSE`, which
 *    surfaced as unrelated tests failing because the first test in a file lost
 *    its server.
 *
 * 2. **Config needs the port before the server exists.** `createRuntime()` reads
 *    `PUBLIC_BASE_URL` (used to build absolute upload URLs) at construction time,
 *    so the port must be known *before* the runtime is created. Binding the
 *    runtime first and patching the env afterwards is too late — upload URLs keep
 *    the placeholder `:0` and every assertion on them fails.
 *
 * The only way to satisfy both is to hold the reservation socket open while the
 * runtime is constructed, then release it immediately before the runtime binds.
 * `allowHalfOpen: false` plus an explicit destroy keeps the window at one tick.
 */
interface PortReservation {
  port: number;
  release: () => Promise<void>;
}

async function reservePort(): Promise<PortReservation> {
  const server = createNetServer();
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  const port = (server.address() as AddressInfo).port;
  let released = false;
  const release = async (): Promise<void> => {
    if (released) return;
    released = true;
    await new Promise<void>((resolve) => server.close(() => resolve()));
  };
  return { port, release };
}

export function uniqueEmail(prefix = 'user'): string {
  return `${prefix}.${Date.now()}.${Math.random().toString(36).slice(2, 8)}@dnk.test`;
}

export interface StartTestServerOptions {
  /**
   * Environment overrides applied after the hermetic pinning block below, so a
   * suite can exercise a non-default config (a CORS allow-list, for example)
   * without hand-rolling its own runtime.
   */
  env?: Record<string, string>;
}

export async function startTestServer(options: StartTestServerOptions = {}): Promise<TestServer> {
  const dataDir = mkdtempSync(path.join(tmpdir(), 'dnk-radio-test-'));

  process.env.NODE_ENV = 'test';
  process.env.DB_DRIVER = 'sqlite';
  process.env.SQLITE_PATH = path.join(dataDir, 'test.db');
  process.env.UPLOAD_DIR = path.join(dataDir, 'uploads');
  process.env.JWT_ACCESS_SECRET = 'test-access-secret-0123456789abcdef0123456789abcdef';
  process.env.JWT_REFRESH_SECRET = 'test-refresh-secret-0123456789abcdef0123456789abcdef';
  process.env.ACCESS_TTL_SEC = '900';
  process.env.REFRESH_TTL_DAYS = '30';
  process.env.GOOGLE_CLIENT_ID = '';
  process.env.ENABLE_DEV_LOGIN = 'true';
  process.env.RATE_LIMIT_RPM = '1000000';
  process.env.RATE_LIMIT_WRITE_RPM = '100000';
  process.env.RATE_LIMIT_AUTH_RPM = '1000000';
  process.env.RATE_LIMIT_LOGIN_RPM = '1000000';
  process.env.LOG_LEVEL = 'silent';
  process.env.ADMIN_THUYDUY_PASSWORD = 'Dnk@ThuyDuy2026';
  process.env.ADMIN_CHUBOSUA_PASSWORD = 'Dnk@ChuBoSua2026';
  process.env.TRUST_PROXY = 'false';
  process.env.CORS_ORIGIN = 'http://localhost:5173,http://127.0.0.1:5173,http://localhost:5599,http://127.0.0.1:5599';
  // ---- Pin every value a developer's `.env` could otherwise leak in ------------
  // `loadConfig()` calls `loadDotEnv()`, which fills only *undefined* keys. That
  // is correct for a server, but it means a developer who followed the README
  // ("copy .env.example to .env") runs the suite with their real .env values for
  // anything this list does not cover — and then six tests fail for a reason that
  // has nothing to do with the code. Pinning them here makes the suite hermetic:
  // it behaves identically with or without a .env on disk.
  process.env.OTP_DEV_MODE = 'true';
  process.env.MIN_APP_VERSION = '1.0.0';
  process.env.MAX_UPLOAD_MB = '25';
  process.env.ACCESS_TTL_SEC = '900';
  process.env.APP_VERSION_OVERRIDE = '';
  // Cloudflare/Metered TURN must be absent so `/rtc/ice` exercises the STUN-only
  // branch deterministically instead of calling a live provider.
  process.env.CLOUDFLARE_TURN_KEY_ID = '';
  process.env.CLOUDFLARE_TURN_API_TOKEN = '';
  process.env.CF_TURN_KEY_ID = '';
  process.env.CF_TURN_API_TOKEN = '';
  process.env.CLOUDFLARE_CALLS_APP_ID = '';
  process.env.CLOUDFLARE_CALLS_APP_SECRET = '';
  process.env.CF_CALLS_APP_ID = '';
  process.env.CF_CALLS_APP_SECRET = '';
  process.env.CLOUDFLARE_CALLS_API_BASE = '';
  process.env.METERED_DOMAIN = '';
  process.env.METERED_API_KEY = '';
  process.env.TURN_URLS = '';
  process.env.TURN_URL = '';
  process.env.TURN_USERNAME = '';
  process.env.TURN_CREDENTIAL = '';
  process.env.GIFT_LUCK_MODE ??= 'off';
  // Legacy test suites don't run phone-OTP before every createRoom/createPost;
  // v6 routes still enforce assertDecree147Verified unconditionally, and v7.2
  // Decree-147 compliance tests explicitly pass `DECREE147_ENFORCE: 'true'`.
  process.env.DECREE147_ENFORCE = 'false';
  process.env.ENABLE_DEMO_TOPUP = 'true';
  process.env.ENABLE_DEV_IAP = 'true';
  process.env.SMS_PROVIDER = 'none';
  process.env.MODERATION_PROVIDER = 'none';
  process.env.R2_PUBLIC_BASE_URL = '';
  process.env.EDGE_ORIGIN_SECRET = '';
  process.env.TURNSTILE_SECRET = '';
  process.env.SIGNUP_IP_DAILY_LIMIT = '1000';
  process.env.UPLOAD_QUOTA_REGULAR_MB = '30';
  process.env.UPLOAD_QUOTA_REGULAR_COUNT = '20';
  process.env.UPLOAD_QUOTA_VIP_MB = '80';
  process.env.UPLOAD_QUOTA_VIP_COUNT = '60';
  process.env.INTRUSION_QUARANTINE_THRESHOLD = '100';

  const { resetIntrusionGuardState } = await import('../src/services/intrusionGuard.ts');
  const { resetTurnstileReplayCache } = await import('../src/services/turnstile.ts');
  resetIntrusionGuardState();
  resetTurnstileReplayCache();

  // Per-suite overrides last, so a CORS-allow-list test wins over the `'*'` pin.
  for (const [key, value] of Object.entries(options.env ?? {})) process.env[key] = value;

  // Reserve a port and KEEP it while the runtime is constructed, so
  // `PUBLIC_BASE_URL` is correct in the config snapshot and no other process can
  // steal the port in between. The reservation is released immediately before the
  // real listener binds.
  const reservation = await reservePort();
  const port = reservation.port;
  const baseUrl = `http://127.0.0.1:${port}`;
  process.env.PUBLIC_BASE_URL = baseUrl;

  const { createRuntime } = await import('../src/app.ts');
  const runtime = await createRuntime();

  await reservation.release();
  await new Promise<void>((resolve) => runtime.server.listen(port, '127.0.0.1', resolve));

  const api = async <T = any>(
    method: string,
    apiPath: string,
    options: { token?: string | null; body?: unknown; headers?: Record<string, string>; rawBody?: BodyInit } = {},
  ): Promise<ApiResponse<T>> => {
    const url = apiPath.startsWith('http') ? apiPath : `${baseUrl}${apiPath}`;
    const headers: Record<string, string> = { ...(options.headers ?? {}) };
    let body: BodyInit | undefined = options.rawBody;
    if (options.body !== undefined) {
      headers['content-type'] = headers['content-type'] ?? 'application/json';
      body = JSON.stringify(options.body);
    }
    if (options.token) headers.authorization = `Bearer ${options.token}`;
    const response = await fetch(url, { method, headers, body, redirect: 'manual' });
    const text = await response.text();
    let parsed: unknown = null;
    try {
      parsed = text.length > 0 ? JSON.parse(text) : null;
    } catch {
      parsed = text;
    }
    return { status: response.status, body: parsed as T, headers: response.headers, text };
  };

  const fetchRaw = (urlPath: string, init?: RequestInit): Promise<Response> =>
    fetch(urlPath.startsWith('http') ? urlPath : `${baseUrl}${urlPath}`, init);

  const devLogin = async (email: string, extra: Record<string, unknown> = {}): Promise<Session> => {
    const response = await api<Session>('POST', '/api/v1/auth/dev-login', {
      body: {
        email,
        deviceId: extra.deviceId ?? `dev-${Math.random().toString(36).slice(2, 10)}`,
        platform: 'web',
        ...extra,
      },
    });
    assert.equal(response.status, 200, `dev-login failed: ${response.text}`);
    return response.body;
  };

  const adminLogin = async (username: string, password: string): Promise<Session> => {
    const response = await api<Session>('POST', '/api/v1/auth/admin/login', {
      body: { username, password, deviceId: `admin-${username}-${Math.random().toString(36).slice(2, 8)}` },
    });
    assert.equal(response.status, 200, `admin login failed for ${username}: ${response.text}`);
    return response.body;
  };

  const close = async (): Promise<void> => {
    try {
      await runtime.shutdown();
    } catch {
      // ignore
    }
    // Windows keeps a handle on the SQLite files for a moment after close, and
    // `rmSync` then throws EBUSY. Swallowing that silently leaked one temp
    // directory per test file per run (175 had accumulated), which eventually
    // starved the whole suite and made unrelated tests fail at random.
    //
    // Retry briefly, and on final failure leave the directory for the OS temp
    // cleaner rather than pretending it is gone.
    for (let attempt = 0; attempt < 5; attempt++) {
      try {
        rmSync(dataDir, { recursive: true, force: true });
        return;
      } catch {
        await new Promise((r) => setTimeout(r, 40 * (attempt + 1)));
      }
    }
  };

  return { baseUrl, runtime, close, api, fetchRaw, devLogin, adminLogin };
}

/** Assert a 2xx response and return the body. */
export function expectOk<T>(response: ApiResponse<T>, label = ''): T {
  assert.ok(
    response.status >= 200 && response.status < 300,
    `${label} expected 2xx, got ${response.status}: ${response.text}`,
  );
  return response.body;
}

/** Assert an error envelope with a specific status + code. */
export function expectError(response: ApiResponse, status: number, code: string, label = ''): void {
  assert.equal(response.status, status, `${label} expected status ${status}, got ${response.status}: ${response.text}`);
  const error = (response.body as { error?: { code?: string; message?: string } })?.error;
  assert.ok(error, `${label} expected error envelope, got: ${response.text}`);
  assert.equal(error?.code, code, `${label} expected code ${code}, got ${error?.code}: ${response.text}`);
}

/** Mark a user as Vietnam-phone verified in tests exercising Decree 147 gates. */
export async function verifyTestPhone(
  server: TestServer,
  token: string,
  phone = '0901234567',
  birthYear = 1998,
): Promise<void> {
  const req = expectOk<{ challengeId: string; devCode?: string }>(
    await server.api('POST', '/api/v1/v6/auth/phone-otp/request', {
      token,
      body: { phone, birthYear },
    }),
    'verifyTestPhone request',
  );
  assert.ok(req.devCode, 'expected devCode in test OTP mode');
  expectOk(
    await server.api('POST', '/api/v1/v6/auth/phone-otp/verify', {
      token,
      body: { challengeId: req.challengeId, code: req.devCode },
    }),
    'verifyTestPhone verify',
  );
}

/** Small deterministic PNG (also exercises the upload dimension parser). */
export function tinyPngBase64(): string {
  // 1x1 red PNG
  return 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
}
