// Print the server endpoints compiled into a Flutter APK's AOT snapshot.
//
//   node tools/inspect_apk_endpoints.mjs dist/DNK-Radio-v5.1.1-b51-release.apk
//
// Answers "which backend does this build actually talk to" without installing
// it. This matters because a build made without `--dart-define=BASE_API_URL`
// silently falls back to `http://localhost:8080`, which on a phone means the
// phone itself — every request then fails with a network error and the app
// reports the server as unavailable.

import { readFileSync } from 'node:fs';
import { inflateRawSync } from 'node:zlib';

const apkPath = process.argv[2];
if (!apkPath) {
  console.error('usage: node tools/inspect_apk_endpoints.mjs <file.apk>');
  process.exit(2);
}

const buf = readFileSync(apkPath);

function zipEntries(b) {
  let eocd = -1;
  for (let i = b.length - 22; i >= Math.max(0, b.length - 66000); i--) {
    if (b.readUInt32LE(i) === 0x06054b50) { eocd = i; break; }
  }
  if (eocd < 0) throw new Error('not a zip');
  const count = b.readUInt16LE(eocd + 10);
  let p = b.readUInt32LE(eocd + 16);
  const out = [];
  for (let n = 0; n < count; n++) {
    const method = b.readUInt16LE(p + 10);
    const compSize = b.readUInt32LE(p + 20);
    const nameLen = b.readUInt16LE(p + 28);
    const extraLen = b.readUInt16LE(p + 30);
    const commentLen = b.readUInt16LE(p + 32);
    const localOffset = b.readUInt32LE(p + 42);
    out.push({
      name: b.toString('utf8', p + 46, p + 46 + nameLen),
      method, compSize, localOffset,
    });
    p += 46 + nameLen + extraLen + commentLen;
  }
  return out;
}

function entryData(entry) {
  const p = entry.localOffset;
  const nameLen = buf.readUInt16LE(p + 26);
  const extraLen = buf.readUInt16LE(p + 28);
  const start = p + 30 + nameLen + extraLen;
  const raw = buf.subarray(start, start + entry.compSize);
  return entry.method === 0 ? raw : inflateRawSync(raw);
}

const entries = zipEntries(buf);

// One ABI is enough: all three libapp.so files are the same Dart snapshot.
const target = entries.find((e) => /^lib\/arm64-v8a\/libapp\.so$/.test(e.name))
  ?? entries.find((e) => /^lib\/.*\/libapp\.so$/.test(e.name));
if (!target) {
  console.error('no libapp.so in this APK');
  process.exit(2);
}

const text = entryData(target).toString('latin1');
const urls = [...new Set(text.match(/https?:\/\/[a-zA-Z0-9.\-:]+/g) ?? [])].sort();

console.log(`APK: ${apkPath}`);
console.log(`snapshot: ${target.name}`);
console.log('');
console.log('URLs compiled in:');
for (const u of urls) console.log(`  ${u}`);

const prod = urls.filter((u) => u.includes('app.dunukha.store') || u.includes('railway.app'));
const local = urls.filter((u) => /localhost|127\.0\.0\.1/.test(u));

console.log('');
if (prod.length > 0) {
  console.log(`PRODUCTION endpoint baked in: yes (${prod.length} URL(s))`);
} else {
  console.log('PRODUCTION endpoint baked in: NO — this APK will not reach the backend.');
}
// The localhost strings are the LAN-tester fallback and are expected; they are
// reported for completeness, not as a failure.
console.log(`localhost literals: ${local.length} (expected — ServerConfig LAN fallback)`);
