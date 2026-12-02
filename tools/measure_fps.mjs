// Measure the real presented-frame rate of a web page in Chrome.
//
// Drives a real Chrome over the DevTools Protocol with Node built-ins only (no
// puppeteer), navigates to a URL, attaches to the page, and samples window
// timestamps from `requestAnimationFrame` for a fixed wall-clock window.
//
// Why `requestAnimationFrame` and not `SchedulerBinding` frame timings: on the
// web engine `addTimingsCallback` reports zeros, and the Flutter test binding
// has no compositor at all. rAF is the only clock that measures what the GPU
// actually presented.
//
// Usage:
//   node tools/measure_fps.mjs <url> [seconds] [width] [height]

import { spawn } from 'node:child_process';
import { createHash, randomBytes } from 'node:crypto';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { connect } from 'node:net';

const CHROME = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';

const url = process.argv[2];
const seconds = Number(process.argv[3] ?? 12);
const width = Number(process.argv[4] ?? 412);
const height = Number(process.argv[5] ?? 915);
if (!url) {
  console.error('usage: node tools/measure_fps.mjs <url> [seconds] [w] [h]');
  process.exit(2);
}

const profile = mkdtempSync(join(tmpdir(), 'chrome-fps-'));
const port = 9333;

const chrome = spawn(CHROME, [
  '--headless=new',
  '--enable-gpu',
  '--use-angle=d3d11',
  '--disable-background-timer-throttling',
  '--disable-renderer-backgrounding',
  '--disable-backgrounding-occluded-windows',
  `--remote-debugging-port=${port}`,
  `--user-data-dir=${profile}`,
  `--window-size=${width},${height}`,
  'about:blank',
], { stdio: 'ignore' });

/** Poll until the DevTools endpoint answers. */
async function waitForDevtools(timeoutMs = 20000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      const res = await fetch(`http://127.0.0.1:${port}/json/version`);
      if (res.ok) return await res.json();
    } catch {
      // not up yet
    }
    await new Promise((r) => setTimeout(r, 250));
  }
  throw new Error('DevTools did not start');
}

/** Minimal WebSocket client (Node has no built-in one). */
function openSocket(wsUrl) {
  return new Promise((resolve, reject) => {
    const u = new URL(wsUrl);
    const key = randomBytes(16).toString('base64');
    const socket = connect({ host: u.hostname, port: Number(u.port) }, () => {
      socket.write(
        `GET ${u.pathname}${u.search} HTTP/1.1\r\n` +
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

    const onMessage = (text) => {
      for (const h of handlers) h(text);
    };

    socket.on('data', (chunk) => {
      buffer = Buffer.concat([buffer, chunk]);
      if (!handshakeDone) {
        const end = buffer.indexOf('\r\n\r\n');
        if (end === -1) return;
        const head = buffer.subarray(0, end).toString('ascii');
        if (!head.includes('101')) {
          reject(new Error(`websocket handshake failed: ${head.split('\r\n')[0]}`));
          socket.destroy();
          return;
        }
        // The server's key check keeps us from talking to the wrong socket.
        const expected = createHash('sha1')
          .update(`${key}258EAFA5-E914-47DA-95CA-C5AB0DC85B11`)
          .digest('base64');
        if (!head.includes(expected)) {
          reject(new Error('websocket accept key mismatch'));
          socket.destroy();
          return;
        }
        handshakeDone = true;
        buffer = buffer.subarray(end + 4);
        resolve({
          send: (obj) => socket.write(frame(JSON.stringify(obj))),
          onMessage: (h) => handlers.add(h),
          close: () => socket.destroy(),
        });
      }
      // Decode every complete frame in the buffer.
      for (;;) {
        if (buffer.length < 2) break;
        const b0 = buffer[0];
        const b1 = buffer[1];
        const opcode = b0 & 0x0f;
        const masked = (b1 & 0x80) !== 0;
        let len = b1 & 0x7f;
        let offset = 2;
        if (len === 126) {
          if (buffer.length < 4) break;
          len = buffer.readUInt16BE(2);
          offset = 4;
        } else if (len === 127) {
          if (buffer.length < 10) break;
          len = Number(buffer.readBigUInt64BE(2));
          offset = 10;
        }
        const maskLen = masked ? 4 : 0;
        if (buffer.length < offset + maskLen + len) break;
        const mask = masked ? buffer.subarray(offset, offset + 4) : null;
        const payload = Buffer.from(
          buffer.subarray(offset + maskLen, offset + maskLen + len),
        );
        if (mask) for (let i = 0; i < payload.length; i++) payload[i] ^= mask[i % 4];
        buffer = buffer.subarray(offset + maskLen + len);
        if (opcode === 0x1) onMessage(payload.toString('utf8'));
        else if (opcode === 0x8) { socket.destroy(); return; }
      }
    });

    socket.on('error', reject);
  });
}

/** Client→server frame (always masked, per spec). */
function frame(text) {
  const payload = Buffer.from(text, 'utf8');
  const mask = randomBytes(4);
  let header;
  if (payload.length < 126) {
    header = Buffer.from([0x81, 0x80 | payload.length]);
  } else if (payload.length < 65536) {
    header = Buffer.alloc(4);
    header[0] = 0x81;
    header[1] = 0x80 | 126;
    header.writeUInt16BE(payload.length, 2);
  } else {
    header = Buffer.alloc(10);
    header[0] = 0x81;
    header[1] = 0x80 | 127;
    header.writeBigUInt64BE(BigInt(payload.length), 2);
  }
  const masked = Buffer.from(payload);
  for (let i = 0; i < masked.length; i++) masked[i] ^= mask[i % 4];
  return Buffer.concat([header, mask, masked]);
}

const version = await waitForDevtools();

// A fresh tab we control.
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

const consoleLines = [];
on('Runtime.consoleAPICalled', (p) => {
  const text = (p.args ?? []).map((a) => a.value ?? a.description ?? '').join(' ');
  if (text) consoleLines.push(text);
});

await send('Runtime.enable');
await send('Page.enable');
await send('Emulation.setDeviceMetricsOverride', {
  width, height, deviceScaleFactor: 1, mobile: false,
});
await send('Page.navigate', { url });

// Let the app boot and start playing.
await new Promise((r) => setTimeout(r, 5000));

// Sample rAF stamps for the requested window, from inside the page.
const sampling = send('Runtime.evaluate', {
  awaitPromise: true,
  returnByValue: true,
  expression: `new Promise((resolve) => {
    const stamps = [];
    const t0 = performance.now();
    function tick(now) {
      stamps.push(now);
      if (now - t0 < ${seconds * 1000}) requestAnimationFrame(tick);
      else resolve(stamps);
    }
    requestAnimationFrame(tick);
  })`,
});

const stamps = (await sampling).result.value;
ws.close();
chrome.kill();
try { rmSync(profile, { recursive: true, force: true }); } catch {}

// ---- report --------------------------------------------------------------
const gaps = [];
for (let i = 1; i < stamps.length; i++) gaps.push(stamps[i] - stamps[i - 1]);
gaps.sort((a, b) => a - b);
const median = gaps[gaps.length >> 1];
const p95 = gaps[Math.floor(gaps.length * 0.95)] ?? median;
const worst = gaps[gaps.length - 1];
const fps = 1000 / median;

console.log(`navigated: ${url}`);
console.log(`viewport:  ${width}x${height}`);
console.log(`frames:    ${stamps.length} sampled over ${seconds}s`);
console.log(`gap:       median ${median.toFixed(2)} ms   p95 ${p95.toFixed(2)} ms   worst ${worst.toFixed(2)} ms`);
console.log(`fps:       ${fps.toFixed(1)} (from median gap; 60 Hz ceiling = 60.0)`);
const perf = consoleLines.filter((l) => l.startsWith('PAINTED_PERF'));
if (perf.length) {
  console.log('\napp-reported:');
  for (const l of [...new Set(perf)]) console.log(`  ${l}`);
}
const errors = consoleLines.filter((l) => /error|exception|failed/i.test(l));
if (errors.length) {
  console.log('\nconsole errors:');
  for (const l of [...new Set(errors)].slice(0, 10)) console.log(`  ${l}`);
}
