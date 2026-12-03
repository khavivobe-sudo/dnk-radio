// Dump every button and the repository-access section on the GitHub App
// installation page, so the correct control can be identified rather than guessed.
import { connect } from './_cdp.mjs';

const c = await connect('http://127.0.0.1:9222', 'github.com/settings/installations');

const buttons = JSON.parse(
  await c.evaluate(`(() => {
    const out = [];
    for (const b of document.querySelectorAll('button, input[type=submit], summary')) {
      const r = b.getBoundingClientRect();
      if (r.width < 4 || r.height < 4) continue;
      out.push({
        tag: b.tagName.toLowerCase(),
        type: b.type || '',
        text: ((b.innerText || b.value || '') + '').trim().slice(0, 40),
        disabled: b.disabled ?? null,
        box: [Math.round(r.x), Math.round(r.y), Math.round(r.width), Math.round(r.height)],
      });
    }
    return JSON.stringify(out);
  })()`),
);
console.log('--- buttons ---');
for (const b of buttons) console.log(JSON.stringify(b));

const section = await c.evaluate(`(() => {
  const t = document.body.innerText;
  const i = t.indexOf('Repository access');
  return i >= 0 ? t.slice(i, i + 300).replace(/\\s+/g, ' ') : 'section not found';
})()`);
console.log('\n--- repository access section ---');
console.log(section);

await c.close();
