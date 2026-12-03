// Probe the GitHub "new repository" form for its visibility controls.
//
// The visibility picker is not a native `<input type=radio>`: it is a list of
// clickable rows rendered by React. Enumerating by visible text is the only
// reliable way to find them, and doing that here (rather than inline in the shell)
// keeps the template literals intact.
import { connect } from './_cdp.mjs';

const c = await connect('http://127.0.0.1:9222', 'github.com/new');

const rows = await c.evaluate(`(() => {
  const out = [];
  for (const el of document.querySelectorAll('label, div, span, button')) {
    const t = (el.innerText || '').trim();
    if (!t || t.length > 40) continue;
    if (!/riêng tư|công khai|private|public/i.test(t)) continue;
    const b = el.getBoundingClientRect();
    if (b.width < 10 || b.height < 10) continue;
    out.push({
      tag: el.tagName.toLowerCase(),
      text: t,
      box: [Math.round(b.x), Math.round(b.y), Math.round(b.width), Math.round(b.height)],
    });
  }
  return JSON.stringify(out.slice(0, 15));
})()`);

console.log(rows);
c.close();
