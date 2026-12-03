// Drive the browser through Railway + GitHub via CDP.
//
// ## Why this is a script and not a series of ad-hoc evaluates
//
// Every step here is a real UI interaction on a site the agent does not own:
// clicking buttons, waiting for client-side rendering, and reading back what
// changed. Doing that one prompt at a time loses the page state and makes failures
// impossible to reason about. This keeps one connection open, waits properly
// between steps, and reports what it saw so a failure is diagnosable.
//
// Usage:
//   node tools/_browser_drive.mjs --goto=https://railway.com/login
//   node tools/_browser_drive.mjs --click="Đăng nhập" --wait=3000
//   node tools/_browser_drive.mjs --type="user@example.com" --into=email
//   node tools/_browser_drive.mjs --state
import { writeFileSync } from 'node:fs';

const CDP = process.env.DNK_CDP ?? 'http://127.0.0.1:9222';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const args = new Map();
for (const raw of process.argv.slice(2)) {
  const m = /^--([a-z-]+)(?:=(.*))?$/s.exec(raw);
  if (m) args.set(m[1], m[2] ?? 'true');
}

const list = await (await fetch(`${CDP}/json/list`)).json();
const pages = list.filter((t) => t.type === 'page');

// Pick the tab to act on. `--tab=` matches a URL substring and is essential once
// more than one tab is open (a stray Google sign-in tab will otherwise be chosen
// and every evaluate times out against a page that never finishes loading).
const tabHint = args.get('tab') ?? '';
const page = tabHint
  ? pages.find((t) => t.url.includes(tabHint)) ?? pages.at(-1)
  : pages.at(-1);
if (!page) {
  console.error('no page target');
  process.exit(1);
}
if (args.has('verbose')) console.log(`target tab: ${page.url}`);

const ws = new WebSocket(page.webSocketDebuggerUrl);
let nextId = 1;
const pending = new Map();

ws.addEventListener('message', (ev) => {
  const msg = JSON.parse(ev.data);
  if (msg.id && pending.has(msg.id)) {
    const { resolve, reject } = pending.get(msg.id);
    pending.delete(msg.id);
    msg.error ? reject(new Error(JSON.stringify(msg.error))) : resolve(msg.result);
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
    }, 60000);
  });

await send('Runtime.enable');
await send('Page.enable');
if (args.has('network')) await send('Network.enable');

/** Evaluate and return the JSON-decoded value. */
const evaluate = async (expression) => {
  const r = await send('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: false, timeout: 45000 });
  if (r.exceptionDetails) return { __error: r.exceptionDetails.text };
  return r.result.value;
};

/** Page snapshot: url, title, and the first slice of visible text. */
const snapshot = async () =>
  JSON.parse(
    await evaluate(`JSON.stringify({
      url: location.href,
      title: document.title,
      text: document.body.innerText.replace(/\\s+/g, ' ').slice(0, ${args.get('chars') ?? 700})
    })`),
  );

// ---------------------------------------------------------------- actions
if (args.has('goto')) {
  const url = args.get('goto');
  await send('Page.navigate', { url });
  await sleep(Number(args.get('wait') ?? 5000));
  console.log(JSON.stringify(await snapshot(), null, 2));
}

if (args.has('click')) {
  const needle = args.get('click');
  // Match by visible text (buttons/links) or by data-testid, then click the
  // centre of the first hit through Input.dispatchMouseEvent — a synthetic
  // `el.click()` is ignored by some React handlers, a real event is not.
  const box = await evaluate(`(() => {
    const needle = ${JSON.stringify(needle)}.toLowerCase();
    const els = [...document.querySelectorAll('a,button,[role=button],[role=link],input[type=submit]')];
    const hit = els.find((e) => {
      const t = (e.innerText || e.value || e.getAttribute('aria-label') || e.getAttribute('data-testid') || '').trim().toLowerCase();
      return t === needle || t.includes(needle);
    });
    if (!hit) return null;
    const r = hit.getBoundingClientRect();
    if (r.width < 2 || r.height < 2) return null;
    return JSON.stringify({ x: r.x + r.width / 2, y: r.y + r.height / 2, label: hit.innerText?.trim().slice(0, 60) });
  })()`);

  if (!box) {
    console.error(`no clickable element matching ${JSON.stringify(needle)}`);
    process.exit(2);
  }
  const { x, y, label } = JSON.parse(box);
  await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x, y, button: 'none' });
  await sleep(60);
  await send('Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: 'left', clickCount: 1 });
  await sleep(60);
  await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: 'left', clickCount: 1 });
  await sleep(Number(args.get('wait') ?? 3000));
  console.log(`clicked: ${label}`);
  console.log(JSON.stringify(await snapshot(), null, 2));
}

if (args.has('clickAt')) {
  const [x, y] = args.get('clickAt').split(',').map(Number);
  await send('Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: 'left', clickCount: 1 });
  await sleep(60);
  await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: 'left', clickCount: 1 });
  await sleep(Number(args.get('wait') ?? 3000));
  console.log(JSON.stringify(await snapshot(), null, 2));
}

if (args.has('type')) {
  // Focus the nth visible text input (or the one whose placeholder/label matches
  // `--into`), then type with Input.insertText so React's onChange fires.
  const into = args.get('into') ?? '';
  const idx = await evaluate(`(() => {
    const want = ${JSON.stringify(into)}.toLowerCase();
    const els = [...document.querySelectorAll('input,textarea')].filter((e) => {
      const r = e.getBoundingClientRect();
      return r.width > 30 && r.height > 8 && !e.disabled && e.type !== 'hidden';
    });
    if (want) {
      const i = els.findIndex((e) =>
        (e.placeholder || '').toLowerCase().includes(want) ||
        (e.name || '').toLowerCase().includes(want) ||
        (e.type || '').toLowerCase().includes(want) ||
        (e.getAttribute('aria-label') || '').toLowerCase().includes(want));
      return i >= 0 ? i : 0;
    }
    return 0;
  })()`);
  await evaluate(`(() => {
    const els = [...document.querySelectorAll('input,textarea')].filter((e) => {
      const r = e.getBoundingClientRect();
      return r.width > 30 && r.height > 8 && !e.disabled && e.type !== 'hidden';
    });
    els[${idx}]?.focus();
  })()`);
  await sleep(200);
  await send('Input.insertText', { text: args.get('type') });
  await sleep(300);
  console.log(`typed into input #${idx}`);
}

if (args.has('shot')) {
  const { data } = await send('Page.captureScreenshot', { format: 'png' });
  const p = args.get('shot');
  writeFileSync(p, Buffer.from(data, 'base64'));
  console.log(`screenshot: ${p}`);
}

if (args.has('state') || process.argv.length === 2) {
  console.log(JSON.stringify(await snapshot(), null, 2));
}

ws.close();

if (args.has('inspect')) {
  // Dump every interactive element with its box, so the next action can target a
  // coordinate instead of guessing at selectors on a site we do not own.
  const rows = JSON.parse(
    await evaluate(`JSON.stringify([...document.querySelectorAll('input,textarea,button,a,[role=button]')]
      .map((e) => {
        const b = e.getBoundingClientRect();
        if (b.width < 4 || b.height < 4) return null;
        return {
          tag: e.tagName.toLowerCase(),
          type: e.type || '',
          name: e.name || '',
          id: e.id || '',
          ph: e.placeholder || '',
          tid: e.getAttribute('data-testid') || '',
          text: (e.innerText || e.value || '').replace(/\\s+/g, ' ').trim().slice(0, 50),
          box: [Math.round(b.x), Math.round(b.y), Math.round(b.width), Math.round(b.height)],
        };
      })
      .filter(Boolean))`),
  );
  console.log(JSON.stringify(rows, null, 1));
}

if (args.has('fill')) {
  // Fill the input matching --into (placeholder/name/id/type) and dispatch the
  // events React listens for. `Input.insertText` alone updates the DOM value but
  // React's synthetic onChange needs the native setter + input event.
  const into = args.get('into') ?? '';
  const value = args.get('fill');
  const ok = await evaluate(`(() => {
    const want = ${JSON.stringify(into)}.toLowerCase();
    const els = [...document.querySelectorAll('input,textarea')].filter((e) => {
      const b = e.getBoundingClientRect();
      return b.width > 20 && b.height > 6 && !e.disabled && e.type !== 'hidden';
    });
    const el = want
      ? els.find((e) =>
          (e.placeholder || '').toLowerCase().includes(want) ||
          (e.name || '').toLowerCase().includes(want) ||
          (e.id || '').toLowerCase() === want ||
          (e.getAttribute('aria-label') || '').toLowerCase().includes(want))
      : els[0];
    if (!el) return 'not-found';
    el.focus();
    const setter = Object.getOwnPropertyDescriptor(
      el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype,
      'value',
    ).set;
    setter.call(el, ${JSON.stringify(value)});
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
    return 'ok:' + (el.id || el.name || el.placeholder);
  })()`);
  console.log(`fill -> ${ok}`);
}

if (args.has('scroll')) {
  const to = args.get('scroll');
  await evaluate(`(() => {
    const els = [...document.querySelectorAll('*')].filter((e) => e.scrollHeight > e.clientHeight + 40);
    if (${JSON.stringify(to)} === 'bottom') window.scrollTo(0, document.body.scrollHeight);
    else window.scrollTo(0, 0);
    return true;
  })()`);
  await sleep(600);
  console.log('scrolled');
}