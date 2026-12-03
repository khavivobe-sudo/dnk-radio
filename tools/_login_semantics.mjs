// Sign in to the production app by driving Flutter's semantics tree.
//
// ## Why semantics instead of coordinates
//
// Flutter paints to a canvas, so there are no DOM inputs to fill. Coordinate clicks
// are fragile: the screenshot is scaled by devicePixelRatio (1.25 here), so image
// pixels must be divided before being sent to `Input.dispatchMouseEvent`, and any
// layout shift silently moves the target.
//
// Flutter can publish an accessibility tree as real DOM elements under
// `flt-semantics-host`. Those nodes carry `aria-label` and a hit-testable box in CSS
// pixels, which is exactly what a click needs. Enabling semantics is the standard
// way to make a Flutter web app automatable.
import { connect } from './_cdp.mjs';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const USER = process.argv.find((a) => a.startsWith('--user='))?.slice(7) ?? 'chubosua';
const PASS = process.env.DNK_PW ?? '';
if (!PASS) {
  console.error('DNK_PW not set');
  process.exit(1);
}

const c = await connect('http://127.0.0.1:9222', 'dnk-api-production');

// ---- 1. Turn on the semantics tree ---------------------------------------
// Flutter only builds it when something asks for it. Clicking the hidden
// placeholder button is the documented way to enable it from outside.
const placeholder = await c.evaluate(`(() => {
  const p = document.querySelector('flt-semantics-placeholder');
  if (!p) return 'no-placeholder';
  p.click();
  return 'clicked';
})()`);
console.log(`semantics: ${placeholder}`);
await sleep(2500);

// ---- 2. Dump the semantics nodes -----------------------------------------
const nodes = JSON.parse(
  await c.evaluate(`JSON.stringify(
    [...document.querySelectorAll('flt-semantics, input, textarea')]
      .map((e) => {
        const r = e.getBoundingClientRect();
        return {
          tag: e.tagName.toLowerCase(),
          role: e.getAttribute('role') || '',
          label: e.getAttribute('aria-label') || '',
          value: e.value ?? '',
          ph: e.getAttribute('placeholder') || '',
          box: [Math.round(r.x), Math.round(r.y), Math.round(r.width), Math.round(r.height)],
        };
      })
      .filter((n) => n.box[2] > 4 && n.box[3] > 4)
  )`),
);

console.log(`\nsemantics nodes: ${nodes.length}`);
for (const n of nodes.slice(0, 30)) {
  console.log(`  <${n.tag}> role=${n.role || '-'} label="${n.label}" ph="${n.ph}" box=${JSON.stringify(n.box)}`);
}

// ---- 3. Locate the two fields and the submit button ----------------------
const find = (pred) => nodes.find(pred);

const emailNode =
  find((n) => /email|tên đăng nhập|username/i.test(n.label + n.ph + n.role)) ??
  find((n) => n.tag === 'input' && n.role !== 'checkbox');

const passNode = find((n) => /mật khẩu|password/i.test(n.label + n.ph + n.role));

const submitNode = find((n) => /đăng nhập|sign in|login/i.test(n.label) && n.box[3] > 20);

if (!emailNode || !passNode) {
  console.error('\nCould not locate both fields; semantics may not be enabled.');
  await c.screenshot('C:\\Users\\dunuk\\login-semantics-fail.png');
  await c.close();
  process.exit(2);
}

const centre = (n) => [n.box[0] + n.box[2] / 2, n.box[1] + n.box[3] / 2];

// ---- 4. Fill the fields --------------------------------------------------
console.log('\nfilling email');
let [ex, ey] = centre(emailNode);
await c.click(ex, ey);
await sleep(500);
// Clear whatever is already there before typing.
await c.send('Input.dispatchKeyEvent', { type: 'keyDown', key: 'a', code: 'KeyA', modifiers: 2 });
await c.send('Input.dispatchKeyEvent', { type: 'keyUp', key: 'a', code: 'KeyA', modifiers: 2 });
await c.send('Input.dispatchKeyEvent', { type: 'keyDown', key: 'Backspace', code: 'Backspace' });
await c.send('Input.dispatchKeyEvent', { type: 'keyUp', key: 'Backspace', code: 'Backspace' });
await sleep(200);
await c.send('Input.insertText', { text: USER });
await sleep(500);

console.log('filling password');
let [px, py] = centre(passNode);
await c.click(px, py);
await sleep(500);
await c.send('Input.insertText', { text: PASS });
await sleep(500);

await c.screenshot('C:\\Users\\dunuk\\login-filled.png');

// ---- 5. Submit -----------------------------------------------------------
if (submitNode) {
  const [sx, sy] = centre(submitNode);
  console.log(`submitting at ${Math.round(sx)},${Math.round(sy)}`);
  await c.click(sx, sy);
} else {
  console.log('no submit node found; pressing Enter');
  await c.send('Input.dispatchKeyEvent', { type: 'keyDown', key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13 });
  await c.send('Input.dispatchKeyEvent', { type: 'keyUp', key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13 });
}

await sleep(11000);

// ---- 6. Report -----------------------------------------------------------
const after = JSON.parse(
  await c.evaluate(`JSON.stringify({
    url: location.href,
    text: document.body.innerText.replace(/\\s+/g, ' ').slice(0, 300),
  })`),
);
console.log(`\nurl: ${after.url}`);
console.log(`text: ${after.text}`);
await c.screenshot('C:\\Users\\dunuk\\login-after.png');
console.log('\nscreenshot: C:\\Users\\dunuk\\login-after.png');

c.close();
