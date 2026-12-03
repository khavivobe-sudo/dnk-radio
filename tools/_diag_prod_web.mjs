// Diagnose why the production web app hangs on the splash screen.
//
// The Railway logs show `/`, `flutter_bootstrap.js`, `main.dart.js` and every font
// returning 200 — but no `/api/v1/config`, which the app calls during startup. That
// means Flutter boots and then stops. Only the browser console can say why, so this
// captures console errors, page errors and failed network requests.
import { connect } from './_cdp.mjs';

const URL = process.argv.find((a) => a.startsWith('--url='))?.slice(6) ?? 'https://dnk-api-production.up.railway.app';

const c = await connect('http://127.0.0.1:9222', 'about:blank');

// Collect everything the page reports while it boots.
const events = [];
await c.evaluate(`(() => {
  window.__dnkErrors = [];
  window.__dnkRequests = [];
  const oe = console.error.bind(console);
  console.error = (...a) => { window.__dnkErrors.push('ERROR: ' + a.map(String).join(' ').slice(0, 300)); oe(...a); };
  const ow = console.warn.bind(console);
  console.warn = (...a) => { window.__dnkErrors.push('WARN: ' + a.map(String).join(' ').slice(0, 300)); ow(...a); };
  window.addEventListener('error', (e) => {
    window.__dnkErrors.push('PAGEERROR: ' + (e.message || '') + ' @ ' + (e.filename || ''));
  });
  window.addEventListener('unhandledrejection', (e) => {
    window.__dnkErrors.push('REJECT: ' + String(e.reason).slice(0, 300));
  });
  const of = window.fetch;
  window.fetch = (...a) => {
    const u = typeof a[0] === 'string' ? a[0] : (a[0] && a[0].url) || '';
    return of(...a).then((r) => {
      window.__dnkRequests.push(r.status + ' ' + u.slice(0, 120));
      return r;
    }).catch((e) => {
      window.__dnkRequests.push('FAIL ' + u.slice(0, 120) + ' :: ' + e.message);
      throw e;
    });
  };
  return 'instrumented';
})()`);

console.log(`navigating to ${URL}`);
await c.goto(URL, 18000);

const report = JSON.parse(
  await c.evaluate(`JSON.stringify({
    title: document.title,
    text: document.body.innerText.replace(/\\s+/g, ' ').slice(0, 400),
    errors: (window.__dnkErrors || []).slice(0, 25),
    requests: (window.__dnkRequests || []).slice(0, 30),
    canvasCount: document.querySelectorAll('canvas').length,
    fltGlassPane: Boolean(document.querySelector('flt-glass-pane')),
  })`),
);

console.log('\n--- title ---');
console.log(report.title);
console.log('\n--- visible text ---');
console.log(report.text || '(empty — splash only)');
console.log(`\n--- flutter mounted: ${report.fltGlassPane} / canvases: ${report.canvasCount} ---`);
console.log('\n--- console errors ---');
for (const e of report.errors) console.log('  ' + e);
console.log('\n--- network requests ---');
for (const r of report.requests) console.log('  ' + r);

await c.screenshot('C:\\Users\\dunuk\\prod-web.png');
console.log('\nscreenshot: C:\\Users\\dunuk\\prod-web.png');
await c.close();
