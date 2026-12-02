// Trace the network traffic of the web build in a real Chrome, and print every
// request that failed — with the reason Chrome gives.
//
//   node tools/trace_app_requests.mjs http://127.0.0.1:5599/ 45
//
// This is the diagnostic for "the app says the server is unavailable but the
// server is fine". A plain `curl` proves the server answers; only the browser
// knows why *its* call was blocked (CORS, mixed content, DNS, refused, timed
// out). DevTools reports that through `Network.loadingFailed` and
// `Network.responseReceived`, neither of which a probe from the shell can see.

import { spawn } from 'node:child_process';
import { createHash, randomBytes } from 'node:crypto';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { connect } from 'node:net';

const CHROME = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const url = process.argv[2];
const seconds = Number(process.argv[3] ?? 40);
if (!url) {
  console.error('usage: node tools/trace_app_requests.mjs <url> [seconds]');
  process.exit(2);
}

const profile = mkdtempSync(join(tmpdir(), 'chrome-trace-'));
const port = 9344;

const chrome = spawn(CHROME, [
  '--headless=new',
  '--enable-gpu',
  '--use-angle=d3d11',
  '--disable-background-timer-throttling',
  '--disable-renderer-backgrounding',
  '--disable-backgrounding-occluded-windows',
  `--remote-debugging-port=${port}`,
  `--user-data-dir=${profile}`,
  '--window-size=412,915',
  'about:blank',
], { stdio: 'ignore' });

async function waitForDevtools(timeoutMs = 20000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      const res = await fetch(`http://127.0.0.1:${port}/json/version`);
      if (res.ok) return await res.json();
    } catch { /* not up yet */ }
    await new Promise((r) => setTimeout(r, 250));
  }
  throw new Error('DevTools did not start');
}

function openSocket(wsUrl) {
  return new Promise((resolve, reject) => {
    const u = new URL(wsUrl);
    const key = randomBytes(16).toString('base64');
    const socket = connect({ host: u.hostname, port: Number(u.port) }, () => {
      socket.write(
        `GET ${u.pathname} HTTP/1.1\r\n` +
        `Host: ${u.host}\r\n` +
        'Upgrade: websocket\r\n' +
        'Connection: Upgrade\r\n' +
        `Sec-WebSocket-Key: ${key}\r\n` +
        'Sec-WebSocket-Version: 13\r\n\r\n',
      );
    });
    let handshakeDone = false;
    let buffer = Buffer.alloc(0);
    const handlers = new Set();
    const emit = (t) => { for (const h of handlers) h(t); };

    socket.on('data', (chunk) => {
      buffer = Buffer.concat([buffer, chunk]);
      if (!handshakeDone) {
        const end = buffer.indexOf('\r\n\r\n');
        if (end === -1) return;
        const head = buffer.subarray(0, end).toString('ascii');
        if (!head.includes('101')) { reject(new Error('ws handshake failed')); socket.destroy(); return; }
        const expected = createHash('sha1')
          .update(`${key}258EAFA5-E914-47DA-95CA-C5AB0DC85B11`).digest('base64');
        if (!head.includes(expected)) { reject(new Error('accept key mismatch')); socket.destroy(); return; }
        handshakeDone = true;
        buffer = buffer.subarray(end + 4);
        resolve({
          send: (obj) => socket.write(frame(JSON.stringify(obj))),
          onMessage: (h) => handlers.add(h),
          close: () => socket.destroy(),
        });
      }
      for (;;) {
        if (buffer.length < 2) break;
        const b0 = buffer[0]; const b1 = buffer[1];
        const opcode = b0 & 0x0f;
        const masked = (b1 & 0x80) !== 0;
        let len = b1 & 0x7f; let offset = 2;
        if (len === 126) { if (buffer.length < 4) break; len = buffer.readUInt16BE(2); offset = 4; }
        else if (len === 127) { if (buffer.length < 10) break; len = Number(buffer.readBigUInt64BE(2)); offset = 10; }
        const maskLen = masked ? 4 : 0;
        if (buffer.length < offset + maskLen + len) break;
        const mask = masked ? buffer.subarray(offset, offset + 4) : null;
        const payload = Buffer.from(buffer.subarray(offset + maskLen, offset + maskLen + len));
        if (mask) for (let i = 0; i < payload.length; i++) payload[i] ^= mask[i % 4];
        buffer = buffer.subarray(offset + maskLen + len);
        if (opcode === 0x1) emit(payload.toString('utf8'));
        else if (opcode === 0x8) { socket.destroy(); return; }
      }
    });
    socket.on('error', reject);
  });
}

function frame(text) {
  const payload = Buffer.from(text, 'utf8');
  const mask = randomBytes(4);
  let header;
  if (payload.length < 126) header = Buffer.from([0x81, 0x80 | payload.length]);
  else if (payload.length < 65536) {
    header = Buffer.alloc(4); header[0] = 0x81; header[1] = 0x80 | 126;
    header.writeUInt16BE(payload.length, 2);
  } else {
    header = Buffer.alloc(10); header[0] = 0x81; header[1] = 0x80 | 127;
    header.writeBigUInt64BE(BigInt(payload.length), 2);
  }
  const masked = Buffer.from(payload);
  for (let i = 0; i < masked.length; i++) masked[i] ^= mask[i % 4];
  return Buffer.concat([header, mask, masked]);
}

await waitForDevtools();

const tab = await (await fetch(
  `http://127.0.0.1:${port}/json/new?${encodeURIComponent('about:blank')}`,
  { method: 'PUT' },
)).json();

const ws = await openSocket(tab.webSocketDebuggerUrl);
let nextId = 1;
const pending = new Map();
const events = new Map();

ws.onMessage((text) => {
  const msg = JSON.parse(text);
  if (msg.id && pending.has(msg.id)) {
    const { resolve, reject } = pending.get(msg.id);
    pending.delete(msg.id);
    if (msg.error) reject(new Error(msg.error.message));
    else resolve(msg.result);
  } else if (msg.method && events.has(msg.method)) {
    for (const h of events.get(msg.method)) h(msg.params);
  }
});

const send = (method, params = {}) => new Promise((resolve, reject) => {
  const id = nextId++;
  pending.set(id, { resolve, reject });
  ws.send({ id, method, params });
});
const on = (method, h) => {
  if (!events.has(method)) events.set(method, new Set());
  events.get(method).add(h);
};

// ---- capture ---------------------------------------------------------------
const requests = new Map();   // requestId -> { url, method, status, type }
const failures = [];
const consoleLines = [];
const exceptions = [];

on('Network.requestWillBeSent', (p) => {
  requests.set(p.requestId, {
    url: p.request.url,
    method: p.request.method,
    hasAuth: Boolean(p.request.headers?.Authorization),
    status: null,
  });
});

on('Network.responseReceived', (p) => {
  const r = requests.get(p.requestId);
  if (r) {
    r.status = p.response.status;
    r.cors = p.response.headers?.['access-control-allow-origin']
      ?? p.response.headers?.['Access-Control-Allow-Origin']
      ?? null;
  }
});

on('Network.loadingFailed', (p) => {
  const r = requests.get(p.requestId);
  failures.push({
    url: r?.url ?? '(unknown)',
    method: r?.method ?? '?',
    error: p.errorText,
    blocked: p.blockedReason ?? null,
    cors: p.corsErrorStatus
      ? `${p.corsErrorStatus.corsError} (${p.corsErrorStatus.failedParameter ?? ''})`
      : null,
  });
});

on('Runtime.consoleAPICalled', (p) => {
  const text = (p.args ?? []).map((a) => a.value ?? a.description ?? '').join(' ');
  if (text) consoleLines.push(`[${p.type}] ${text}`);
});

on('Runtime.exceptionThrown', (p) => {
  const d = p.exceptionDetails;
  exceptions.push(d?.exception?.description ?? d?.text ?? '(unknown)');
});

await send('Network.enable');
await send('Runtime.enable');
await send('Page.enable');
await send('Emulation.setDeviceMetricsOverride', {
  width: 412, height: 915, deviceScaleFactor: 1, mobile: false,
});
await send('Page.navigate', { url });

await new Promise((r) => setTimeout(r, seconds * 1000));

// Optional in-page login probe: `--login <identifier> <password>`.
//
// The point is to exercise the path the user actually takes, from inside the
// page, using the page's own origin and credentials — not a shell `curl`, which
// has no `Origin` header and so cannot see a CORS rejection at all. That gap is
// exactly why "the server is up but the app says it is down" took a DevTools
// trace to explain.
const loginIdx = process.argv.indexOf('--login');
if (loginIdx !== -1) {
  const identifier = process.argv[loginIdx + 1];
  const password = process.argv[loginIdx + 2];
  // `--api` names the backend, for builds that talk to a different origin than
  // the page (the production web build does). Default: same origin as the page.
  const apiIdx = process.argv.indexOf('--api');
  const apiOrigin = apiIdx !== -1 ? process.argv[apiIdx + 1].replace(/\/$/, '') : '';
  const result = await send('Runtime.evaluate', {
    expression: `
      (async () => {
        try {
          const res = await fetch(${JSON.stringify(`${apiOrigin}/api/v1/auth/login`)}, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json', 'X-App-Version': '5.1.1' },
            body: JSON.stringify({
              identifier: ${JSON.stringify(identifier)},
              password: ${JSON.stringify(password)},
              deviceId: 'trace-probe',
              fingerprint: 'trace-probe',
              platform: 'web',
            }),
          });
          const text = await res.text();
          return JSON.stringify({ status: res.status, body: text.slice(0, 200) });
        } catch (e) {
          return JSON.stringify({ error: String(e) });
        }
      })()
    `,
    awaitPromise: true,
    returnByValue: true,
  });
  reportLogin(result);
  await new Promise((r) => setTimeout(r, 1500));
}

function reportLogin(result) {
  const raw = result?.result?.value;
  console.log('\nin-page login probe:');
  if (!raw) {
    console.log(`  no result (${JSON.stringify(result?.exceptionDetails ?? result)})`);
    return;
  }
  const parsed = JSON.parse(raw);
  if (parsed.error) {
    console.log(`  BLOCKED BEFORE THE SERVER: ${parsed.error}`);
    console.log('  (a CORS/preflight rejection looks exactly like this)');
    return;
  }
  console.log(`  status ${parsed.status}: ${parsed.body}`);
}

// ---- report ----------------------------------------------------------------
// A same-origin deployment (the backend serving `SERVE_WEB_DIR`) puts the API on
// the page's own origin, and filtering those out would hide exactly the calls
// this tool exists to inspect. Only the static app shell is noise.
const pageOrigin = new URL(url).origin;
const staticAsset = /\.(dart\.js|js|wasm|json|png|jpg|jpeg|webp|svg|woff2?|ttf|otf|ico|map)$/i;
const interesting = [...requests.values()].filter((r) =>
  !r.url.startsWith('data:') && !r.url.startsWith('blob:') &&
  !(r.url.startsWith(pageOrigin) && staticAsset.test(new URL(r.url).pathname)),
);

console.log(`requested: ${url}`);
console.log(`window: ${seconds}s\n`);

console.log(`network requests (${interesting.length}):`);
for (const r of interesting) {
  const cors = r.cors === null ? '' : `  cors=${r.cors}`;
  console.log(`  ${String(r.status ?? '—').padStart(4)} ${r.method.padEnd(6)} ${r.url}${cors}`);
}

console.log(`\nfailed loads (${failures.length}):`);
for (const f of failures) {
  console.log(`  ${f.method} ${f.url}`);
  console.log(`      error: ${f.error}${f.blocked ? `  blocked: ${f.blocked}` : ''}`);
  if (f.cors) console.log(`      cors: ${f.cors}`);
}
if (failures.length === 0) console.log('  none');

if (exceptions.length > 0) {
  console.log(`\nuncaught exceptions (${exceptions.length}):`);
  for (const e of exceptions) console.log(`  ${e.split('\n')[0]}`);
}

if (consoleLines.length > 0) {
  console.log(`\nconsole (${consoleLines.length}):`);
  for (const l of consoleLines.slice(-25)) console.log(`  ${l}`);
}

chrome.kill();
process.exit(failures.length > 0 ? 1 : 0);
