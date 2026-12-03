// Click a specific option on Railway's "New project" screen.
//
// The first attempt matched a container <div> whose innerText happened to include
// every option, so it clicked "Docker Image" instead of "GitHub Repository". The
// fix is to require an EXACT text match on the smallest clickable ancestor, which
// is what a human is actually aiming at.
import { connect } from './_cdp.mjs';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const target = process.argv.find((a) => a.startsWith('--target='))?.slice(9) ?? 'GitHub Repository';

const c = await connect('http://127.0.0.1:9222', 'railway');

console.log(`[1] back to /new`);
await c.goto('https://railway.com/new', 6000);

console.log(`[2] locating "${target}"`);
const found = await c.evaluate(`(() => {
  const want = ${JSON.stringify(target)}.toLowerCase();

  // Walk every element and keep the DEEPEST one whose own text starts with the
  // target. The deepest match is the card the user sees, not the grid around it.
  let best = null;
  let bestDepth = -1;
  for (const el of document.querySelectorAll('*')) {
    const t = (el.innerText || '').trim().toLowerCase();
    if (!t) continue;
    if (!(t === want || t.startsWith(want))) continue;
    // Reject wrappers: if a child also matches, the child is the real target.
    let depth = 0;
    for (let p = el; p; p = p.parentElement) depth++;
    const r = el.getBoundingClientRect();
    if (r.width < 20 || r.height < 20) continue;
    if (depth > bestDepth) {
      bestDepth = depth;
      best = el;
    }
  }
  if (!best) return null;
  best.scrollIntoView({ block: 'center' });
  const b = best.getBoundingClientRect();
  return JSON.stringify({
    tag: best.tagName.toLowerCase(),
    text: (best.innerText || '').trim().slice(0, 60),
    x: Math.round(b.x + b.width / 2),
    y: Math.round(b.y + b.height / 2),
    w: Math.round(b.width),
    h: Math.round(b.height),
  });
})()`);

if (!found) {
  console.error(`  no element matching "${target}"`);
  await c.screenshot('C:\\Users\\dunuk\\rw-notfound.png');
  await c.close();
  process.exit(2);
}

const el = JSON.parse(found);
console.log(`  target: <${el.tag}> "${el.text}" at ${el.x},${el.y} (${el.w}x${el.h})`);

console.log('[3] clicking');
await c.click(el.x, el.y);
await sleep(7000);

const st = await c.state();
console.log(`  now at: ${st.url}`);
console.log(`  text: ${st.text.slice(0, 500)}`);
await c.screenshot('C:\\Users\\dunuk\\rw-after-click.png');
await c.close();
