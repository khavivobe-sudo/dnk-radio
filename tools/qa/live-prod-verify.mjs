import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { createServer } from 'node:net';
import os from 'node:os';
import path from 'node:path';

const PROD_BASE = (process.env.PROD_BASE || 'https://app.dunukha.store').replace(/\/+$/, '');
const EXPECTED_VERSION = (process.env.EXPECTED_VERSION || '').trim();
const EXPECTED_BUILD = (process.env.EXPECTED_BUILD || '').trim();
const CHROME_PATH = process.env.CHROME_PATH || 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';

const results = [];
function pass(name, detail = '') {
  results.push({ name, ok: true, detail });
  console.log(`[PASS] ${name}${detail ? ` — ${detail}` : ''}`);
}
function fail(name, err) {
  const msg = err instanceof Error ? err.message : String(err);
  results.push({ name, ok: false, detail: msg });
  console.error(`[FAIL] ${name} — ${msg}`);
}

async function getFreePort() {
  return new Promise((resolve, reject) => {
    const srv = createServer();
    srv.unref();
    srv.on('error', reject);
    srv.listen(0, '127.0.0.1', () => {
      const addr = srv.address();
      const port = typeof addr === 'object' && addr ? addr.port : 0;
      srv.close(() => resolve(port));
    });
  });
}

async function fetchCheck(reqPath, { method = 'GET', headers = {} } = {}) {
  const res = await fetch(`${PROD_BASE}${reqPath}`, {
    method,
    headers,
    signal: AbortSignal.timeout(20_000),
  });
  const text = method === 'HEAD' ? '' : await res.text();
  return { status: res.status, headers: res.headers, text };
}

async function runBrowserShellCheck() {
  const port = await getFreePort();
  const userDataDir = mkdtempSync(path.join(os.tmpdir(), 'dnk-qa-chrome-'));
  const chrome = spawn(
    CHROME_PATH,
    [
      '--headless=new',
      '--disable-gpu',
      '--no-sandbox',
      '--disable-dev-shm-usage',
      `--remote-debugging-port=${port}`,
      `--user-data-dir=${userDataDir}`,
      'about:blank',
    ],
    { stdio: ['ignore', 'ignore', 'ignore'] },
  );

  let ws = null;
  try {
    let wsUrl = '';
    const deadline = Date.now() + 15_000;
    while (Date.now() < deadline) {
      try {
        const listRes = await fetch(`http://127.0.0.1:${port}/json/list`, { signal: AbortSignal.timeout(1500) });
        if (listRes.ok) {
          const targets = await listRes.json();
          const pageTarget = targets.find((t) => t.type === 'page' && t.webSocketDebuggerUrl);
          if (pageTarget) {
            wsUrl = pageTarget.webSocketDebuggerUrl;
            break;
          }
        }
      } catch {
        // retry
      }
      await new Promise((r) => setTimeout(r, 250));
    }
    assert.ok(wsUrl, 'Headless Chrome CDP target did not open');

    ws = new WebSocket(wsUrl);
    await new Promise((resolve, reject) => {
      const t = setTimeout(() => reject(new Error('CDP WebSocket open timeout')), 10_000);
      ws.addEventListener('open', () => {
        clearTimeout(t);
        resolve();
      });
      ws.addEventListener('error', (err) => {
        clearTimeout(t);
        reject(err);
      });
    });

    let nextId = 1;
    const pending = new Map();
    const consoleErrors = [];
    const pageExceptions = [];
    const failedAssets = [];
    const deferredEvents = [];

    ws.addEventListener('message', (ev) => {
      const msg = JSON.parse(String(ev.data));
      if (msg.id !== undefined) {
        const cb = pending.get(msg.id);
        if (cb) {
          pending.delete(msg.id);
          if (msg.error) cb.reject(new Error(msg.error.message || JSON.stringify(msg.error)));
          else cb.resolve(msg.result);
        }
        return;
      }
      if (msg.method === 'Runtime.consoleAPICalled') {
        const type = msg.params?.type;
        const text = (msg.params?.args ?? [])
          .map((a) => a.value ?? a.description ?? '')
          .join(' ')
          .trim();
        if (/DeferredLoadException|Không tải được/i.test(text)) {
          deferredEvents.push(`console:${type}: ${text}`);
        }
        if (type === 'error') {
          consoleErrors.push(text);
        }
      } else if (msg.method === 'Runtime.exceptionThrown') {
        const ex = msg.params?.exceptionDetails;
        const text = ex?.exception?.description || ex?.text || JSON.stringify(ex);
        if (/DeferredLoadException/i.test(text)) deferredEvents.push(`exception: ${text}`);
        pageExceptions.push(text);
      } else if (msg.method === 'Log.entryAdded') {
        const entry = msg.params?.entry;
        if (entry?.level === 'error') {
          const txt = `${entry.source || 'log'}: ${entry.text || ''} (${entry.url || ''})`;
          if (/DeferredLoadException/i.test(txt)) deferredEvents.push(txt);
          consoleErrors.push(txt);
        }
      } else if (msg.method === 'Network.responseReceived') {
        const resp = msg.params?.response;
        if (resp && resp.status >= 400 && /dunukha\.store/i.test(resp.url || '')) {
          failedAssets.push(`${resp.status} ${resp.url}`);
        }
      } else if (msg.method === 'Network.loadingFailed') {
        const errText = msg.params?.errorText || 'loadingFailed';
        if (!/ERR_ABORTED/i.test(errText)) {
          failedAssets.push(`failed:${errText}`);
        }
      }
    });

    const cdp = (method, params = {}) =>
      new Promise((resolve, reject) => {
        const id = nextId++;
        const t = setTimeout(() => {
          pending.delete(id);
          reject(new Error(`CDP timeout on ${method}`));
        }, 15_000);
        pending.set(id, {
          resolve: (res) => {
            clearTimeout(t);
            resolve(res);
          },
          reject: (err) => {
            clearTimeout(t);
            reject(err);
          },
        });
        ws.send(JSON.stringify({ id, method, params }));
      });

    await cdp('Page.enable');
    await cdp('Runtime.enable');
    await cdp('Log.enable');
    await cdp('Network.enable');

    await cdp('Page.navigate', { url: `${PROD_BASE}/#/shell` });

    // Wait up to 20s for Flutter bootstrap & deferred shell load to settle
    let domState = null;
    const settleEnd = Date.now() + 20_000;
    while (Date.now() < settleEnd) {
      await new Promise((r) => setTimeout(r, 1500));
      const evalRes = await cdp('Runtime.evaluate', {
        expression: `(() => {
          const text = (document.body && document.body.innerText) ? document.body.innerText : '';
          const hasFlutter = Boolean(document.querySelector('flutter-view, flt-glass-pane, canvas'));
          const hash = location.hash || '';
          const title = document.title || '';
          return { hasFlutter, hash, title, textLen: text.length, hasDeferredErr: /DeferredLoadException|Không tải được/i.test(text), sample: text.slice(0, 200) };
        })()`,
        returnByValue: true,
      });
      domState = evalRes?.result?.value;
      if (domState?.hasFlutter && Date.now() > settleEnd - 12_000) {
        // Give deferred chunks a few extra seconds to settle after Flutter mounts
        await new Promise((r) => setTimeout(r, 4000));
        const finalEval = await cdp('Runtime.evaluate', {
          expression: `(() => {
            const text = (document.body && document.body.innerText) ? document.body.innerText : '';
            const hasFlutter = Boolean(document.querySelector('flutter-view, flt-glass-pane, canvas'));
            return { hasFlutter, hash: location.hash || '', textLen: text.length, hasDeferredErr: /DeferredLoadException|Không tải được/i.test(text), sample: text.slice(0, 200) };
          })()`,
          returnByValue: true,
        });
        domState = finalEval?.result?.value;
        break;
      }
    }

    assert.ok(domState?.hasFlutter, `Flutter view did not mount on /#/shell: ${JSON.stringify(domState)}`);
    assert.equal(domState.hasDeferredErr, false, `Deferred load error in DOM: ${domState.sample}`);
    assert.equal(deferredEvents.length, 0, `DeferredLoadException events: ${deferredEvents.join(' | ')}`);
    assert.equal(pageExceptions.length, 0, `Uncaught exceptions: ${pageExceptions.join(' | ')}`);
    assert.equal(consoleErrors.length, 0, `Console errors: ${consoleErrors.join(' | ')}`);
    assert.equal(failedAssets.length, 0, `Failed first-party network assets: ${failedAssets.join(' | ')}`);

    pass(
      '7. Browser load check on /#/shell',
      `hasFlutter=true, hash=${domState.hash}, consoleErrors=0, exceptions=0, deferredErrors=0, failedAssets=0`,
    );
  } finally {
    try {
      ws?.close();
    } catch {
      // ignore
    }
    if (chrome.pid) {
      await new Promise((resolve) => {
        const killer = spawn('taskkill', ['/F', '/T', '/PID', String(chrome.pid)], { stdio: 'ignore' });
        killer.once('exit', () => resolve());
        setTimeout(resolve, 2000);
      });
    }
    try {
      rmSync(userDataDir, { recursive: true, force: true, maxRetries: 6, retryDelay: 250 });
    } catch {
      // best-effort temp profile cleanup on Windows
    }
  }
}

async function main() {
  console.log(`Verifying LIVE production at ${PROD_BASE}${EXPECTED_VERSION ? ` (expected v${EXPECTED_VERSION}+${EXPECTED_BUILD || '*'})` : ''}`);

  try {
    // 1. /version.json
    const verRes = await fetchCheck('/version.json');
    assert.equal(verRes.status, 200, `/version.json HTTP ${verRes.status}`);
    assert.match(verRes.headers.get('cache-control') || '', /no-cache/i, '/version.json Cache-Control');
    assert.equal((verRes.headers.get('x-dnk-edge-cache') || '').toUpperCase(), 'BYPASS', '/version.json Edge cache');
    const verJson = JSON.parse(verRes.text);
    if (EXPECTED_VERSION) assert.equal(verJson.version, EXPECTED_VERSION, `version mismatch: ${verRes.text}`);
    if (EXPECTED_BUILD) assert.equal(String(verJson.build_number), EXPECTED_BUILD, `build_number mismatch: ${verRes.text}`);
    pass('1. /version.json', `v${verJson.version}+${verJson.build_number} (no-cache, BYPASS)`);

    // 2. /api/v1/config
    const cfgRes = await fetchCheck('/api/v1/config');
    assert.equal(cfgRes.status, 200, `/api/v1/config HTTP ${cfgRes.status}`);
    const cfg = JSON.parse(cfgRes.text);
    assert.equal(cfg.features?.livekit, true, 'features.livekit should be true');
    assert.equal(cfg.demoTopupEnabled, false, 'demoTopupEnabled must be false in prod');
    assert.ok(Array.isArray(cfg.gifts) && cfg.gifts.length >= 20, `expected 20 gifts, got ${cfg.gifts?.length}`);
    pass('2. /api/v1/config', `livekit=true, gifts=${cfg.gifts.length}, demoTopupEnabled=false`);

    // 3. /health/deep
    const healthRes = await fetchCheck('/health/deep');
    assert.equal(healthRes.status, 200, `/health/deep HTTP ${healthRes.status}`);
    const health = JSON.parse(healthRes.text);
    assert.equal(health.status, 'ok', `health status: ${healthRes.text}`);
    pass('3. /health/deep', `status=ok (${health.at})`);

    // 4. /download.html + GitHub APK URL HTTP 200
    const dlRes = await fetchCheck('/download.html');
    assert.equal(dlRes.status, 200, `/download.html HTTP ${dlRes.status}`);
    assert.match(dlRes.headers.get('cache-control') || '', /no-cache/i, '/download.html Cache-Control');
    assert.equal((dlRes.headers.get('x-dnk-edge-cache') || '').toUpperCase(), 'BYPASS', '/download.html Edge cache');
    const apkMatch = dlRes.text.match(/https:\/\/github\.com\/[^\s"'<>]+\.apk/);
    assert.ok(apkMatch, 'No GitHub APK URL found in /download.html');
    const apkUrl = apkMatch[0];
    if (EXPECTED_VERSION) {
      assert.ok(apkUrl.includes(EXPECTED_VERSION), `APK URL ${apkUrl} does not match expected v${EXPECTED_VERSION}`);
    }
    const apkHead = await fetch(apkUrl, { method: 'HEAD', redirect: 'follow', signal: AbortSignal.timeout(20_000) });
    assert.equal(apkHead.status, 200, `GitHub APK HEAD ${apkUrl} returned ${apkHead.status}`);
    const apkBytes = Number(apkHead.headers.get('content-length') || 0);
    assert.ok(apkBytes > 10_000_000, `Unexpected APK size: ${apkBytes}`);
    pass('4. /download.html + GitHub APK HTTP 200', `${apkUrl} (${(apkBytes / (1024 * 1024)).toFixed(2)} MB)`);

    // 5. main.dart.js & *.part.js & flutter_bootstrap.js & index.html cache headers
    const edgeBypassAssets = [
      '/',
      '/index.html',
      '/manifest.json',
      '/flutter_bootstrap.js',
      '/flutter_service_worker.js',
      '/main.dart.js',
      '/main.dart.js_1.part.js',
      '/main.dart.js_3.part.js',
    ];
    const assetSummary = [];
    for (const p of edgeBypassAssets) {
      const r = await fetchCheck(p, { method: 'HEAD' });
      assert.equal(r.status, 200, `${p} returned ${r.status}`);
      assert.match(r.headers.get('cache-control') || '', /no-cache/i, `${p} missing Cache-Control: no-cache`);
      assert.equal((r.headers.get('x-dnk-edge-cache') || '').toUpperCase(), 'BYPASS', `${p} missing X-DNK-Edge-Cache: BYPASS`);
      assetSummary.push(`${p}:200`);
    }
    pass('5. Unhashed JS/HTML Cache-Control: no-cache & BYPASS', assetSummary.join(', '));

    // 6. Edge security isolation (.map 404, hotlink 403, .env 403/404)
    const mapRes = await fetchCheck('/main.dart.js.map', { method: 'HEAD' });
    assert.equal(mapRes.status, 404, `expected 404 for .map, got ${mapRes.status}`);
    const hotlinkRes = await fetchCheck('/main.dart.js', {
      method: 'HEAD',
      headers: { Referer: 'https://evil-leecher.example/', 'Sec-Fetch-Site': 'cross-site' },
    });
    assert.equal(hotlinkRes.status, 403, `expected 403 for cross-site hotlink, got ${hotlinkRes.status}`);
    const envRes = await fetchCheck('/.env', { method: 'HEAD' });
    assert.ok(envRes.status === 403 || envRes.status === 404, `expected 403/404 for /.env, got ${envRes.status}`);
    pass('6. Live Edge WAF & isolation', '.map=404, hotlink=403, .env=' + envRes.status);

    // 7. Browser load check on /#/shell
    await runBrowserShellCheck();
  } catch (err) {
    fail('Live Production Verify', err);
  }

  const failed = results.filter((r) => !r.ok);
  console.log(`\nSUMMARY: ${results.length - failed.length}/${results.length} checks passed`);
  process.exit(failed.length === 0 ? 0 : 1);
}

main();
