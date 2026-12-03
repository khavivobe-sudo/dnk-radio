// Find why the Flutter app shows the splash but never paints.
//
// `flt-glass-pane` exists (the engine created its host element) but there are zero
// canvases, which means the renderer never initialised. That happens when CanvasKit
// loads but the WASM fails to instantiate, or when the first frame is never
// scheduled. This reports which modules were fetched, their sizes, and whether the
// CanvasKit global exists — the three facts that separate those causes.
import WebSocket from 'ws';

const URL = 'https://dnk-api-production.up.railway.app';
const list = await (await fetch('http://127.0.0.1:9222/json/list')).json();
const page = list.filter((t) => t.type === 'page').at(-1);

const ws = new WebSocket(page.webSocketDebuggerUrl, { perMessageDeflate: false });
await new Promise((res, rej) => {
  ws.once('open', res);
  ws.once('error', rej);
});

let id = 1;
const pending = new Map();
const fetched = [];
const consoleLines = [];

ws.on('message', (raw) => {
  const msg = JSON.parse(raw.toString());
  if (msg.id && pending.has(msg.id)) {
    const { resolve } = pending.get(msg.id);
    pending.delete(msg.id);
    resolve(msg.result);
    return;
  }
  if (msg.method === 'Network.responseReceived') {
    const r = msg.params.response;
    if (/canvaskit|main\.dart|skwasm|flutter_bootstrap|\.wasm/.test(r.url)) {
      fetched.push({
        url: r.url.replace(/^https?:\/\/[^/]+/, ''),
        status: r.status,
        mime: r.mimeType,
        enc: r.headers['content-encoding'] ?? r.headers['Content-Encoding'] ?? '',
      });
    }
  }
  if (msg.method === 'Runtime.exceptionThrown') {
    consoleLines.push('EXC: ' + (msg.params.exceptionDetails.exception?.description ?? msg.params.exceptionDetails.text).slice(0, 400));
  }
  if (msg.method === 'Runtime.consoleAPICalled' && ['error', 'warning'].includes(msg.params.type)) {
    const t = (msg.params.args || []).map((a) => a.value ?? a.description ?? '').join(' ');
    consoleLines.push(`[${msg.params.type}] ${String(t).slice(0, 400)}`);
  }
});

const send = (method, params = {}) =>
  new Promise((resolve) => {
    const myId = id++;
    pending.set(myId, { resolve });
    ws.send(JSON.stringify({ id: myId, method, params }));
  });

await send('Runtime.enable');
await send('Network.enable');
await send('Page.enable');
await send('Page.navigate', { url: URL });
await new Promise((r) => setTimeout(r, 25000));

const probe = await send('Runtime.evaluate', {
  expression: `(async () => {
    const out = {
      glass: Boolean(document.querySelector('flt-glass-pane')),
      canvases: document.querySelectorAll('canvas').length,
      flutterViews: document.querySelectorAll('flutter-view').length,
      hasCanvasKit: typeof window.CanvasKit !== 'undefined',
      hasFlutterLoader: Boolean(window._flutter && window._flutter.loader),
      configSet: Boolean(window.flutterConfiguration),
      // Ask the engine whether it reported a failure anywhere visible.
      domText: document.body.innerText.replace(/\\s+/g, ' ').slice(0, 200),
    };
    // Try loading CanvasKit from the same origin the way the engine would.
    try {
      const r = await fetch('canvaskit/canvaskit.js', { method: 'HEAD' });
      out.localCanvasKitStatus = r.status;
      out.localCanvasKitType = r.headers.get('content-type');
    } catch (e) {
      out.localCanvasKitStatus = 'FAIL: ' + e.message;
    }
    return JSON.stringify(out);
  })()`,
  returnByValue: true,
  awaitPromise: true,
});

console.log('--- state ---');
console.log(probe.result.value);
console.log('\n--- modules fetched ---');
for (const f of fetched.slice(0, 15)) console.log(`  ${f.status} ${f.url} (${f.mime}, enc=${f.enc || 'none'})`);
console.log('\n--- console ---');
for (const l of consoleLines.slice(0, 12)) console.log('  ' + l);

ws.close();
