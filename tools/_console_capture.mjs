// Capture the browser console during a production page load.
//
// The earlier diagnostics instrumented `console` from inside the page, which runs
// too late: Flutter's bootstrap script executes before that code and any error it
// throws is already gone. CDP's Runtime domain reports console messages and
// uncaught exceptions as they happen, regardless of when the page was opened, so
// this is the only reliable way to see a boot failure.
import WebSocket from 'ws';

const URL = process.argv.find((a) => a.startsWith('--url='))?.slice(6) ?? 'https://dnk-api-production.up.railway.app';
const CDP = 'http://127.0.0.1:9222';

const list = await (await fetch(`${CDP}/json/list`)).json();
const page = list.filter((t) => t.type === 'page').at(-1);

const ws = new WebSocket(page.webSocketDebuggerUrl, { perMessageDeflate: false });
await new Promise((res, rej) => {
  ws.once('open', res);
  ws.once('error', rej);
});

let id = 1;
const pending = new Map();
const logs = [];
const failures = [];

ws.on('message', (raw) => {
  const msg = JSON.parse(raw.toString());

  if (msg.id && pending.has(msg.id)) {
    const { resolve, reject } = pending.get(msg.id);
    pending.delete(msg.id);
    msg.error ? reject(new Error(JSON.stringify(msg.error))) : resolve(msg.result);
    return;
  }

  // Console output (console.error/warn/log and browser-level errors).
  if (msg.method === 'Runtime.consoleAPICalled') {
    const text = (msg.params.args || [])
      .map((a) => a.value ?? a.description ?? a.unserializableValue ?? '')
      .join(' ');
    logs.push(`[${msg.params.type}] ${String(text).slice(0, 400)}`);
  }

  // Uncaught exceptions — this is where a Flutter boot failure shows up.
  if (msg.method === 'Runtime.exceptionThrown') {
    const d = msg.params.exceptionDetails;
    logs.push(
      `[EXCEPTION] ${d.text} ${d.exception?.description ?? ''} @ ${d.url ?? ''}:${d.lineNumber ?? ''}`.slice(0, 500),
    );
  }

  // Failed network requests.
  if (msg.method === 'Network.loadingFailed') {
    failures.push(`${msg.params.errorText} (${msg.params.blockedReason ?? 'no reason'})`);
  }
  if (msg.method === 'Network.responseReceived') {
    const r = msg.params.response;
    if (r.status >= 400) failures.push(`HTTP ${r.status} ${r.url.slice(-60)}`);
  }
});

const send = (method, params = {}) =>
  new Promise((resolve, reject) => {
    const myId = id++;
    pending.set(myId, { resolve, reject });
    ws.send(JSON.stringify({ id: myId, method, params }));
  });

await send('Runtime.enable');
await send('Network.enable');
await send('Log.enable');
await send('Page.enable');

console.log(`loading ${URL}`);
await send('Page.navigate', { url: URL });
await new Promise((r) => setTimeout(r, 22000));

const state = await send('Runtime.evaluate', {
  expression: `JSON.stringify({
    glass: Boolean(document.querySelector('flt-glass-pane')),
    canvas: document.querySelectorAll('canvas').length,
    text: document.body.innerText.replace(/\\s+/g,' ').slice(0,200)
  })`,
  returnByValue: true,
});
console.log('\n--- page state ---');
console.log(state.result.value);

console.log('\n--- console (in order) ---');
if (logs.length === 0) console.log('  (nothing)');
for (const l of logs.slice(0, 40)) console.log('  ' + l);

console.log('\n--- network failures ---');
if (failures.length === 0) console.log('  (none)');
for (const f of failures.slice(0, 20)) console.log('  ' + f);

ws.close();
