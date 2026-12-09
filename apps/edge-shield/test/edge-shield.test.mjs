import test from 'node:test';
import assert from 'node:assert/strict';
import {
  handleEdgeShieldRequest,
  inspectSinkholeProbe,
  isHotlinkBlocked,
  classifyEdgeCachePolicy,
} from '../src/index.ts';

function createMemoryCache() {
  const store = new Map();
  return {
    store,
    async match(req) {
      const key = typeof req === 'string' ? req : req.url;
      const hit = store.get(key);
      if (!hit) return undefined;
      return new Response(hit.body.slice(0), { status: hit.status, headers: new Headers(hit.headers) });
    },
    async put(req, res) {
      const key = typeof req === 'string' ? req : req.url;
      const body = new Uint8Array(await res.arrayBuffer());
      store.set(key, { status: res.status, headers: new Headers(res.headers), body });
    },
  };
}

test('Edge Sinkhole blocks scanners, dotfiles, source maps, webshells & traversal with 0 origin hits', async () => {
  let originCalls = 0;
  const mockFetch = async () => {
    originCalls += 1;
    return new Response('should-not-hit-origin', { status: 200 });
  };

  const probes = [
    ['/.git/config', 404],
    ['//.git/config', 404],
    ['/.env', 404],
    ['//.env', 404],
    ['/main.dart.js.map', 404],
    ['/main.dart.js.map/', 404],
    ['/admin-portal/package.json', 404],
    ['//admin-portal/', 404],
    ['/wp-login.php', 403],
    ['/shell.php', 403],
    ['/shell.php/', 403],
    ['/backup.sql', 403],
    ['/uploads/..%2f..%2fpackage.json', 403],
    ['/uploads/%252e%252e/etc/passwd', 403],
    ['/uploads/../../etc/passwd', 403],
  ];

  for (const [pathname, expectedStatus] of probes) {
    assert.ok(inspectSinkholeProbe(pathname) !== null, `expected sinkhole match for ${pathname}`);
    const res = await handleEdgeShieldRequest(
      new Request(`https://app.dunukha.store${pathname}`),
      {},
      undefined,
      { fetchImpl: mockFetch, cache: createMemoryCache() },
    );
    assert.equal(res.status, expectedStatus, `probe ${pathname} should return ${expectedStatus}`);
    assert.equal(res.headers.get('x-dnk-shield'), 'cloudflare-fortress-v85');
    assert.equal(res.headers.get('x-powered-by'), null);
  }
  assert.equal(originCalls, 0, 'sinkhole must cost ZERO Railway origin requests');
});

test('Edge Anti-Hotlink blocks cross-site embeds (403 HOTLINK_BLOCKED) and allows trusted & native mobile clients', async () => {
  let originCalls = 0;
  const mockFetch = async () => {
    originCalls += 1;
    return new Response('binary-asset-ok', {
      status: 200,
      headers: { 'Content-Type': 'application/javascript' },
    });
  };

  // Cross-site leecher Referer + Sec-Fetch-Site on /main.dart.js and /uploads/test.jpg
  for (const path of ['/main.dart.js', '/main.dart.js_1.part.js', '/uploads/test.jpg', '/gift-assets/fireworks.m4a']) {
    const evilReq = new Request(`https://app.dunukha.store${path}`, {
      headers: {
        Referer: 'https://evil-leecher.example/steal.html',
        'Sec-Fetch-Site': 'cross-site',
        'Sec-Fetch-Mode': 'no-cors',
      },
    });
    assert.equal(isHotlinkBlocked(evilReq, path, 'app.dunukha.store'), true);
    const res = await handleEdgeShieldRequest(evilReq, {}, undefined, {
      fetchImpl: mockFetch,
      cache: createMemoryCache(),
    });
    assert.equal(res.status, 403, `expected 403 for leeched ${path}`);
    const json = await res.json();
    assert.equal(json.error.code, 'HOTLINK_BLOCKED');
  }
  assert.equal(originCalls, 0, 'hotlink blocks must cost ZERO origin requests');

  // Same-origin browser request succeeds
  const trustedReq = new Request('https://app.dunukha.store/main.dart.js', {
    headers: {
      Referer: 'https://app.dunukha.store/',
      'Sec-Fetch-Site': 'same-origin',
      'Sec-Fetch-Mode': 'cors',
    },
  });
  const ok1 = await handleEdgeShieldRequest(trustedReq, {}, undefined, {
    fetchImpl: mockFetch,
    cache: createMemoryCache(),
  });
  assert.equal(ok1.status, 200);

  // Native mobile app (no Referer / no Origin / no Sec-Fetch-Site) succeeds
  const nativeReq = new Request('https://app.dunukha.store/uploads/cover.jpg', {
    headers: { 'User-Agent': 'Dart/3.7 (dart:io)' },
  });
  const ok2 = await handleEdgeShieldRequest(nativeReq, {}, undefined, {
    fetchImpl: mockFetch,
    cache: createMemoryCache(),
  });
  assert.equal(ok2.status, 200);
  assert.equal(originCalls, 2);
});

test('Zero-Egress Edge Cache caches static assets & split chunks, serves HIT with 0 origin egress, never caches /api or index.html', async () => {
  let originCalls = 0;
  const cache = createMemoryCache();
  const mockFetch = async (req) => {
    originCalls += 1;
    const u = new URL(req.url);
    return new Response(`payload:${u.pathname}:${originCalls}`, {
      status: 200,
      headers: {
        'Content-Type': u.pathname.endsWith('.js') ? 'application/javascript' : 'application/json',
        Server: 'railway-edge',
        'X-Powered-By': 'Express',
      },
    });
  };

  // First GET /main.dart.js_2.part.js -> MISS (1 origin hit)
  const r1 = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/main.dart.js_2.part.js'),
    { ASSET_CACHE_EPOCH: 'v850-test' },
    undefined,
    { fetchImpl: mockFetch, cache },
  );
  assert.equal(r1.status, 200);
  assert.equal(r1.headers.get('x-dnk-edge-cache'), 'MISS');
  assert.equal(r1.headers.get('server'), null);
  assert.equal(r1.headers.get('x-powered-by'), null);
  assert.equal(r1.headers.get('cross-origin-resource-policy'), 'same-site');
  assert.equal(r1.headers.get('x-frame-options'), 'DENY');
  assert.match(r1.headers.get('strict-transport-security') || '', /max-age=63072000/);
  assert.equal(await r1.text(), 'payload:/main.dart.js_2.part.js:1');

  // Second GET -> HIT (0 new origin hits!)
  const r2 = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/main.dart.js_2.part.js'),
    { ASSET_CACHE_EPOCH: 'v850-test' },
    undefined,
    { fetchImpl: mockFetch, cache },
  );
  assert.equal(r2.status, 200);
  assert.equal(r2.headers.get('x-dnk-edge-cache'), 'HIT');
  assert.equal(r2.headers.get('cf-cache-status'), 'HIT');
  assert.equal(await r2.text(), 'payload:/main.dart.js_2.part.js:1');
  assert.equal(originCalls, 1, 'second static fetch must be served entirely from Cloudflare Edge cache');

  // /api/v1/health and /index.html MUST NEVER be cached
  assert.equal(classifyEdgeCachePolicy(new Request('https://app.dunukha.store/api/v1/health'), '/api/v1/health').cacheable, false);
  assert.equal(classifyEdgeCachePolicy(new Request('https://app.dunukha.store/index.html'), '/index.html').cacheable, false);
  assert.equal(classifyEdgeCachePolicy(new Request('https://app.dunukha.store/version.json'), '/version.json').cacheable, false);

  const api1 = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/api/v1/health'),
    {},
    undefined,
    { fetchImpl: mockFetch, cache },
  );
  const api2 = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/api/v1/health'),
    {},
    undefined,
    { fetchImpl: mockFetch, cache },
  );
  assert.equal(api1.headers.get('x-dnk-edge-cache'), 'BYPASS');
  assert.equal(api2.headers.get('x-dnk-edge-cache'), 'BYPASS');
  assert.equal(originCalls, 3);
});

test('Edge Origin Proof secret injection strips spoofed client proof and forwards WebSocket upgrades transparently', async () => {
  let capturedReq = null;
  const mockFetch = async (req) => {
    capturedReq = req;
    return new Response(JSON.stringify({ ok: true }), {
      status: 200,
      headers: {
        'Content-Type': 'application/json',
        'Access-Control-Allow-Origin': '*', // Edge must strip any wildcard *!
      },
    });
  };

  // Spoofed incoming proof & spoofed X-Forwarded-For must be replaced with true Worker secret & CF-Connecting-IP; wildcard CORS stripped
  const res = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/api/v1/gifts', {
      headers: {
        'X-DNK-Edge-Origin-Proof': 'attacker-spoofed',
        'X-Forwarded-For': '1.2.3.4, 5.6.7.8',
        Origin: 'https://evil.attacker.example',
        'CF-Connecting-IP': '203.0.113.42',
      },
    }),
    { EDGE_ORIGIN_SECRET: 'real-edge-secret-999' },
    undefined,
    { fetchImpl: mockFetch, cache: createMemoryCache() },
  );
  assert.equal(res.status, 200);
  assert.equal(capturedReq.headers.get('x-dnk-edge-origin-proof'), 'real-edge-secret-999');
  assert.equal(capturedReq.headers.get('cf-connecting-ip'), '203.0.113.42');
  assert.equal(capturedReq.headers.get('x-forwarded-for'), '203.0.113.42', 'spoofed client XFF must be discarded');
  assert.equal(res.headers.get('access-control-allow-origin'), null, 'Edge must never allow wildcard * or untrusted origin');

  // WebSocket upgrade passes directly to Railway origin preserving true first-party Origin
  const wsRes = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/rt/?EIO=4&transport=websocket', {
      headers: {
        Upgrade: 'websocket',
        Connection: 'Upgrade',
        Origin: 'https://app.dunukha.store',
      },
    }),
    { EDGE_ORIGIN_SECRET: 'real-edge-secret-999' },
    undefined,
    { fetchImpl: mockFetch, cache: createMemoryCache() },
  );
  assert.equal(wsRes.status, 200);
  assert.equal(capturedReq.url, 'https://dnk-api-production.up.railway.app/rt/?EIO=4&transport=websocket');
  assert.equal(capturedReq.headers.get('origin'), 'https://app.dunukha.store');
  assert.equal(capturedReq.headers.get('x-dnk-edge-origin-proof'), 'real-edge-secret-999');
});

test('Edge Cache bypasses signed media (?exp=&sig=) and Range requests, and prevents CORS cache poisoning', async () => {
  let originCalls = 0;
  const cache = createMemoryCache();
  const mockFetch = async (req) => {
    originCalls += 1;
    const u = new URL(req.url);
    if (u.searchParams.get('sig') === 'invalid') {
      return new Response(JSON.stringify({ error: { code: 'INVALID_MEDIA_SIGNATURE' } }), { status: 403 });
    }
    return new Response('media-bytes', {
      status: 200,
      headers: {
        'Content-Type': 'image/png',
        'Access-Control-Allow-Origin': req.headers.get('origin') || '',
      },
    });
  };

  // Populate edge cache with unsigned /uploads/a.png from admin.dunukha.store
  const first = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/uploads/a.png', {
      headers: { Origin: 'https://admin.dunukha.store', 'Sec-Fetch-Site': 'same-site' },
    }),
    {},
    undefined,
    { fetchImpl: mockFetch, cache },
  );
  assert.equal(first.status, 200);
  assert.equal(first.headers.get('x-dnk-edge-cache'), 'MISS');
  assert.equal(first.headers.get('access-control-allow-origin'), 'https://admin.dunukha.store');

  // Cached hit for app.dunukha.store MUST NOT receive admin.dunukha.store ACAO
  const second = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/uploads/a.png', {
      headers: { Origin: 'https://app.dunukha.store', 'Sec-Fetch-Site': 'same-origin' },
    }),
    {},
    undefined,
    { fetchImpl: mockFetch, cache },
  );
  assert.equal(second.status, 200);
  assert.equal(second.headers.get('x-dnk-edge-cache'), 'HIT');
  assert.equal(second.headers.get('access-control-allow-origin'), 'https://app.dunukha.store');
  assert.equal(originCalls, 1);

  // Tampered signed URL MUST bypass cache and hit origin -> 403
  const badSig = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/uploads/a.png?exp=9999999999&sig=invalid'),
    {},
    undefined,
    { fetchImpl: mockFetch, cache },
  );
  assert.equal(badSig.status, 403);
  assert.equal(badSig.headers.get('x-dnk-edge-cache'), 'BYPASS');
  assert.equal(originCalls, 2);

  // Range request MUST bypass edge cache
  assert.equal(
    classifyEdgeCachePolicy(
      new Request('https://app.dunukha.store/uploads/song.m4a', { headers: { Range: 'bytes=0-1023' } }),
      '/uploads/song.m4a',
    ).cacheable,
    false,
  );
});

test('Upstream failure returns sanitized 502 BAD_GATEWAY with zero internal URL/stack leakage', async () => {
  const mockFetch = async () => {
    throw new Error('connect ECONNREFUSED internal-railway-host:8080');
  };
  const res = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/api/v1/health'),
    {},
    undefined,
    { fetchImpl: mockFetch, cache: createMemoryCache() },
  );
  assert.equal(res.status, 502);
  const text = await res.text();
  assert.doesNotMatch(text, /ECONNREFUSED|internal-railway-host|8080/);
  const json = JSON.parse(text);
  assert.equal(json.error.code, 'BAD_GATEWAY');
});
