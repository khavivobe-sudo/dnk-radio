// Wait for the Flutter app to paint, and report what it renders.
//
// The previous probe sampled 25 s after navigate and saw `flutter-view` created but
// no canvas. CanvasKit WASM instantiation on a first, cold load can take longer
// than that; this polls until a canvas appears or a timeout expires, then reports
// the visible text so a "loaded but blank" state is distinguishable from "still
// booting".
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
const errors = [];
ws.on('message', (raw) => {
  const msg = JSON.parse(raw.toString());
  if (msg.id && pending.has(msg.id)) {
    pending.get(msg.id)(msg.result);
    pending.delete(msg.id);
    return;
  }
  if (msg.method === 'Runtime.exceptionThrown') {
    errors.push((msg.params.exceptionDetails.exception?.description ?? msg.params.exceptionDetails.text).slice(0, 300));
  }
});

const send = (method, params = {}) =>
  new Promise((resolve) => {
    const myId = id++;
    pending.set(myId, resolve);
    ws.send(JSON.stringify({ id: myId, method, params }));
  });

await send('Runtime.enable');
await send('Page.enable');
await send('Page.navigate', { url: URL });

const started = Date.now();
for (let i = 0; i < 20; i++) {
  await new Promise((r) => setTimeout(r, 3000));
  const r = await send('Runtime.evaluate', {
    expression: `JSON.stringify({
      t: Math.round(performance.now()),
      canvases: document.querySelectorAll('canvas').length,
      text: document.body.innerText.replace(/\\s+/g,' ').trim().slice(0, 160),
      glass: Boolean(document.querySelector('flt-glass-pane')),
    })`,
    returnByValue: true,
  });
  const s = JSON.parse(r.result.value);
  const elapsed = ((Date.now() - started) / 1000).toFixed(0);
  console.log(`[${elapsed}s] canvases=${s.canvases} text="${s.text}"`);
  if (s.canvases > 0 && s.text.length > 20) {
    console.log('\nAPP PAINTED');
    break;
  }
}

console.log('\n--- exceptions ---');
if (errors.length === 0) console.log('  (none)');
for (const e of errors.slice(0, 10)) console.log('  ' + e);

ws.close();
