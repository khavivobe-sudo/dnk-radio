// Drive the production web app through a real sign-in and capture the result.
//
// This is the only check that proves the deployed app actually works for a user:
// the splash is gone, the login form renders, and after credentials the app should
// navigate into the feed. Coordinate clicks are used because Flutter paints to a
// canvas — there are no DOM buttons to query.
import { connect } from './_cdp.mjs';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const c = await connect('http://127.0.0.1:9222', 'dnk-api-production');

const state = async () =>
  JSON.parse(
    await c.evaluate(`JSON.stringify({
      canvasCount: document.querySelectorAll('canvas').length,
      glassChildren: document.querySelector('flt-glass-pane') ? document.querySelector('flt-glass-pane').children.length : -1,
      sceneHost: Boolean(document.querySelector('flt-scene-host')),
      loadingGone: !document.getElementById('loading'),
      text: document.body.innerText.replace(/\\s+/g, ' ').slice(0, 200),
    })`),
  );

console.log('initial:', JSON.stringify(await state()));
await c.screenshot('C:\\Users\\dunuk\\prod-login.png');

// The login form sits centred in a ~590px-wide card. Field and button positions
// come from the screenshot (1920x912 viewport): email 957,619 · password 957,700
// · submit 957,791.
console.log('focusing email field');
await c.click(957, 619);
await sleep(600);
await c.send('Input.insertText', { text: 'chubosua' });
await sleep(400);

console.log('focusing password field');
await c.click(957, 700);
await sleep(600);
await c.send('Input.insertText', { text: process.env.DNK_PW ?? '' });
await sleep(400);

await c.screenshot('C:\\Users\\dunuk\\prod-filled.png');

console.log('submitting');
await c.click(957, 791);
await sleep(9000);

console.log('after submit:', JSON.stringify(await state()));
await c.screenshot('C:\\Users\\dunuk\\prod-after-login.png');

c.close();
