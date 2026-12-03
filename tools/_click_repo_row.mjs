// Click the repository row despite the react-flow canvas overlay.
//
// `document.elementFromPoint` at the row's centre returns `react-flow__pane`, an
// absolutely-positioned canvas that sits ON TOP of the picker. Real mouse events
// therefore never reach the row — this is why the coordinate clicks did nothing.
//
// Dispatching a synthetic MouseEvent straight at the row bypasses hit testing
// entirely, which is legitimate here: the goal is to trigger the row's own handler,
// not to prove the pixel is clickable for a human (a human would see the picker,
// because the canvas only covers the area when no modal is open).
import { connect } from './_cdp.mjs';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const REPO = 'khavivobe-sudo/dnk-radio';

const c = await connect('http://127.0.0.1:9222', 'railway.com/new/github');

console.log('[1] locating the row and its clickable ancestor');
const target = await c.evaluate(`(() => {
  const want = ${JSON.stringify(REPO)};
  const leaf = [...document.querySelectorAll('*')].find((e) => (e.innerText || '').trim() === want);
  if (!leaf) return null;

  // Walk up to the element that actually has a pointer handler: the list item,
  // which is a sibling-level wrapper with a fixed height, not the text node.
  let el = leaf;
  for (let i = 0; i < 8 && el.parentElement; i++) {
    el = el.parentElement;
    const r = el.getBoundingClientRect();
    // A row is wide and short; stop at the first ancestor shaped like a row.
    if (r.height > 30 && r.height < 90 && r.width > 300) break;
  }

  const r = el.getBoundingClientRect();
  return JSON.stringify({
    tag: el.tagName.toLowerCase(),
    cls: (el.className || '').toString().slice(0, 120),
    box: [Math.round(r.x), Math.round(r.y), Math.round(r.width), Math.round(r.height)],
  });
})()`);

if (!target) {
  console.error('  row not found');
  await c.close();
  process.exit(2);
}
console.log('  ' + target);

console.log('[2] dispatching pointer + mouse events at the row');
const fired = await c.evaluate(`(() => {
  const want = ${JSON.stringify(REPO)};
  const leaf = [...document.querySelectorAll('*')].find((e) => (e.innerText || '').trim() === want);
  let el = leaf;
  for (let i = 0; i < 8 && el.parentElement; i++) {
    el = el.parentElement;
    const r = el.getBoundingClientRect();
    if (r.height > 30 && r.height < 90 && r.width > 300) break;
  }
  const r = el.getBoundingClientRect();
  const cx = r.x + r.width / 2;
  const cy = r.y + r.height / 2;
  const opts = { bubbles: true, cancelable: true, clientX: cx, clientY: cy, button: 0, buttons: 1, view: window };
  const log = [];
  for (const type of ['pointerover', 'pointerenter', 'pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click']) {
    try {
      const Ev = type.startsWith('pointer') ? PointerEvent : MouseEvent;
      el.dispatchEvent(new Ev(type, opts));
      log.push(type);
    } catch (e) {
      log.push(type + ':ERR');
    }
  }
  return log.join(',');
})()`);
console.log('  fired: ' + fired);

await sleep(12000);
const st = await c.state();
console.log(`[3] url: ${st.url}`);
console.log(`  text: ${st.text.slice(0, 400)}`);
await c.screenshot('C:\\Users\\dunuk\\rw-after-dispatch.png');
await c.close();
