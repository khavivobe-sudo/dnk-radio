// Find out why the Flutter web app never mounts in production.
//
// The splash HTML renders (DNK RADIO / NGÔI NHÀ ÂM NHẠC) but no `<flt-glass-pane>`
// appears and no canvas is created, so `main.dart.js` either failed to load, threw
// before runApp(), or the engine never started. This checks each of those in order.
import { connect } from './_cdp.mjs';

const URL = 'https://dnk-api-production.up.railway.app';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const c = await connect('http://127.0.0.1:9222', 'about:blank');

// Listen to CDP's own network + console domains: they see failures that a JS
// `fetch` wrapper cannot (script loads are not fetch calls).
const seen = [];
await c.send('Network.enable');
await c.send('Log.enable');
await c.send('Runtime.enable');

// The client does not expose event subscriptions in _cdp.mjs, so poll the DOM and
// the resource timings instead — those survive even a hard failure.
await c.goto(URL, 20000);

for (let i = 0; i < 6; i++) {
  const state = JSON.parse(
    await c.evaluate(`JSON.stringify({
      t: Math.round(performance.now()),
      glass: Boolean(document.querySelector('flt-glass-pane')),
      canvas: document.querySelectorAll('canvas').length,
      view: Boolean(document.querySelector('flutter-view')),
      scripts: [...document.querySelectorAll('script[src]')].map((s) => s.src.split('/').pop()),
      resources: performance.getEntriesByType('resource')
        .filter((r) => /main\\.dart\\.js|flutter_bootstrap|canvaskit|engine/.test(r.name))
        .map((r) => ({
          name: r.name.split('/').pop(),
          dur: Math.round(r.duration),
          size: r.transferSize,
        })),
      // Flutter writes a boot error here when the engine fails to start.
      bodyChildren: [...document.body.children].map((e) => e.tagName.toLowerCase()),
    })`),
  );
  console.log(`[${i}] t=${state.t}ms glass=${state.glass} canvas=${state.canvas} flutter-view=${state.view}`);
  console.log(`     scripts: ${state.scripts.join(', ') || '(none)'}`);
  console.log(`     resources: ${JSON.stringify(state.resources)}`);
  console.log(`     body: ${state.bodyChildren.join(' ')}`);
  if (state.canvas > 0) break;
  await sleep(4000);
}

// Ask the page directly what happened.
const diag = JSON.parse(
  await c.evaluate(`(() => {
    const out = {};
    try { out.hasFlutterApp = typeof window._flutter !== 'undefined'; } catch (e) { out.hasFlutterApp = 'err'; }
    try { out.hasLoadError = Boolean(window._flutter && window._flutter.loader && window._flutter.loader._didThrow); } catch (e) {}
    const s = document.createElement('script');
    out.ua = navigator.userAgent.slice(0, 80);
    out.onLine = navigator.onLine;
    out.secure = window.isSecureContext;
    out.sab = typeof SharedArrayBuffer !== 'undefined';
    out.wasm = typeof WebAssembly !== 'undefined';
    return JSON.stringify(out);
  })()`),
);
console.log('\n--- environment ---');
console.log(JSON.stringify(diag, null, 2));

await c.close();
