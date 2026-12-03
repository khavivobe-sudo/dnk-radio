import { connect } from './_cdp.mjs';
const c = await connect('http://127.0.0.1:9222', 'dnk-api-production');
const raw = await c.evaluate(`localStorage.getItem('flutter.dnk.user_json') || 'null'`);
console.log('user_json:', raw);
c.close();
