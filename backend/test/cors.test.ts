/**
 * CORS contract.
 *
 * This file exists because of a real outage report: the Flutter web build showed
 * "Máy chủ đang tạm thời gián đoạn" on *every* request while `curl` against the
 * same endpoint returned 200. The cause was a CORS header that lied — the
 * deployment echoed its own origin instead of the caller's, so Chrome rejected
 * each preflight with `PreflightAllowOriginMismatch` and no REST call ever left
 * the browser.
 *
 * The distinction the old code missed:
 *
 *   * `CORS_ORIGIN=*` means answer the **literal** `*` — never the configured
 *     string, which a deployment may well have set to its own URL.
 *   * An explicit list means echo the caller's origin **only if it is on the
 *     list**, and emit no header otherwise. Silently returning some other origin
 *     is worse than returning nothing: the browser's error then blames the
 *     server's absence rather than its misconfiguration.
 */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { startTestServer, type TestServer } from './helpers.ts';

// ===========================================================================
// 1. WILDCARD — the default, and what the Android/LAN story relies on
// ===========================================================================

test('cors: CORS_ORIGIN=* answers the literal wildcard, whatever Origin asks', async (t) => {
  const server = await startTestServer();
  t.after(() => server.close());

  for (const origin of ['http://127.0.0.1:5599', 'http://localhost:5599', undefined]) {
    const res = await server.fetchRaw('/api/v1/config', {
      headers: origin ? { origin } : {},
    });
    assert.equal(
      res.headers.get('access-control-allow-origin'),
      '*',
      `wildcard config must answer "*" for origin=${String(origin)}`,
    );
  }
});

test('cors: wildcard preflight is 204 and reflects the headers the browser asked for', async (t) => {
  const server = await startTestServer();
  t.after(() => server.close());

  const res = await server.fetchRaw('/api/v1/auth/login', {
    method: 'OPTIONS',
    headers: {
      origin: 'http://127.0.0.1:5599',
      'access-control-request-method': 'POST',
      'access-control-request-headers': 'content-type,x-app-version,idempotency-key',
    },
  });

  assert.equal(res.status, 204, 'preflight must short-circuit with 204');
  assert.equal(res.headers.get('access-control-allow-origin'), '*');
  const allowHeaders = (res.headers.get('access-control-allow-headers') ?? '').toLowerCase();
  for (const header of ['content-type', 'x-app-version', 'idempotency-key']) {
    assert.ok(
      allowHeaders.includes(header),
      `preflight must allow "${header}", got "${allowHeaders}" — a header missing here makes Chrome reject the whole request`,
    );
  }
});

// ===========================================================================
// 2. ALLOW-LIST — must echo the caller, and must stay silent for a stranger
// ===========================================================================

test('cors: an allow-list echoes a listed origin and omits the header otherwise', async (t) => {
  const server = await startTestServer({
    env: { CORS_ORIGIN: 'https://app.dnkradio.vn, http://127.0.0.1:5599' },
  });
  t.after(() => server.close());

  const listed = await server.fetchRaw('/api/v1/config', {
    headers: { origin: 'http://127.0.0.1:5599' },
  });
  assert.equal(
    listed.headers.get('access-control-allow-origin'),
    'http://127.0.0.1:5599',
    'a listed origin must be echoed back verbatim (whitespace in the list trimmed)',
  );

  const stranger = await server.fetchRaw('/api/v1/config', {
    headers: { origin: 'https://evil.example' },
  });
  assert.equal(
    stranger.headers.get('access-control-allow-origin'),
    null,
    'an unlisted origin must get NO CORS header — never a different origin, which is the bug that caused the outage',
  );
  // The compression middleware appends `Accept-Encoding` to `Vary`; only the
  // presence of `Origin` is this test's business.
  assert.match(
    stranger.headers.get('vary') ?? '',
    /(^|,\s*)Origin(\s*,|$)/,
    'responses must vary on Origin for caches to stay honest',
  );
});

test('cors: an allow-list never degrades into answering its own first entry', async (t) => {
  // The exact shape of the production failure: the deployment's list held only
  // its own URL. A page served from anywhere else then received that URL back as
  // `Access-Control-Allow-Origin`, which Chrome reports as a mismatch.
  const server = await startTestServer({
    env: { CORS_ORIGIN: 'https://backend-production-7a865091.up.railway.app' },
  });
  t.after(() => server.close());

  const res = await server.fetchRaw('/api/v1/config', {
    headers: { origin: 'http://127.0.0.1:5599' },
  });
  assert.notEqual(
    res.headers.get('access-control-allow-origin'),
    'https://backend-production-7a865091.up.railway.app',
    'must not answer a foreign origin with the configured origin — that is PreflightAllowOriginMismatch',
  );
  assert.equal(res.headers.get('access-control-allow-origin'), null);
});
