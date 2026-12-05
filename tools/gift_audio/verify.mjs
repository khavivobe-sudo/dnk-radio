// Verifies gift WAVs: duration, peak, RMS, clipping, fade-in/out. Usage: node tools/gift_audio/verify.mjs
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const DIR = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../apps/mobile/assets/gifts/audio');
const EXPECT = { gift_flower: 2.5, gift_bicycle: 5, gift_fireworks: 7, gift_countryside_couple: 8, gift_campfire_meteor_vip: 15 };
const db = (x) => (x > 0 ? 20 * Math.log10(x) : -Infinity);
let fail = 0;
console.log('file'.padEnd(26), 'dur(s)'.padStart(7), 'peak dBFS'.padStart(10), 'rms dBFS'.padStart(9), 'head dB'.padStart(8), 'tail dB'.padStart(8), 'edges');
for (const [name, want] of Object.entries(EXPECT)) {
  const b = fs.readFileSync(path.join(DIR, name + '.wav'));
  const ch = b.readUInt16LE(22), sr = b.readUInt32LE(24), n = (b.readUInt32LE(40)) / (2 * ch), dur = n / sr;
  const s = (i) => { let m = 0; for (let c = 0; c < ch; c++) m += b.readInt16LE(44 + (i * ch + c) * 2) / 32768; return m / ch; };
  let pk = 0, sq = 0, clip = 0;
  for (let i = 0; i < n; i++) for (let c = 0; c < ch; c++) { const v = b.readInt16LE(44 + (i * ch + c) * 2) / 32768; pk = Math.max(pk, Math.abs(v)); sq += v * v; if (Math.abs(v) >= 0.999) clip++; }
  const rms = Math.sqrt(sq / (n * ch));
  const seg = (a, z) => { let q = 0; for (let i = Math.round(a * sr); i < Math.round(z * sr); i++) q += s(i) ** 2; return Math.sqrt(q / ((z - a) * sr)); };
  const head = seg(0, 0.4), tail = seg(dur - 0.4, dur), h50 = seg(0, 0.05), t50 = seg(dur - 0.05, dur);
  const errs = [];
  if (Math.abs(dur - want) > 0.05) errs.push('duration');
  if (clip || pk >= 0.999) errs.push('clipping');
  if (pk > 0.75) errs.push('peak>-2.5dB');
  // fades: edge 0.4 s must sit well below body, and the very ends essentially silent
  if (head > rms * 0.5 || tail > rms * 0.5) errs.push('edge-not-quiet');
  if (db(h50) > -50 || db(t50) > -45) errs.push('end-not-silent');
  if (errs.length) fail++;
  console.log(name.padEnd(26), dur.toFixed(3).padStart(7), db(pk).toFixed(2).padStart(10), db(rms).toFixed(2).padStart(9), db(head).toFixed(1).padStart(8), db(tail).toFixed(1).padStart(8), errs.length ? 'FAIL ' + errs.join(',') : 'ok');
}
if (fail) { console.error(fail + ' file(s) failed'); process.exit(1); }
console.log('all ok');
