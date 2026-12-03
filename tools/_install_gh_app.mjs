// Install the Railway GitHub App on the account.
//
// Coordinate clicks missed: the page re-renders after the radio selection, which
// moves the submit button, so a precomputed box lands on nothing. Clicking the
// actual elements by id/role is stable across that re-render.
import { connect } from './_cdp.mjs';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const c = await connect('http://127.0.0.1:9222', 'github.com/apps/railway-app');

console.log('[1] selecting "All repositories"');
const sel = await c.evaluate(`(() => {
  const radio = document.getElementById('install_target_all');
  if (!radio) return 'no-radio';
  radio.click();
  return radio.checked ? 'checked' : 'clicked';
})()`);
console.log(`  ${sel}`);
await sleep(1500);

console.log('[2] submitting');
const submit = await c.evaluate(`(() => {
  const btn = [...document.querySelectorAll('button')].find((b) => {
    const t = (b.innerText || '').trim().toLowerCase();
    return t.includes('install') || t.includes('cài đặt');
  });
  if (!btn) return 'no-button';
  if (btn.disabled) return 'disabled';
  btn.click();
  return 'clicked:' + btn.innerText.trim().slice(0, 40);
})()`);
console.log(`  ${submit}`);

await sleep(10000);
const st = await c.state();
console.log(`  url: ${st.url}`);
console.log(`  title: ${st.title}`);
console.log(`  text: ${st.text.slice(0, 300)}`);
await c.screenshot('C:\\Users\\dunuk\\gh-install-result.png');
await c.close();
