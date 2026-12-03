// Diagnose why clicking the repository row does nothing.
//
// Two candidates: an invisible overlay intercepting the click, or the row only
// responding to pointer events (Railway's list is a Radix-style component that
// listens for pointerdown, not click). This reports what the hit test actually
// returns and what handlers exist.
import { connect } from './_cdp.mjs';

const c = await connect('http://127.0.0.1:9222', 'railway.com/new/github');

const info = JSON.parse(
  await c.evaluate(`(() => {
    // What is on top at the row's centre?
    const el = document.elementFromPoint(1180, 472);
    const chain = [];
    for (let e = el; e && chain.length < 6; e = e.parentElement) {
      chain.push({
        tag: e.tagName.toLowerCase(),
        cls: (e.className || '').toString().slice(0, 80),
        role: e.getAttribute('role') || '',
        text: (e.innerText || '').trim().slice(0, 40),
      });
    }
    // What sits directly at the text of the row?
    const row = [...document.querySelectorAll('*')].find(
      (e) => (e.innerText || '').trim() === 'khavivobe-sudo/dnk-radio',
    );
    const rb = row ? row.getBoundingClientRect() : null;

    return JSON.stringify({
      atPoint: el ? { tag: el.tagName.toLowerCase(), cls: (el.className || '').toString().slice(0, 80) } : null,
      chain,
      rowExists: Boolean(row),
      rowBox: rb ? [Math.round(rb.x), Math.round(rb.y), Math.round(rb.width), Math.round(rb.height)] : null,
      // Radix rows expose data-radix-collection-item or role=menuitem/option.
      rowAttrs: row
        ? [...row.attributes].map((a) => a.name + '=' + a.value.slice(0, 40))
        : [],
    });
  })()`),
);

console.log(JSON.stringify(info, null, 2));
await c.close();
