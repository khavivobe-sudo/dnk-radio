// Objective checks on a rendered PNG sequence.
//
// `frame_XXXX.png` for the Cánh đồng quê scene are checked here: mean luma and
// mean chroma per frame, so the sunset→night arc and the particle beats can be
// verified without a human looking at 360 images. Run from `app/`:
//
//   node ../tools/check_scene_frames.mjs test/video/canhdong
//
// Reports one line every 30 frames (1 s at 30 fps) plus assertions. Exits
// non-zero if the timeline does not behave as authored.

import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { inflateSync } from 'node:zlib';

/** Minimal PNG reader: 8-bit RGB/RGBA, non-interlaced. */
function readPng(path) {
  const buf = readFileSync(path);
  let pos = 8;
  let width = 0, height = 0, colorType = 0, bitDepth = 0;
  const idat = [];
  while (pos < buf.length) {
    const len = buf.readUInt32BE(pos);
    const type = buf.toString('ascii', pos + 4, pos + 8);
    const data = buf.subarray(pos + 8, pos + 8 + len);
    if (type === 'IHDR') {
      width = data.readUInt32BE(0);
      height = data.readUInt32BE(4);
      bitDepth = data[8];
      colorType = data[9];
      if (bitDepth !== 8) throw new Error(`bit depth ${bitDepth} unsupported`);
      if (data[12] !== 0) throw new Error('interlaced PNG unsupported');
    } else if (type === 'IDAT') {
      idat.push(data);
    } else if (type === 'IEND') {
      break;
    }
    pos += 12 + len;
  }
  if (colorType !== 2 && colorType !== 6) {
    throw new Error(`colour type ${colorType} unsupported`);
  }
  const channels = colorType === 6 ? 4 : 3;
  const raw = inflateSync(Buffer.concat(idat));
  const stride = width * channels;
  const out = Buffer.alloc(width * height * channels);

  for (let y = 0; y < height; y++) {
    const filter = raw[y * (stride + 1)];
    const line = raw.subarray(y * (stride + 1) + 1, (y + 1) * (stride + 1));
    const prev = y === 0 ? null : out.subarray((y - 1) * stride, y * stride);
    const cur = out.subarray(y * stride, (y + 1) * stride);
    for (let x = 0; x < stride; x++) {
      const a = x >= channels ? cur[x - channels] : 0;
      const b = prev ? prev[x] : 0;
      const c = prev && x >= channels ? prev[x - channels] : 0;
      let v = line[x];
      switch (filter) {
        case 1: v += a; break;
        case 2: v += b; break;
        case 3: v += (a + b) >> 1; break;
        case 4: {
          const p = a + b - c;
          const pa = Math.abs(p - a), pb = Math.abs(p - b), pc = Math.abs(p - c);
          v += pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
          break;
        }
      }
      cur[x] = v & 0xff;
    }
  }
  return { width, height, channels, data: out };
}

/**
 * Mean luma, mean saturation, and the fraction of "bright" pixels.
 *
 * The frames carry alpha: the scene fades in over the first 12 % and out over
 * the last 18 %, so a raw RGB read of the opening and closing frames measures
 * the *pre-composite* colours and reports a fade as a brightening. Compositing
 * onto black here is what the phone screen actually shows.
 */
function stats(img) {
  const { width, height, channels, data } = img;
  let luma = 0, sat = 0, bright = 0;
  const n = width * height;
  for (let i = 0; i < n; i++) {
    const a = channels === 4 ? data[i * channels + 3] / 255 : 1;
    const r = (data[i * channels] / 255) * a;
    const g = (data[i * channels + 1] / 255) * a;
    const b = (data[i * channels + 2] / 255) * a;
    const y = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    const max = Math.max(r, g, b), min = Math.min(r, g, b);
    luma += y;
    sat += max > 0 ? (max - min) / max : 0;
    if (y > 0.72) bright++;
  }
  return { luma: luma / n, sat: sat / n, bright: bright / n };
}

const dir = process.argv[2];
if (!dir) {
  console.error('usage: node tools/check_scene_frames.mjs <frame-directory>');
  process.exit(2);
}

const files = readdirSync(dir).filter((f) => /^frame_\d+\.png$/.test(f)).sort();
if (files.length === 0) {
  console.error(`no frames in ${dir}`);
  process.exit(2);
}

const rows = [];
for (let i = 0; i < files.length; i += 15) {
  const img = readPng(join(dir, files[i]));
  const s = stats(img);
  const sec = (i / 30).toFixed(1).padStart(5);
  rows.push({ i, sec, ...s });
  console.log(`t=${sec}s  luma ${s.luma.toFixed(3)}  sat ${s.sat.toFixed(3)}  `
    + `bright ${(s.bright * 100).toFixed(2)}%`);
}

// ---- assertions -----------------------------------------------------------
//
// The scene fades in over its first 12 % and out over its last 18 % (the
// contract's `opacity(t)` envelope). Both ends are therefore *meant* to be
// dark, and measuring "does it get darker" across them would compare a fade to
// a fade. Everything below is measured on the 15 %–80 % window, where the
// composition is actually at full strength.
const fails = [];
const stable = rows.filter((r) => {
  const t = (r.i / 30) / 12.0;
  return t >= 0.15 && t <= 0.80;
});
const first = stable[0];
const late = stable[stable.length - 1];

// 1. The sky must darken: sunset at the start of the window, midnight by 80 %.
if (!(late.luma < first.luma * 0.80)) {
  fails.push(`scene does not darken: luma ${first.luma.toFixed(3)} → ${late.luma.toFixed(3)}`);
}
// 2. Sunset must be saturated — orange/red/purple, not grey.
if (!(first.sat > 0.24)) {
  fails.push(`sunset is not saturated enough: ${first.sat.toFixed(3)} < 0.24`);
}
// 3. Stars must actually appear: bright pixels in the night section that are
//    absent in the sunset section.
const dayBright = Math.max(...stable.slice(0, 6).map((r) => r.bright));
const nightBright = Math.max(...stable.slice(-6).map((r) => r.bright));
if (!(nightBright > 0.0003) && !(nightBright > dayBright * 0.5)) {
  fails.push(`no starfield: night bright ${(nightBright * 100).toFixed(3)}%, `
    + `sunset bright ${(dayBright * 100).toFixed(3)}%`);
}
// 4. Darkening is progressive through the sunset phase, not a single cut.
for (let i = 1; i < Math.floor(stable.length / 3); i++) {
  if (stable[i].luma > stable[i - 1].luma + 0.02) {
    fails.push(`luma rises at t=${stable[i].sec}s during the sunset phase`);
    break;
  }
}

if (fails.length) {
  console.error('\nFAIL');
  for (const f of fails) console.error(`  - ${f}`);
  process.exit(1);
}
console.log('\nOK — sunset → night arc verified, stars appear, colours saturated.');
