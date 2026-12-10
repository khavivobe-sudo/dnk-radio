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
  assert.equal(r1.headers.get('cache-control'), 'public, max-age=0, s-maxage=86400, must-revalidate');
  assert.doesNotMatch(r1.headers.get('cache-control') || '', /immutable|31536000/);
  assert.equal(r1.headers.get('server'), null);
  assert.equal(r1.headers.get('x-powered-by'), null);
  assert.equal(r1.headers.get('cross-origin-resource-policy'), 'same-site');
  assert.equal(r1.headers.get('x-frame-options'), 'DENY');
  assert.match(r1.headers.get('strict-transport-security') || '', /max-age=63072000/);
  assert.equal(await r1.text(), 'payload:/main.dart.js_2.part.js:1');

  // Second GET -> HIT (0 new origin hits!) with safe browser revalidation Cache-Control
  const r2 = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/main.dart.js_2.part.js'),
    { ASSET_CACHE_EPOCH: 'v850-test' },
    undefined,
    { fetchImpl: mockFetch, cache },
  );
  assert.equal(r2.status, 200);
  assert.equal(r2.headers.get('x-dnk-edge-cache'), 'HIT');
  assert.equal(r2.headers.get('cf-cache-status'), 'HIT');
  assert.equal(r2.headers.get('cache-control'), 'public, max-age=0, s-maxage=86400, must-revalidate');
  assert.equal(await r2.text(), 'payload:/main.dart.js_2.part.js:1');
  assert.equal(originCalls, 1, 'second static fetch must be served entirely from Cloudflare Edge cache');

  // ETag conditional revalidation on cached chunk returns 304 Not Modified at Edge (0 origin hits, 0 body bytes)
  const etagCache = createMemoryCache();
  let etagOriginCalls = 0;
  const etagFetch = async () => {
    etagOriginCalls += 1;
    return new Response('chunk-bytes', {
      status: 200,
      headers: { 'Content-Type': 'application/javascript', ETag: 'W/"abc123"' },
    });
  };
  const e1 = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/main.dart.js_3.part.js'),
    { ASSET_CACHE_EPOCH: 'v853-test' },
    undefined,
    { fetchImpl: etagFetch, cache: etagCache },
  );
  assert.equal(e1.status, 200);
  assert.equal(e1.headers.get('x-dnk-edge-cache'), 'MISS');
  const e2 = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/main.dart.js_3.part.js', {
      headers: { 'If-None-Match': 'W/"abc123"' },
    }),
    { ASSET_CACHE_EPOCH: 'v853-test' },
    undefined,
    { fetchImpl: etagFetch, cache: etagCache },
  );
  assert.equal(e2.status, 304);
  assert.equal(e2.headers.get('x-dnk-edge-cache'), 'HIT');
  assert.equal(etagOriginCalls, 1);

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

  // Spoofed incoming proof, spoofed X-DNK-Client-IP & spoofed X-Forwarded-For must be replaced with true Worker secret & CF-Connecting-IP; wildcard CORS stripped
  const res = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/api/v1/gifts', {
      headers: {
        'X-DNK-Edge-Origin-Proof': 'attacker-spoofed',
        'X-DNK-Client-IP': '9.9.9.9',
        'X-Forwarded-For': '1.2.3.4, 5.6.7.8',
        Origin: 'https://evil.attacker.example',
        'CF-Connecting-IP': '203.0.113.42',
        'CF-IPCountry': 'VN',
      },
    }),
    { EDGE_ORIGIN_SECRET: 'real-edge-secret-999' },
    undefined,
    { fetchImpl: mockFetch, cache: createMemoryCache() },
  );
  assert.equal(res.status, 200);
  assert.equal(capturedReq.headers.get('x-dnk-edge-origin-proof'), 'real-edge-secret-999');
  assert.equal(capturedReq.headers.get('x-dnk-client-ip'), '203.0.113.42', 'custom X-DNK-Client-IP must carry true visitor IP and strip spoofed value');
  assert.equal(capturedReq.headers.get('x-dnk-client-country'), 'VN');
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

test('Red-Team: Protocol-relative //evil.com SSRF & EDGE_ORIGIN_SECRET exfiltration blocked with 0 outbound hits', async () => {
  let outboundCalls = 0;
  const mockFetch = async (req) => {
    outboundCalls += 1;
    return new Response(`leaked:${req.url}`, { status: 200 });
  };

  for (const probeUrl of [
    'https://app.dunukha.store//evil.attacker.example/steal',
    'https://app.dunukha.store///evil.attacker.example/steal',
    'https://app.dunukha.store//main.dart.js',
  ]) {
    const res = await handleEdgeShieldRequest(
      new Request(probeUrl),
      { EDGE_ORIGIN_SECRET: 'top-secret-do-not-leak' },
      undefined,
      { fetchImpl: mockFetch, cache: createMemoryCache() },
    );
    assert.equal(res.status, 400, `expected 400 for ${probeUrl}, got ${res.status}`);
  }

  // Also test WebSocket upgrade with //evil.com SSRF attempt
  const wsSsrf = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store//evil.attacker.example/ws', {
      headers: { Upgrade: 'websocket', Connection: 'Upgrade' },
    }),
    { EDGE_ORIGIN_SECRET: 'top-secret-do-not-leak' },
    undefined,
    { fetchImpl: mockFetch, cache: createMemoryCache() },
  );
  assert.equal(wsSsrf.status, 400);
  assert.equal(outboundCalls, 0, 'ZERO outbound requests may be made on protocol-relative paths');
});

test('Red-Team: Percent-encoded static paths, insecure http:// Origin/Referer, Admin CORS refusal, WebSocket path/Origin & config files blocked', async () => {
  let originCalls = 0;
  const cache = createMemoryCache();
  const mockFetch = async (req) => {
    originCalls += 1;
    const u = new URL(req.url);
    if (u.pathname.startsWith('/api/v1/admin-portal')) {
      // Simulate backend denying consumer origin (no ACAO emitted)
      return new Response(JSON.stringify({ error: { code: 'FORBIDDEN_ORIGIN' } }), {
        status: 403,
        headers: { 'Content-Type': 'application/json' },
      });
    }
    return new Response('bundle-js-payload', {
      status: 200,
      headers: { 'Content-Type': 'application/javascript' },
    });
  };

  // 1. Percent-encoded hotlink bypass `/%6dain.dart.js` & `/%75ploads/a.png` MUST be blocked at Edge (0 origin hits)
  for (const encodedUrl of [
    'https://app.dunukha.store/%6dain.dart.js',
    'https://app.dunukha.store/%75ploads/secret.png',
    'https://app.dunukha.store/%67ift-assets/fireworks.m4a',
  ]) {
    const blocked = await handleEdgeShieldRequest(
      new Request(encodedUrl, {
        headers: { Referer: 'https://evil.attacker.example/', 'Sec-Fetch-Site': 'cross-site' },
      }),
      {},
      undefined,
      { fetchImpl: mockFetch, cache },
    );
    assert.equal(blocked.status, 403, `expected 403 HOTLINK_BLOCKED for ${encodedUrl}`);
  }
  assert.equal(originCalls, 0);

  // 2. Cleartext http:// Referer and custom port Referer MUST be blocked by Anti-Hotlink
  for (const badRef of ['http://app.dunukha.store/page', 'https://app.dunukha.store:8443/page']) {
    const r = await handleEdgeShieldRequest(
      new Request('https://app.dunukha.store/main.dart.js', { headers: { Referer: badRef } }),
      {},
      undefined,
      { fetchImpl: mockFetch, cache },
    );
    assert.equal(r.status, 403, `expected 403 for insecure Referer ${badRef}`);
  }
  assert.equal(originCalls, 0);

  // 3. Same-origin /%6dain.dart.js shares canonical Edge cache with /main.dart.js, and http:// Origin NEVER receives ACAO on HIT
  const miss = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/main.dart.js', {
      headers: { Referer: 'https://app.dunukha.store/', 'Sec-Fetch-Site': 'same-origin' },
    }),
    {},
    undefined,
    { fetchImpl: mockFetch, cache },
  );
  assert.equal(miss.status, 200);
  assert.equal(miss.headers.get('x-dnk-edge-cache'), 'MISS');
  assert.equal(originCalls, 1);

  const encodedHit = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/%6dain.dart.js', {
      headers: { Origin: 'https://app.dunukha.store', 'Sec-Fetch-Site': 'same-origin' },
    }),
    {},
    undefined,
    { fetchImpl: mockFetch, cache },
  );
  assert.equal(encodedHit.status, 200);
  assert.equal(encodedHit.headers.get('x-dnk-edge-cache'), 'HIT');
  assert.equal(encodedHit.headers.get('access-control-allow-origin'), 'https://app.dunukha.store');
  assert.equal(originCalls, 1, 'percent-encoded static path must hit canonical Edge cache');

  const httpOriginHit = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/main.dart.js', {
      headers: { Origin: 'http://app.dunukha.store' },
    }),
    {},
    undefined,
    { fetchImpl: mockFetch, cache },
  );
  assert.equal(httpOriginHit.status, 403, 'insecure http:// Origin on hotlink-protected path must be rejected');

  // 4. Edge Shield MUST NOT invent Access-Control-Allow-Origin when upstream denies Admin Portal CORS
  const adminFromConsumer = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/api/v1/admin-portal/overview', {
      headers: { Origin: 'https://app.dunukha.store' },
    }),
    {},
    undefined,
    { fetchImpl: mockFetch, cache },
  );
  assert.equal(adminFromConsumer.status, 403);
  assert.equal(adminFromConsumer.headers.get('access-control-allow-origin'), null);

  // 5. WebSocket upgrades restricted strictly to /rt and trusted HTTPS Origin
  const wsBadPath = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/api/v1/gifts', {
      headers: { Upgrade: 'websocket', Connection: 'Upgrade' },
    }),
    {},
    undefined,
    { fetchImpl: mockFetch, cache },
  );
  assert.equal(wsBadPath.status, 400);

  const wsEvilOrigin = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/rt/?EIO=4&transport=websocket', {
      headers: { Upgrade: 'websocket', Connection: 'Upgrade', Origin: 'https://evil.attacker.example' },
    }),
    {},
    undefined,
    { fetchImpl: mockFetch, cache },
  );
  assert.equal(wsEvilOrigin.status, 403);

  // Opaque sandboxed iframe Origin: null MUST be blocked at Edge on both WebSocket /rt and hotlink paths (0 origin hits)
  const callsBeforeNull = originCalls;
  const wsNullOrigin = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/rt/?EIO=4&transport=websocket', {
      headers: { Upgrade: 'websocket', Connection: 'Upgrade', Origin: 'null' },
    }),
    {},
    undefined,
    { fetchImpl: mockFetch, cache },
  );
  assert.equal(wsNullOrigin.status, 403);

  const wsUpperPath = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/RT/?EIO=4&transport=websocket', {
      headers: { Upgrade: 'websocket', Connection: 'Upgrade', Origin: 'https://app.dunukha.store' },
    }),
    {},
    undefined,
    { fetchImpl: mockFetch, cache },
  );
  assert.equal(wsUpperPath.status, 400);

  const hotlinkNullOrigin = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/main.dart.js', {
      headers: { Origin: 'null' },
    }),
    {},
    undefined,
    { fetchImpl: mockFetch, cache },
  );
  assert.equal(hotlinkNullOrigin.status, 403);
  assert.equal(originCalls, callsBeforeNull, 'Origin: null and /RT/ probes must cost ZERO origin requests');

  // Non-101 WebSocket error responses and normal HTTP responses MUST strip x-hikari-trace and x-railway-* headers
  const hikariMockFetch = async () =>
    new Response('bad handshake', {
      status: 400,
      headers: {
        Server: 'railway-hikari',
        'X-Railway-Edge': 'hnd1',
        'X-Railway-Request-Id': 'req-123',
        'X-Hikari-Trace': 'hnd1.leak',
      },
    });
  const wsNon101 = await handleEdgeShieldRequest(
    new Request('https://app.dunukha.store/rt/?EIO=4&transport=websocket', {
      headers: { Upgrade: 'websocket', Connection: 'Upgrade', Origin: 'https://app.dunukha.store' },
    }),
    {},
    undefined,
    { fetchImpl: hikariMockFetch, cache },
  );
  assert.equal(wsNon101.status, 400);
  assert.equal(wsNon101.headers.get('x-hikari-trace'), null);
  assert.equal(wsNon101.headers.get('x-railway-edge'), null);
  assert.equal(wsNon101.headers.get('x-railway-request-id'), null);
  assert.equal(wsNon101.headers.get('server'), null);

  // 6. Config/build artifacts blocked at Edge Sinkhole (404)
  for (const cfgPath of ['/package.json', '/tsconfig.json', '/Dockerfile', '/wrangler.jsonc', '/_headers']) {
    const res = await handleEdgeShieldRequest(
      new Request(`https://app.dunukha.store${cfgPath}`),
      {},
      undefined,
      { fetchImpl: mockFetch, cache },
    );
    assert.equal(res.status, 404, `expected 404 for ${cfgPath}`);
  }
});
