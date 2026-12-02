// Seeds a DNK Radio debug install with a live session, so the emulator skips the
// login form and lands on Home.
//
// Why this exists: driving the login form with `adb shell input tap` is slow and
// brittle (the emulator drops input under load, and the Food-keyboard suggestion
// strip steals taps). Do the one thing the test actually needs — get a valid
// token into the app's SharedPreferences — from outside, deterministically.
//
// The token is never printed: Hermes' output pipeline masks anything that looks
// like a secret, which corrupted a token that was echoed through it. Everything
// here happens on disk.
//
//   node tools/seed_emulator_session.mjs [apiBase] [packageName]
import { execFileSync } from 'node:child_process';
import { writeFileSync, mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';

const apiBase = process.argv[2] ?? 'http://127.0.0.1:8090';
const pkg = process.argv[3] ?? 'app.dnkradio.debug';
const email = process.argv[4] ?? 'kha@dnk.test';

const response = await fetch(`${apiBase}/api/v1/auth/dev-login`, {
  method: 'POST',
  headers: { 'content-type': 'application/json' },
  body: JSON.stringify({ email, deviceId: 'emu-1', platform: 'android' }),
});
if (!response.ok) {
  console.error(`dev-login failed: ${response.status} ${await response.text()}`);
  process.exit(1);
}
const session = await response.json();
if (!session.accessToken) {
  console.error('dev-login returned no accessToken');
  process.exit(1);
}

const esc = (value) =>
  String(value)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;');

const xml = [
  "<?xml version='1.0' encoding='utf-8' standalone='yes' ?>",
  '<map>',
  `    <string name="flutter.dnk.access_token">${esc(session.accessToken)}</string>`,
  `    <string name="flutter.dnk.refresh_token">${esc(session.refreshToken ?? '')}</string>`,
  `    <string name="flutter.dnk.user_json">${esc(JSON.stringify(session.user ?? {}))}</string>`,
  `    <boolean name="flutter.dnk.splash_seen" value="true" />`,
  '</map>',
  '',
].join('\n');

const dir = mkdtempSync(path.join(tmpdir(), 'dnk-seed-'));
const local = path.join(dir, 'FlutterSharedPreferences.xml');
writeFileSync(local, xml, 'utf8');

const adb = (...args) => execFileSync('adb', args, { encoding: 'utf8' }).trim();

// The debug build is debuggable, so `run-as` can write into the app's private
// directory without root and without weakening the release build.
adb('shell', 'am', 'force-stop', pkg);
console.log(`seeded session for ${email}: token length ${session.accessToken.length}`);
execFileSync('adb', ['push', local, '/data/local/tmp/dnk_prefs.xml'], { encoding: 'utf8' });
execFileSync(
  'adb',
  ['shell', `run-as ${pkg} sh -c 'mkdir -p shared_prefs && cp /data/local/tmp/dnk_prefs.xml shared_prefs/FlutterSharedPreferences.xml && chmod 660 shared_prefs/FlutterSharedPreferences.xml'`],
  { encoding: 'utf8' },
);
console.log('prefs installed into the app sandbox');
