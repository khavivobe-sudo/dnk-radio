// Select a repository in Railway's GitHub picker and start the deploy.
import { connect } from './_cdp.mjs';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const REPO = process.argv.find((a) => a.startsWith('--repo='))?.slice(7) ?? 'khavivobe-sudo/dnk-radio';

const c = await connect('http://127.0.0.1:9222', 'railway.com/new/github');

const st = await c.state();
console.log(`page: ${st.url}`);
console.log(`repos visible: ${st.text.includes(REPO)}`);

console.log(`[1] clicking ${REPO}`);
const hit = await c.evaluate(`(() => {
  const want = ${JSON.stringify(REPO)};
  for (const el of document.querySelectorAll('*')) {
    const t = (el.innerText || '').trim();
    if (t !== want) continue;
    const r = el.getBoundingClientRect();
    if (r.width < 20 || r.height < 10) continue;
    // Deepest match wins: the row, not the list around it.
    let depth = 0;
    for (let p = el; p; p = p.parentElement) depth++;
    el.setAttribute('data-dnk-depth', String(depth));
  }
  let best = null;
  let bestDepth = -1;
  for (const el of document.querySelectorAll('[data-dnk-depth]')) {
    const d = Number(el.getAttribute('data-dnk-depth'));
    if (d > bestDepth) { bestDepth = d; best = el; }
  }
  if (!best) return null;
  best.scrollIntoView({ block: 'center' });
  const b = best.getBoundingClientRect();
  return JSON.stringify({ x: Math.round(b.x + b.width / 2), y: Math.round(b.y + b.height / 2), text: best.innerText.trim().slice(0, 60) });
})()`);

if (!hit) {
  console.error(`  ${REPO} not found on screen`);
  await c.screenshot('C:\\Users\\dunuk\\rw-no-repo.png');
  await c.close();
  process.exit(2);
}

const box = JSON.parse(hit);
console.log(`  clicking "${box.text}" at ${box.x},${box.y}`);
await c.click(box.x, box.y);
await sleep(10000);

const after = await c.state();
console.log(`[2] now at: ${after.url}`);
console.log(`  text: ${after.text.slice(0, 350)}`);
await c.screenshot('C:\\Users\\dunuk\\rw-deploying.png');
await c.close();
