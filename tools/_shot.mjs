import { connect } from './_cdp.mjs';

const c = await connect('http://127.0.0.1:9222', 'dnk-api-production');
const state = await c.evaluate(`JSON.stringify({
  canvases: document.querySelectorAll('canvas').length,
  text: document.body.innerText.replace(/\\s+/g, ' ').slice(0, 300),
  glassChildren: document.querySelector('flt-glass-pane') ? document.querySelector('flt-glass-pane').children.length : -1,
  sceneHost: Boolean(document.querySelector('flt-scene-host')),
  flutterView: Boolean(document.querySelector('flutter-view')),
  loadingGone: !document.getElementById('loading'),
  config: window.flutterConfiguration || null,
})`);
console.log(state);
await c.screenshot('C:/Users/dunuk/prod-now.png');
console.log('screenshot saved');
c.close();
