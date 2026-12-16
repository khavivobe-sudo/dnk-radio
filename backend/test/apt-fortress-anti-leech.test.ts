/**
 * Round 8 — Operation Fortress APT & Anti-Free-Riding End-to-End Test Suite
 *
 * Verifies ALL 9 backend APT defenses:
 *   1. Anti-Hotlink CORP (`403 HOTLINK_BLOCKED`) on `/uploads/*` & `/gift-assets/*` + native mobile allow
 *   2. Constant-time HMAC-SHA256 expiring signed media URLs (`200` valid, `403` tampered/expired)
 *   3. Persistent per-user 24h Upload Quota (`429 UPLOAD_QUOTA_EXCEEDED` + `Retry-After`) + VIP/Admin tiers
 *   4. Per-IP 24h Signup Cap (`429 SIGNUP_QUOTA_EXCEEDED` + `Retry-After`)
 *   5. Cloudflare Turnstile canonical `siteverify` (fail-closed `403`, hostname check, single-use replay block, `/auth/security-config`)
 *   6. Cloudflare Edge Origin Lock (`X-DNK-Edge-Origin-Proof`, `403 ORIGIN_DIRECT_ACCESS_DENIED` vs `200`, health probes open)
 *   7. Deep JSON nesting (> 16 -> `400 JSON_DEPTH_EXCEEDED`), Prototype Pollution (`400 PROTOTYPE_POLLUTION_BLOCKED`), HPP (`400 HPP_BLOCKED`)
 *   8. Atomic per-DJ 1-concurrent-room cap under parallel race
 *   9. Progressive APT IP Quarantine (`403 IP_QUARANTINED`) + Zero-Trust Admin Portal Fortress telemetry & unquarantine
 */
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { createServer as createHttpServer } from 'node:http';
import type { AddressInfo } from 'node:net';
import { after, before, test } from 'node:test';
import { createApp } from '../src/app.ts';
import { signMediaPath } from '../src/lib/mediaSignature.ts';
import { rewriteLegacyMediaUrlsDeep, rewriteLegacyMediaUrlString } from '../src/lib/legacyOriginRewrite.ts';
import { setTurnstileFetchForTest, verifyTurnstileToken } from '../src/services/turnstile.ts';
import { createAntiHotlinkGuard } from '../src/middleware/antiHotlink.ts';
import { createAdminOriginGuard } from '../src/middleware/requestFirewall.ts';
import { checkIpQuarantine, recordSecurityStrike, resetIntrusionGuardState } from '../src/services/intrusionGuard.ts';
import { expectOk, startTestServer, uniqueEmail, type TestServer } from './helpers.ts';

const TINY_PNG_B64 =
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

const ADMIN_PW = 'TestAdmin!Fortress99';
const TOTP_SECRET = 'JBSWY3DPEHPK3PXP';

function base32Decode(str: string): Buffer {
  const alpha = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  const clean = str.toUpperCase().replace(/[^A-Z2-7]/g, '');
  let bits = 0;
  let value = 0;
  const out: number[] = [];
  for (const ch of clean) {
    const idx = alpha.indexOf(ch);
    if (idx < 0) continue;
    value = (value << 5) | idx;
    bits += 5;
    if (bits >= 8) {
      out.push((value >>> (bits - 8)) & 0xff);
      bits -= 8;
    }
  }
  return Buffer.from(out);
}

function generateTotp(secret: string): string {
  const counter = Math.floor(Date.now() / 1000 / 30);
  const buf = Buffer.alloc(8);
  buf.writeUInt32BE(Math.floor(counter / 0x100000000), 0);
  buf.writeUInt32BE(counter >>> 0, 4);
  const digest = createHmac('sha1', base32Decode(secret)).update(buf).digest();
  const offset = digest[digest.length - 1]! & 0x0f;
  const code =
    (((digest[offset]! & 0x7f) << 24) |
      ((digest[offset + 1]! & 0xff) << 16) |
      ((digest[offset + 2]! & 0xff) << 8) |
      (digest[offset + 3]! & 0xff)) %
    1_000_000;
  return String(code).padStart(6, '0');
}

function buildDeepJson(depth: number): Record<string, unknown> {
  let obj: Record<string, unknown> = { leaf: 'ok' };
  for (let i = 0; i < depth; i += 1) {
    obj = { nested: obj };
  }
  return obj;
}

let server: TestServer;

before(async () => {
  server = await startTestServer({
    env: {
      ADMIN_THUYDUY_PASSWORD: ADMIN_PW,
      ADMIN_PORTAL_TOTP_SECRET: TOTP_SECRET,
      JWT_ADMIN_PORTAL_SECRET: 'fortress-admin-portal-jwt-secret-0123456789abcdef',
      UPLOAD_QUOTA_REGULAR_COUNT: '2',
      UPLOAD_QUOTA_VIP_COUNT: '5',
      INTRUSION_QUARANTINE_THRESHOLD: '8',
    },
  });
});

after(async () => {
  setTurnstileFetchForTest(null);
  await server.close();
});

test('1. Anti-Hotlink blocks cross-site embeds on /uploads/* (403 HOTLINK_BLOCKED) & allows trusted + native mobile', async () => {
  const user = await server.devLogin(uniqueEmail('hotlink.u'), { displayName: 'Hotlink User' });
  const uploaded = expectOk(
    await server.api<{ url: string }>('POST', '/api/v1/media', {
      token: user.accessToken,
      body: { dataBase64: TINY_PNG_B64, mimeType: 'image/png', filename: 'ok.png', purpose: 'avatar' },
    }),
    'upload tiny png',
  );
  const uploadPath = new URL(uploaded.url).pathname;

  // Cross-site Referer -> 403 HOTLINK_BLOCKED
  const evilRef = await server.fetchRaw(uploadPath, {
    headers: { Referer: 'https://evil-leecher.example/embed.html', 'Sec-Fetch-Site': 'cross-site' },
  });
  assert.equal(evilRef.status, 403);
  assert.equal(evilRef.headers.get('cross-origin-resource-policy'), 'same-site');
  const evilJson = (await evilRef.json()) as { error: { code: string } };
  assert.equal(evilJson.error.code, 'HOTLINK_BLOCKED');

  // Trusted DNK origin Referer -> 200 OK
  const trustedRef = await server.fetchRaw(uploadPath, {
    headers: { Referer: 'https://app.dunukha.store/', 'Sec-Fetch-Site': 'same-origin' },
  });
  assert.equal(trustedRef.status, 200);
  assert.equal(trustedRef.headers.get('cross-origin-resource-policy'), 'same-site');

  // Native mobile app (no Referer / no Origin / no Sec-Fetch-Site) -> 200 OK
  const nativeMobile = await server.fetchRaw(uploadPath, {
    headers: { 'User-Agent': 'Dart/3.7 (dart:io)' },
  });
  assert.equal(nativeMobile.status, 200);

  resetIntrusionGuardState();
});

test('2. HMAC-SHA256 Signed Media URLs allow valid signatures and reject tampered or expired ones (403)', async () => {
  const user = await server.devLogin(uniqueEmail('sigmedia.u'), { displayName: 'Signed Media User' });
  const uploaded = expectOk(
    await server.api<{ url: string }>('POST', '/api/v1/media', {
      token: user.accessToken,
      body: { dataBase64: TINY_PNG_B64, mimeType: 'image/png', filename: 'signed.png', purpose: 'post' },
    }),
    'upload for signed test',
  );
  const uploadPath = new URL(uploaded.url).pathname;
  const secret = server.runtime.config.mediaSigningSecret;

  const valid = signMediaPath(uploadPath, secret, { ttlSec: 300 });
  const okRes = await server.fetchRaw(valid.url);
  assert.equal(okRes.status, 200);

  // Tampered signature -> 403 INVALID_MEDIA_SIGNATURE
  const tamperedRes = await server.fetchRaw(`${uploadPath}?exp=${valid.exp}&sig=tampered_signature_0000`);
  assert.equal(tamperedRes.status, 403);
  assert.equal(((await tamperedRes.json()) as { error: { code: string } }).error.code, 'INVALID_MEDIA_SIGNATURE');

  // Expired signature -> 403 INVALID_MEDIA_SIGNATURE
  const expired = signMediaPath(uploadPath, secret, { ttlSec: 60, nowSec: Math.floor(Date.now() / 1000) - 3600 });
  const expiredRes = await server.fetchRaw(expired.url);
  assert.equal(expiredRes.status, 403);
  assert.equal(((await expiredRes.json()) as { error: { code: string } }).error.code, 'INVALID_MEDIA_SIGNATURE');
});

test('3. Persistent 24h Per-User Upload Quota blocks excess uploads (429 UPLOAD_QUOTA_EXCEEDED + Retry-After) & honors VIP/Admin tiers', async () => {
  const reg = await server.devLogin(uniqueEmail('quota.reg'), { displayName: 'Quota Regular' });
  // Configured UPLOAD_QUOTA_REGULAR_COUNT=2 -> first 2 succeed, 3rd returns 429
  for (let i = 0; i < 2; i += 1) {
    const res = await server.api('POST', '/api/v1/media', {
      token: reg.accessToken,
      body: { dataBase64: TINY_PNG_B64, mimeType: 'image/png', filename: `ok-${i}.png`, purpose: 'post' },
    });
    assert.equal(res.status, 200, `upload ${i + 1} should pass`);
  }
  const over = await server.api<{ error: { code: string } }>('POST', '/api/v1/media', {
    token: reg.accessToken,
    body: { dataBase64: TINY_PNG_B64, mimeType: 'image/png', filename: 'over.png', purpose: 'post' },
  });
  assert.equal(over.status, 429);
  assert.equal(over.body.error.code, 'UPLOAD_QUOTA_EXCEEDED');
  assert.ok(Number(over.headers.get('retry-after') || 0) >= 60, '429 must return Retry-After header');

  // VIP 3+ user receives higher VIP quota (5 uploads configured in this test server)
  const vip = await server.devLogin(uniqueEmail('quota.vip'), { displayName: 'Quota VIP' });
  await server.runtime.db.run('UPDATE users SET vip_tier = 4 WHERE id = ?', [vip.user.id]);
  for (let i = 0; i < 3; i += 1) {
    const res = await server.api('POST', '/api/v1/media', {
      token: vip.accessToken,
      body: { dataBase64: TINY_PNG_B64, mimeType: 'image/png', filename: `vip-${i}.png`, purpose: 'post' },
    });
    assert.equal(res.status, 200, `VIP upload ${i + 1} should pass regular limit`);
  }
});

test('4. Per-IP 24h Signup Cap enforces max 3 registrations/IP/24h (429 SIGNUP_QUOTA_EXCEEDED)', async () => {
  const capServer = await startTestServer({
    env: { SIGNUP_IP_DAILY_LIMIT: '3' },
  });
  try {
    for (let i = 0; i < 3; i += 1) {
      const r = await capServer.api('POST', '/api/v1/auth/register', {
        body: {
          email: uniqueEmail(`signup.ok.${i}`),
          password: 'StrongPassword!2026',
          displayName: `Signup ${i}`,
          deviceId: `dev-signup-${i}`,
        },
      });
      assert.equal(r.status, 200, `signup ${i + 1}/3 should succeed`);
    }
    const fourth = await capServer.api<{ error: { code: string } }>('POST', '/api/v1/auth/register', {
      body: {
        email: uniqueEmail('signup.blocked'),
        password: 'StrongPassword!2026',
        displayName: 'Signup Blocked',
        deviceId: 'dev-signup-blocked',
      },
    });
    assert.equal(fourth.status, 429);
    assert.equal(fourth.body.error.code, 'SIGNUP_QUOTA_EXCEEDED');
    assert.ok(Number(fourth.headers.get('retry-after') || 0) >= 60);
  } finally {
    await capServer.close();
  }
});

test('5. Cloudflare Turnstile canonical siteverify: fail-closed, hostname validation, single-use replay rejection & public security-config', async () => {
  const tsServer = await startTestServer({
    env: {
      TURNSTILE_SECRET: 'test-turnstile-secret-do-not-expose',
      TURNSTILE_SITE_KEY: '0x4AAAAAAGnaO2AjqL0GizQG',
      INTRUSION_QUARANTINE_THRESHOLD: '50',
    },
  });
  try {
    // Public security-config exposes ONLY enabled flag + public sitekey (NEVER the secret!)
    const cfgRes = await tsServer.api<{ turnstileEnabled: boolean; turnstileSiteKey: string }>(
      'GET',
      '/api/v1/auth/security-config',
    );
    assert.equal(cfgRes.status, 200);
    assert.equal(cfgRes.body.turnstileEnabled, true);
    assert.equal(cfgRes.body.turnstileSiteKey, '0x4AAAAAAGnaO2AjqL0GizQG');
    assert.ok(!JSON.stringify(cfgRes.body).includes('test-turnstile-secret'));

    // Missing token -> 403 TURNSTILE_REQUIRED
    const missing = await tsServer.api<{ error: { code: string } }>('POST', '/api/v1/auth/register', {
      body: { email: uniqueEmail('ts.miss'), password: 'StrongPassword!2026', deviceId: 'dev-ts-1' },
    });
    assert.equal(missing.status, 403);
    assert.equal(missing.body.error.code, 'TURNSTILE_REQUIRED');

    // Mock Turnstile failure -> 403 TURNSTILE_FAILED
    setTurnstileFetchForTest(async () => new Response(JSON.stringify({ success: false, 'error-codes': ['invalid-input-response'] }), { status: 200 }));
    const failed = await tsServer.api<{ error: { code: string } }>('POST', '/api/v1/auth/register', {
      body: { email: uniqueEmail('ts.fail'), password: 'StrongPassword!2026', deviceId: 'dev-ts-2', cfTurnstileToken: 'bad-tok-1' },
    });
    assert.equal(failed.status, 403);
    assert.equal(failed.body.error.code, 'TURNSTILE_FAILED');

    // Mock untrusted hostname -> 403 TURNSTILE_HOSTNAME_MISMATCH
    setTurnstileFetchForTest(async () =>
      new Response(JSON.stringify({ success: true, hostname: 'evil-phishing.example', action: 'register' }), { status: 200 }),
    );
    const badHost = await tsServer.api<{ error: { code: string } }>('POST', '/api/v1/auth/register', {
      body: { email: uniqueEmail('ts.host'), password: 'StrongPassword!2026', deviceId: 'dev-ts-3', cfTurnstileToken: 'host-tok-1' },
    });
    assert.equal(badHost.status, 403);
    assert.equal(badHost.body.error.code, 'TURNSTILE_HOSTNAME_MISMATCH');

    // Mock valid Turnstile response -> 200 OK
    setTurnstileFetchForTest(async () =>
      new Response(JSON.stringify({ success: true, hostname: 'app.dunukha.store', action: 'register' }), { status: 200 }),
    );
    const okReg = await tsServer.api('POST', '/api/v1/auth/register', {
      body: { email: uniqueEmail('ts.ok'), password: 'StrongPassword!2026', deviceId: 'dev-ts-4', cfTurnstileToken: 'single-use-tok-99' },
    });
    assert.equal(okReg.status, 200);

    // Replaying exact same single-use token -> 403 TURNSTILE_REPLAY
    const replay = await tsServer.api<{ error: { code: string } }>('POST', '/api/v1/auth/register', {
      body: { email: uniqueEmail('ts.replay'), password: 'StrongPassword!2026', deviceId: 'dev-ts-5', cfTurnstileToken: 'single-use-tok-99' },
    });
    assert.equal(replay.status, 403);
    assert.equal(replay.body.error.code, 'TURNSTILE_REPLAY');

    // Missing or mismatched Turnstile action MUST fail closed (403 TURNSTILE_ACTION_MISMATCH)
    setTurnstileFetchForTest(async () =>
      new Response(JSON.stringify({ success: true, hostname: 'app.dunukha.store', action: '' }), { status: 200 }),
    );
    const missingAction = await tsServer.api<{ error: { code: string } }>('POST', '/api/v1/auth/register', {
      body: { email: uniqueEmail('ts.noact'), password: 'StrongPassword!2026', deviceId: 'dev-ts-6', cfTurnstileToken: 'empty-action-tok-1' },
    });
    assert.equal(missingAction.status, 403);
    assert.equal(missingAction.body.error.code, 'TURNSTILE_ACTION_MISMATCH');

    setTurnstileFetchForTest(async () =>
      new Response(JSON.stringify({ success: true, hostname: 'app.dunukha.store', action: 'login' }), { status: 200 }),
    );
    const wrongAction = await tsServer.api<{ error: { code: string } }>('POST', '/api/v1/auth/register', {
      body: { email: uniqueEmail('ts.wrongact'), password: 'StrongPassword!2026', deviceId: 'dev-ts-7', cfTurnstileToken: 'wrong-action-tok-1' },
    });
    assert.equal(wrongAction.status, 403);
    assert.equal(wrongAction.body.error.code, 'TURNSTILE_ACTION_MISMATCH');

    // Legacy /auth/admin/login also enforces Turnstile when armed
    const adminNoTs = await tsServer.api<{ error: { code: string } }>('POST', '/api/v1/auth/admin/login', {
      body: { username: 'thuyduy', password: 'wrong', deviceId: 'dev-ts-admin' },
    });
    assert.equal(adminNoTs.status, 403);
    assert.equal(adminNoTs.body.error.code, 'TURNSTILE_REQUIRED');

    // CSP on API/Web responses MUST allow Cloudflare Turnstile widget strictly from challenges.cloudflare.com
    const csp = cfgRes.headers.get('content-security-policy') || '';
    assert.match(csp, /script-src[^;]*https:\/\/challenges\.cloudflare\.com/);
    assert.match(csp, /connect-src[^;]*https:\/\/challenges\.cloudflare\.com/);
    assert.match(csp, /frame-src[^;]*https:\/\/challenges\.cloudflare\.com/);

    // Production Turnstile config MUST reject localhost / 127.0.0.1 hostnames
    const prodLikeCfg = { ...tsServer.runtime.config, isProd: true };
    const prevFetch = globalThis.fetch;
    globalThis.fetch = async () =>
      new Response(JSON.stringify({ success: true, hostname: 'localhost', action: 'login' }), { status: 200 });
    try {
      await assert.rejects(
        () => verifyTurnstileToken(prodLikeCfg, { token: 'prod-localhost-tok', ip: '203.0.113.9', expectedAction: 'login' }),
        (err: { code?: string }) => err.code === 'TURNSTILE_HOSTNAME_MISMATCH',
      );
    } finally {
      globalThis.fetch = prevFetch;
    }
  } finally {
    setTurnstileFetchForTest(null);
    await tsServer.close();
  }
});

test('6. Cloudflare Edge Origin Lock blocks direct Railway origin bypass (403) while keeping healthchecks & valid proof open (200)', async () => {
  const lockSecret = 'edge-origin-lock-fortress-secret-85';
  const lockServer = await startTestServer({
    env: { EDGE_ORIGIN_SECRET: lockSecret, INTRUSION_QUARANTINE_THRESHOLD: '50' },
  });
  try {
    // Health probes remain accessible for Railway orchestrator
    const health = await lockServer.api('GET', '/api/v1/health');
    assert.equal(health.status, 200);
    const live = await lockServer.api('GET', '/health/live');
    assert.equal(live.status, 200);

    // Direct API access without proof -> 403 ORIGIN_DIRECT_ACCESS_DENIED
    const noProof = await lockServer.api<{ error: { code: string } }>('GET', '/api/v1/gifts');
    assert.equal(noProof.status, 403);
    assert.equal(noProof.body.error.code, 'ORIGIN_DIRECT_ACCESS_DENIED');

    // Forged proof -> 403 ORIGIN_DIRECT_ACCESS_DENIED
    const badProof = await lockServer.api<{ error: { code: string } }>('GET', '/api/v1/gifts', {
      headers: { 'X-DNK-Edge-Origin-Proof': 'wrong-secret' },
    });
    assert.equal(badProof.status, 403);
    assert.equal(badProof.body.error.code, 'ORIGIN_DIRECT_ACCESS_DENIED');

    // Direct OPTIONS preflight without Edge proof MUST also be blocked (403, never 204!)
    const directOptions = await lockServer.fetchRaw('/api/v1/gifts', {
      method: 'OPTIONS',
      headers: { Origin: 'https://evil.example', 'Access-Control-Request-Method': 'GET' },
    });
    assert.equal(directOptions.status, 403, 'direct OPTIONS must not bypass EDGE_ORIGIN_SECRET');
    assert.equal(((await directOptions.json()) as { error: { code: string } }).error.code, 'ORIGIN_DIRECT_ACCESS_DENIED');

    // Valid Edge proof on OPTIONS -> 204
    const validOptions = await lockServer.fetchRaw('/api/v1/gifts', {
      method: 'OPTIONS',
      headers: {
        'X-DNK-Edge-Origin-Proof': lockSecret,
        Origin: 'https://app.dunukha.store',
        'Access-Control-Request-Method': 'GET',
      },
    });
    assert.equal(validOptions.status, 204);

    // Valid Edge proof -> 200 OK
    const validProof = await lockServer.api('GET', '/api/v1/gifts', {
      headers: { 'X-DNK-Edge-Origin-Proof': lockSecret },
    });
    assert.equal(validProof.status, 200);

    // Socket.IO `/rt` MUST also enforce Edge Origin Lock (cannot bypass via Engine.IO direct upgrade/polling!)
    const rtNoProof = await lockServer.fetchRaw('/rt/?EIO=4&transport=polling');
    assert.ok(rtNoProof.status === 400 || rtNoProof.status === 403, `expected direct /rt blocked, got ${rtNoProof.status}`);
    const rtBadProof = await lockServer.fetchRaw('/rt/?EIO=4&transport=polling', {
      headers: { 'X-DNK-Edge-Origin-Proof': 'forged-rt-proof' },
    });
    assert.ok(rtBadProof.status === 400 || rtBadProof.status === 403, `expected forged /rt blocked, got ${rtBadProof.status}`);
    const rtValidProof = await lockServer.fetchRaw('/rt/?EIO=4&transport=polling', {
      headers: { 'X-DNK-Edge-Origin-Proof': lockSecret, 'CF-Connecting-IP': '198.51.100.25' },
    });
    assert.equal(rtValidProof.status, 200, 'valid Edge proof on /rt polling must succeed');

    // Verified CF-Connecting-IP isolates per-user rate/quarantine buckets behind Cloudflare Edge
    const strikeProbe = await lockServer.fetchRaw('/wp-login.php', {
      headers: { 'X-DNK-Edge-Origin-Proof': lockSecret, 'CF-Connecting-IP': '203.0.113.200' },
    });
    assert.equal(strikeProbe.status, 404);
    const otherUserOk = await lockServer.api('GET', '/api/v1/gifts', {
      headers: { 'X-DNK-Edge-Origin-Proof': lockSecret, 'CF-Connecting-IP': '203.0.113.201' },
    });
    assert.equal(otherUserOk.status, 200);
  } finally {
    await lockServer.close();
  }
});

test('10. Admin Origin Guard blocks untrusted/consumer Origins even without Sec-Fetch-Site: cross-site, and legacy Railway media URLs rewrite cleanly', () => {
  // Admin Origin Guard rejects consumer Origin `https://app.dunukha.store` even with `same-site` or omitted Sec-Fetch-Site
  const guard = createAdminOriginGuard(['https://admin.dunukha.store']);
  const runGuard = (headers: Record<string, string>) => {
    let passed = false;
    let statusCode = 200;
    let payload: { error?: { code?: string } } | null = null;
    const req = { headers, path: '/admin-portal/overview', ip: '198.51.100.7', socket: { remoteAddress: '198.51.100.7' } } as unknown as Parameters<typeof guard>[0];
    const res = {
      status(code: number) {
        statusCode = code;
        return this;
      },
      json(body: { error?: { code?: string } }) {
        payload = body;
        return this;
      },
    } as unknown as Parameters<typeof guard>[1];
    guard(req, res, () => {
      passed = true;
    });
    return { passed, statusCode, payload };
  };

  const adminOk = runGuard({ origin: 'https://admin.dunukha.store', 'sec-fetch-site': 'same-site' });
  assert.equal(adminOk.passed, true);

  const consumerSameSite = runGuard({ origin: 'https://app.dunukha.store', 'sec-fetch-site': 'same-site' });
  assert.equal(consumerSameSite.passed, false);
  assert.equal(consumerSameSite.statusCode, 403);
  assert.equal(consumerSameSite.payload?.error?.code, 'FORBIDDEN_ORIGIN');

  const evilNoFetchSite = runGuard({ origin: 'https://evil.example' });
  assert.equal(evilNoFetchSite.passed, false);
  assert.equal(evilNoFetchSite.statusCode, 403);

  // Legacy Railway media URL rewrite preserves external URLs and rewrites only exact /uploads/ & /gift-assets/
  assert.equal(
    rewriteLegacyMediaUrlString('https://dnk-api-production.up.railway.app/uploads/2026/12/a.png', 'https://app.dunukha.store'),
    'https://app.dunukha.store/uploads/2026/12/a.png',
  );
  assert.equal(
    rewriteLegacyMediaUrlString('https://dnk-api-production.up.railway.app/gift-assets/fireworks.m4a', 'https://app.dunukha.store'),
    'https://app.dunukha.store/gift-assets/fireworks.m4a',
  );
  assert.equal(
    rewriteLegacyMediaUrlString('https://evil.example/uploads/x.png', 'https://app.dunukha.store'),
    'https://evil.example/uploads/x.png',
  );
  const rewrittenObj = rewriteLegacyMediaUrlsDeep(
    {
      user: { avatarUrl: 'https://dnk-api-production.up.railway.app/uploads/2026/12/u.webp' },
      items: [{ coverUrl: 'https://dnk-api-production.up.railway.app/uploads/2026/12/r.jpg' }],
    },
    'https://app.dunukha.store',
  );
  assert.equal(rewrittenObj.user.avatarUrl, 'https://app.dunukha.store/uploads/2026/12/u.webp');
  assert.equal(rewrittenObj.items[0]!.coverUrl, 'https://app.dunukha.store/uploads/2026/12/r.jpg');
});

test('7. Deep JSON nesting (>16), Prototype Pollution & HTTP Parameter Pollution (HPP) are rejected with 400', async () => {
  resetIntrusionGuardState();

  // Deep JSON nesting (20 levels > 16) -> 400 JSON_DEPTH_EXCEEDED
  const deepRes = await server.api<{ error: { code: string } }>('POST', '/api/v1/auth/login', {
    body: buildDeepJson(20),
  });
  assert.equal(deepRes.status, 400);
  assert.equal(deepRes.body.error.code, 'JSON_DEPTH_EXCEEDED');

  // Prototype pollution -> 400 PROTOTYPE_POLLUTION_BLOCKED
  const ppRes = await server.fetchRaw('/api/v1/auth/login', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: '{"__proto__":{"polluted":true},"identifier":"x","password":"y","deviceId":"dev-pp"}',
  });
  assert.equal(ppRes.status, 400);
  assert.equal(((await ppRes.json()) as { error: { code: string } }).error.code, 'PROTOTYPE_POLLUTION_BLOCKED');
  assert.equal((({}) as Record<string, unknown>).polluted, undefined);

  // HTTP Parameter Pollution (duplicate single-value query key) -> 400 HPP_BLOCKED
  const hppRes = await server.api<{ error: { code: string } }>('GET', '/api/v1/rooms?limit=1&limit=999');
  assert.equal(hppRes.status, 400);
  assert.equal(hppRes.body.error.code, 'HPP_BLOCKED');

  resetIntrusionGuardState();
});

test('8. Per-DJ 1-Concurrent-Room Atomic Cap ensures parallel createRoom calls never leave >1 live room', async () => {
  const dj = await server.devLogin(uniqueEmail('dj.one.room'), { displayName: 'Single Room DJ' });
  const results = await Promise.all([
    server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Concurrent Live 1' } }),
    server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Concurrent Live 2' } }),
    server.api('POST', '/api/v1/rooms', { token: dj.accessToken, body: { title: 'Concurrent Live 3' } }),
  ]);
  for (const r of results) {
    assert.equal(r.status, 200);
  }
  const liveCountRow = await server.runtime.db.one<{ c: number | string }>(
    "SELECT COUNT(*) AS c FROM rooms WHERE dj_id = ? AND status = 'live'",
    [dj.user.id],
  );
  assert.equal(Number(liveCountRow?.c ?? 0), 1, 'DJ must have strictly 1 concurrent live room');
});

test('9. Progressive APT IP Quarantine (403 IP_QUARANTINED) + Zero-Trust Admin Portal Fortress Telemetry & Unquarantine', async () => {
  resetIntrusionGuardState();
  const portalLogin = expectOk(
    await server.api<{ accessToken: string }>('POST', '/api/v1/admin-portal/auth/login', {
      body: { username: 'thuyduy', password: ADMIN_PW, totpCode: generateTotp(TOTP_SECRET) },
    }),
    'portal login for fortress test',
  );

  // Fire 2 traversal probes (4 pts each = 8 pts -> triggers Tier 1 IP Quarantine!)
  const p1 = await server.fetchRaw('/uploads/..%2f..%2fetc/passwd');
  assert.equal(p1.status, 403);
  const p2 = await server.fetchRaw('/wp-login.php');
  assert.equal(p2.status, 404);

  // Next ordinary request from same IP MUST be quarantined (403 IP_QUARANTINED + Retry-After)!
  const blocked = await server.api<{ error: { code: string } }>('GET', '/api/v1/gifts');
  assert.equal(blocked.status, 403);
  assert.equal(blocked.body.error.code, 'IP_QUARANTINED');
  assert.ok(Number(blocked.headers.get('retry-after') || 0) >= 60);

  // Zero-Trust Admin Portal Fortress telemetry endpoint still reachable & exposes quarantined IP!
  const telemetry = expectOk(
    await server.api<{
      shields: { antiHotlinkActive: boolean; deepJsonAndHppGuardActive: boolean };
      intrusion: { activeQuarantinedCount: number; totalStrikesRecorded: number; quarantinedIps: Array<{ ip: string }> };
      antiLeech24h: { uploadsCount: number };
    }>('GET', '/api/v1/admin-portal/security-fortress', {
      token: portalLogin.accessToken,
    }),
    'fortress telemetry',
  );
  assert.equal(telemetry.shields.antiHotlinkActive, true);
  assert.equal(telemetry.shields.deepJsonAndHppGuardActive, true);
  assert.ok(telemetry.intrusion.activeQuarantinedCount >= 1);
  assert.ok(telemetry.intrusion.totalStrikesRecorded >= 2);
  assert.ok(telemetry.antiLeech24h.uploadsCount >= 1);

  const quarantinedIp = telemetry.intrusion.quarantinedIps[0]!.ip;
  // Unquarantine via Admin Portal -> writes hash-chained audit record and restores IP immediately
  const unq = expectOk(
    await server.api<{ ok: boolean; removed: boolean }>('POST', '/api/v1/admin-portal/security-fortress/unquarantine', {
      token: portalLogin.accessToken,
      body: { ip: quarantinedIp, reason: 'Verified clean IP in Fortress test' },
    }),
    'unquarantine ip',
  );
  assert.equal(unq.ok, true);
  assert.equal(unq.removed, true);

  const restored = await server.api('GET', '/api/v1/gifts');
  assert.equal(restored.status, 200);
});

test('11. Red-Team: Admin Portal OPTIONS/GET CORS isolation, HTTPS-only Anti-Hotlink in prod & Intrusion Guard flood-proof eviction', async () => {
  resetIntrusionGuardState();

  // A. Production-mode CORS isolation on /api/v1/admin-portal/* (blocks consumer Origin on BOTH OPTIONS & GET with zero ACAO!)
  const prodApp = createApp({
    db: server.runtime.db,
    config: {
      ...server.runtime.config,
      isProd: true,
      env: 'production',
      publicBaseUrl: 'https://app.dunukha.store',
      corsOrigin: 'https://app.dunukha.store,https://admin.dunukha.store,https://dunukha.store',
      trustProxy: 1,
    },
  });
  const prodHttp = createHttpServer(prodApp);
  await new Promise<void>((resolve) => prodHttp.listen(0, '127.0.0.1', resolve));
  const prodPort = (prodHttp.address() as AddressInfo).port;
  const prodBase = `http://127.0.0.1:${prodPort}`;
  try {
    const adminOptFromConsumer = await fetch(`${prodBase}/api/v1/admin-portal/overview`, {
      method: 'OPTIONS',
      headers: { Origin: 'https://app.dunukha.store', 'Access-Control-Request-Method': 'GET' },
    });
    assert.equal(adminOptFromConsumer.status, 403, 'consumer Origin OPTIONS to /admin-portal must return 403');
    assert.equal(adminOptFromConsumer.headers.get('access-control-allow-origin'), null);

    const adminOptFromAdmin = await fetch(`${prodBase}/api/v1/admin-portal/overview`, {
      method: 'OPTIONS',
      headers: { Origin: 'https://admin.dunukha.store', 'Access-Control-Request-Method': 'GET' },
    });
    assert.equal(adminOptFromAdmin.status, 204);
    assert.equal(adminOptFromAdmin.headers.get('access-control-allow-origin'), 'https://admin.dunukha.store');

    const adminGetFromConsumer = await fetch(`${prodBase}/api/v1/admin-portal/overview`, {
      headers: { Origin: 'https://app.dunukha.store' },
    });
    assert.equal(adminGetFromConsumer.status, 403);
    assert.equal(adminGetFromConsumer.headers.get('access-control-allow-origin'), null);

    // Case-sensitivity & percent-encoding bypass attempts on Admin Portal CORS MUST also fail closed with zero ACAO
    for (const [bypassPath, expectedGetStatus] of [
      ['/api/v1/ADMIN-PORTAL/overview', 403],
      ['/api/v1/%61dmin-portal/overview', 404],
    ] as const) {
      resetIntrusionGuardState();
      const optBypass = await fetch(`${prodBase}${bypassPath}`, {
        method: 'OPTIONS',
        headers: { Origin: 'https://app.dunukha.store', 'Access-Control-Request-Method': 'GET' },
      });
      assert.equal(optBypass.status, 403, `consumer OPTIONS to ${bypassPath} must return 403`);
      assert.equal(optBypass.headers.get('access-control-allow-origin'), null);

      const getBypass = await fetch(`${prodBase}${bypassPath}`, {
        headers: { Origin: 'https://app.dunukha.store' },
      });
      assert.equal(getBypass.status, expectedGetStatus, `consumer GET to ${bypassPath} must return ${expectedGetStatus}`);
      assert.equal(getBypass.headers.get('access-control-allow-origin'), null);
    }
    resetIntrusionGuardState();
  } finally {
    await new Promise<void>((resolve) => prodHttp.close(() => resolve()));
  }

  // B. Anti-Hotlink in production rejects cleartext http://, custom ports, and opaque Origin: null
  const prodHotlink = createAntiHotlinkGuard({
    ...server.runtime.config,
    isProd: true,
    publicBaseUrl: 'https://app.dunukha.store',
    corsOrigin: 'https://app.dunukha.store,https://admin.dunukha.store',
  });
  const invokeHotlink = (headers: Record<string, string>) => {
    let passed = false;
    let statusCode = 200;
    const req = {
      headers,
      hostname: 'app.dunukha.store',
      originalUrl: '/uploads/a.png',
      path: '/a.png',
      baseUrl: '/uploads',
      query: {},
      ip: '198.51.100.88',
      socket: { remoteAddress: '198.51.100.88' },
    } as unknown as Parameters<typeof prodHotlink>[0];
    const res = {
      setHeader() {
        return this;
      },
      status(code: number) {
        statusCode = code;
        return this;
      },
      json() {
        return this;
      },
    } as unknown as Parameters<typeof prodHotlink>[1];
    prodHotlink(req, res, () => {
      passed = true;
    });
    return { passed, statusCode };
  };

  assert.equal(invokeHotlink({ referer: 'http://app.dunukha.store/page' }).statusCode, 403);
  assert.equal(invokeHotlink({ origin: 'http://app.dunukha.store' }).statusCode, 403);
  assert.equal(invokeHotlink({ origin: 'null' }).statusCode, 403);
  assert.equal(invokeHotlink({ referer: 'null' }).statusCode, 403);
  assert.equal(invokeHotlink({ referer: 'https://app.dunukha.store:8443/page' }).statusCode, 403);
  assert.equal(invokeHotlink({ referer: 'https://app.dunukha.store/page' }).passed, true);

  // C. IntrusionGuard bounded eviction MUST preserve active quarantined IPs under rotating-IP flood (>10,000 IPs)
  resetIntrusionGuardState();
  recordSecurityStrike('198.51.100.66', 'origin_bypass_attempt', '/rt', { threshold: 8 });
  recordSecurityStrike('198.51.100.66', 'origin_bypass_attempt', '/rt', { threshold: 8 });
  assert.equal(checkIpQuarantine('198.51.100.66').quarantined, true);

  for (let i = 0; i < 10_050; i += 1) {
    recordSecurityStrike(`2001:db8::${i.toString(16)}`, 'hotlink_flood', '/uploads/x.png', { threshold: 8 });
  }
  assert.equal(
    checkIpQuarantine('198.51.100.66').quarantined,
    true,
    'active IP quarantine must survive 10k+ rotating IPv6 single-strike flood',
  );
  resetIntrusionGuardState();
});

test('12. Audit regressions: mid-file polyglot upload, trailing-space shell filename & DM SSRF mediaUrl blocked', async () => {
  const sender = await server.devLogin(uniqueEmail('dm.ssrf.sender'), { displayName: 'Sender' });
  const peer = await server.devLogin(uniqueEmail('dm.ssrf.peer'), { displayName: 'Peer' });

  // A. Mid-file (>32KB) PNG+PHP polyglot rejected
  const pngHdr = Buffer.from('89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c489', 'hex');
  const padA = Buffer.alloc(40_000, 0x41);
  const phpMid = Buffer.from('<?php system($_GET["c"]); ?>', 'utf8');
  const padB = Buffer.alloc(10_000, 0x42);
  const midPolyglot = Buffer.concat([pngHdr, padA, phpMid, padB]);
  const polyRes = await server.api('POST', '/api/v1/media', {
    token: sender.accessToken,
    body: {
      dataBase64: midPolyglot.toString('base64'),
      mimeType: 'image/png',
      filename: 'clean.png',
      purpose: 'post',
    },
  });
  assert.equal(polyRes.status, 400);

  // B. Trailing space/dot double-extension filename (`shell.php .png` / `shell.php.`) rejected with 415
  const validPngB64 = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
  const badNameRes = await server.api('POST', '/api/v1/media', {
    token: sender.accessToken,
    body: {
      dataBase64: validPngB64,
      mimeType: 'image/png',
      filename: 'shell.php .png',
      purpose: 'post',
    },
  });
  assert.equal(badNameRes.status, 415);

  // C. DM mediaUrl rejects private/metadata SSRF targets
  const convRes = expectOk(
    await server.api<{ conversation: { id: string } }>('POST', '/api/v1/conversations', {
      token: sender.accessToken,
      body: { userId: peer.user.id },
    }),
    'create dm conv',
  );
  for (const ssrfUrl of [
    'http://169.254.169.254/latest/meta-data/',
    'http://127.0.0.1:8080/internal-admin',
    'javascript:alert(1)',
  ]) {
    const dmRes = await server.api('POST', `/api/v1/conversations/${convRes.conversation.id}/messages`, {
      token: sender.accessToken,
      body: { type: 'image', mediaUrl: ssrfUrl },
    });
    assert.equal(dmRes.status, 400, `DM mediaUrl SSRF target must be rejected: ${ssrfUrl}`);
  }
});
