#!/usr/bin/env node
/**
 * Throwaway probe: boot the real backend and print the exact JSON shape of the
 * five endpoints the QA audit is arguing with, so the harness is fixed from
 * observation rather than from guesses.
 */
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const BACKEND = path.join(ROOT, 'backend');

const dataDir = mkdtempSync(path.join(os.tmpdir(), 'dnk-probe-'));
const port = await new Promise((resolve) => {
  const s = http.createServer();
  s.listen(0, '127.0.0.1', () => {
    const p = s.address().port;
    s.close(() => resolve(p));
  });
});
const base = `http://127.0.0.1:${port}`;

const child = spawn(process.execPath, ['src/main.ts'], {
  cwd: BACKEND,
  env: {
    ...process.env,
    NODE_ENV: 'test',
    PORT: String(port),
    HOST: '127.0.0.1',
    DB_DRIVER: 'sqlite',
    SQLITE_PATH: path.join(dataDir, 'p.db'),
    UPLOAD_DIR: path.join(dataDir, 'u'),
    PUBLIC_BASE_URL: base,
    JWT_ACCESS_SECRET: 'probe-access-0123456789abcdef0123456789abcdef',
    JWT_REFRESH_SECRET: 'probe-refresh-0123456789abcdef0123456789abcdef',
    GOOGLE_CLIENT_ID: '',
    ENABLE_DEV_LOGIN: 'true',
    RATE_LIMIT_RPM: '1000000',
    RATE_LIMIT_AUTH_RPM: '1000000',
    RATE_LIMIT_LOGIN_RPM: '1000000',
    LOG_LEVEL: 'error',
    ADMIN_THUYDUY_PASSWORD: 'Dnk@ThuyDuy2026',
    CORS_ORIGIN: '*',
    OTP_DEV_MODE: 'true',
    GIFT_LUCK_MODE: 'off',
  },
  stdio: ['ignore', 'ignore', 'pipe'],
});
child.stderr.on('data', () => {});

for (let i = 0; i < 200; i += 1) {
  try {
    const r = await fetch(`${base}/api/v1/health`, { signal: AbortSignal.timeout(2000) });
    if (r.ok) break;
  } catch {
    /* not up yet */
  }
  await new Promise((r) => setTimeout(r, 250));
}

async function api(method, p, { token, body } = {}) {
  const res = await fetch(`${base}${p}`, {
    method,
    headers: {
      ...(body ? { 'content-type': 'application/json' } : {}),
      ...(token ? { authorization: `Bearer ${token}` } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let json;
  try {
    json = JSON.parse(text);
  } catch {
    json = { raw: text };
  }
  return { status: res.status, body: json };
}

const stamp = Date.now().toString(36);
async function login(name) {
  const r = await api('POST', '/api/v1/auth/dev-login', {
    body: { email: `probe.${name}.${stamp}@dnk.test`, displayName: name, deviceId: `probe-${name}-${stamp}` },
  });
  if (r.status !== 200) throw new Error(`login ${name} ${r.status} ${JSON.stringify(r)}`);
  return r.body;
}

const a = await login('alpha');
const b = await login('beta');
console.log('DEV LOGIN KEYS:', Object.keys(a));

// --- follow + followers shape ----------------------------------------------
console.log('\n=== FOLLOW ===' , (await api('POST', `/api/v1/users/${b.user.id}/follow`, { token: a.accessToken })).status);
const followers = await api('GET', `/api/v1/users/${b.user.id}/followers`, { token: a.accessToken });
console.log('FOLLOWERS status', followers.status, 'shape', JSON.stringify(followers.body).slice(0, 400));

// --- community + post + grid ----------------------------------------------
const slug = `probe-${stamp}`;
const com = await api('POST', '/api/v1/social/communities', {
  token: a.accessToken,
  body: { name: `Probe group ${stamp}`, slug, isPublic: true },
});
console.log('\nCOMMUNITY status', com.status, 'id', com.body?.id, 'slug', com.body?.slug);

const post = await api('POST', '/api/v1/posts', {
  token: a.accessToken,
  body: { content: `Probe post ${stamp}`, visibility: 'public', communitySlug: slug },
});
console.log('POST status', post.status, 'keys', post.body ? Object.keys(post.body) : null, JSON.stringify(post.body).slice(0, 300));

const grid = await api('GET', `/api/v1/feed/community?limit=10&communitySlug=${slug}`, { token: a.accessToken });
console.log('GRID(scoped) status', grid.status, 'keys', grid.body ? Object.keys(grid.body) : null);
console.log('GRID items', Array.isArray(grid.body?.items) ? grid.body.items.length : grid.body?.items);
if (Array.isArray(grid.body?.items)) {
  console.log('GRID ids', grid.body.items.map((p) => p.id));
}
const gridAll = await api('GET', '/api/v1/feed/community?limit=10', { token: a.accessToken });
console.log('GRID(unscoped) status', gridAll.status, 'items', gridAll.body?.items?.length);

// --- comments shape --------------------------------------------------------
const comment = await api('POST', `/api/v1/posts/${post.body?.id}/comments`, {
  token: b.accessToken,
  body: { content: 'Probe comment' },
});
console.log('\nCOMMENT status', comment.status, JSON.stringify(comment.body).slice(0, 300));
const listed = await api('GET', `/api/v1/posts/${post.body?.id}/comments`, { token: b.accessToken });
console.log('COMMENTS status', listed.status, 'keys', listed.body ? Object.keys(listed.body) : null);
console.log('COMMENTS body', JSON.stringify(listed.body).slice(0, 600));

// --- sessions --------------------------------------------------------------
const sec = await api('POST', '/api/v1/auth/login', {
  body: {
    identifier: a.user.email,
    password: 'ProbePassw0rd!2026',
    deviceId: `probe-second-${stamp}`,
    platform: 'web',
    appVersion: '7.0.0',
  },
});
console.log('\n2ND LOGIN status', sec.status, JSON.stringify(sec.body).slice(0, 200));
const sessions = await api('GET', '/api/v1/auth/sessions', { token: a.accessToken });
console.log('SESSIONS status', sessions.status, JSON.stringify(sessions.body).slice(0, 500));

// --- ended room detail -----------------------------------------------------
const room = await api('POST', '/api/v1/rooms', { token: a.accessToken, body: { title: 'Probe room' } });
console.log('\nROOM status', room.status, 'id', room.body?.id);
await api('POST', `/api/v1/rooms/${room.body.id}/end`, { token: a.accessToken });
const detail = await api('GET', `/api/v1/rooms/${room.body.id}`, { token: a.accessToken });
console.log('ENDED DETAIL status', detail.status, 'status field', detail.body?.status, 'isLive', detail.body?.isLive);
console.log('ENDED DETAIL body', JSON.stringify(detail.body).slice(0, 400));

child.kill('SIGKILL');
try {
  rmSync(dataDir, { recursive: true, force: true });
} catch {
  /* windows locks */
}
process.exit(0);
