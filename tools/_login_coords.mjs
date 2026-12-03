// Sign in to production using precise coordinates.
//
// Flutter's release web build does not publish a semantics tree, so there is no DOM
// to query: the only way in is to click where the widget was painted.
//
// ## The devicePixelRatio trap
//
// `Page.captureScreenshot` returns the framebuffer at the device pixel ratio
// (1.25 here), so the PNG is 1920x912 while the CSS viewport is 1536x730.
// `Input.dispatchMouseEvent` takes CSS pixels. Using image pixels directly lands
// ~25% off — far enough to miss every field, which is why the earlier attempt typed
// into nothing while the form kept reporting "please enter your email".
//
// Every coordinate below is measured on the CSS viewport.
import { connect } from './_cdp.mjs';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const USER = process.argv.find((a) => a.startsWith('--user='))?.slice(7) ?? 'chubosua';
const PASS = process.env.DNK_PW ?? '';
if (!PASS) {
  console.error('DNK_PW not set');
  process.exit(1);
}

const c = await connect('http://127.0.0.1:9222', 'dnk-api-production');

const vp = JSON.parse(await c.evaluate('JSON.stringify({w: innerWidth, h: innerHeight, dpr: devicePixelRatio})'));
console.log(`viewport: ${vp.w}x${vp.h} @${vp.dpr}x`);

// The login card is centred. Positions are fractions of the viewport, derived from
// the rendered layout: the email field sits at ~68% height, password at ~77%, and
// the submit button at ~87% of a 730px-tall viewport.
const W = vp.w;
const H = vp.h;
const cx = Math.round(W / 2);
const emailY = Math.round(H * 0.679);
const passY = Math.round(H * 0.766);
const submitY = Math.round(H * 0.868);

console.log(`email ≈ (${cx}, ${emailY})  password ≈ (${cx}, ${passY})  submit ≈ (${cx}, ${submitY})`);

// ---- email ---------------------------------------------------------------
console.log('\n[1] email field');
await c.click(cx, emailY);
await sleep(700);
// Select-all then delete: the field may still hold text from a previous attempt.
await c.send('Input.dispatchKeyEvent', { type: 'keyDown', key: 'a', code: 'KeyA', windowsVirtualKeyCode: 65, modifiers: 2 });
await c.send('Input.dispatchKeyEvent', { type: 'keyUp', key: 'a', code: 'KeyA', windowsVirtualKeyCode: 65, modifiers: 2 });
await sleep(200);
await c.send('Input.dispatchKeyEvent', { type: 'keyDown', key: 'Backspace', code: 'Backspace', windowsVirtualKeyCode: 8 });
await c.send('Input.dispatchKeyEvent', { type: 'keyUp', key: 'Backspace', code: 'Backspace', windowsVirtualKeyCode: 8 });
await sleep(300);
await c.send('Input.insertText', { text: USER });
await sleep(700);
await c.screenshot('C:\\Users\\dunuk\\login-step1-email.png');

// ---- password ------------------------------------------------------------
console.log('[2] password field');
await c.click(cx, passY);
await sleep(700);
await c.send('Input.insertText', { text: PASS });
await sleep(700);
await c.screenshot('C:\\Users\\dunuk\\login-step2-password.png');

// ---- submit --------------------------------------------------------------
console.log('[3] submit');
await c.click(cx, submitY);
await sleep(4000);

// The app may show a validation error; if the fields are still visible, try Enter.
const stillOnLogin = await c.evaluate(`location.hash.includes('login') || document.body.innerText.includes('Đăng nhập')`);
console.log(`still on login: ${stillOnLogin}`);

await sleep(9000);

const after = JSON.parse(
  await c.evaluate(`JSON.stringify({
    url: location.href,
    text: document.body.innerText.replace(/\\s+/g, ' ').slice(0, 250),
  })`),
);
console.log(`\nurl: ${after.url}`);
console.log(`text: ${after.text}`);
await c.screenshot('C:\\Users\\dunuk\\login-result.png');
console.log('\nscreenshot: C:\\Users\\dunuk\\login-result.png');

c.close();
