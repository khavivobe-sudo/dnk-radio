// Health-check the running web app: console errors, failed network calls, and a
// few real API round-trips made *through the browser's own fetch* so the token,
// CORS and origin all match what the app actually uses.
//
// Usage: node tools/_web_health_probe.mjs
const CDP = process.env.DNK_CDP ?? 'http://127.0.0.1:9333';

const list = await (await fetch(`${CDP}/json/list`)).json();
const page = list.find((t) => t.type === 'page' && t.url.includes('8099'));
if (!page) {
  console.error('no app page');
  process.exit(1);
}

const ws = new WebSocket(page.webSocketDebuggerUrl);
let nextId = 1;
const pending = new Map();
const consoleErrors = [];
const netFailures = [];
const netRequests = [];

ws.addEventListener('message', (ev) => {
  const msg = JSON.parse(ev.data);
  if (msg.id && pending.has(msg.id)) {
    const { resolve, reject } = pending.get(msg.id);
    pending.delete(msg.id);
    msg.error ? reject(new Error(JSON.stringify(msg.error))) : resolve(msg.result);
    return;
  }
  if (msg.method === 'Runtime.consoleAPICalled') {
    const type = msg.params.type;
    if (type === 'error' || type === 'warning') {
      const text = (msg.params.args ?? [])
        .map((a) => a.value ?? a.description ?? a.type)
        .join(' ')
        .slice(0, 300);
      consoleErrors.push({ type, text });
    }
  }
  if (msg.method === 'Runtime.exceptionThrown') {
    const d = msg.params.exceptionDetails;
    consoleErrors.push({
      type: 'exception',
      text: (d.exception?.description ?? d.text ?? '').slice(0, 400),
    });
  }
  if (msg.method === 'Network.responseReceived') {
    const r = msg.params.response;
    netRequests.push({ url: r.url, status: r.status });
    if (r.status >= 400) netFailures.push({ url: r.url, status: r.status });
  }
  if (msg.method === 'Network.loadingFailed') {
    netFailures.push({ url: msg.params.requestId, error: msg.params.errorText });
  }
});

await new Promise((res, rej) => {
  ws.addEventListener('open', res, { once: true });
  ws.addEventListener('error', rej, { once: true });
  setTimeout(() => rej(new Error('ws open timeout')), 10000);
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

/** Evaluate an expression in the page, returning the JSON-decoded value. */
const evaluate = async (expression, awaitPromise = false) => {
  const r = await send('Runtime.evaluate', {
    expression,
    returnByValue: true,
    awaitPromise,
  });
  if (r.exceptionDetails) {
    return { error: r.exceptionDetails.exception?.description ?? r.exceptionDetails.text };
  }
  return r.result.value;
};

// The app stores its session in localStorage (not a cookie), so a fetch made from
// this page must attach the bearer token exactly like the app's HTTP client does.
const probe = async (label, path) => {
  const expr = `(async () => {
    const raw = localStorage.getItem('flutter.dnk.access_token');
    const token = raw ? JSON.parse(raw) : null;
    const res = await fetch('${path}', {
      headers: token ? { Authorization: 'Bearer ' + token } : {},
    });
    let body = null;
    try { body = await res.json(); } catch { body = null; }
    return JSON.stringify({
      status: res.status,
      size: body ? JSON.stringify(body).length : 0,
      sample: body ? JSON.stringify(body).slice(0, 160) : null,
    });
  })()`;
  const out = await evaluate(expr, true);
  return { label, path, ...(typeof out === 'string' ? JSON.parse(out) : { error: out }) };
};

const results = [];
results.push(await probe('health', '/api/v1/health'));
results.push(await probe('me', '/api/v1/auth/me'));
results.push(await probe('gift catalog', '/api/v1/gifts/catalog'));
results.push(await probe('communities', '/api/v1/social/communities?limit=5'));
results.push(await probe('community feed', '/api/v1/feed/community?limit=5'));
results.push(await probe('my communities', '/api/v1/social/communities/mine'));
results.push(await probe('trending', '/api/v1/social/trending'));
results.push(await probe('rooms now', '/api/v1/rooms/now'));
results.push(await probe('leaderboard', '/api/v1/vip/leaderboard?period=week'));
results.push(await probe('wallet', '/api/v1/wallet'));
results.push(await probe('notifications', '/api/v1/notifications?limit=5'));

// Socket.IO handshake: the app's realtime layer must connect, not just REST.
const socketState = await evaluate(`(async () => {
  try {
    const res = await fetch('/rt/?EIO=4&transport=polling');
    const text = await res.text();
    return JSON.stringify({ status: res.status, first: text.slice(0, 80) });
  } catch (e) { return JSON.stringify({ error: String(e) }); }
})()`, true);

const out = {
  route: await evaluate('location.hash'),
  socketHandshake: typeof socketState === 'string' ? JSON.parse(socketState) : socketState,
  api: results,
  consoleProblems: consoleErrors.slice(0, 12),
  networkFailures: netFailures.slice(0, 12),
  requestCount: netRequests.length,
};
console.log(JSON.stringify(out, null, 2));
ws.close();
