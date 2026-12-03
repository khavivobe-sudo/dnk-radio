// Grant the Railway GitHub App access to all repositories.
//
// The app was installed with "only select repositories", which is why Railway's
// repo picker showed "No repositories found" — the freshly created dnk-radio repo
// was not in the allowed set. This flips the installation to "All repositories".
import { connect } from './_cdp.mjs';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const c = await connect('http://127.0.0.1:9222', 'github.com/settings/installations');

const st = await c.state();
console.log(`page: ${st.title} :: ${st.url}`);

console.log('[1] selecting "All repositories"');
const radio = await c.evaluate(`(() => {
  const el = document.getElementById('install_target_all');
  if (!el) return 'not-found';
  el.click();
  return el.checked ? 'checked' : 'failed';
})()`);
console.log(`  ${radio}`);
if (radio === 'not-found') {
  await c.screenshot('C:\\Users\\dunuk\\gh-no-install-radio.png');
  await c.close();
  process.exit(2);
}
await sleep(1500);

console.log('[2] clicking Save');
const saved = await c.evaluate(`(() => {
  const btns = [...document.querySelectorAll('button, input[type=submit]')];
  const hit = btns.find((b) => {
    const t = ((b.innerText || b.value || '') + '').trim().toLowerCase();
    return t === 'save' || t === 'lưu';
  });
  if (!hit) return 'not-found';
  if (hit.disabled) return 'disabled';
  hit.click();
  return 'clicked';
})()`);
console.log(`  ${saved}`);

await sleep(8000);
const after = await c.state();
console.log(`  now at: ${after.url}`);
console.log(`  text: ${after.text.slice(0, 250)}`);
await c.close();
