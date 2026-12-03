// Confirm the browser is actually signed in, and read what the shell rendered.
import { connect } from './_cdp.mjs';

const c = await connect('http://127.0.0.1:9222', 'dnk-api-production');

const state = JSON.parse(
  await c.evaluate(`(() => {
    let keys = [];
    try {
      keys = Object.keys(localStorage);
    } catch (e) {
      keys = ['blocked: ' + e.message];
    }
    const tokenish = keys.filter((k) => /token|session|auth|dnk/i.test(k));
    return JSON.stringify({
      url: location.href,
      storageKeys: keys.slice(0, 12),
      authKeys: tokenish,
      bodyText: document.body.innerText.replace(/\\s+/g, ' ').slice(0, 300),
    });
  })()`),
);

console.log(JSON.stringify(state, null, 2));

c.close();
