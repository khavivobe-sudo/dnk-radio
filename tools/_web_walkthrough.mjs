// Walk the signed-in web app through its five tabs and capture each screen.
//
// This is the "app actually holds together" check: it clicks real bottom-nav
// coordinates, waits for the route to settle, screenshots, and reports any
// console error or failed request raised along the way. A route that renders an
// empty stack or throws is visible in the capture.
//
// Usage: node tools/_web_walkthrough.mjs [--out=C:\path\prefix]
import { writeFileSync, mkdirSync } from 'node:fs';

const CDP = process.env.DNK_CDP ?? 'http://127.0.0.1:9333';
const outPrefix = process.argv.find((a) => a.startsWith('--out='))?.slice(6) ?? 'C:\\Users\\dunuk\\dnk_walk';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const list = await (await fetch(`${CDP}/json/list`)).json();
const page = list.find((t) => t.type === 'page' && t.url.includes('8099'));
if (!page) {
  console.error('no app page');
  process.exit(1);
}

const ws = new WebSocket(page.webSocketDebuggerUrl);
let nextId = 1;
const pending = new Map();
const problems = [];
const failedRequests = [];

ws.addEventListener('message', (ev) => {
  const msg = JSON.parse(ev.data);
  if (msg.id && pending.has(msg.id)) {
    const { resolve, reject } = pending.get(msg.id);
    pending.delete(msg.id);
    msg.error ? reject(new Error(JSON.stringify(msg.error))) : resolve(msg.result);
    return;
  }
  if (msg.method === 'Runtime.exceptionThrown') {
    const d = msg.params.exceptionDetails;
    problems.push({ where: 'exception', text: (d.exception?.description ?? d.text ?? '').slice(0, 300) });
  }
  if (msg.method === 'Runtime.consoleAPICalled' && msg.params.type === 'error') {
    problems.push({
      where: 'console.error',
      text: (msg.params.args ?? []).map((a) => a.value ?? a.description ?? a.type).join(' ').slice(0, 300),
    });
  }
  if (msg.method === 'Network.responseReceived' && msg.params.response.status >= 400) {
    failedRequests.push({ url: msg.params.response.url, status: msg.params.response.status });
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

await send('Page.enable');
await send('Runtime.enable');
await send('Network.enable');

const vp = JSON.parse(
  (
    await send('Runtime.evaluate', {
      expression: 'JSON.stringify({w:innerWidth,h:innerHeight,dpr:devicePixelRatio})',
      returnByValue: true,
    })
  ).result.value,
);
console.log('viewport', vp);

const shot = async (name) => {
  const { data } = await send('Page.captureScreenshot', { format: 'png' });
  const p = `${outPrefix}-${name}.png`;
  writeFileSync(p, Buffer.from(data, 'base64'));
  return p;
};

const click = async (x, y) => {
  await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x, y, button: 'none' });
  await sleep(50);
  await send('Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: 'left', clickCount: 1 });
  await sleep(50);
  await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: 'left', clickCount: 1 });
  await sleep(400);
};

const hash = async () =>
  (await send('Runtime.evaluate', { expression: 'location.hash', returnByValue: true })).result.value;

// Bottom navigation: five evenly sized destinations across the bar's width, sitting
// near the bottom edge. Taken as fractions so it is resolution independent.
const navY = vp.h * 0.965;
const tabs = [
  { name: 'home', fx: 0.1 },
  { name: 'discover', fx: 0.3 },
  { name: 'community', fx: 0.5 },
  { name: 'ranking', fx: 0.7 },
  { name: 'profile', fx: 0.9 },
];

const results = [];
for (const tab of tabs) {
  await click(Math.round(vp.w * tab.fx), Math.round(navY));
  await sleep(1200);
  const route = await hash();
  const capture = await shot(tab.name);
  results.push({ tab: tab.name, route, screenshot: capture });
  console.log(`${tab.name.padEnd(10)} -> ${route}`);
}

const out = {
  screens: results,
  consoleProblems: problems.slice(0, 15),
  failedRequests: failedRequests.slice(0, 15),
};
writeFileSync(`${outPrefix}-report.json`, JSON.stringify(out, null, 2), 'utf8');
console.log(JSON.stringify({ problems: out.consoleProblems.length, failures: out.failedRequests.length }, null, 2));
ws.close();
