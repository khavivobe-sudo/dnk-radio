// Create a Railway project from the GitHub repo and add PostgreSQL.
//
// Railways's UI is a React app with shadow-free but hash-less routing, so this
// walks it the way a person would: sign-in check, dashboard, "New Project",
// "Deploy from GitHub repo", pick the repo. Each step reports the URL it reached
// so a failure points at the exact screen.
import { connect } from './_cdp.mjs';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const REPO = process.argv.find((a) => a.startsWith('--repo='))?.slice(7) ?? 'dnk-radio';
const PROJECT = process.argv.find((a) => a.startsWith('--project='))?.slice(10) ?? 'dnk-radio';

const c = await connect('http://127.0.0.1:9222', 'railway');

const step = (n, msg) => console.log(`\n[${n}] ${msg}`);

// ---------------------------------------------------------------------------
step(1, 'opening Railway dashboard');
await c.goto('https://railway.com/dashboard', 8000);
let st = await c.state();
console.log(`  url: ${st.url}`);

if (/login|signin/i.test(st.url)) {
  console.error('  not signed in to Railway — sign in in the browser first, then re-run');
  await c.close();
  process.exit(2);
}

// ---------------------------------------------------------------------------
step(2, 'starting a new project');
await c.goto('https://railway.com/new', 7000);
st = await c.state();
console.log(`  url: ${st.url}`);
console.log(`  text: ${st.text.slice(0, 300)}`);

// The new-project screen offers several sources; pick the GitHub one.
const clicked = await c.evaluate(`(() => {
  const els = [...document.querySelectorAll('a,button,[role=button],div[role=button]')];
  const hit = els.find((e) => {
    const t = (e.innerText || '').toLowerCase();
    return t.includes('github repo') || t.includes('deploy from github');
  });
  if (!hit) return null;
  hit.scrollIntoView({ block: 'center' });
  const b = hit.getBoundingClientRect();
  return JSON.stringify({ x: Math.round(b.x + b.width / 2), y: Math.round(b.y + b.height / 2), text: hit.innerText.trim().slice(0, 60) });
})()`);

if (!clicked) {
  console.error('  could not find the "Deploy from GitHub repo" option');
  await c.screenshot('C:\\Users\\dunuk\\rw-new.png');
  await c.close();
  process.exit(3);
}

const box = JSON.parse(clicked);
console.log(`  clicking: "${box.text}"`);
await c.click(box.x, box.y);
await sleep(6000);

st = await c.state();
console.log(`  now at: ${st.url}`);
console.log(`  text: ${st.text.slice(0, 400)}`);

await c.screenshot('C:\\Users\\dunuk\\rw-github-picker.png');
await c.close();
