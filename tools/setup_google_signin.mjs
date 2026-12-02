#!/usr/bin/env node
/**
 * Configure Google Sign-In for this deployment in one step.
 *
 * ## The actual failure
 *
 * The user's report was "đăng nhập Google báo chưa bật trên máy chủ". The app was
 * right: `GOOGLE_CLIENT_ID` was empty, so `verifyGoogleIdToken` refuses every
 * token and `/config` hands the app an empty `googleClientId`, which the login
 * screen turns into "Google chưa được bật". Nothing was broken in code — the
 * deployment had no OAuth client.
 *
 * This script removes the guesswork from that setup. It takes the client IDs the
 * operator created in Google Cloud Console and writes a correct `.env`, then
 * prints the exact remaining manual steps (there are two that only a human can
 * do: creating the OAuth client, and adding the signing SHA-1).
 *
 * ## Usage
 *
 *   node tools/setup_google_signin.mjs \
 *     --web=1234-abc.apps.googleusercontent.com \
 *     --android=1234-def.apps.googleusercontent.com \
 *     [--ios=1234-ghi.apps.googleusercontent.com] \
 *     [--env=backend/.env]
 *
 * Idempotent: re-running with the same IDs rewrites the same lines in place and
 * leaves every other key untouched.
 */
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');

const args = new Map();
for (const raw of process.argv.slice(2)) {
  const m = /^--([a-z-]+)=(.*)$/.exec(raw);
  if (m) args.set(m[1], m[2].trim());
}

const web = args.get('web') ?? '';
const android = args.get('android') ?? '';
const ios = args.get('ios') ?? '';
const envPath = path.resolve(ROOT, args.get('env') ?? 'backend/.env');

const SUFFIX = '.apps.googleusercontent.com';
function checkId(label, value) {
  if (!value) return null;
  if (!value.endsWith(SUFFIX)) {
    throw new Error(
      `${label} client id must end with "${SUFFIX}" — got "${value}".\n` +
        'Copy it from Google Cloud Console → APIs & Services → Credentials.',
    );
  }
  if (!/^\d+-[a-z0-9]+\.apps\.googleusercontent\.com$/i.test(value)) {
    throw new Error(`${label} client id does not look like a Google OAuth client id: "${value}"`);
  }
  return value;
}

const ids = {
  web: checkId('--web', web),
  android: checkId('--android', android),
  ios: checkId('--ios', ios),
};

if (!ids.web) {
  console.error(
    [
      'Missing --web. That value is mandatory: it is the audience the server',
      'verifies every id_token against, and the id it hands to the app via /config.',
      '',
      'Where to get it:',
      '  1. https://console.cloud.google.com/apis/credentials',
      '  2. Create Credentials → OAuth client ID',
      '  3. Application type: Web application  → copy the client ID',
      '  4. Repeat with type "Android" (needs your signing SHA-1) → pass to --android',
      '',
      'Then run:',
      '  node tools/setup_google_signin.mjs --web=<web-id> --android=<android-id>',
    ].join('\n'),
  );
  process.exit(1);
}

// `GOOGLE_CLIENT_ID` is the server-side allow-list: every audience we accept.
// The web id must appear here because the app requests a token for it.
const audienceList = [ids.web, ids.android, ids.ios].filter(Boolean).join(',');

// ---------------------------------------------------------------------------
// Write .env, preserving everything that is already there.
// ---------------------------------------------------------------------------
let text = existsSync(envPath) ? readFileSync(envPath, 'utf8') : '';
const hadFile = existsSync(envPath);

function upsert(source, key, value) {
  const line = `${key}=${value}`;
  const re = new RegExp(`^${key}=.*$`, 'm');
  if (re.test(source)) return source.replace(re, line);
  return `${source.replace(/\s*$/, '')}\n${line}\n`;
}

text = upsert(text, 'GOOGLE_CLIENT_ID', audienceList);
text = upsert(text, 'GOOGLE_SERVER_CLIENT_ID', ids.web);

// A dev .env also needs the secrets the server refuses to start without.
const NEEDS = {
  JWT_ACCESS_SECRET: 'dev-access-secret-change-me-0123456789abcdef',
  JWT_REFRESH_SECRET: 'dev-refresh-secret-change-me-0123456789abcdef',
  ADMIN_THUYDUY_PASSWORD: 'Dnk@ThuyDuy2026',
  ADMIN_CHUBOSUA_PASSWORD: 'Dnk@ChuBoSua2026',
};
for (const [k, v] of Object.entries(NEEDS)) {
  if (!new RegExp(`^${k}=`, 'm').test(text)) text = upsert(text, k, v);
}

if (!/^NODE_ENV=/m.test(text)) text = upsert(text, 'NODE_ENV', 'development');

writeFileSync(envPath, text, 'utf8');

// ---------------------------------------------------------------------------
// Report
// ---------------------------------------------------------------------------
console.log(`\n${hadFile ? 'Updated' : 'Created'} ${path.relative(ROOT, envPath)}\n`);
console.log('  GOOGLE_CLIENT_ID        = ' + audienceList);
console.log('  GOOGLE_SERVER_CLIENT_ID = ' + ids.web);
console.log('');

console.log('Now verify it took effect:');
console.log('  cd backend && node src/main.ts          # start the server');
console.log('  curl -s localhost:3000/api/v1/config | grep -o \'"googleClientId":"[^"]*"\'\n');

console.log('Remaining manual steps (only you can do these):\n');
console.log('  1. Add every signing SHA-1 to the ANDROID OAuth client.');
console.log('     Without this, Google returns ApiException: 10 (DEVELOPER_ERROR) and');
console.log('     login fails on a release build even though the code is correct:');
console.log('       cd apps/mobile/android && ./gradlew signingReport');
console.log('     Copy the SHA1 of the "release" variant into:');
console.log('       Google Cloud Console → Credentials → your Android client →');
console.log('       "Certificate fingerprint (SHA-1)"');
console.log('');
console.log('     You need THREE fingerprints for a full release pipeline:');
console.log('       * your local release keystore      (gradlew signingReport)');
console.log('       * the Play App Signing certificate (Play Console → App integrity)');
console.log('       * the upload key certificate       (if you use Play App Signing)');
console.log('');
console.log('  2. Enable the Google Sign-In API for the project:');
console.log('       https://console.cloud.google.com/apis/library/identitytoolkit.googleapis.com');
console.log('');
console.log('  3. On the OAuth consent screen, publish the app (not "Testing"), or only');
console.log('     the test users you listed will be able to sign in.\n');
