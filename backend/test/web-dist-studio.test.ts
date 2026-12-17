/**
 * End-to-end verification of the compiled DNK Radio Web Broadcast Studio (`web-dist/`)
 * served through the hardened Express server (`createRuntime`).
 */
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { after, before, test } from 'node:test';
import { startTestServer, type TestServer } from './helpers.ts';

const WEB_DIST_DIR = path.resolve(process.cwd(), '..', 'web-dist');

let server: TestServer;

before(async () => {
  server = await startTestServer({
    env: {
      SERVE_WEB: 'true',
      SERVE_WEB_DIR: WEB_DIST_DIR,
      SERVE_ADMIN_PORTAL: 'false',
    },
  });
});

after(async () => {
  await server.close();
});

test('Web Studio index.html serves with no-cache, strict CSP, zero inline scripts, and frozen bridges', async () => {
  const res = await fetch(`${server.baseUrl}/`);
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('cache-control'), 'no-cache');
  assert.equal(res.headers.get('x-frame-options'), 'DENY');
  assert.equal(res.headers.get('x-content-type-options'), 'nosniff');
  assert.equal(res.headers.get('cross-origin-opener-policy'), 'same-origin');
  const csp = res.headers.get('content-security-policy') || '';
  assert.match(csp, /frame-ancestors 'none'/);
  assert.match(csp, /connect-src[^;]*\bblob:/);
  assert.match(csp, /connect-src[^;]*\bdata:/);

  const html = await res.text();
  assert.match(html, /src="boot-config\.js"/);
  assert.match(html, /src="web-platform\.js"/);
  assert.match(html, /src="splash-hide\.js"/);
  // Strict CSP compliance: every <script> tag in index.html must carry src= and empty body
  const scripts = [...html.matchAll(/<script\b([^>]*)>([\s\S]*?)<\/script>/gi)];
  assert.ok(scripts.length >= 4, 'Expected external bootstrap scripts');
  for (const m of scripts) {
    assert.match(m[1], /\bsrc=/i, `Inline script without src found: ${m[0]}`);
    assert.equal(m[2].trim(), '', `Inline script body found: ${m[0]}`);
  }
});

test('web-platform.js, boot-config.js, splash-hide.js, download.html, manifest.json, main.dart.js, flutter*.js & *.part.js serve with no-cache', async () => {
  for (const file of ['boot-config.js', 'web-platform.js', 'splash-hide.js']) {
    const res = await fetch(`${server.baseUrl}/${file}`);
    assert.equal(res.status, 200, `Expected 200 for /${file}`);
    assert.equal(res.headers.get('cache-control'), 'no-cache', `Expected no-cache for /${file}`);
    assert.equal(res.headers.get('x-content-type-options'), 'nosniff');
    const body = await res.text();
    if (file === 'boot-config.js') {
      assert.match(body, /Object\.freeze\(\{ canvasKitBaseUrl: 'canvaskit\/' \}\)/);
    }
    if (file === 'web-platform.js') {
      assert.match(body, /Object\.freeze\(/);
      assert.match(body, /__dnkWebBridge/);
      assert.match(body, /mediaSession/);
    }
  }
  const partFile = fs
    .readdirSync(WEB_DIST_DIR)
    .find((f) => /^main\.dart\.js_\d+\.part\.js$/.test(f));
  assert.ok(partFile, 'Expected at least one main.dart.js_*.part.js chunk');
  for (const noCacheAsset of [
    'download.html',
    'index.html',
    'version.json',
    'manifest.json',
    'main.dart.js',
    'flutter.js',
    'flutter_bootstrap.js',
    'flutter_service_worker.js',
    partFile,
  ]) {
    const res = await fetch(`${server.baseUrl}/${noCacheAsset}`);
    assert.equal(res.status, 200, `Expected 200 for /${noCacheAsset}`);
    assert.equal(res.headers.get('cache-control'), 'no-cache', `Expected no-cache for /${noCacheAsset}`);
  }
});

test('PWA manifest.json is valid JSON with standalone desktop/mobile support and deep-link ?room= returns SPA shell', async () => {
  const manifestRes = await fetch(`${server.baseUrl}/manifest.json`);
  assert.equal(manifestRes.status, 200);
  const manifest = (await manifestRes.json()) as Record<string, unknown>;
  const versionRes = await fetch(`${server.baseUrl}/version.json`);
  assert.equal(versionRes.status, 200);
  const versionInfo = (await versionRes.json()) as Record<string, unknown>;
  assert.equal(manifest.version, versionInfo.version, 'manifest.json version must stay synced with version.json');
  assert.equal(manifest.version, '8.9.1');
  assert.equal(manifest.orientation, 'any');
  assert.ok(Array.isArray(manifest.shortcuts) && manifest.shortcuts.length >= 2);

  const fontManifestRes = await fetch(`${server.baseUrl}/assets/FontManifest.json`);
  assert.equal(fontManifestRes.status, 200);
  assert.match(fontManifestRes.headers.get('content-type') || '', /application\/json/);

  const deepLinkRes = await fetch(`${server.baseUrl}/?room=e5d66bc9-985d-492b`);
  assert.equal(deepLinkRes.status, 200);
  const html = await deepLinkRes.text();
  assert.match(html, /DNK RADIO/);
});

test('Static firewall continues blocking dotfiles, source maps, and detached admin-portal on web-dist', async () => {
  for (const bad of ['/.last_build_id', '/main.dart.js.map', '/backup.zip', '/admin-portal/']) {
    const res = await fetch(`${server.baseUrl}${bad}`);
    assert.equal(res.status, 404, `Expected 404 for ${bad}`);
  }
});

test('web-platform.js openTrustedExternal rejects path traversal, javascript:, and untrusted origins while allowing official links', async () => {
  const res = await fetch(`${server.baseUrl}/web-platform.js`);
  assert.equal(res.status, 200);
  const src = await res.text();

  const opened: string[] = [];
  const win: Record<string, unknown> = {
    location: { search: '?room=valid_room_8899', href: 'https://dnk-api-production.up.railway.app/?room=valid_room_8899', origin: 'https://dnk-api-production.up.railway.app' },
    history: { replaceState() {} },
    addEventListener() {},
    dispatchEvent() {},
    open(u: string) { opened.push(u); return null; },
  };
  const ctx = vm.createContext({
    window: win,
    document: { addEventListener() {}, querySelector() { return null; }, fullscreenElement: null, documentElement: {} },
    navigator: {},
    URL,
    URLSearchParams,
    CustomEvent: class {
      type: string;
      init?: unknown;
      constructor(type: string, init?: unknown) {
        this.type = type;
        this.init = init;
      }
    },
    Promise,
  });
  vm.runInContext(src, ctx);

  const bridge = win.__dnkWebBridge as {
    openTrustedExternal(u: string): boolean;
    consumeInitialRoomId(): string;
  };
  assert.ok(bridge && Object.isFrozen(bridge));
  assert.equal(bridge.consumeInitialRoomId(), 'valid_room_8899');
  assert.equal(bridge.openTrustedExternal('https://dunukha.store/'), true);
  assert.equal(bridge.openTrustedExternal('https://app.dunukha.store/'), true);
  assert.equal(bridge.openTrustedExternal('https://github.com/khavivobe-sudo/dnk-radio/releases/tag/v8.5.0'), true);
  assert.equal(bridge.openTrustedExternal('https://github.com/khavivobe-sudo/dnk-radio/../../attacker/evil'), false);
  assert.equal(bridge.openTrustedExternal('https://dunukha.store/..%2f@evil.com'), false);
  assert.equal(bridge.openTrustedExternal('http://dunukha.store/'), false);
  assert.equal(bridge.openTrustedExternal('https://evil.com/phish'), false);
  assert.equal(bridge.openTrustedExternal('javascript:alert(1)'), false);
  assert.equal(opened.length, 3);
});

test('web-platform.js Turnstile loader cleans failed script tags on error and cancels stale renders after destroy', async () => {
  const res = await fetch(`${server.baseUrl}/web-platform.js`);
  assert.equal(res.status, 200);
  const src = await res.text();

  const headChildren: Array<Record<string, unknown>> = [];
  const bodyChildren: Array<Record<string, unknown>> = [];
  const headObj = {
    appendChild(node: Record<string, unknown>) {
      node.parentNode = headObj;
      headChildren.push(node);
      return node;
    },
    removeChild(node: Record<string, unknown>) {
      const idx = headChildren.indexOf(node);
      if (idx >= 0) headChildren.splice(idx, 1);
      node.parentNode = null;
      return node;
    },
  };
  const bodyObj = {
    appendChild(node: Record<string, unknown>) {
      node.parentNode = bodyObj;
      bodyChildren.push(node);
      return node;
    },
    removeChild(node: Record<string, unknown>) {
      const idx = bodyChildren.indexOf(node);
      if (idx >= 0) bodyChildren.splice(idx, 1);
      node.parentNode = null;
      return node;
    },
  };

  const win: Record<string, unknown> = {
    location: { search: '', href: 'https://app.dunukha.store/', origin: 'https://app.dunukha.store' },
    history: { replaceState() {} },
    addEventListener() {},
    dispatchEvent() {},
    open() { return null; },
  };
  const ctx = vm.createContext({
    window: win,
    document: {
      head: headObj,
      body: bodyObj,
      addEventListener() {},
      createElement(tag: string) {
        const attrs = new Map<string, string>();
        return {
          tagName: tag.toUpperCase(),
          style: {},
          setAttribute(k: string, v: string) { attrs.set(k, v); },
          getAttribute(k: string) { return attrs.get(k) ?? null; },
        };
      },
      querySelector(sel: string) {
        if (sel === 'script[data-dnk-turnstile="1"]') {
          return headChildren.find((n) => typeof n.getAttribute === 'function' && (n.getAttribute as (k: string) => string | null)('data-dnk-turnstile') === '1') ?? null;
        }
        return null;
      },
      fullscreenElement: null,
      documentElement: {},
    },
    navigator: {},
    URL,
    URLSearchParams,
    CustomEvent: class {
      type: string;
      init?: unknown;
      constructor(type: string, init?: unknown) {
        this.type = type;
        this.init = init;
      }
    },
    Promise,
    setTimeout,
    clearTimeout,
  });
  vm.runInContext(src, ctx);

  const bridge = win.__dnkWebBridge as {
    renderTurnstile(siteKey: string, action: string): Promise<boolean>;
    destroyTurnstile(): void;
  };

  // 1. Transient script error must remove the failed <script> tag and allow clean retry
  const firstAttempt = bridge.renderTurnstile('0x4AAAAAAGnaO2AjqL0GizQG', 'login');
  assert.equal(headChildren.length, 1);
  (headChildren[0].onerror as () => void)();
  assert.equal(await firstAttempt, false);
  assert.equal(headChildren.length, 0, 'failed turnstile <script> must be removed so retry never hangs');

  // 2. destroyTurnstile() during pending script load must cancel stale mount (no ghost #dnk-turnstile-host)
  const secondAttempt = bridge.renderTurnstile('0x4AAAAAAGnaO2AjqL0GizQG', 'login');
  assert.equal(headChildren.length, 1);
  bridge.destroyTurnstile();
  win.turnstile = { render: () => 'w1', remove() {}, reset() {} };
  (headChildren[0].onload as () => void)();
  assert.equal(await secondAttempt, false);
  assert.equal(bodyChildren.length, 0, 'destroyed turnstile call must not mount ghost host element');

  // 3. Subsequent clean render succeeds now that window.turnstile is loaded
  const thirdAttempt = await bridge.renderTurnstile('0x4AAAAAAGnaO2AjqL0GizQG', 'register');
  assert.equal(thirdAttempt, true);
  assert.equal(bodyChildren.length, 1);
});

test('Compiled web-dist uses clean single-column layout (zero sidebars/toolbar), zero room enter/exit/footstep SFX, and zero admin leaks', async () => {
  const indexHtml = fs.readFileSync(path.join(WEB_DIST_DIR, 'index.html'), 'utf8');
  const mainJs = fs.readFileSync(path.join(WEB_DIST_DIR, 'main.dart.js'), 'utf8');
  const webPlatformJs = fs.readFileSync(path.join(WEB_DIST_DIR, 'web-platform.js'), 'utf8');
  const partFiles = fs
    .readdirSync(WEB_DIST_DIR)
    .filter((f) => /^main\.dart\.js_\d+\.part\.js$/.test(f))
    .sort();
  assert.ok(
    partFiles.length >= 4,
    `Expected true Dart deferred code splitting (>=4 main.dart.js_*.part.js chunks), found ${partFiles.length}`,
  );
  const partsCombined = partFiles
    .map((f) => fs.readFileSync(path.join(WEB_DIST_DIR, f), 'utf8'))
    .join('\n');
  const combined = `${indexHtml}\n${webPlatformJs}\n${mainJs}\n${partsCombined}`;

  // 1. Legacy 3-column desktop sidebars & studio toolbar must be 100% gone
  for (const removedUi of [
    'RADAR PHÒNG TRỰC TUYẾN',
    'NHỊP SÂN KHẤU VỪA QUA',
    'ĐIỀU HƯỚNG & KHÁM PHÁ',
    '5 THỜI KHẮC ÁNH SÁNG',
    '8 BẢNG MÀU NHẤN STUDIO',
    'ÂM THANH & HIỆU ỨNG',
    'BÀN ĐIỀU KHIỂN PHÒNG LIVE',
    'Phím tắt Web Broadcast Studio',
  ]) {
    assert.equal(
      combined.includes(removedUi),
      false,
      `Legacy sidebar/studio string still present in web-dist: ${removedUi}`,
    );
  }

  // 2. Clean centered desktop stage key & v8.9.x release label compiled into bundle
  assert.match(
    indexHtml,
    /v8\.9\.\d+/,
    'Expected v8.9.x release label in web-dist/index.html',
  );
  assert.equal(
    mainJs.includes('web-clean-stage-frame'),
    true,
    'Expected clean single-column desktop frame marker in web-dist/main.dart.js',
  );
  // Anti-RE: zero source-map files shipped inside web-dist/
  const walkMaps = (dir: string): string[] => {
    const out: string[] = [];
    for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, ent.name);
      if (ent.isDirectory()) out.push(...walkMaps(full));
      else if (ent.name.endsWith('.map')) out.push(full);
    }
    return out;
  };
  assert.deepEqual(walkMaps(WEB_DIST_DIR), [], 'Source map (.map) files must not ship in web-dist/');

  // 2b. Studio Gift Audio Compression: 20 studio .m4a (<1.8 MB total), ZERO legacy .wav bloat
  const giftAudioDir = path.join(WEB_DIST_DIR, 'assets', 'assets', 'gifts', 'audio');
  assert.equal(fs.existsSync(giftAudioDir), true, 'Expected gifts/audio directory in web-dist');
  const giftAudioEntries = fs.readdirSync(giftAudioDir);
  const legacyWavs = giftAudioEntries.filter((f) => f.toLowerCase().endsWith('.wav'));
  assert.deepEqual(legacyWavs, [], `Legacy .wav bloat must not ship in web-dist: ${legacyWavs.join(', ')}`);
  const m4aFiles = giftAudioEntries.filter((f) => f.toLowerCase().endsWith('.m4a'));
  assert.equal(m4aFiles.length, 20, `Expected exactly 20 compressed .m4a gift audio files, found ${m4aFiles.length}`);
  const m4aTotalBytes = m4aFiles.reduce(
    (sum, f) => sum + fs.statSync(path.join(giftAudioDir, f)).size,
    0,
  );
  assert.ok(
    m4aTotalBytes > 100_000 && m4aTotalBytes < 1_800_000,
    `Expected compressed 20x .m4a total between 100KB and 1.8MB, got ${m4aTotalBytes}`,
  );

  // 3. Zero room enter/exit/footstep/door audio assets or JS triggers in web-dist
  for (const forbiddenSfx of [
    'footstep',
    'playRoomEnter',
    'playRoomLeave',
    'playRoomExit',
    'room_enter.wav',
    'room_exit.wav',
  ]) {
    assert.equal(
      combined.toLowerCase().includes(forbiddenSfx.toLowerCase()),
      false,
      `Unexpected room enter/exit/footstep SFX reference in web-dist: ${forbiddenSfx}`,
    );
  }
  const webHtmlAndJs = `${indexHtml}\n${webPlatformJs}`.toLowerCase();
  for (const forbiddenWebSfx of ['ui_paper', 'door_open', 'footstep']) {
    assert.equal(
      webHtmlAndJs.includes(forbiddenWebSfx),
      false,
      `Unexpected web audio SFX reference in web-dist HTML/JS: ${forbiddenWebSfx}`,
    );
  }
  assert.equal(
    indexHtml.toLowerCase().includes('audiocontext'),
    false,
    'Unexpected audiocontext reference in web-dist index.html',
  );
  const assetsAudioDir = path.join(WEB_DIST_DIR, 'assets', 'assets', 'audio');
  if (fs.existsSync(assetsAudioDir)) {
    const audioFiles = fs.readdirSync(assetsAudioDir).map((f) => f.toLowerCase());
    for (const f of audioFiles) {
      assert.equal(
        /(footstep|step|door|ui_paper|room_enter|room_exit|enter_room|leave_room)/.test(f),
        false,
        `Unexpected enter/exit/footstep/door audio asset shipped in web-dist: ${f}`,
      );
    }
  }
  for (const manifestFile of ['AssetManifest.json', 'AssetManifest.bin.json']) {
    const manifestPath = path.join(WEB_DIST_DIR, 'assets', manifestFile);
    if (fs.existsSync(manifestPath)) {
      const manifestRaw = fs.readFileSync(manifestPath, 'utf8').toLowerCase();
      assert.equal(manifestRaw.includes('ui_paper'), false, `ui_paper still in ${manifestFile}`);
      assert.equal(manifestRaw.includes('door_open'), false, `door_open still in ${manifestFile}`);
      assert.equal(manifestRaw.includes('footstep'), false, `footstep still in ${manifestFile}`);
    }
  }

  // 4. Hard 5-Layer Admin Isolation: ZERO forbidden admin identifiers or service secrets in web-dist
  for (const forbiddenAdmin of ['thuyduy', 'chubosua', 'QA_AUTO_LOGIN', 'SUPABASE_SERVICE_ROLE_KEY', 'ADMIN_PORTAL_JWT_SECRET']) {
    assert.equal(
      combined.toLowerCase().includes(forbiddenAdmin.toLowerCase()),
      false,
      `Forbidden admin identifier/secret leaked into web-dist: ${forbiddenAdmin}`,
    );
  }
});
