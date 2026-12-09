// Binary grep over a built APK: proves no build-time secret, staff admin handle,
// or QA credential ended up in the shipped v6.0 artifact.
//
// The APK is a zip; Dart code lands in lib/*/libapp.so (AOT) and Kotlin/Java in
// classes*.dex, so a plain text search of assets/ is not enough — the strings a
// `--dart-define` compiles in are inside the native snapshot.
//
//   node tools/scan_apk_secrets.mjs releases/DNK-Radio-v6.0.0-b60-release.apk

import { readFileSync } from 'node:fs';
import { inflateRawSync } from 'node:zlib';

const apkPath = process.argv[2];
if (!apkPath) {
  console.error('usage: node tools/scan_apk_secrets.mjs <file.apk>');
  process.exit(2);
}

const NEEDLES = [
  ['staff admin handle (1)', 'thuyduy'],
  ['staff admin handle (2)', 'chubosua'],
  ['QA auto-login password', 'Dnk@ThuyDuy2026'],
  ['QA auto-login password (2)', 'Dnk@ChuBoSua2026'],
  ['QA_AUTO_LOGIN_USER value', 'QA_AUTO_LOGIN_USER'],
  ['QA_AUTO_LOGIN_PASS value', 'QA_AUTO_LOGIN_PASS'],
  ['JWT access secret', 'JWT_ACCESS_SECRET'],
  ['JWT refresh secret', 'JWT_REFRESH_SECRET'],
  ['Admin Portal JWT secret', 'ADMIN_PORTAL_JWT_SECRET'],
  ['Supabase service role key', 'SUPABASE_SERVICE_ROLE_KEY'],
  ['admin seed password env', 'ADMIN_THUYDUY_PASSWORD'],
  ['admin seed password env (2)', 'ADMIN_CHUBOSUA_PASSWORD'],
  ['database url', 'DATABASE_URL'],
  ['service key', 'service_role'],
  ['private key block', 'BEGIN PRIVATE KEY'],
  ['Sieuthicode API URL', 'SIEUTHICODE_API_URL'],
  ['Sieuthicode MB token', 'SIEUTHICODE_MB_TOKEN'],
  ['Sieuthicode MB password', 'SIEUTHICODE_MB_PASSWORD'],
  ['Telegram bot token', 'TELEGRAM_BOT_TOKEN'],
  ['Payment webhook secret', 'PAYMENT_WEBHOOK_SECRET'],
];

const PRODUCTION = [
  'https://app.dunukha.store',
  'wss://app.dunukha.store/rt',
  'https://dnk-api-production.up.railway.app',
  'wss://dnk-api-production.up.railway.app/rt',
  'https://backend-production-7a865091.up.railway.app',
  'wss://backend-production-7a865091.up.railway.app/rt',
  'https://api.dnkradio.app',
  'wss://api.dnkradio.app/rt',
];

function zipEntries(buf) {
  let eocd = -1;
  for (let i = buf.length - 22; i >= Math.max(0, buf.length - 66000); i--) {
    if (buf.readUInt32LE(i) === 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) throw new Error('not a zip: no end-of-central-directory record');

  const count = buf.readUInt16LE(eocd + 10);
  const cdOffset = buf.readUInt32LE(eocd + 16);
  const entries = [];
  let p = cdOffset;

  for (let n = 0; n < count; n++) {
    if (buf.readUInt32LE(p) !== 0x02014b50) throw new Error('bad central directory header');
    const method = buf.readUInt16LE(p + 10);
    const compSize = buf.readUInt32LE(p + 20);
    const nameLen = buf.readUInt16LE(p + 28);
    const extraLen = buf.readUInt16LE(p + 30);
    const commentLen = buf.readUInt16LE(p + 32);
    const localOffset = buf.readUInt32LE(p + 42);
    const name = buf.toString('utf8', p + 46, p + 46 + nameLen);
    entries.push({ name, method, compSize, localOffset });
    p += 46 + nameLen + extraLen + commentLen;
  }
  return entries;
}

function readEntry(buf, entry) {
  const p = entry.localOffset;
  if (buf.readUInt32LE(p) !== 0x04034b50) throw new Error(`bad local header for ${entry.name}`);
  const nameLen = buf.readUInt16LE(p + 26);
  const extraLen = buf.readUInt16LE(p + 28);
  const start = p + 30 + nameLen + extraLen;
  const raw = buf.subarray(start, start + entry.compSize);
  if (entry.method === 0) return raw;
  if (entry.method === 8) return inflateRawSync(raw);
  return null;
}

const apk = readFileSync(apkPath);
const entries = zipEntries(apk);

const TARGETS = entries.filter(
  (e) =>
    /^lib\/.*\.so$/.test(e.name) ||
    /^classes\d*\.dex$/.test(e.name) ||
    e.name === 'assets/flutter_assets/kernel_blob.bin',
);

if (TARGETS.length === 0) {
  console.error('no libapp.so / classes.dex found — is this a Flutter APK?');
  process.exit(2);
}

let failures = 0;
const scanned = [];
let productionSeen = false;

for (const entry of TARGETS) {
  const data = readEntry(apk, entry);
  if (!data) continue;
  scanned.push(`${entry.name} (${(data.length / 1024 / 1024).toFixed(1)} MB)`);
  const text = data.toString('latin1');

  for (const [label, needle] of NEEDLES) {
    if (text.includes(needle)) {
      console.error(`FAIL  ${entry.name}: found ${label}`);
      failures++;
    }
  }

  if (PRODUCTION.some((endpoint) => text.includes(endpoint))) productionSeen = true;
}

if (!productionSeen) {
  console.error('FAIL  no production endpoint is baked in — was the build');
  console.error('      run without --dart-define=BASE_API_URL / WS_URL?');
  failures++;
}

console.log(`scanned: ${scanned.join(', ')}`);
console.log(`secret needles checked: ${NEEDLES.length} x ${TARGETS.length} file(s)`);
console.log(`production endpoint present: ${productionSeen ? 'yes' : 'NO'}`);

if (failures > 0) {
  console.error(`\n${failures} problem(s) found — DO NOT SHIP THIS APK.`);
  process.exit(1);
}
console.log('OK — zero admin/secret strings in native binary, production endpoint baked in.');
