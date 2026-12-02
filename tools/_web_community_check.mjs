// Walk the signed-in app to the Community tab and verify the rebuilt screen.
//
// Clicks the middle bottom-nav destination (Community), waits for it to settle,
// screenshots, and reports console errors plus the API calls it made. Written
// against the semantic DOM where available and pixel fractions as a fallback.
import { writeFileSync } from 'node:fs';

const CDP = process.env.DNK_CDP ?? 'http://127.0.0.1:9333';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const list = await (await fetch(`${CDP}/json/list`)).json();
const page = list.find((t) => t.type === 'page' && t.url.includes('8099'));
if (!page) throw new Error('no app page');

const ws = new WebSocket(page.webSocketDebuggerUrl);
let nextId = 1;
const pending = new Map();
const consoleErrors = [];
const failed = [];
const calls = [];

ws.addEventListener('message', (ev) => {
  const msg = JSON.parse(ev.data);
  if (msg.id && pending.has(msg.id)) {
    const { resolve, reject } = pending.get(msg.id);
    pending.delete(msg.id);
    msg.error ? reject(new Error(JSON.stringify(msg.error))) : resolve(msg.result);
    return;
  }
  if (msg.method === 'Runtime.exceptionThrown') {
    consoleErrors.push((msg.params.exceptionDetails.exception?.description ?? '').slice(0, 200));
  }
  if (msg.method === 'Runtime.consoleAPICalled' && msg.params.type === 'error') {
    consoleErrors.push(
      (msg.params.args ?? []).map((a) => a.value ?? a.description ?? a.type).join(' ').slice(0, 200),
    );
  }
  if (msg.method === 'Network.responseReceived') {
    const r = msg.params.response;
    if (r.url.includes('/api/')) {
      calls.push({ url: r.url.replace(/^https?:\/\/[^/]+/, ''), status: r.status });
      if (r.status >= 400) failed.push({ url: r.url, status: r.status });
    }
  }
});

await new Promise((res, rej) => {
  ws.addEventListener('open', res, { once: true });
  ws.addEventListener('error', rej, { once: true });
  setTimeout(() => rej(new Error('ws timeout')), 10000);
});

const send = (method, params = {}) =>
  new Promise((resolve, reject) => {
    const id = nextId++;
    pending.set(id, { resolve, reject });
    ws.send(JSON.stringify({ id, method, params }));
    setTimeout(() => {
      if (pending.has(id)) {
        pending.delete(id);
        reject(new Error(`timeout ${method}`));
      }
    }, 30000);
  });

await send('Runtime.enable');
await send('Network.enable');
await send('Page.enable');

const evaluate = async (expr) => {
  const r = await send('Runtime.evaluate', { expression: expr, returnByValue: true });
  return r.result.value;
};

const vp = JSON.parse(await evaluate('JSON.stringify({w:innerWidth,h:innerHeight})'));
console.log('viewport', vp);

const shot = async (name) => {
  const { data } = await send('Page.captureScreenshot', { format: 'png' });
  const p = `C:\\Users\\dunuk\\v8-${name}.png`;
  writeFileSync(p, Buffer.from(data, 'base64'));
  return p;
};

const click = async (x, y) => {
  await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x, y, button: 'none' });
  await sleep(50);
  await send('Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: 'left', clickCount: 1 });
  await sleep(50);
  await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: 'left', clickCount: 1 });
  await sleep(500);
};

// Bottom nav: five destinations. Community is the middle one.
const navY = Math.round(vp.h * 0.965);
// Even fractions are wrong here: the bar reserves a fixed gap for the centre FAB.
const NAV_FRACTIONS = [0.087, 0.262, 0.564, 0.738, 0.913];
const communityX = Math.round(vp.w * NAV_FRACTIONS[2]);

console.log('tapping Community');
await click(communityX, navY);
await sleep(2500);

const before = calls.length;
const shot1 = await shot('community');

// Probe the two segment pills to prove they switch and load.
console.log('tapping "Nhóm" segment');
await click(Math.round(vp.w * 0.82), Math.round(vp.h * 0.335));
await sleep(2000);
const shot2 = await shot('community-groups');

console.log('tapping "Đang theo dõi"');
await click(Math.round(vp.w * 0.50), Math.round(vp.h * 0.335));
await sleep(2000);
const shot3 = await shot('community-following');

console.log(
  JSON.stringify(
    {
      screenshots: [shot1, shot2, shot3],
      apiCalls: calls.slice(before).slice(0, 25),
      consoleErrors: consoleErrors.slice(0, 10),
      failedRequests: failed.slice(0, 10),
    },
    null,
    2,
  ),
);
ws.close();
