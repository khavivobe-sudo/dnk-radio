/**
 * Simulates what a REMOTE user's browser actually does when they open the
 * hosted web app. This is the check that was missing the first time: the bundle
 * had been compiled with `BASE_API_URL=http://localhost:8090`, which only works
 * on the developer's own laptop.
 *
 * Steps, exactly like the SPA:
 *   1. GET /                      → HTML shell
 *   2. GET /main.dart.js          → the compiled app
 *   3. Assert the bundle contains NO localhost endpoint baked in as a default.
 *   4. Call /api/v1/health and /api/v1/gifts/catalog on the SAME ORIGIN the app
 *      would use (this is what `same-origin` resolves to in the browser).
 *   5. Open the Socket.IO handshake at /rt on the same origin.
 */
const BASE = process.env.DNK_BASE ?? 'https://app.dnkradio.workers.dev';

let failures = 0;
function check(name, ok, detail = '') {
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${detail ? ' — ' + detail : ''}`);
  if (!ok) failures += 1;
}

async function main() {
  console.log(`Remote-user simulation against ${BASE}\n`);

  // 1) HTML shell
  const index = await fetch(`${BASE}/`);
  const html = await index.text();
  check('GET / returns 200', index.status === 200, `status=${index.status}`);
  check('shell references flutter_bootstrap.js', html.includes('flutter_bootstrap'));

  // 2) compiled app
  const jsRes = await fetch(`${BASE}/main.dart.js`);
  const js = await jsRes.text();
  check('GET /main.dart.js returns 200', jsRes.status === 200,
    `${(js.length / 1024 / 1024).toFixed(1)} MB`);

  // 3) the critical assertion — a remote browser must not see a laptop-only URL
  const hasLocalhost8090 = js.includes('localhost:8090');
  const sameOriginCount = (js.match(/same-origin/g) ?? []).length;
  check(
    'bundle does NOT bake in localhost:8090',
    !hasLocalhost8090,
    hasLocalhost8090 ? 'FOUND — remote users would break' : 'clean',
  );
  check('bundle uses the same-origin sentinel', sameOriginCount > 0, `x${sameOriginCount}`);

  // 4) same-origin REST calls (exactly what the SPA will do)
  const health = await fetch(`${BASE}/api/v1/health`);
  const healthBody = await health.json();
  check('same-origin /api/v1/health', health.status === 200 && healthBody.ok === true,
    `db=${healthBody.db}`);

  const catalog = await fetch(`${BASE}/api/v1/gifts/catalog`);
  const catalogBody = await catalog.json();
  const items = catalogBody.items ?? [];
  check('same-origin /api/v1/gifts/catalog', catalog.status === 200, `${items.length} gifts`);
  const painted = items.filter((g) => g.painted === true).length;
  check('catalog includes the 5 painted gifts', painted === 5, `painted=${painted}`);

  // 5) socket handshake on the same origin
  const { io } = await import('socket.io-client');
  const socketResult = await new Promise((resolve) => {
    const s = io(BASE, {
      path: '/rt',
      transports: ['websocket'],
      reconnection: false,
      forceNew: true,
      auth: { token: 'invalid-on-purpose' },
    });
    const timer = setTimeout(() => {
      s.close();
      resolve({ ok: false, why: 'timeout' });
    }, 15000);
    // Reaching the server proves the WS path works; the server correctly
    // rejects the bogus token, which is the expected outcome.
    s.on('connect', () => {
      clearTimeout(timer);
      s.close();
      resolve({ ok: true, why: 'connected (token rejected later as expected)' });
    });
    s.on('connect_error', (err) => {
      clearTimeout(timer);
      s.close();
      const msg = String(err?.message ?? err);
      // UNAUTHORIZED here means we DID reach the socket server.
      resolve({ ok: msg.includes('UNAUTHORIZED'), why: msg });
    });
  });
  check('WebSocket /rt reachable from the internet', socketResult.ok, socketResult.why);

  // 6) the APK download link must work for a phone
  const apkHead = await fetch(`${BASE}/dnk-radio-v3.4.0.apk`, { method: 'HEAD' });
  check('APK download URL reachable', apkHead.status === 200, `status=${apkHead.status}`);

  console.log(`\n${failures === 0 ? 'ALL REMOTE-USER CHECKS PASSED' : failures + ' CHECK(S) FAILED'}`);
  process.exit(failures === 0 ? 0 : 1);
}

main().catch((e) => {
  console.error('CRASH:', e?.message ?? e);
  process.exit(1);
});
