// Create the dnk-radio repository through GitHub's own form.
//
// Steps that had to be discovered by looking at the real page rather than assumed:
//   * the name field id is `repository-name-input`
//   * the submit button is BELOW the fold, so it must be scrolled into view first
//   * the page renders in Vietnamese, so the label is "Tạo kho lưu trữ"
//
// The script reports what it sees at each step, so a failure names the step.
import { connect } from './_cdp.mjs';

const REPO = process.argv.find((a) => a.startsWith('--repo='))?.slice(7) ?? 'dnk-radio';

const c = await connect('http://127.0.0.1:9222', 'github.com');

console.log('[1] opening /new');
await c.goto('https://github.com/new', 6000);
let st = await c.state();
if (!st.url.includes('/new')) {
  console.error(`  unexpected page: ${st.url}`);
  process.exit(1);
}

console.log('[2] filling name');
await c.fill('repository-name-input', REPO);
await new Promise((r) => setTimeout(r, 500));

console.log('[3] filling description');
await c.fill('Description', 'DNK Radio - live audio social app (Flutter + Node)');
await new Promise((r) => setTimeout(r, 500));

console.log('[4] scrolling to the submit button');
await c.evaluate(`(() => {
  const btn = [...document.querySelectorAll('button')].find((b) => {
    const t = (b.innerText || '').trim().toLowerCase();
    return t.includes('create repository') || t.includes('tạo kho lưu trữ');
  });
  if (!btn) return 'not-found';
  btn.scrollIntoView({ block: 'center' });
  return 'ok';
})()`);
await new Promise((r) => setTimeout(r, 800));

console.log('[5] clicking submit');
const label = await c.evaluate(`(() => {
  const btn = [...document.querySelectorAll('button')].find((b) => {
    const t = (b.innerText || '').trim().toLowerCase();
    return t.includes('create repository') || t.includes('tạo kho lưu trữ');
  });
  if (!btn) return null;
  const b = btn.getBoundingClientRect();
  return JSON.stringify({ x: Math.round(b.x + b.width / 2), y: Math.round(b.y + b.height / 2), text: btn.innerText.trim(), disabled: btn.disabled });
})()`);

if (!label) {
  console.error('  submit button not found');
  await c.screenshot('C:\\Users\\dunuk\\gh-no-submit.png');
  await c.close();
  process.exit(2);
}

const box = JSON.parse(label);
console.log(`  button: "${box.text}" disabled=${box.disabled} at ${box.x},${box.y}`);
if (box.disabled) {
  console.error('  button is disabled - the form is not valid');
  await c.screenshot('C:\\Users\\dunuk\\gh-disabled.png');
  await c.close();
  process.exit(3);
}

await c.click(box.x, box.y);
await new Promise((r) => setTimeout(r, 8000));

st = await c.state();
console.log(`[6] landed on: ${st.url}`);
console.log(`  title: ${st.title}`);

const ok = new RegExp(`/${REPO}(/|$)`).test(st.url);
if (!ok) {
  console.error('  repository was not created');
  await c.screenshot('C:\\Users\\dunuk\\gh-create-result.png');
  console.log('  page text: ' + st.text.slice(0, 400));
  await c.close();
  process.exit(4);
}

console.log(`  created: https://github.com/${st.url.split('/').slice(3, 5).join('/')}`);
await c.close();
