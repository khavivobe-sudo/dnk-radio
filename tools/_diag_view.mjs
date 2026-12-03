// Inspect the Flutter view's internals after the app has booted.
//
// Evidence so far: `/api/v1/config` is requested and returns 200, so Dart is running
// and the widget tree is building. Yet `document.querySelectorAll('canvas')` is 0
// and the splash overlay is still visible. That combination points at either the
// splash overlay never being removed, or the renderer mounting into a shadow root
// that a plain `querySelectorAll` cannot see.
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
ws.on('message', (raw) => {
  const msg = JSON.parse(raw.toString());
  if (msg.id && pending.has(msg.id)) {
    pending.get(msg.id)(msg.result);
    pending.delete(msg.id);
  }
});

const send = (method, params = {}) =>
  new Promise((resolve) => {
    const myId = id++;
    pending.set(myId, resolve);
    ws.send(JSON.stringify({ id: myId, method, params }));
  });

await send('Runtime.enable');
await send('Page.navigate', { url: URL });
await new Promise((r) => setTimeout(r, 25000));

const probe = await send('Runtime.evaluate', {
  expression: `(() => {
    const out = {};
    const fv = document.querySelector('flutter-view');
    out.flutterViewFound = Boolean(fv);
    if (fv) {
      out.flutterViewChildren = [...fv.children].map((c) => c.tagName.toLowerCase());
      out.hasShadowRoot = Boolean(fv.shadowRoot);
      if (fv.shadowRoot) {
        out.shadowChildren = [...fv.shadowRoot.children].map((c) => c.tagName.toLowerCase());
        out.shadowCanvases = fv.shadowRoot.querySelectorAll('canvas').length;
      }
      out.innerCanvases = fv.querySelectorAll('canvas').length;
      out.innerHTML = fv.innerHTML.slice(0, 300);
    }

    // The splash overlay is a plain <div id="loading"> in index.html. If Flutter is
    // running, it should have been removed or given class "hidden" on first frame.
    const loading = document.getElementById('loading');
    out.loadingPresent = Boolean(loading);
    out.loadingClass = loading ? loading.className : null;
    out.loadingDisplay = loading ? getComputedStyle(loading).display : null;
    out.loadingOpacity = loading ? getComputedStyle(loading).opacity : null;

    // Flutter's own element tree, regardless of shadow boundaries.
    out.allCustomElements = [...document.querySelectorAll('*')]
      .map((e) => e.tagName.toLowerCase())
      .filter((t) => t.includes('-'))
      .slice(0, 15);

    // Did the first frame ever fire?
    out.firstFrameFired = Boolean(window.__flutterFirstFrame);
    return JSON.stringify(out);
  })()`,
  returnByValue: true,
});

console.log(JSON.stringify(JSON.parse(probe.result.value), null, 2));

await send('Page.captureScreenshot', { format: 'png' }).then(async (r) => {
  const { writeFileSync } = await import('node:fs');
  writeFileSync('C:\\Users\\dunuk\\prod-state.png', Buffer.from(r.data, 'base64'));
  console.log('\nscreenshot: C:\\Users\\dunuk\\prod-state.png');
});

ws.close();
