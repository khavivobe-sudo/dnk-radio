// Drive the DNK Radio web app through CDP and sign in as `chubosua`.
//
// Flutter/CanvasKit paints into a <canvas>, so there are no DOM <input> elements
// unless the semantics tree is enabled. This does both: it turns semantics on (so
// the text fields and buttons become real, queryable DOM nodes) and falls back to
// pixel coordinates when semantics are unavailable.
//
// Driving the real UI — instead of injecting a token into localStorage — is what
// makes this a genuine end-to-end check of the login form.
import { writeFileSync } from 'node:fs';

const CDP = process.env.DNK_CDP ?? 'http://127.0.0.1:9333';
const USER = process.env.DNK_USER ?? 'chubosua';
const PASS = process.env.DNK_PASS ?? 'Dnk@ChuBoSua2026';
const shotPath = process.argv.find((a) => a.startsWith('--shot='))?.slice(7) ?? null;

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const list = await (await fetch(`${CDP}/json/list`)).json();
const page = list.find((t) => t.type === 'page' && t.url.includes(process.env.DNK_PORT ?? '8099'));
if (!page) {
  console.error('no app page target found');
  process.exit(1);
}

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

await send('Page.enable');
await send('Runtime.enable');

const screenshot = async () => {
  const { data } = await send('Page.captureScreenshot', { format: 'png' });
  return Buffer.from(data, 'base64');
};

const evaluate = async (expression, awaitPromise = false) => {
  const r = await send('Runtime.evaluate', { expression, returnByValue: true, awaitPromise });
  if (r.exceptionDetails) throw new Error(r.exceptionDetails.text ?? 'eval failed');
  return r.result.value;
};

const click = async (x, y) => {
  await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x, y, button: 'none', clickCount: 0 });
  await sleep(60);
  await send('Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: 'left', clickCount: 1 });
  await sleep(60);
  await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: 'left', clickCount: 1 });
  await sleep(300);
};

const type = async (text) => {
  await send('Input.insertText', { text });
  await sleep(150);
};

// Reload first: a previous failed attempt leaves validation errors on screen and
// a half-filled form, which makes the run unreproducible.
await send('Page.reload', { ignoreCache: false });
await sleep(4000);

// ---------------------------------------------------------------- open semantics
await evaluate(`(() => {
  const p = document.querySelector('flt-semantics-placeholder');
  if (p) { p.click(); return 'clicked'; }
  return 'already-on';
})()`);
await sleep(1500);

const vp = JSON.parse(await evaluate('JSON.stringify({w:innerWidth,h:innerHeight,dpr:devicePixelRatio})'));
console.log('viewport', vp);

/** Every focusable DOM target Flutter exposed, in document order. */
const targets = async () =>
  JSON.parse(
    await evaluate(`(() => {
      const out = [];
      for (const el of document.querySelectorAll('input, textarea, [role="button"], flt-semantics')) {
        const b = el.getBoundingClientRect();
        if (b.width < 4 || b.height < 4) continue;
        out.push({
          tag: el.tagName.toLowerCase(),
          role: el.getAttribute('role') ?? '',
          label: (el.getAttribute('aria-label') ?? el.textContent ?? '').trim().slice(0, 40),
          x: Math.round(b.x + b.width / 2),
          y: Math.round(b.y + b.height / 2),
          w: Math.round(b.width),
          h: Math.round(b.height),
        });
      }
      return JSON.stringify(out);
    })()`),
  );

let found = await targets();
const inputs = found.filter((t) => t.tag === 'input' || t.tag === 'textarea');
console.log(`semantics targets: ${found.length}, text inputs: ${inputs.length}`);

/** Click a coordinate and make sure the field actually took focus. */
const focusField = async (x, y, expectIndex) => {
  await click(x, y);
  await sleep(250);
  const active = await evaluate(`(() => {
    const a = document.activeElement;
    if (!a) return -1;
    const els = [...document.querySelectorAll('input, textarea')];
    return els.indexOf(a);
  })()`);
  return active === expectIndex;
};

if (inputs.length >= 2) {
  console.log('step 1-2: identifier');
  const okId = await focusField(inputs[0].x, inputs[0].y, 0);
  console.log('  focused:', okId);
  await type(USER);

  console.log('step 3-4: password');
  // Re-read: typing the identifier can shift layout if a hint collapses.
  found = await targets();
  const inputs2 = found.filter((t) => t.tag === 'input' || t.tag === 'textarea');
  const okPw = await focusField(inputs2[1].x, inputs2[1].y, 1);
  console.log('  focused:', okPw);
  await type(PASS);

  if (shotPath) writeFileSync(shotPath, await screenshot());

  console.log('step 5: submit');
  // Submit is the LOWEST "Đăng nhập" on screen; the one near the top is the
  // login/register mode tab and clicking it does nothing but re-select the mode.
  const buttons = found
    .filter((t) => t.role === 'button' && /đăng nhập/i.test(t.label) && t.w > 120)
    .sort((a, b) => b.y - a.y);
  console.log('  submit candidates:', buttons.map((b) => `y=${b.y} w=${b.w}`).join(', '));
  if (buttons.length > 0) {
    await click(buttons[0].x, buttons[0].y);
  } else {
    // Submit by pressing the form's action: Enter inside the password field.
    await send('Input.dispatchKeyEvent', { type: 'keyDown', windowsVirtualKeyCode: 13, key: 'Enter' });
    await send('Input.dispatchKeyEvent', { type: 'keyUp', windowsVirtualKeyCode: 13, key: 'Enter' });
  }
} else {
  // No semantics: use the pristine-form fractions.
  console.log('falling back to pixel coordinates');
  const at = (fx, fy) => ({ x: Math.round(vp.w * fx), y: Math.round(vp.h * fy) });
  const idField = at(0.5, 0.681);
  const pwField = at(0.5, 0.757);
  const submitBtn = at(0.5, 0.845);
  await click(idField.x, idField.y);
  await type(USER);
  await click(pwField.x, pwField.y);
  await type(PASS);
  if (shotPath) writeFileSync(shotPath, await screenshot());
  await click(submitBtn.x, submitBtn.y);
}

// ---------------------------------------------------------------- wait for route
let landed = null;
let lastHash = '';
for (let i = 0; i < 50; i++) {
  await sleep(400);
  lastHash = (await evaluate('location.hash')) ?? '';
  if (lastHash && !lastHash.includes('/login')) {
    landed = lastHash;
    break;
  }
}

const finalShot = await screenshot();
const out = shotPath
  ? shotPath.replace(/\.png$/, '-after.png')
  : 'C:\\Users\\dunuk\\dnk_web_after.png';
writeFileSync(out, finalShot);

const identity = landed
  ? await evaluate(`(() => {
      try {
        const raw = localStorage.getItem('flutter.dnk.user_json');
        const u = raw ? JSON.parse(JSON.parse(raw)) : null;
        return JSON.stringify(u ? { username: u.username, displayName: u.displayName, role: u.role, diamonds: u.diamonds } : null);
      } catch (e) { return JSON.stringify({ error: String(e) }); }
    })()`)
  : null;

console.log(
  JSON.stringify(
    { landed, lastHash, identity: identity ? JSON.parse(identity) : null, screenshot: out },
    null,
    2,
  ),
);
ws.close();
