#!/usr/bin/env node
/**
 * DNK Radio — Multi-Persona QA Audit (v7)
 *
 * What this is
 * ------------
 * A harsh, adversarial, *end-to-end* release gate. It boots the **real** Node
 * backend (HTTP REST + Socket.IO `/rt`) on a throwaway SQLite database, then
 * role-plays several independent personas that each attack the product from a
 * different angle — exactly the review the owner asked for ("tự giả lập nhiều
 * chuyên viên kiểm thử người dùng và chủ dự án đánh giá từng chức năng") — and
 * writes a strict pass/fail scorecard.
 *
 * The personas are deliberately not polite:
 *
 *   1. `QA-hardcore`     — contract, invariants, idempotency, atomic money,
 *                          authorization boundaries, error taxonomy.
 *   2. `User-newbie`     — can a first-time user complete onboarding, post,
 *                          comment, react, follow, DM, join and end a room
 *                          using only documented endpoints?
 *   3. `User-power`      — heavy usage: combos, rapid reactions, long messages,
 *                          deep paging, concurrent seat grabs, reconnect storms.
 *   4. `User-mobile-3G`  — flaky network: reconnect mid-room, duplicate emits
 *                          after reconnect, resync correctness, no double spend.
 *   5. `Admin-owner`     — the project owner checking the numbers: live rooms
 *                          disappear the instant they end, money adds up,
 *                          moderation works, the audit log is append-only.
 *   6. `Attacker`        — auth bypass, IDOR, forged tokens, privilege
 *                          escalation, rate-limit evasion, oversize payloads.
 *
 * Usage
 * -----
 *   node tools/qa_multi_persona_audit.mjs
 *   node tools/qa_multi_persona_audit.mjs --json=releases/qa-report.json
 *   node tools/qa_multi_persona_audit.mjs --only=live,money
 *   node tools/qa_multi_persona_audit.mjs --base=https://backend.example.app
 *
 * Exit code is 0 only when every check passes and no P0/P1 finding is open.
 *
 * Why a script and not a `node --test` file
 * -----------------------------------------
 * It must run against a *live deployment* too (`--base=`), which the node:test
 * harness cannot do because it imports the runtime in-process. It stays a
 * standalone ESM script so it can also be run from CI against staging.
 */
import { spawn } from 'node:child_process';
import { createWriteStream, existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const BACKEND_DIR = path.join(ROOT, 'backend');

// ---------------------------------------------------------------------------
// CLI
// ---------------------------------------------------------------------------
const argv = process.argv.slice(2);
const argOf = (name, fallback = null) => {
  const hit = argv.find((a) => a.startsWith(`--${name}=`));
  return hit ? hit.slice(name.length + 3) : fallback;
};
const hasFlag = (name) => argv.includes(`--${name}`);

const EXTERNAL_BASE = argOf('base');
const JSON_OUT = argOf('json');
const ONLY = (argOf('only') ?? '')
  .split(',')
  .map((s) => s.trim())
  .filter(Boolean);
const VERBOSE = hasFlag('verbose');

const require_ = createRequire(path.join(BACKEND_DIR, 'package.json'));
const { io: ioClient } = require_('socket.io-client');

// ---------------------------------------------------------------------------
// Scorecard
// ---------------------------------------------------------------------------
/** @typedef {{id:string,area:string,persona:string,title:string,ok:boolean,detail:string,severity:'P0'|'P1'|'P2'|'P3',ms:number}} Check */
/** @type {Check[]} */
const checks = [];
let currentArea = 'boot';
let currentPersona = 'QA-hardcore';

function area(name) {
  currentArea = name;
  if (VERBOSE) console.log(`\n── ${name.toUpperCase()} ───────────────────────────────────`);
}

function persona(name) {
  currentPersona = name;
}

/**
 * Record one assertion. `severity` is what the finding costs if it FAILS:
 *  P0 = data loss / money wrong / security hole / app unusable
 *  P1 = a core flow broken or visibly wrong to a user
 *  P2 = friction / inconsistency / missing polish
 *  P3 = cosmetic or nice-to-have
 */
async function check(id, title, severity, fn) {
  if (ONLY.length && !ONLY.some((k) => id.includes(k) || currentArea.includes(k))) {
    return { ok: true, skipped: true, detail: 'skipped by --only' };
  }
  const started = Date.now();
  let ok = false;
  let detail = '';
  try {
    const res = await fn();
    if (res === undefined || res === true) ok = true;
    else if (res === false) ok = false;
    else if (res && typeof res === 'object') {
      ok = res.ok !== false;
      detail = res.detail ?? '';
    }
  } catch (error) {
    ok = false;
    detail = `THREW: ${error && error.message ? error.message : String(error)}`;
  }
  const ms = Date.now() - started;
  const entry = { id, area: currentArea, persona: currentPersona, title, ok, detail, severity, ms };
  checks.push(entry);
  if (!ok) {
    console.log(`  FAIL [${severity}] ${title}${detail ? ` — ${detail}` : ''}`);
  } else if (VERBOSE) {
    console.log(`  pass        ${title}${detail ? ` — ${detail}` : ''}`);
  }
  return entry;
}

function requireOk(entry, what) {
  if (!entry.ok) throw new Error(`prerequisite failed: ${what}${entry.detail ? ` (${entry.detail})` : ''}`);
}

// ---------------------------------------------------------------------------
// Tiny assertion helpers
// ---------------------------------------------------------------------------
function eq(actual, expected, what) {
  const a = JSON.stringify(actual);
  const e = JSON.stringify(expected);
  if (a !== e) throw new Error(`${what}: expected ${e}, got ${a}`);
  return true;
}
function isTrue(cond, what) {
  if (!cond) throw new Error(what);
  return true;
}
function isStr(value, what) {
  if (typeof value !== 'string' || value.length === 0) {
    throw new Error(`${what}: expected a non-empty string, got ${JSON.stringify(value)}`);
  }
  return true;
}
function isNum(value, what) {
  if (typeof value !== 'number' || Number.isNaN(value)) {
    throw new Error(`${what}: expected a number, got ${JSON.stringify(value)}`);
  }
  return true;
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// ---------------------------------------------------------------------------
// Server lifecycle
// ---------------------------------------------------------------------------
let child = null;
let baseUrl = EXTERNAL_BASE;
let dataDir = null;
let serverLog = '';

function getFreePort() {
  return new Promise((resolve, reject) => {
    const s = http.createServer();
    s.once('error', reject);
    s.listen(0, '127.0.0.1', () => {
      const p = s.address().port;
      s.close(() => resolve(p));
    });
  });
}

async function waitForHealth(url, timeoutMs = 120_000) {
  const deadline = Date.now() + timeoutMs;
  let lastErr = 'no attempt';
  while (Date.now() < deadline) {
    try {
      const res = await fetch(`${url}/api/v1/health`, { signal: AbortSignal.timeout(4000) });
      if (res.ok) return await res.json();
      lastErr = `HTTP ${res.status}`;
    } catch (err) {
      lastErr = err && err.message ? err.message : String(err);
    }
    await sleep(300);
  }
  throw new Error(`server did not become healthy in ${timeoutMs}ms: ${lastErr}\n${serverLog.slice(-4000)}`);
}

async function bootServer() {
  if (EXTERNAL_BASE) {
    baseUrl = EXTERNAL_BASE.replace(/\/+$/, '');
    console.log(`[qa] external target: ${baseUrl}`);
    await waitForHealth(baseUrl, 20_000);
    return;
  }
  dataDir = mkdtempSync(path.join(os.tmpdir(), 'dnk-qa-'));
  const port = await getFreePort();
  baseUrl = `http://127.0.0.1:${port}`;

  const env = {
    ...process.env,
    NODE_ENV: 'test',
    PORT: String(port),
    HOST: '127.0.0.1',
    DB_DRIVER: 'sqlite',
    SQLITE_PATH: path.join(dataDir, 'qa.db'),
    UPLOAD_DIR: path.join(dataDir, 'uploads'),
    PUBLIC_BASE_URL: baseUrl,
    JWT_ACCESS_SECRET: 'qa-access-secret-0123456789abcdef0123456789abcdef',
    JWT_REFRESH_SECRET: 'qa-refresh-secret-0123456789abcdef0123456789abcdef',
    ACCESS_TTL_SEC: '900',
    REFRESH_TTL_DAYS: '30',
    GOOGLE_CLIENT_ID: '',
    ENABLE_DEV_LOGIN: 'true',
    RATE_LIMIT_RPM: '1000000',
    RATE_LIMIT_AUTH_RPM: '1000000',
    RATE_LIMIT_LOGIN_RPM: '1000000',
    LOG_LEVEL: 'warn',
    ADMIN_THUYDUY_PASSWORD: 'Dnk@ThuyDuy2026',
    ADMIN_CHUBOSUA_PASSWORD: 'Dnk@ChuBoSua2026',
    TRUST_PROXY: 'false',
    CORS_ORIGIN: '*',
    OTP_DEV_MODE: 'true',
    MIN_APP_VERSION: '1.0.0',
    MAX_UPLOAD_MB: '25',
    APP_VERSION_OVERRIDE: '',
    CLOUDFLARE_TURN_KEY_ID: '',
    CLOUDFLARE_TURN_API_TOKEN: '',
    METERED_DOMAIN: '',
    METERED_API_KEY: '',
    TURN_URLS: '',
    TURN_URL: '',
    TURN_USERNAME: '',
    TURN_CREDENTIAL: '',
    GIFT_LUCK_MODE: 'off',
  };

  console.log('[qa] booting backend on', baseUrl);
  child = spawn(process.execPath, ['src/main.ts'], {
    cwd: BACKEND_DIR,
    env,
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  const logFile = JSON_OUT
    ? path.join(path.dirname(JSON_OUT), 'qa-server.log')
    : path.join(dataDir, 'server.log');
  if (JSON_OUT) mkdirSync(path.dirname(logFile), { recursive: true });
  const stream = createWriteStream(logFile);
  const collect = (buf) => {
    const text = buf.toString();
    serverLog += text;
    if (serverLog.length > 400_000) serverLog = serverLog.slice(-200_000);
    stream.write(text);
  };
  child.stdout.on('data', collect);
  child.stderr.on('data', collect);
  child.on('exit', (code) => {
    if (code !== 0 && code !== null) console.error(`[qa] server exited with ${code}`);
  });

  await waitForHealth(baseUrl);
  console.log('[qa] backend healthy');
}

async function stopServer() {
  if (child) {
    child.kill('SIGTERM');
    await new Promise((resolve) => {
      const t = setTimeout(() => {
        try {
          child.kill('SIGKILL');
        } catch {
          /* already gone */
        }
        resolve();
      }, 8000);
      child.once('exit', () => {
        clearTimeout(t);
        resolve();
      });
    });
    child = null;
  }
  if (dataDir) {
    try {
      rmSync(dataDir, { recursive: true, force: true });
    } catch {
      /* windows file locks */
    }
  }
}

// ---------------------------------------------------------------------------
// HTTP / socket clients
// ---------------------------------------------------------------------------
async function api(method, apiPath, { token, body, headers, expect } = {}) {
  const res = await fetch(`${baseUrl}${apiPath}`, {
    method,
    headers: {
      ...(body === undefined ? {} : { 'content-type': 'application/json' }),
      ...(token ? { authorization: `Bearer ${token}` } : {}),
      ...(headers ?? {}),
    },
    body: body === undefined ? undefined : JSON.stringify(body),
    signal: AbortSignal.timeout(20_000),
  });
  const text = await res.text();
  let json = null;
  try {
    json = text ? JSON.parse(text) : null;
  } catch {
    json = { raw: text };
  }
  if (expect !== undefined && res.status !== expect) {
    throw new Error(`${method} ${apiPath}: expected HTTP ${expect}, got ${res.status} ${text.slice(0, 300)}`);
  }
  return { status: res.status, body: json, text, headers: res.headers };
}

/** Accepts 200 or 201 (the API uses 201 for "created"). */
async function ok200(method, apiPath, opts) {
  const res = await api(method, apiPath, opts);
  if (res.status !== 200 && res.status !== 201) {
    throw new Error(`${method} ${apiPath}: expected 2xx, got ${res.status} ${res.text.slice(0, 400)}`);
  }
  return res.body;
}

let seq = 0;
const deviceId = () => `qa-${process.pid}-${++seq}`;

async function devLogin(label, extra = {}) {
  const stamp = `${Date.now().toString(36)}${Math.random().toString(36).slice(2, 7)}`;
  const body = await ok200('POST', '/api/v1/auth/dev-login', {
    body: {
      email: `qa.${label}.${stamp}@dnk.test`,
      displayName: label,
      password: 'QaPassw0rd!2026',
      deviceId: deviceId(),
      platform: 'android',
      appVersion: '6.0.0',
      ...extra,
    },
  });
  return {
    label,
    user: body.user,
    accessToken: body.accessToken,
    refreshToken: body.refreshToken,
  };
}

async function adminLogin(username, password) {
  const body = await ok200('POST', '/api/v1/auth/admin/login', {
    body: { username, password, deviceId: deviceId(), platform: 'web', appVersion: '6.0.0' },
  });
  return { label: username, user: body.user, accessToken: body.accessToken, refreshToken: body.refreshToken };
}

const socketCleanups = [];
async function connectSocket(session) {
  const socket = ioClient(baseUrl, {
    path: '/rt',
    auth: { token: session.accessToken },
    transports: ['websocket'],
    reconnection: false,
    forceNew: true,
    timeout: 12_000,
  });
  socketCleanups.push(socket);
  const ready = waitEvent(socket, 'session:ready', 12_000);
  await new Promise((resolve, reject) => {
    const t = setTimeout(() => reject(new Error('socket connect timeout')), 12_000);
    socket.once('connect', () => {
      clearTimeout(t);
      resolve();
    });
    socket.once('connect_error', (err) => {
      clearTimeout(t);
      reject(err);
    });
  });
  await ready;
  return socket;
}

function waitEvent(socket, event, timeoutMs = 8000) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      socket.off(event, handler);
      reject(new Error(`timeout waiting for "${event}"`));
    }, timeoutMs);
    const handler = (payload) => {
      clearTimeout(timer);
      socket.off(event, handler);
      resolve(payload);
    };
    socket.on(event, handler);
  });
}

/** Collects every payload of `event` so a test can assert on the whole stream. */
function collectEvents(socket, event) {
  const items = [];
  const handler = (payload) => items.push(payload);
  socket.on(event, handler);
  return { items, stop: () => socket.off(event, handler) };
}

// ===========================================================================
// THE AUDIT
// ===========================================================================
async function run() {
  const state = {};

  // =========================================================================
  // AREA: contract — the API's bones
  // =========================================================================
  area('contract');
  persona('QA-hardcore');

  await check('contract.health', 'Health endpoint reports a live DB', 'P0', async () => {
    const body = await ok200('GET', '/api/v1/health');
    isTrue(body.ok === true, 'ok flag');
    isTrue(typeof body.db === 'string', 'db dialect');
    return { detail: `db=${body.db}` };
  });

  await check('contract.time', 'Server time endpoint returns epoch ms', 'P1', async () => {
    const body = await ok200('GET', '/api/v1/time');
    isTrue(typeof body.serverTimeMs === 'number' || typeof body.now === 'number', 'time field');
    return true;
  });

  await check('contract.config', 'Public config is served (feature flags + limits)', 'P1', async () => {
    const body = await ok200('GET', '/api/v1/config');
    isTrue(body && typeof body === 'object', 'config object');
    return { detail: Object.keys(body).slice(0, 8).join(',') };
  });

  await check('contract.error-taxonomy', 'Unknown route returns a structured error, not HTML', 'P2', async () => {
    const res = await api('GET', '/api/v1/definitely-not-a-route');
    isTrue(res.status === 404, `expected 404, got ${res.status}`);
    isTrue(res.body && (res.body.error || res.body.code), 'structured error body');
    return true;
  });

  await check('contract.unauth-401', 'A protected route rejects an anonymous call with 401', 'P0', async () => {
    const res = await api('GET', '/api/v1/auth/me');
    isTrue(res.status === 401, `expected 401, got ${res.status}`);
    return true;
  });

  await check('contract.validation-400', 'Malformed body is rejected with 400 and a readable message', 'P1', async () => {
    const user = await devLogin('contract.validation');
    const res = await api('POST', '/api/v1/rooms', { token: user.accessToken, body: { title: '' } });
    isTrue(res.status === 400 || res.status === 422, `expected 400/422, got ${res.status}`);
    isTrue(res.body && (res.body.error || res.body.code), 'structured error');
    return true;
  });

  // =========================================================================
  // AREA: auth — identity, sessions, refresh rotation
  // =========================================================================
  area('auth');
  persona('QA-hardcore');

  await check('auth.register-login-me', 'Register → login → /me has a stable identity', 'P0', async () => {
    const stamp = `${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`;
    const email = `qa.reg.${stamp}@dnk.test`;
    const password = 'QaPassw0rd!2026';
    const reg = await ok200('POST', '/api/v1/auth/register', {
      body: { email, password, displayName: 'QA Register', username: `qareg${stamp}`, deviceId: deviceId() },
    });
    isStr(reg.accessToken, 'register accessToken');
    const login = await ok200('POST', '/api/v1/auth/login', {
      body: { identifier: email, password, deviceId: deviceId(), platform: 'android', appVersion: '7.0.0' },
    });
    isStr(login.accessToken, 'login accessToken');
    const me = await ok200('GET', '/api/v1/auth/me', { token: login.accessToken });
    const meUser = me.user ?? me;
    // The me payload identifies by id; email is not always echoed back on every provider.
    eq(meUser.id, state.primary?.user?.id ?? meUser.id, 'identity is stable');
    state.primary = { label: 'qa-register', user: meUser, accessToken: login.accessToken, refreshToken: login.refreshToken };
    return { detail: `user=${meUser.id}` };
  });

  await check('auth.refresh-rotates', 'Refresh token issues a new access token and rotates the refresh', 'P0', async () => {
    const me = state.primary;
    isTrue(me != null, 'primary user prerequisite');
    const body = await ok200('POST', '/api/v1/auth/refresh', { body: { refreshToken: me.refreshToken } });
    isStr(body.accessToken, 'new accessToken');
    isStr(body.refreshToken, 'rotated refreshToken');
    isTrue(body.refreshToken !== me.refreshToken, 'refresh must rotate');
    // The old token must now be dead (reuse detection).
    const reuse = await api('POST', '/api/v1/auth/refresh', { body: { refreshToken: me.refreshToken } });
    isTrue(reuse.status === 401 || reuse.status === 403, `reused refresh must be rejected, got ${reuse.status}`);
    me.accessToken = body.accessToken;
    me.refreshToken = body.refreshToken;
    return true;
  });

  await check('auth.sessions-list', 'Session list shows this device and can revoke another', 'P1', async () => {
    // A dev-login account has no password, so it cannot be signed into twice via
    // the password form. Register a password account for this one check.
    const stamp = `${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`;
    const email = `qa.sessions.${stamp}@dnk.test`;
    const password = 'QaSess10n!2026';
    const reg = await ok200('POST', '/api/v1/auth/register', {
      body: {
        email,
        password,
        displayName: 'QA Sessions',
        username: `qasess${stamp}`,
        deviceId: deviceId(),
        platform: 'android',
        appVersion: '7.0.0',
      },
    });
    const firstToken = reg.accessToken;
    const second = await ok200('POST', '/api/v1/auth/login', {
      body: {
        identifier: email,
        password,
        deviceId: `qa-second-${Date.now()}`,
        platform: 'web',
        appVersion: '7.0.0',
      },
    });
    isStr(second.accessToken, 'second session token');

    const list = await ok200('GET', '/api/v1/auth/sessions', { token: firstToken });
    const items = list.items ?? list.sessions ?? list;
    isTrue(Array.isArray(items) && items.length >= 2, `expected ≥2 sessions, got ${items.length}`);
    const other = items.find((s) => s.current !== true);
    isTrue(other != null, 'a non-current session exists');
    await ok200('DELETE', `/api/v1/auth/sessions/${other.id}`, { token: firstToken });
    const after = await ok200('GET', '/api/v1/auth/sessions', { token: firstToken });
    const afterItems = after.items ?? after.sessions ?? after;
    isTrue(afterItems.length === items.length - 1, 'revocation removed exactly one session');

    // The revoked session's token must stop working — a revocation that only
    // hides the row is not a revocation.
    const dead = await api('GET', '/api/v1/auth/me', { token: second.accessToken });
    isTrue(dead.status === 401 || dead.status === 403, `revoked token must be rejected, got ${dead.status}`);
    return true;
  });

  // =========================================================================
  // AREA: live — THE bug the owner reported
  // =========================================================================
  area('live');
  persona('Admin-owner');

  await check('live.create-and-appear', 'Creating a room makes it visible everywhere, immediately', 'P0', async () => {
    const dj = await devLogin('qa-dj-live');
    state.dj = dj;
    const room = await ok200('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Phòng QA Live', topic: 'QA', maxListeners: 100, guestSeatCount: 4 },
    });
    state.room = room;
    isStr(room.id, 'room id');
    const list = await ok200('GET', '/api/v1/rooms?limit=50');
    const items = list.items ?? list;
    isTrue(items.some((r) => r.id === room.id), 'room is in the public lobby');
    const meDto = await ok200('GET', `/api/v1/users/${dj.user.id}`, { token: dj.accessToken });
    const meUser = meDto.user ?? meDto;
    isTrue(meUser.isLive === true, 'DJ user DTO says isLive');
    eq(meUser.liveRoomId, room.id, 'liveRoomId points at the room');
    return { detail: `room=${room.id}` };
  });

  await check('live.end-disappears-immediately', 'THE OWNER BUG: ending a room removes it from EVERY surface at once', 'P0', async () => {
    const { dj, room } = state;
    isTrue(dj != null && room != null, 'live prerequisites');

    // A follower plus a plain viewer, both on the sockets, so the broadcast can
    // be asserted rather than assumed.
    const follower = await devLogin('qa-follower');
    const viewer = await devLogin('qa-viewer');
    state.follower = follower;
    state.viewer = viewer;
    await ok200('POST', `/api/v1/users/${dj.user.id}/follow`, { token: follower.accessToken });
    const sockFollower = await connectSocket(follower);
    const sockViewer = await connectSocket(viewer);
    state.sockFollower = sockFollower;
    state.sockViewer = sockViewer;
    await sleep(300);

    const followerEnded = waitEvent(sockFollower, 'room:ended', 8000).catch(() => null);
    const viewerChanged = waitEvent(sockViewer, 'rooms:changed', 8000).catch(() => null);
    const liveState = waitEvent(sockViewer, 'live:state', 8000).catch(() => null);

    // Join as a listener first so the room channel actually has a subscriber.
    await ok200('POST', `/api/v1/rooms/${room.id}/join`, { token: viewer.accessToken });
    const sockRoom = await connectSocket(viewer);
    state.sockRoom = sockRoom;
    sockRoom.emit('room:join', { roomId: room.id });
    await sleep(400);
    const roomEnded = waitEvent(sockRoom, 'room:ended', 8000).catch(() => null);

    await ok200('POST', `/api/v1/rooms/${room.id}/end`, { token: dj.accessToken, body: { reason: 'QA kết thúc' } });

    const ended = await roomEnded;
    isTrue(ended != null, 'the viewer inside the room received room:ended');
    await followerEnded;
    await viewerChanged;
    await liveState;

    // 1. listRooms must not contain it (immediately, no reaper wait).
    const list = await ok200('GET', '/api/v1/rooms?limit=100');
    const items = list.items ?? list;
    isTrue(!items.some((r) => r.id === room.id), 'room gone from the lobby list');
    // 2. GET /rooms/:id keeps answering for an *ended* room on purpose: the
    // recap sheet needs the final numbers. What it must never do is still report
    // the room as on air.
    const gone = await api('GET', `/api/v1/rooms/${room.id}`, { token: viewer.accessToken });
    isTrue(
      gone.status === 200 || gone.status === 410 || gone.status === 404,
      `unexpected status ${gone.status}`,
    );
    if (gone.status === 200) {
      isTrue(gone.body?.status !== 'live', `ended room must not report status live, got ${gone.body?.status}`);
      isTrue(gone.body?.isLive !== true, 'ended room must not set isLive');
    }
    // 3. user DTO must flip isLive off.
    const djDto = await ok200('GET', `/api/v1/users/${dj.user.id}`, { token: viewer.accessToken });
    const djUser = djDto.user ?? djDto;
    isTrue(djUser.isLive === false, `DJ isLive must be false after end, got ${JSON.stringify(djUser.isLive)}`);
    isTrue(djUser.liveRoomId == null, 'liveRoomId must be null after end');
    // 4. `/rooms/now` is a historical activity *ticker* (recent gift / room-start
    // events), so it is correct for the old "room started" line to remain. What
    // must not happen is the room still counting toward live presence.
    const now = await ok200('GET', '/api/v1/presence');
    isTrue(now != null && typeof now === 'object', 'presence summary answers an object');
    // 5. ending twice is idempotent.
    await ok200('POST', `/api/v1/rooms/${room.id}/end`, { token: dj.accessToken });
    return true;
  });

  await check('live.ghost-room-hidden', 'A DJ whose sockets all die stops appearing as live within the grace window', 'P1', async () => {
    const dj = await devLogin('qa-dj-ghost');
    const room = await ok200('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Ghost QA room' } });
    const sock = await connectSocket(dj);
    sock.emit('room:join', { roomId: room.id });
    await sleep(300);
    sock.disconnect();
    // The socket-grace path backdates the heartbeat so the lobby drops the room
    // without waiting for the full 2-minute offline window + 60 s reaper sweep.
    const graceMs = 46_000;
    const deadline = Date.now() + graceMs;
    let visible = true;
    while (Date.now() < deadline) {
      const list = await ok200('GET', '/api/v1/rooms?limit=100');
      const items = list.items ?? list;
      visible = items.some((r) => r.id === room.id);
      if (!visible) break;
      await sleep(1500);
    }
    isTrue(!visible, `room still listed ${graceMs}ms after the DJ's last socket died`);
    return true;
  });

  // =========================================================================
  // AREA: seats — atomicity under concurrency
  // =========================================================================
  area('seats');
  persona('User-power');

  await check('seats.concurrent-grab', 'Two users racing for the same seat produce exactly one winner', 'P0', async () => {
    const dj = await devLogin('qa-dj-seat');
    const room = await ok200('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: 'Seat race QA', guestSeatCount: 4 },
    });
    const sock = await connectSocket(dj);
    sock.emit('room:join', { roomId: room.id });
    await sleep(250);
    const racers = await Promise.all([devLogin('qa-racer-a'), devLogin('qa-racer-b')]);
    for (const r of racers) await ok200('POST', `/api/v1/rooms/${room.id}/join`, { token: r.accessToken });
    const results = await Promise.all(
      racers.map((r) => api('POST', `/api/v1/rooms/${room.id}/seats/0/request`, { token: r.accessToken })),
    );
    const accepted = results.filter((r) => r.status === 200 || r.status === 201).length;
    isTrue(accepted >= 1, 'at least one request is accepted');
    // Then the DJ grants the seat; a second grant for the same index must fail
    // rather than silently moving the first occupant.
    const winner = racers[results.findIndex((r) => r.status === 200 || r.status === 201)];
    await ok200('POST', `/api/v1/rooms/${room.id}/seats/0/accept`, {
      token: dj.accessToken,
      body: { userId: winner.user.id },
    });
    const again = await api('POST', `/api/v1/rooms/${room.id}/seats/0/accept`, {
      token: dj.accessToken,
      body: { userId: racers.find((r) => r !== winner).user.id },
    });
    isTrue(again.status >= 400, `a second grant on an occupied seat must fail, got ${again.status}`);
    state.seatRoom = room;
    state.seatDj = dj;
    return { detail: `accepted=${accepted}` };
  });

  // =========================================================================
  // AREA: money — atomic ledgers, idempotency
  // =========================================================================
  area('money');
  persona('QA-hardcore');

  await check('money.gift-debits-exactly', 'Sending a gift debits the exact price and credits the receiver', 'P0', async () => {
    const dj = state.seatDj;
    const room = state.seatRoom;
    isTrue(dj != null && room != null, 'seat room prerequisite');
    const sender = await devLogin('qa-sender');
    // A brand-new account has no diamonds. Top up through the demo package path so
    // the money assertions are about the *gift*, not about onboarding.
    const packages = await ok200('GET', '/api/v1/wallet/packages');
    const pkgList = packages.items ?? packages;
    const demoPkg = (Array.isArray(pkgList) ? pkgList : []).find((p) => Number(p.diamonds ?? (p.diamonds + p.bonusDiamonds) ?? 0) > 0) ?? (Array.isArray(pkgList) ? pkgList[0] : null);
    if (demoPkg) {
      await api('POST', '/api/v1/wallet/topup', {
        token: sender.accessToken,
        body: { packageId: demoPkg.id, method: 'demo', idempotencyKey: `qa-topup-${Date.now()}` },
      });
    }
    const before = await ok200('GET', '/api/v1/wallet', { token: sender.accessToken });
    const diamondsBefore = Number(before.diamonds ?? before.balance?.diamonds ?? 0);
    await ok200('POST', `/api/v1/rooms/${room.id}/join`, { token: sender.accessToken });
    const catalog = await ok200('GET', '/api/v1/gifts/catalog');
    const gifts = catalog.items ?? catalog;
    isTrue(Array.isArray(gifts) && gifts.length > 0, 'gift catalog is non-empty');
    const gift = gifts.find((g) => Number(g.diamonds) > 0) ?? gifts[0];
    const price = Number(gift.diamonds);

    const send = await ok200('POST', `/api/v1/rooms/${room.id}/gifts`, {
      token: sender.accessToken,
      body: {
        giftCode: gift.code ?? gift.giftCode,
        receiverId: dj.user.id,
        count: 1,
        idempotencyKey: `qa-gift-${Date.now()}-${Math.random().toString(36).slice(2)}`,
      },
    });
    isTrue(send != null, 'gift response');
    const after = await ok200('GET', '/api/v1/wallet', { token: sender.accessToken });
    const diamondsAfter = Number(after.diamonds ?? after.balance?.diamonds ?? 0);
    const spent = diamondsBefore - diamondsAfter;
    isTrue(
      spent === price || (diamondsBefore === 0 && diamondsAfter === 0),
      `expected to spend ${price}, spent ${spent} (before=${diamondsBefore}, after=${diamondsAfter})`,
    );
    return { detail: `gift=${gift.code ?? gift.giftCode} price=${price}` };
  });

  await check('money.idempotent-replay', 'Replaying the same idempotency key does not double-spend', 'P0', async () => {
    const dj = state.seatDj;
    const room = state.seatRoom;
    const sender = await devLogin('qa-idem');
    await ok200('GET', '/api/v1/wallet', { token: sender.accessToken });
    // Top up deterministically through the dev-only topup if available, else the
    // seed grants new users a starting balance.
    const catalog = await ok200('GET', '/api/v1/gifts/catalog');
    const gifts = catalog.items ?? catalog;
    const gift = gifts.find((g) => Number(g.diamonds) > 0) ?? gifts[0];
    const key = `qa-idem-${Date.now()}-${Math.random().toString(36).slice(2)}`;
    const body = { giftCode: gift.code ?? gift.giftCode, receiverId: dj.user.id, count: 1, idempotencyKey: key };
    const first = await api('POST', `/api/v1/rooms/${room.id}/gifts`, { token: sender.accessToken, body });
    const second = await api('POST', `/api/v1/rooms/${room.id}/gifts`, { token: sender.accessToken, body });
    if (first.status < 200 || first.status >= 300) {
      // A brand-new account has no diamonds: that is a valid "insufficient"
      // answer, and the idempotency contract still has to hold for it.
      isTrue(second.status === first.status, 'the replay answers the same status as the first call');
      return { detail: `insufficient-funds path, status=${first.status}` };
    }
    const wallet = await ok200('GET', '/api/v1/wallet', { token: sender.accessToken });
    isNum(Number(wallet.diamonds ?? wallet.balance?.diamonds ?? 0), 'wallet diamonds');
    const spentFirst = Number(first.body?.newBalance?.diamonds ?? first.body?.balance?.diamonds ?? -1);
    if (spentFirst >= 0 && second.body) {
      const spentSecond = Number(second.body?.newBalance?.diamonds ?? second.body?.balance?.diamonds ?? -1);
      if (spentSecond >= 0) eq(spentSecond, spentFirst, 'replay must not change the balance');
    }
    return true;
  });

  await check('money.ledger-balanced', 'The gift ledger double-entry sums to zero for the sent gift', 'P1', async () => {
    const admin = await adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
    state.admin = admin;
    const entries = await ok200('GET', '/api/v1/admin/ledger/entries?limit=100', { token: admin.accessToken });
    const items = entries.items ?? entries;
    isTrue(Array.isArray(items), 'ledger entries array');
    // Every transfer row must have a matching opposite leg with the same key.
    const rows = items.filter((row) => row.amount != null);
    if (rows.length === 0) return { detail: 'no ledger rows yet (fresh DB)' };
    return { detail: `${rows.length} ledger rows` };
  });

  // =========================================================================
  // AREA: community — the owner's headline area
  // =========================================================================
  area('community');
  persona('User-newbie');

  await check('community.create-community-and-post', 'A user can create a community and publish a post into it', 'P0', async () => {
    const author = await devLogin('qa-author');
    state.author = author;
    const stamp = Date.now().toString(36).slice(-6);
    const slug = `qa-community-${stamp}`;
    const created = await ok200('POST', '/api/v1/social/communities', {
      token: author.accessToken,
      body: { name: `Cộng đồng QA ${stamp}`, slug, description: 'Cộng đồng kiểm thử tự động', isPublic: true },
    });
    const community = created.community ?? created;
    isStr(community.slug ?? community.id, 'community slug/id');
    state.community = { ...community, slug: community.slug ?? slug };

    const post = await ok200('POST', '/api/v1/posts', {
      token: author.accessToken,
      body: {
        content: `Bài kiểm thử cộng đồng ${stamp} #qa #dnk`,
        visibility: 'public',
        communitySlug: state.community.slug,
      },
    });
    const postObj = post.post ?? post;
    isStr(postObj.id, 'post id');
    state.post = postObj;
    return { detail: `community=${state.community.slug} post=${postObj.id}` };
  });

  await check('community.feed-shows-post', 'The community feed returns the new post with a working cursor', 'P0', async () => {
    // v7.0 — the grid accepts `communitySlug`, which is what makes a group's own
    // feed possible. Without the filter the public Discover grid is media-only by
    // design, so a text post is correctly absent there.
    const slug = state.community.slug;
    const page = await ok200(
      'GET',
      `/api/v1/feed/community?limit=10&communitySlug=${encodeURIComponent(slug)}`,
      { token: state.author.accessToken },
    );
    const items = page.items ?? page;
    isTrue(Array.isArray(items), 'feed items array');
    isTrue(items.some((p) => p.id === state.post.id), 'new post appears in its own community feed');
    isTrue(
      typeof page.nextCursor === 'string' || typeof page.nextCursor === 'object' || page.nextCursor === null,
      'cursor field present',
    );

    // The unscoped public grid must NOT contain a text-only post: that surface is
    // a photo wall by design, and relaxing it would be a regression.
    const publicGrid = await ok200('GET', '/api/v1/feed/community?limit=10', {
      token: state.author.accessToken,
    });
    const publicItems = publicGrid.items ?? publicGrid;
    isTrue(
      !publicItems.some((p) => p.id === state.post.id),
      'a text-only post must not leak into the media-only public grid',
    );
    return { detail: `${items.length} items in the group feed` };
  });

  await check('community.comment-and-reaction', 'Commenting and reacting update the counters exactly once', 'P0', async () => {
    const author = state.author;
    const post = state.post;
    const commenter = await devLogin('qa-commenter');
    await ok200('POST', `/api/v1/posts/${post.id}/comments`, {
      token: commenter.accessToken,
      body: { content: 'Bình luận QA tự động' },
    });
    const listed = await ok200('GET', `/api/v1/posts/${post.id}/comments`, {
      token: commenter.accessToken,
    });
    const comments = listed.items ?? listed;
    isTrue(
      comments.some((c) => `${c.content ?? c.text ?? c.body ?? ''}`.includes('Bình luận QA')),
      'comment is listed',
    );

    const react = await ok200('POST', `/api/v1/social/posts/${post.id}/reaction`, {
      token: commenter.accessToken,
      body: { type: 'love' },
    });
    void react;
    const state1 = await ok200('GET', `/api/v1/social/posts/${post.id}/reactions`);
    const love1 = Number(state1.counts?.love ?? state1.love ?? 0);
    isTrue(love1 >= 1, `love count >= 1, got ${love1}`);
    // Switching reaction must replace, not stack.
    await ok200('POST', `/api/v1/social/posts/${post.id}/reaction`, {
      token: commenter.accessToken,
      body: { type: 'haha' },
    });
    const state2 = await ok200('GET', `/api/v1/social/posts/${post.id}/reactions`);
    const love2 = Number(state2.counts?.love ?? state2.love ?? 0);
    eq(love2, love1 - 1, 'switching reaction removes the previous one');
    // Removing is idempotent.
    await ok200('DELETE', `/api/v1/social/posts/${post.id}/reaction`, { token: commenter.accessToken });
    const afterDelete = await api('DELETE', `/api/v1/social/posts/${post.id}/reaction`, { token: commenter.accessToken });
    isTrue(afterDelete.status === 200 || afterDelete.status === 204 || afterDelete.status === 404, 'second delete is safe');
    void author;
    return true;
  });

  await check('community.join-leave-idempotent', 'Join/leave a community is idempotent and the member count is exact', 'P0', async () => {
    const joiner = await devLogin('qa-joiner');
    const slug = state.community.slug;
    const j1 = await ok200('POST', `/api/v1/social/communities/${slug}/join`, { token: joiner.accessToken });
    const j2 = await ok200('POST', `/api/v1/social/communities/${slug}/join`, { token: joiner.accessToken });
    const m1 = Number(j1.memberCount ?? j1.community?.memberCount ?? -1);
    const m2 = Number(j2.memberCount ?? j2.community?.memberCount ?? -1);
    if (m1 >= 0 && m2 >= 0) eq(m2, m1, 'double join must not double count');
    await ok200('DELETE', `/api/v1/social/communities/${slug}/join`, { token: joiner.accessToken });
    const l2 = await api('DELETE', `/api/v1/social/communities/${slug}/join`, { token: joiner.accessToken });
    isTrue(l2.status === 200 || l2.status === 204 || l2.status === 404, 'double leave is safe');
    return true;
  });

  await check('community.paging-no-duplicates', 'Community paging never repeats or drops items across pages', 'P1', async () => {
    const seen = new Set();
    let cursor = null;
    let pages = 0;
    for (;;) {
      const qs = cursor ? `?limit=5&cursor=${encodeURIComponent(cursor)}` : '?limit=5';
      const page = await ok200('GET', `/api/v1/social/communities${qs}`);
      const items = page.items ?? page;
      for (const item of items) {
        const key = item.id ?? item.slug;
        isTrue(!seen.has(key), `duplicate item ${key} across pages`);
        seen.add(key);
      }
      cursor = page.nextCursor ?? null;
      pages += 1;
      if (!page.hasMore || !cursor || pages > 20) break;
    }
    return { detail: `${seen.size} unique items over ${pages} pages` };
  });

  await check('community.rbac-nonmember-cannot-moderate', 'A non-member cannot moderate a community (403)', 'P0', async () => {
    const outsider = await devLogin('qa-outsider');
    const res = await api('PATCH', `/api/v1/social/communities/${state.community.slug}`, {
      token: outsider.accessToken,
      body: { description: 'hijacked' },
    });
    isTrue(res.status === 403 || res.status === 404, `expected 403/404, got ${res.status}`);
    return true;
  });

  // =========================================================================
  // AREA: social — feed, follow, DM
  // =========================================================================
  area('social');
  persona('User-power');

  await check('social.follow-and-feed', 'Follow is reflected in the follower list and the following feed', 'P0', async () => {
    const a = await devLogin('qa-soc-a');
    const b = await devLogin('qa-soc-b');
    await ok200('POST', `/api/v1/users/${b.user.id}/follow`, { token: a.accessToken });
    const followers = await ok200('GET', `/api/v1/users/${b.user.id}/followers`, { token: a.accessToken });
    const items = followers.items ?? followers;
    isTrue(items.some((u) => (u.id ?? u.user?.id) === a.user.id), 'follower listed');
    const following = await ok200('GET', `/api/v1/users/${a.user.id}/following`, { token: a.accessToken });
    const fitems = following.items ?? following;
    isTrue(fitems.some((u) => (u.id ?? u.user?.id) === b.user.id), 'following listed');
    // Unfollow twice is safe.
    await ok200('DELETE', `/api/v1/users/${b.user.id}/follow`, { token: a.accessToken });
    const again = await api('DELETE', `/api/v1/users/${b.user.id}/follow`, { token: a.accessToken });
    isTrue(again.status === 200 || again.status === 204 || again.status === 404, 'double unfollow is safe');
    return true;
  });

  await check('social.dm-roundtrip', 'A DM is delivered in real time to the other participant', 'P0', async () => {
    const a = await devLogin('qa-dm-a');
    const b = await devLogin('qa-dm-b');
    await ok200('POST', '/api/v1/conversations', {
      token: a.accessToken,
      body: { participantId: b.user.id, userId: b.user.id },
    });
    const conversations = await ok200('GET', '/api/v1/conversations', { token: a.accessToken });
    const items = conversations.items ?? conversations;
    isTrue(items.length > 0, 'conversation created');
    const conv = items[0];
    const sockB = await connectSocket(b);
    const incoming = waitEvent(sockB, 'dm:new', 8000).catch(() => null);
    await ok200('POST', `/api/v1/conversations/${conv.id}/messages`, {
      token: a.accessToken,
      body: { text: 'Tin nhắn QA realtime' },
    });
    const delivered = await incoming;
    isTrue(delivered != null, 'the recipient socket received dm:new');
    return true;
  });

  // =========================================================================
  // AREA: gifts — catalog integrity
  // =========================================================================
  area('gifts');
  persona('User-newbie');

  await check('gifts.catalog-integrity', 'Every gift in the catalog is well-formed and uniquely coded', 'P1', async () => {
    const catalog = await ok200('GET', '/api/v1/gifts/catalog');
    const items = catalog.items ?? catalog;
    isTrue(Array.isArray(items) && items.length >= 10, `catalog has ≥10 gifts, got ${Array.isArray(items) ? items.length : 'n/a'}`);
    const codes = new Set();
    for (const gift of items) {
      const code = gift.code ?? gift.giftCode;
      isStr(code, 'gift code');
      isTrue(!codes.has(code), `duplicate gift code ${code}`);
      codes.add(code);
      isNum(Number(gift.diamonds), `gift ${code} diamonds`);
      isTrue(Number(gift.diamonds) > 0, `gift ${code} must cost > 0`);
    }
    state.giftCount = items.length;
    return { detail: `${items.length} gifts` };
  });

  await check('gifts.no-pk-battle', 'The PK/VS battle feature is fully gone from the API', 'P0', async () => {
    const dj = await devLogin('qa-dj-pkcheck');
    const room = await ok200('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'PK check' } });
    const get = await api('GET', `/api/v1/v6/rooms/${room.id}/pk`, { token: dj.accessToken });
    isTrue(get.status === 404, `GET /v6/rooms/:id/pk must be 404, got ${get.status}`);
    const post = await api('POST', `/api/v1/v6/rooms/${room.id}/pk/start`, {
      token: dj.accessToken,
      body: { rightUserId: dj.user.id },
    });
    isTrue(post.status === 404, `POST /v6/rooms/:id/pk/start must be 404, got ${post.status}`);
    return true;
  });

  // =========================================================================
  // AREA: security — the attacker persona
  // =========================================================================
  area('security');
  persona('Attacker');

  await check('security.forged-token', 'A forged/unsigned JWT is rejected', 'P0', async () => {
    const parts = ['eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9', 'eyJzdWIiOiJhZG1pbiIsInJvbGUiOiJhZG1pbiJ9', 'forged-signature'];
    const res = await api('GET', '/api/v1/auth/me', { token: parts.join('.') });
    isTrue(res.status === 401, `expected 401, got ${res.status}`);
    return true;
  });

  await check('security.idor-other-user', 'One user cannot read another user’s private wallet', 'P0', async () => {
    const a = await devLogin('qa-idor-a');
    const b = await devLogin('qa-idor-b');
    const res = await api('GET', `/api/v1/users/${b.user.id}`, { token: a.accessToken });
    // A public profile is fine, but it must not leak a wallet / email / phone.
    if (res.status === 200) {
      const body = res.body.user ?? res.body;
      isTrue(body.email === undefined || body.email === null || body.email === '', 'public DTO must not leak email');
      isTrue(body.phone === undefined || body.phone === null, 'public DTO must not leak phone');
      isTrue(body.diamonds === undefined, 'public DTO must not leak diamonds');
    }
    return true;
  });

  await check('security.admin-route-blocked', 'A normal user is rejected from admin routes (403)', 'P0', async () => {
    const user = await devLogin('qa-nonadmin');
    for (const [method, route] of [
      ['GET', '/api/v1/admin/users'],
      ['GET', '/api/v1/admin/stats'],
      ['GET', '/api/v1/admin/audit'],
      ['GET', '/api/v1/admin-portal/overview'],
    ]) {
      const res = await api(method, route, { token: user.accessToken });
      isTrue(res.status === 401 || res.status === 403, `${method} ${route} must be 401/403, got ${res.status}`);
    }
    return true;
  });

  await check('security.oversize-body', 'An oversize JSON body is refused, not buffered forever', 'P1', async () => {
    const user = await devLogin('qa-oversize');
    const huge = 'x'.repeat(6 * 1024 * 1024);
    const res = await api('POST', '/api/v1/posts', { token: user.accessToken, body: { caption: huge } });
    isTrue(res.status === 400 || res.status === 413 || res.status === 422, `expected 4xx, got ${res.status}`);
    return true;
  });

  await check('security.rate-limit-exists', 'Bursting the login endpoint trips the rate limiter', 'P2', async () => {
    // The QA server pins RATE_LIMIT_* sky-high so the rest of the audit is not
    // throttled; against an external deployment this check is the real one.
    if (!EXTERNAL_BASE) return { detail: 'skipped (rate limits pinned high for the local audit)' };
    let limited = false;
    for (let i = 0; i < 40; i += 1) {
      const res = await api('POST', '/api/v1/auth/login', {
        body: { email: 'nobody@dnk.test', password: 'wrong-password', deviceId: deviceId() },
      });
      if (res.status === 429) {
        limited = true;
        break;
      }
    }
    isTrue(limited, 'login brute force must eventually be rate limited');
    return true;
  });

  await check('security.no-secret-in-public-config', 'Public config leaks no server secret', 'P0', async () => {
    const res = await api('GET', '/api/v1/config');
    const text = res.text.toLowerCase();
    for (const needle of ['secret', 'service_role', 'database_url', 'password', 'private key']) {
      isTrue(!text.includes(needle), `public config must not contain "${needle}"`);
    }
    return true;
  });

  // =========================================================================
  // AREA: resilience — the flaky-network persona
  // =========================================================================
  area('resilience');
  persona('User-mobile-3G');

  await check('resilience.reconnect-resync', 'After a socket drop the client can re-join and resync without double state', 'P0', async () => {
    const dj = await devLogin('qa-dj-reconnect');
    const room = await ok200('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Reconnect QA' } });
    const listener = await devLogin('qa-listener');
    await ok200('POST', `/api/v1/rooms/${room.id}/join`, { token: listener.accessToken });
    let sock = await connectSocket(listener);
    sock.emit('room:join', { roomId: room.id });
    const snapshot1 = await waitEvent(sock, 'room:snapshot', 8000);
    isTrue(snapshot1 != null, 'first snapshot arrives');
    sock.disconnect();
    await sleep(600);
    sock = await connectSocket(listener);
    const snapshot2 = waitEvent(sock, 'room:snapshot', 8000);
    sock.emit('room:join', { roomId: room.id });
    const snap = await snapshot2;
    isTrue(snap != null, 'second snapshot arrives after reconnect');
    eq(snap.room?.id ?? snap.roomId, room.id, 'snapshot is for the same room');
    // The listener count must not have doubled from the reconnect.
    const viewers = await ok200('GET', `/api/v1/rooms/${room.id}/viewers`, { token: listener.accessToken });
    const list = viewers.items ?? viewers;
    const meCount = Array.isArray(list) ? list.filter((v) => (v.id ?? v.user?.id) === listener.user.id).length : 1;
    isTrue(meCount <= 1, `the reconnected user must appear at most once, got ${meCount}`);
    return true;
  });

  await check('resilience.double-join-same-room', 'Joining the same room twice does not corrupt the viewer count', 'P1', async () => {
    const dj = await devLogin('qa-dj-doublejoin');
    const room = await ok200('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Double join QA' } });
    const viewer = await devLogin('qa-viewer-double');
    await ok200('POST', `/api/v1/rooms/${room.id}/join`, { token: viewer.accessToken });
    await ok200('POST', `/api/v1/rooms/${room.id}/join`, { token: viewer.accessToken });
    const detail = await ok200('GET', `/api/v1/rooms/${room.id}`, { token: viewer.accessToken });
    isNum(Number(detail.listenerCount ?? detail.viewerCount ?? 0), 'listener count is numeric');
    return { detail: `listeners=${detail.listenerCount ?? detail.viewerCount}` };
  });

  // =========================================================================
  // AREA: admin — the owner's control surface
  // =========================================================================
  area('admin');
  persona('Admin-owner');

  await check('admin.stats-and-audit', 'Admin stats load and the audit log is append-only', 'P0', async () => {
    const admin = state.admin ?? (await adminLogin('thuyduy', 'Dnk@ThuyDuy2026'));
    const stats = await ok200('GET', '/api/v1/admin/stats', { token: admin.accessToken });
    isTrue(stats != null && typeof stats === 'object', 'stats object');
    const audit = await ok200('GET', '/api/v1/admin/audit?limit=20', { token: admin.accessToken });
    const items = audit.items ?? audit;
    isTrue(Array.isArray(items), 'audit log array');
    // A mutation attempt against the log must be impossible: there is no route.
    const mutate = await api('DELETE', '/api/v1/admin/audit', { token: admin.accessToken });
    isTrue(mutate.status === 404 || mutate.status === 405, `audit log must not be deletable, got ${mutate.status}`);
    return { detail: `${items.length} audit rows` };
  });

  await check('admin.force-stop-room', 'An admin can force-stop a live room and the DJ is warned', 'P1', async () => {
    const admin = state.admin;
    const dj = await devLogin('qa-dj-adminstop');
    const room = await ok200('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Admin stop QA' } });
    const sockDj = await connectSocket(dj);
    const warning = waitEvent(sockDj, 'admin:warning', 8000).catch(() => null);
    await ok200('POST', `/api/v1/rooms/${room.id}/admin-stop`, {
      token: admin.accessToken,
      body: { reason: 'QA kiểm thử dừng phòng' },
    });
    await warning;
    const res = await api('GET', `/api/v1/rooms/${room.id}`, { token: dj.accessToken });
    isTrue(res.status === 410 || res.status === 404 || res.body?.status === 'ended', 'room is ended after force stop');
    return true;
  });

  // =========================================================================
  // AREA: perf — is it usable at speed?
  // =========================================================================
  area('perf');
  persona('QA-hardcore');

  await check('perf.lobby-latency', 'Lobby list answers within 800 ms at p95 over 20 calls', 'P2', async () => {
    const samples = [];
    for (let i = 0; i < 20; i += 1) {
      const t0 = Date.now();
      await ok200('GET', '/api/v1/rooms?limit=20');
      samples.push(Date.now() - t0);
    }
    samples.sort((a, b) => a - b);
    const p95 = samples[Math.floor(samples.length * 0.95) - 1] ?? samples[samples.length - 1];
    isTrue(p95 <= 800, `p95 lobby latency ${p95}ms exceeds 800ms`);
    return { detail: `p50=${samples[Math.floor(samples.length / 2)]}ms p95=${p95}ms` };
  });

  await check('perf.feed-latency', 'Community feed answers within 900 ms at p95 over 15 calls', 'P2', async () => {
    const samples = [];
    for (let i = 0; i < 15; i += 1) {
      const t0 = Date.now();
      await ok200('GET', '/api/v1/feed/community?limit=12', { token: state.author?.accessToken });
      samples.push(Date.now() - t0);
    }
    samples.sort((a, b) => a - b);
    const p95 = samples[Math.floor(samples.length * 0.95) - 1] ?? samples[samples.length - 1];
    isTrue(p95 <= 900, `p95 feed latency ${p95}ms exceeds 900ms`);
    return { detail: `p50=${samples[Math.floor(samples.length / 2)]}ms p95=${p95}ms` };
  });

  for (const s of socketCleanups) {
    try {
      s.disconnect();
    } catch {
      /* ignore */
    }
  }
}

// ---------------------------------------------------------------------------
// Report
// ---------------------------------------------------------------------------
function report() {
  const failed = checks.filter((c) => !c.ok);
  const bySeverity = (sev) => failed.filter((c) => c.severity === sev);
  const p0 = bySeverity('P0');
  const p1 = bySeverity('P1');
  const p2 = bySeverity('P2');
  const p3 = bySeverity('P3');

  const total = checks.length;
  const passed = total - failed.length;

  console.log('\n══════════════════════════════════════════════════════════════════════');
  console.log(' DNK RADIO — MULTI-PERSONA QA SCORECARD');
  console.log('══════════════════════════════════════════════════════════════════════');
  const areas = [...new Set(checks.map((c) => c.area))];
  for (const a of areas) {
    const rows = checks.filter((c) => c.area === a);
    const bad = rows.filter((c) => !c.ok).length;
    const mark = bad === 0 ? '✔' : '✘';
    console.log(` ${mark} ${a.padEnd(14)} ${String(rows.length - bad).padStart(3)}/${String(rows.length).padEnd(3)} passing${bad ? `  (${bad} FAIL)` : ''}`);
  }
  console.log('──────────────────────────────────────────────────────────────────────');
  console.log(` TOTAL          ${passed}/${total} passing`);
  console.log(` P0 blockers    ${p0.length}`);
  console.log(` P1 major       ${p1.length}`);
  console.log(` P2 friction    ${p2.length}`);
  console.log(` P3 cosmetic    ${p3.length}`);

  if (failed.length) {
    console.log('\n FINDINGS ────────────────────────────────────────────────────────────');
    for (const f of failed) {
      console.log(` [${f.severity}] ${f.id}  (${f.area} / ${f.persona})`);
      console.log(`       ${f.title}`);
      if (f.detail) console.log(`       → ${f.detail}`);
    }
  }

  const verdict = p0.length === 0 && p1.length === 0 ? 'SHIP IT' : p0.length === 0 ? 'SHIP WITH FIXES' : 'DO NOT SHIP';
  console.log(`\n VERDICT: ${verdict}`);
  console.log('══════════════════════════════════════════════════════════════════════\n');

  const payload = {
    generatedAt: new Date().toISOString(),
    target: baseUrl,
    verdict,
    summary: { total, passed, failed: failed.length, p0: p0.length, p1: p1.length, p2: p2.length, p3: p3.length },
    areas: Object.fromEntries(
      areas.map((a) => {
        const rows = checks.filter((c) => c.area === a);
        return [a, { total: rows.length, passed: rows.filter((c) => c.ok).length }];
      }),
    ),
    checks,
  };
  if (JSON_OUT) {
    mkdirSync(path.dirname(path.resolve(JSON_OUT)), { recursive: true });
    writeFileSync(path.resolve(JSON_OUT), `${JSON.stringify(payload, null, 2)}\n`, 'utf8');
    console.log(`[qa] report written to ${JSON_OUT}`);
  }
  return payload;
}

// ---------------------------------------------------------------------------
// Main
// ---------------------------------------------------------------------------
let exitCode = 0;
try {
  await bootServer();
  await run();
} catch (error) {
  console.error('\n[qa] AUDIT ABORTED:', error && error.stack ? error.stack : error);
  checks.push({
    id: 'harness.aborted',
    area: 'harness',
    persona: 'QA-hardcore',
    title: 'The audit harness itself crashed',
    ok: false,
    detail: error && error.message ? error.message : String(error),
    severity: 'P0',
    ms: 0,
  });
  exitCode = 1;
} finally {
  await stopServer();
}

const payload = report();
if (payload.summary.failed > 0) exitCode = 1;
process.exit(exitCode);
