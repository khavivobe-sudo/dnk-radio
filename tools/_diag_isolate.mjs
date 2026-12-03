// Determine whether the Dart isolate is running at all.
//
// The deployed bundle matches the local build and contains the watchdog, yet the
// watchdog never fires and no canvas appears. Two possibilities:
//   a) Dart never starts executing (module load / wasm instantiation stalls)
//   b) Dart starts but blocks synchronously before the event loop can run timers
//
// A synchronous block inside Dart would also freeze a `setInterval` we install from
// outside. This installs one before navigating and reports whether it keeps ticking,
// which cleanly separates (a) from (b).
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
const reqs = [];
ws.on('message', (raw) => {
  const msg = JSON.parse(raw.toString());
  if (msg.id && pending.has(msg.id)) {
    pending.get(msg.id)(msg.result);
    pending.delete(msg.id);
    return;
  }
  if (msg.method === 'Network.responseReceived') {
    const r = msg.params.response;
    if (/\.(js|wasm)(\?|$)/.test(r.url) || r.url.endsWith('/')) {
      reqs.push(`${r.status} ${r.url.replace(/^https?:\/\/[^/]+/, '') || '/'}`);
    }
  }
});

const send = (method, params = {}) =>
  new Promise((resolve) => {
    const myId = id++;
    pending.set(myId, resolve);
    ws.send(JSON.stringify({ id: myId, method, params }));
  });

await send('Runtime.enable');
await send('Network.enable');
await send('Page.enable');

// Install the tick counter BEFORE the app's own script can block.
await send('Page.addScriptToEvaluateOnNewDocument', {
  source: `
    window.__ticks = 0;
    window.__dartStarted = false;
    setInterval(() => { window.__ticks++; }, 250);
    // Flutter sets these globals during boot; watching them tells us how far it got.
    Object.defineProperty(window, '__probe', {
      get() {
        return JSON.stringify({
          ticks: window.__ticks,
          hasCanvasKit: typeof window.CanvasKit !== 'undefined',
          hasFlutterLoader: Boolean(window._flutter && window._flutter.loader),
          config: window.flutterConfiguration || null,
          canvases: document.querySelectorAll('canvas').length,
          glassChildren: document.querySelector('flt-glass-pane')
            ? document.querySelector('flt-glass-pane').children.length : -1,
        });
      },
      configurable: true,
    });
  `,
});

await send('Page.navigate', { url: URL });

for (let i = 1; i <= 10; i++) {
  await new Promise((r) => setTimeout(r, 4000));
  const p = await send('Runtime.evaluate', { expression: 'window.__probe', returnByValue: true });
  console.log(`[${i * 4}s] ${p.result.value}`);
}

console.log('\n--- resources ---');
for (const r of reqs.slice(0, 20)) console.log('  ' + r);

ws.close();
