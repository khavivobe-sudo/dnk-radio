// DNK Radio gift audio synthesiser. Usage: node tools/gift_audio/synth.mjs
// Pure Node, writes 16-bit stereo 32 kHz WAV files to apps/mobile/assets/gifts/audio/
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const SR = Number(process.env.SR) || 32000;
const TAU = Math.PI * 2;
const OUT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../apps/mobile/assets/gifts/audio');
const PEAK = Math.pow(10, -3 / 20);

// deterministic RNG per sound
function rng(seed) { let s = seed >>> 0; return () => ((s = (Math.imul(s, 1664525) + 1013904223) >>> 0) / 4294967296); }
const mk = (sec) => [new Float32Array(Math.round(sec * SR)), new Float32Array(Math.round(sec * SR))];

// ---------- filters (RBJ biquad) ----------
function biquad(type, f, q = 0.707, gainDb = 0) {
  const w = TAU * f / SR, c = Math.cos(w), s = Math.sin(w), al = s / (2 * q), A = Math.pow(10, gainDb / 40);
  let b0, b1, b2, a0, a1, a2;
  if (type === 'lp') { b0 = (1 - c) / 2; b1 = 1 - c; b2 = b0; a0 = 1 + al; a1 = -2 * c; a2 = 1 - al; }
  else if (type === 'hp') { b0 = (1 + c) / 2; b1 = -(1 + c); b2 = b0; a0 = 1 + al; a1 = -2 * c; a2 = 1 - al; }
  else if (type === 'bp') { b0 = al; b1 = 0; b2 = -al; a0 = 1 + al; a1 = -2 * c; a2 = 1 - al; }
  else { b0 = 1 + al * A; b1 = -2 * c; b2 = 1 - al * A; a0 = 1 + al / A; a1 = -2 * c; a2 = 1 - al / A; } // peak
  const k = [b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0];
  let x1 = 0, x2 = 0, y1 = 0, y2 = 0;
  const fn = (x) => { const y = k[0] * x + k[1] * x1 + k[2] * x2 - k[3] * y1 - k[4] * y2; x2 = x1; x1 = x; y2 = y1; y1 = y; return y; };
  return fn;
}
function filt(buf, fn) { for (let i = 0; i < buf.length; i++) buf[i] = fn(buf[i]); }

// ---------- reverb (Schroeder: 4 combs + 2 allpass, per channel) ----------
function reverb(chs, decaySec, wet) {
  const combD = [[1557, 1617, 1491, 1422], [1580, 1640, 1513, 1445]];
  const apD = [[225, 556], [248, 579]];
  chs.forEach((x, c) => {
    const n = x.length, out = new Float32Array(n);
    const combs = combD[c].map((d) => {
      const dl = Math.round(d * SR / 44100);
      const g = Math.pow(0.001, dl / SR / decaySec);
      return { b: new Float32Array(dl), i: 0, g, lp: 0 };
    });
    const aps = apD[c].map((d) => ({ b: new Float32Array(Math.round(d * SR / 44100)), i: 0 }));
    for (let i = 0; i < n; i++) {
      let s = 0;
      for (const cb of combs) {
        const y = cb.b[cb.i];
        cb.lp = y * 0.65 + cb.lp * 0.35; // damping
        cb.b[cb.i] = x[i] * 0.25 + cb.lp * cb.g;
        cb.i = (cb.i + 1) % cb.b.length; s += y;
      }
      for (const ap of aps) {
        const d = ap.b[ap.i], v = s + d * 0.5; ap.b[ap.i] = v; s = d - v * 0.5; ap.i = (ap.i + 1) % ap.b.length;
      }
      out[i] = s;
    }
    for (let i = 0; i < n; i++) x[i] = x[i] * (1 - wet * 0.5) + out[i] * wet;
  });
}

// ---------- voices ----------
function addAt(chs, start, sig, gain = 1, pan = 0) { // pan -1..1 (constant power)
  const a = (pan + 1) * Math.PI / 4, gl = Math.cos(a) * gain, gr = Math.sin(a) * gain;
  const s0 = Math.round(start * SR);
  for (let i = 0; i < sig.length; i++) {
    const j = s0 + i; if (j < 0 || j >= chs[0].length) continue;
    chs[0][j] += sig[i] * gl; chs[1][j] += sig[i] * gr;
  }
}
// additive bell / pluck: partials [ratio, amp, decayScale]
function partials(freq, dur, parts, decay, attack = 0.003, detune = 0) {
  const n = Math.round(dur * SR), o = new Float32Array(n);
  for (const [r, a, d] of parts) {
    const f = freq * r * (1 + detune * (r % 1 + 0.1)), k = 6.9 / (decay * d);
    let ph = 0; const inc = TAU * f / SR;
    for (let i = 0; i < n; i++) { const t = i / SR; o[i] += Math.sin(ph) * a * Math.exp(-k * t) * Math.min(1, t / attack); ph += inc; }
  }
  return o;
}
function karplus(freq, dur, bright = 0.5, rand = Math.random) {
  const n = Math.round(dur * SR), d = Math.round(SR / freq), buf = new Float32Array(d), o = new Float32Array(n);
  let lp = 0; for (let i = 0; i < d; i++) { const v = rand() * 2 - 1; lp = lp * (1 - bright) + v * bright; buf[i] = lp; }
  let idx = 0, prev = 0;
  const damp = 0.5 + 0.49 * Math.min(1, bright + 0.3);
  for (let i = 0; i < n; i++) {
    const v = buf[idx], nx = buf[(idx + 1) % d];
    const y = (v * damp + nx * (1 - damp)) * 0.9965; buf[idx] = y; idx = (idx + 1) % d;
    prev = prev * 0.6 + v * 0.4; o[i] = prev;
    const t = i / SR; if (t < 0.004) o[i] *= t / 0.004;
  }
  return o;
}
function noise(n, rand) { const o = new Float32Array(n); for (let i = 0; i < n; i++) o[i] = rand() * 2 - 1; return o; }
const mtof = (m) => 440 * Math.pow(2, (m - 69) / 12);
function env(n, fn) { const o = new Float32Array(n); for (let i = 0; i < n; i++) o[i] = fn(i / SR, i / n); return o; }
function mul(a, b) { for (let i = 0; i < a.length; i++) a[i] *= b[i]; return a; }
// slow-attack pad voice: detuned saw/sine stack
function pad(freq, dur, att, rel, saw = 0.4, rand = Math.random) {
  const n = Math.round(dur * SR), o = new Float32Array(n);
  const dets = [-0.007, -0.003, 0, 0.004, 0.008];
  for (const d of dets) {
    const f = freq * (1 + d), ph0 = rand(); let ph = ph0;
    for (let i = 0; i < n; i++) {
      ph += f / SR; ph -= Math.floor(ph);
      o[i] += (Math.sin(TAU * ph) * (1 - saw) + (2 * ph - 1) * saw * 0.5) / dets.length;
    }
  }
  const lp = biquad('lp', Math.min(3500, freq * 5), 0.6); filt(o, lp);
  for (let i = 0; i < n; i++) { const t = i / SR; o[i] *= Math.min(1, t / att) * Math.min(1, (dur - t) / rel); }
  return o;
}

// ---------- master ----------
function master(chs, sec, { lowpass = 10000, duck = true, rev = null } = {}) {
  if (rev) reverb(chs, rev[0], rev[1]);
  for (const c of chs) {
    filt(c, biquad('hp', 40, 0.7));
    filt(c, biquad('lp', lowpass, 0.707));
    if (duck) { filt(c, biquad('peak', 2000, 0.8, -3)); }
  }
  // peak-normalise to -3 dBFS (before fade, fades only reduce)
  let pk = 0; for (const c of chs) for (const v of c) pk = Math.max(pk, Math.abs(v));
  const g = PEAK / (pk || 1);
  const n = chs[0].length, fi = Math.round(0.5 * SR), fo = Math.round(0.8 * SR);
  for (const c of chs) for (let i = 0; i < n; i++) {
    let f = 1;
    if (i < fi) { const x = i / fi; f = x * x * (3 - 2 * x); f *= f; } // smoothstep^2: deep near-silence at start
    const r = n - 1 - i; if (r < fo) { const x = r / fo; const e = x * x * (3 - 2 * x); f *= e * e; }
    c[i] *= g * f;
  }
  // gentle soft-clip safety (no-op below peak)
  for (const c of chs) for (let i = 0; i < n; i++) c[i] = Math.max(-PEAK, Math.min(PEAK, c[i]));
}

function writeWav(name, chs) {
  const n = chs[0].length, buf = Buffer.alloc(44 + n * 4);
  buf.write('RIFF', 0); buf.writeUInt32LE(36 + n * 4, 4); buf.write('WAVEfmt ', 8);
  buf.writeUInt32LE(16, 16); buf.writeUInt16LE(1, 20); buf.writeUInt16LE(2, 22);
  buf.writeUInt32LE(SR, 24); buf.writeUInt32LE(SR * 4, 28); buf.writeUInt16LE(4, 32); buf.writeUInt16LE(16, 34);
  buf.write('data', 36); buf.writeUInt32LE(n * 4, 40);
  for (let i = 0; i < n; i++) for (let c = 0; c < 2; c++) buf.writeInt16LE(Math.round(Math.max(-1, Math.min(1, chs[c][i])) * 32767), 44 + i * 4 + c * 2);
  fs.mkdirSync(OUT, { recursive: true });
  fs.writeFileSync(path.join(OUT, name + '.wav'), buf);
  console.log('wrote', name + '.wav', (n / SR).toFixed(2) + 's', buf.length, 'bytes');
}

const BELL = [[1, 1, 1], [2.76, 0.5, 0.6], [5.4, 0.3, 0.35], [8.93, 0.12, 0.2]];
const GLASS = [[1, 1, 1], [2, 0.35, 0.7], [3, 0.2, 0.5], [4.01, 0.08, 0.3]];
const KALIMBA = [[1, 1, 1], [5.4, 0.18, 0.12], [2.0, 0.15, 0.5]];

// ---------- 1. flower (2.5 s) ----------
function flower() {
  const D = 2.5, r = rng(11), c = mk(D);
  // pentatonic kalimba/glass pluck: pleasant stacked
  addAt(c, 0.5, partials(mtof(84), 1.4, KALIMBA, 0.7), 0.9, -0.1);
  addAt(c, 0.5, partials(mtof(96), 1.2, GLASS, 0.6), 0.25, 0.1);
  addAt(c, 0.72, partials(mtof(88), 1.2, KALIMBA, 0.6), 0.55, 0.2);
  // water drop: fast downward-then-upward sine blip
  const wd = new Float32Array(Math.round(0.18 * SR)); let ph = 0;
  for (let i = 0; i < wd.length; i++) { const t = i / SR, f = 700 + 1800 * (1 - Math.exp(-t * 28)); ph += TAU * f / SR; wd[i] = Math.sin(ph) * Math.exp(-t * 22); }
  addAt(c, 0.62, wd, 0.3, -0.25);
  // stardust shimmer: tiny high bell grains
  for (let k = 0; k < 14; k++) {
    const f = mtof(96 + [0, 2, 4, 7, 9][Math.floor(r() * 5)] + 12 * (r() > 0.6 ? 1 : 0)), t0 = 0.6 + r() * 1.0;
    addAt(c, t0, partials(Math.min(f, 6500), 0.5, [[1, 1, 1], [2.3, 0.3, 0.5]], 0.25), 0.07 * (1 - t0 / 2), r() * 2 - 1);
  }
  master(c, D, { rev: [2.0, 0.55] });
  writeWav('gift_flower', c);
}

// ---------- 2. bicycle (5 s) ----------
function bicycle() {
  const D = 5, r = rng(22), c = mk(D);
  const bellParts = [[1, 1, 1], [2.32, 0.7, 0.8], [3.87, 0.45, 0.5], [5.12, 0.3, 0.4], [6.9, 0.18, 0.25]];
  const dings = [[0.65, 0.3, 0.95], [0.9, 0.0, 1.05], [2.1, 0.5, 0.7], [2.33, 0.6, 0.78]];
  // pairs of "ching-ching" travelling left to right
  for (const [t, , g] of dings) {
    const pan = -0.9 + 1.8 * (t / D), f = (t > 1 ? 2350 : 2250) + (t % 0.3) * 100;
    addAt(c, t, partials(f, 1.3, bellParts, 0.55, 0.0015), 0.55 * g, pan);
  }
  // breeze: bandpassed noise with swell, panning
  const n = Math.round(D * SR), nz = noise(n, r), nz2 = noise(n, r);
  const b1 = biquad('bp', 700, 0.7), b2 = biquad('bp', 1300, 0.6), b3 = biquad('bp', 700, 0.7), b4 = biquad('bp', 1300, 0.6);
  for (let i = 0; i < n; i++) {
    const t = i / SR, sw = Math.min(1, t / 0.7) * (0.25 + 0.75 * Math.pow(Math.sin(Math.PI * t / D), 2) * (0.7 + 0.3 * Math.sin(t * 2.3)));
    const p = t / D; const lg = Math.cos((p) * Math.PI / 2 + 0.2), rg = Math.sin(p * Math.PI / 2 + 0.2);
    c[0][i] += (b1(nz[i]) + b2(nz[i]) * 0.6) * sw * 0.35 * lg;
    c[1][i] += (b3(nz2[i]) + b4(nz2[i]) * 0.6) * sw * 0.35 * rg;
  }
  // wind chimes (random pentatonic bells)
  for (let k = 0; k < 16; k++) {
    const t0 = 0.8 + r() * 3.4, f = mtof(84 + [0, 2, 4, 7, 9, 12][Math.floor(r() * 6)]);
    addAt(c, t0, partials(f, 1.2, [[1, 1, 1], [2.7, 0.35, 0.5], [5.2, 0.12, 0.3]], 0.6), 0.14, -0.8 + 1.6 * (t0 / D) + (r() - 0.5) * 0.4);
  }
  master(c, D, { rev: [1.4, 0.35] });
  writeWav('gift_bicycle', c);
}

// ---------- 3. fireworks (7 s) ----------
function fireworks() {
  const D = 7, r = rng(33), c = mk(D);
  // whistle 0.5..1.9 s: sine glide, quiet
  const wl = Math.round(1.4 * SR), wh = new Float32Array(wl); let ph = 0;
  for (let i = 0; i < wl; i++) { const t = i / wl, f = 500 + 2300 * t * t; ph += TAU * f / SR; wh[i] = (Math.sin(ph) + 0.25 * Math.sin(ph * 2)) * Math.pow(t, 1.5) * (1 - Math.pow(t, 8)) * 0.18; }
  addAt(c, 0.5, wh, 1, -0.2);
  // bloom 1.95 s: soft low thump (sine drop with slow attack) + muffled noise puff
  const bloom = (t0, pan, g, f0) => {
    const n = Math.round(1.2 * SR), th = new Float32Array(n); let p = 0;
    for (let i = 0; i < n; i++) { const t = i / SR, f = f0 * (0.45 + 0.55 * Math.exp(-t * 6)); p += TAU * f / SR; th[i] = Math.sin(p) * Math.exp(-t * 4.5) * Math.min(1, t / 0.012); }
    addAt(c, t0, th, 0.9 * g, pan);
    const pf = biquad('lp', 900, 0.6), nz = noise(Math.round(0.7 * SR), r);
    for (let i = 0; i < nz.length; i++) nz[i] = pf(nz[i]) * Math.exp(-i / SR * 5) * Math.min(1, i / SR / 0.02) * 1.2;
    addAt(c, t0, nz, 0.5 * g, pan);
    // bell bloom
    for (let k = 0; k < 5; k++) addAt(c, t0 + k * 0.025, partials(mtof(72 + [0, 4, 7, 12, 16][k]), 1.8, BELL, 1.3), 0.15 * g, pan + (k - 2) * 0.15);
    // cascading glitter + champagne fizz grains
    for (let k = 0; k < 90; k++) {
      const gt = t0 + 0.1 + Math.pow(r(), 0.8) * 2.8, fall = 1 - (gt - t0) / 3.2;
      const fr = 3000 + r() * 4500;
      if (r() > 0.45) addAt(c, gt, partials(Math.min(fr, 7000), 0.5, [[1, 1, 1], [2.4, 0.3, 0.4]], 0.22), 0.07 * fall * g, pan + (r() - 0.5) * 1.2);
      else { // fizz grain
        const len = Math.round((0.01 + r() * 0.03) * SR), gr = new Float32Array(len), bp = biquad('bp', fr, 3);
        for (let i = 0; i < len; i++) gr[i] = bp(r() * 2 - 1) * Math.sin(Math.PI * i / len) * 1.5;
        addAt(c, gt, gr, 0.2 * fall * g, pan + (r() - 0.5) * 1.5);
      }
    }
  };
  bloom(1.95, 0, 1, 90);
  bloom(3.7, -0.5, 0.55, 110); // small secondary burst
  master(c, D, { rev: [1.8, 0.4] });
  writeWav('gift_fireworks', c);
}

// ---------- 4. countryside couple (8 s) ----------
function countryside() {
  const D = 8, r = rng(44), c = mk(D);
  const beat = 60 / 75, step = beat / 2; // 8th notes at 75 BPM
  // Am - F - C - G, 2 bars each (8 s â‰ˆ 12.5 8ths bars... ~ 1 chord / 2 beats)
  const chords = [[57, 60, 64, 69], [53, 57, 60, 65], [48, 55, 60, 64], [55, 59, 62, 67]];
  const pattern = [0, 2, 3, 1, 3, 2, 3, 1];
  let k = 0;
  for (let t = 0.45; t < D - 0.9; t += step, k++) {
    const ch = chords[Math.floor(k / 8) % 4], note = ch[pattern[k % 8]] + (pattern[k % 8] === 3 ? 0 : 0);
    const s = karplus(mtof(note), 2.2, 0.55, r);
    const acc = k % 8 === 0 ? 1 : 0.75 + r() * 0.1;
    addAt(c, t + (r() - 0.5) * 0.008, s, 0.8 * acc, -0.15 + (pattern[k % 8] * 0.1));
  }
  // bass note on chord start
  for (let b = 0; b < 4; b++) addAt(c, 0.45 + b * beat * 4 + 0.0, karplus(mtof(chords[b][0] - 12), 2.4, 0.3, r), 0.7, -0.2);
  // meadow breeze
  const n = Math.round(D * SR), nz = noise(n, r), a = biquad('bp', 500, 0.5), b = biquad('lp', 1400, 0.5);
  for (let i = 0; i < n; i++) { const t = i / SR, sw = 0.3 + 0.7 * Math.pow(0.5 + 0.5 * Math.sin(t * 0.9 + 1), 2); const v = b(a(nz[i])) * sw * 0.55; c[0][i] += v; c[1][i] += v * 0.8; }
  // crickets: AM'd 4.5k tones, soft
  for (let ci = 0; ci < 3; ci++) {
    const f = 4400 + ci * 130, rate = 28 + ci * 3, pan = -0.6 + ci * 0.6; let ph = 0; const sig = new Float32Array(n);
    for (let i = 0; i < n; i++) {
      const t = i / SR, chirpGate = Math.max(0, Math.sin(TAU * (0.9 + ci * 0.13) * t + ci * 2)) ** 3 > 0.2 ? 1 : 0;
      const am = Math.max(0, Math.sin(TAU * rate * t)); ph += TAU * f / SR;
      sig[i] = Math.sin(ph) * am * am * chirpGate * 0.035;
    }
    addAt(c, 0, sig, 1, pan);
  }
  master(c, D, { rev: [1.6, 0.3] });
  writeWav('gift_countryside_couple', c);
}

// ---------- 5. campfire + meteor VIP (12 s, 4-Act "Việt Nam" flagship) ----------
// Timeline is shared verbatim with apps/mobile/lib/features/gift/vfx/vip_timeline.dart:
// Act I (0.0–2.8 s), Act II (2.8–6.2 s), Act III (6.2–8.8 s), Act IV (8.8–12.0 s);
// accelerating heartbeat 0.6–8.2 s (0.88 s -> 0.30 s), settled 1.15 Hz 8.8–11.8 s.
function flute(freq, dur, r) { // sáo trúc: breathy bamboo flute + grace pitch scoop + vibrato
  const n = Math.round(dur * SR), o = new Float32Array(n), nz = noise(n, r), bp = biquad('bp', Math.min(freq * 2, 7000), 3.2);
  let ph = 0;
  for (let i = 0; i < n; i++) {
    const t = i / SR;
    const scoop = 1 - 0.014 * Math.exp(-t / 0.032);
    const vib = 1 + 0.0065 * Math.sin(TAU * 5.3 * t) * Math.min(1, t / 0.32);
    ph += TAU * freq * scoop * vib / SR;
    const e = Math.min(1, t / 0.075) * Math.min(1, (dur - t) / 0.22);
    o[i] = (Math.sin(ph) + 0.20 * Math.sin(2 * ph) + 0.065 * Math.sin(3 * ph) + 0.075 * bp(nz[i])) * e;
  }
  return o;
}
function danTranh(freq, dur, r) { // Đàn Tranh: Vietnamese plucked silk zither
  const body = karplus(freq, dur, 0.72, r);
  const shimmer = partials(freq, Math.min(dur, 0.9), [[1, 0.35, 0.8], [2, 0.24, 0.45], [3, 0.14, 0.28], [4, 0.07, 0.18]], 0.55, 0.0018);
  for (let i = 0; i < shimmer.length && i < body.length; i++) body[i] = body[i] * 0.78 + shimmer[i] * 0.42;
  return body;
}
function kalimba(freq) { return partials(freq, 1.15, [[1, 1, 1], [2, 0.14, 0.38], [6.27, 0.10, 0.12]], 0.95, 0.002); }
function thump() { // soft warm heartbeat body
  const n = Math.round(0.28 * SR), o = new Float32Array(n); let ph = 0;
  for (let i = 0; i < n; i++) { const t = i / SR, f = 46 + 44 * Math.exp(-t * 26); ph += TAU * f / SR; o[i] = Math.sin(ph) * Math.exp(-t * 13.5) * Math.min(1, t / 0.004); }
  return o;
}
function trongHoi(fBase, r) { // Trống Hội: festive Vietnamese drum hit + woody attack
  const n = Math.round(0.32 * SR), o = new Float32Array(n), nz = noise(n, r), bp = biquad('bp', 1450, 2.2);
  let ph = 0;
  for (let i = 0; i < n; i++) {
    const t = i / SR;
    const f = fBase * (0.62 + 0.75 * Math.exp(-t * 24));
    ph += TAU * f / SR;
    const skin = (Math.sin(ph) + 0.28 * Math.sin(ph * 1.59)) * Math.exp(-t * 11.5);
    const snap = bp(nz[i]) * Math.exp(-t * 48) * 0.55;
    o[i] = (skin + snap) * Math.min(1, t / 0.0025);
  }
  return o;
}
function trongDongGong(r) { // Trống Đồng Đông Sơn: deep resonant bronze gong reveal bloom
  const dur = 3.1, n = Math.round(dur * SR), o = new Float32Array(n);
  // Fundamental G2 (98 Hz) + C3 (130.81 Hz) warm bronze shell + inharmonic bronze sheen
  const modes = [
    [98.0, 0.72, 2.7], [130.81, 0.85, 2.9], [196.0, 0.42, 2.4],
    [261.63, 0.34, 2.2], [358.4, 0.22, 1.85], [452.0, 0.16, 1.55],
    [643.5, 0.10, 1.25], [812.0, 0.06, 0.95],
  ];
  for (const [f0, amp, dec] of modes) {
    let ph = r() * TAU;
    const k = 4.6 / dec;
    for (let i = 0; i < n; i++) {
      const t = i / SR;
      const bend = 1 + 0.012 * Math.exp(-t * 9);
      const swell = Math.min(1, t / 0.018) * (0.85 + 0.15 * Math.sin(TAU * 1.8 * t));
      ph += TAU * f0 * bend / SR;
      o[i] += Math.sin(ph) * amp * Math.exp(-k * t) * swell;
    }
  }
  // Soft velvet mallet bloom
  const nz = noise(Math.round(0.35 * SR), r), lp = biquad('lp', 650, 0.7);
  for (let i = 0; i < nz.length; i++) {
    const t = i / SR;
    o[i] += lp(nz[i]) * Math.exp(-t * 14) * Math.min(1, t / 0.008) * 0.45;
  }
  return o;
}
function khenMong(freqs, dur, r) { // Khèn Mông: warm highland bamboo free-reed harmonic drone
  const n = Math.round(dur * SR), o = new Float32Array(n);
  const lp = biquad('lp', 2200, 0.75);
  for (const f0 of freqs) {
    let ph = r() * TAU;
    for (let i = 0; i < n; i++) {
      const t = i / SR;
      const vib = 1 + 0.0045 * Math.sin(TAU * 4.8 * t) * Math.min(1, t / 0.28);
      ph += TAU * f0 * vib / SR;
      // Soft free-reed harmonic stack (warm odd + even bamboo buzz)
      o[i] += (Math.sin(ph) * 0.62 + Math.sin(2 * ph) * 0.24 + Math.sin(3 * ph) * 0.14 + Math.sin(5 * ph) * 0.05) / freqs.length;
    }
  }
  for (let i = 0; i < n; i++) {
    const t = i / SR;
    const envS = Math.min(1, t / 0.16) * Math.min(1, (dur - t) / 0.30);
    o[i] = lp(o[i]) * envS;
  }
  return o;
}
function congChieng(freq, dur, r) { // Cồng Chiêng Tây Nguyên / Mường: warm highland bronze gong pulse
  const n = Math.round(dur * SR), o = new Float32Array(n);
  const modes = [[1.0, 0.82, 1.0], [1.498, 0.42, 0.78], [2.01, 0.24, 0.62], [2.84, 0.12, 0.44]];
  for (const [ratio, amp, dec] of modes) {
    let ph = r() * TAU;
    const k = 5.2 / (dur * dec);
    for (let i = 0; i < n; i++) {
      const t = i / SR;
      ph += TAU * freq * ratio * (1 + 0.008 * Math.exp(-t * 10)) / SR;
      o[i] += Math.sin(ph) * amp * Math.exp(-k * t) * Math.min(1, t / 0.015);
    }
  }
  return o;
}
function campfire() {
  const D = 12, r = rng(55), c = mk(D);
  const SCALE = [60, 62, 64, 67, 69, 72, 74, 76, 79, 81, 84, 86, 88]; // C major pentatonic
  const LAUNCH = 6.2, REVEAL = 8.8;

  // Accelerating heartbeat beats: EXACT same formula as vip_timeline.dart (0.6 s -> 8.2 s)
  const beats = [];
  {
    let t = 0.6;
    while (t <= 8.2 + 1e-9) {
      beats.push(t);
      const p = Math.max(0, Math.min(1, (t - 0.6) / (8.2 - 0.6)));
      const interval = Math.max(0.30, Math.min(0.88, 0.88 - 0.58 * Math.pow(p, 0.85)));
      t += interval;
    }
  }

  // ── Pads across all 4 Acts: Am9 -> Fmaj7 -> C -> G -> Fmaj7 -> Gsus4 -> Cadd9 (Act IV resolve)
  const chords = [
    [0.0, [45, 57, 60, 64, 67], 0.22],
    [1.8, [41, 53, 57, 60, 64], 0.26],
    [3.3, [48, 55, 60, 64, 67], 0.30],
    [4.9, [43, 55, 59, 62, 67], 0.33],
    [6.2, [41, 53, 57, 60, 67], 0.36],
    [7.4, [43, 55, 60, 62, 67], 0.40],
    [REVEAL, [48, 55, 60, 64, 67, 74, 79], 0.58], // Lush Cadd9 orchestral resolve!
  ];
  chords.forEach(([t0, ch, g], b) => {
    const isFinale = b === chords.length - 1;
    const end = isFinale ? D : chords[b + 1][0] + 0.55;
    const dur = Math.max(0.8, end - t0);
    ch.forEach((m, i) => {
      const pan = -0.68 + (i / Math.max(1, ch.length - 1)) * 1.36;
      addAt(c, t0, pad(mtof(m), dur, isFinale ? 0.22 : 0.75, isFinale ? 1.15 : 0.85, 0.42, r), g, pan);
    });
  });

  // ── Act I & II: soft warm campfire crackle embers (0.5–6.2 s)
  for (let k = 0; k < 48; k++) {
    const t0 = 0.4 + r() * 5.8, len = Math.round((0.004 + r() * 0.005) * SR), g = new Float32Array(len), bp = biquad('bp', 1500 + r() * 3000, 1.5);
    for (let i = 0; i < len; i++) g[i] = bp(r() * 2 - 1) * Math.exp(-i / len * 5);
    addAt(c, t0, g, 0.16, r() * 1.6 - 0.8);
  }

  // ── Accelerating heartbeat (lub-dub) across 0.6–8.2 s
  beats.forEach((b, k) => {
    const prog = k / Math.max(1, beats.length - 1);
    const g = 0.24 + 0.34 * prog;
    addAt(c, b, thump(), g, 0);
    addAt(c, b + Math.max(0.11, 0.17 - 0.05 * prog), thump(), g * 0.55, 0);
  });

  // ── Act IV settled warm heartbeat tail at 1.15 Hz (8.8–11.8 s, matches vipHeartbeat)
  for (let t = REVEAL; t < 11.75; t += 1 / 1.15) {
    const tailFade = t > 11.1 ? 0.55 : 1.0;
    addAt(c, t, thump(), 0.34 * tailFade, 0);
    addAt(c, t + 0.19, thump(), 0.20 * tailFade, 0);
  }

  // ── Act I & II: Đàn Tranh + Kalimba pentatonic arpeggios (0.4–6.5 s)
  const motif = [4, 5, 7, 8, 7, 5, 4, 2, 4, 5, 7, 9];
  {
    let t = 0.42, k = 0;
    while (t < LAUNCH + 0.35) {
      const step = t < 2.8 ? 0.38 : (t < 4.8 ? 0.28 : 0.21);
      const deg = motif[k % motif.length] + (t > 4.2 && k % 4 === 3 ? 2 : 0);
      const f = mtof(SCALE[Math.min(SCALE.length - 1, deg)]);
      const pan = -0.45 + 0.90 * ((k % 5) / 4);
      if (k % 2 === 0) {
        addAt(c, t, danTranh(f, 1.5, r), 0.24 + 0.12 * Math.min(1, t / 5.0), pan);
      } else {
        addAt(c, t, kalimba(f), 0.26 + 0.14 * Math.min(1, t / 5.0), -pan * 0.8);
      }
      t += step; k++;
    }
  }

  // ── Act I–III: Expressive Vietnamese pentatonic Sáo Trúc melody phrases
  const fluteNotes = [
    // Act I (0.0–2.8 s): gentle moonlit opening
    [0.85, 69, 0.95, 0.26], [1.90, 72, 0.65, 0.28], [2.55, 74, 0.95, 0.30],
    // Act II (2.8–6.2 s): soaring bonfire & meteor phrases
    [3.55, 76, 0.65, 0.34], [4.20, 79, 0.85, 0.36], [5.05, 76, 0.50, 0.34], [5.55, 74, 0.65, 0.35],
    // Act III (6.2–8.8 s): rising lantern ascension
    [6.30, 76, 0.55, 0.36], [6.90, 79, 0.60, 0.38], [7.55, 81, 0.62, 0.40], [8.18, 84, 0.52, 0.42],
  ];
  fluteNotes.forEach(([t0, m, d, g], i) =>
    addAt(c, t0, flute(mtof(m), d + 0.12, r), g, 0.22 + 0.14 * ((i % 3) - 1)),
  );
  // Act IV (8.8–12.0 s): Triumphant held high Sáo Trúc resolve note (C6 + gentle D6 ornament)
  addAt(c, REVEAL + 0.06, flute(mtof(84), 2.35, r), 0.44, 0.08);
  addAt(c, REVEAL + 1.55, flute(mtof(86), 0.52, r), 0.22, -0.15);
  addAt(c, REVEAL + 2.02, flute(mtof(84), 0.95, r), 0.26, 0.12);

  // ── Act II (2.8–6.2 s): Warm Khèn Mông highland reed swells + delicate Cồng Chiêng shimmer
  addAt(c, 2.88, khenMong([mtof(60), mtof(67), mtof(72)], 1.45, r), 0.16, -0.32);
  addAt(c, 4.35, khenMong([mtof(62), mtof(67), mtof(74)], 1.35, r), 0.17, 0.30);
  addAt(c, 5.55, khenMong([mtof(60), mtof(64), mtof(67)], 1.10, r), 0.15, -0.22);
  addAt(c, 3.10, congChieng(mtof(55), 1.65, r), 0.20, 0.38); // G3 warm bronze gong
  addAt(c, 4.45, congChieng(mtof(52), 1.65, r), 0.21, -0.36); // E3 bronze gong
  addAt(c, 5.65, congChieng(mtof(55), 1.70, r), 0.22, 0.28); // G3 rising into Act III

  // ── Act II (2.8–6.2 s): Airy meteor shimmer whooshes + crystal star glints
  [[2.85, 0.65, -0.55], [3.55, 0.80, 0.45], [4.25, 0.92, -0.40], [4.95, 1.05, 0.50], [5.55, 1.15, -0.30], [6.02, 1.10, 0.35]]
    .forEach(([t0, g, pan]) => {
      const len = Math.round(0.85 * SR), L = new Float32Array(len), nl = noise(len, r);
      let bl = biquad('bp', 6200, 2.6), last = 0;
      for (let i = 0; i < len; i++) {
        if (i - last > 64) { bl = biquad('bp', 6400 * Math.pow(0.14, i / len), 2.6); last = i; }
        const e = Math.sin(Math.PI * Math.pow(i / len, 0.62)) ** 2;
        L[i] = bl(nl[i]) * e;
      }
      addAt(c, t0, L, 0.26 * g, pan);
      addAt(c, t0 + 0.18, partials(mtof(91 + Math.floor(r() * 5)), 0.7, GLASS, 0.45), 0.09 * g, pan * 0.8);
    });

  // ── Act III (6.2–8.8 s): Driving Trống Hội + bamboo clack + ascending golden bell roll
  {
    let tt = LAUNCH, kk = 0;
    while (tt < REVEAL - 0.08) {
      const p = (tt - LAUNCH) / (REVEAL - LAUNCH);
      const note = SCALE[Math.min(SCALE.length - 1, 3 + Math.floor(p * 9))];
      const bellMidi = note + 12 > 98 ? note : note + 12;
      addAt(c, tt, partials(mtof(bellMidi), 0.95, BELL, 0.82), 0.14 + 0.24 * p, -0.55 + (kk % 5) * 0.27);
      // Trống Hội drum hits accelerating cleanly
      addAt(c, tt, trongHoi(118 + 26 * (kk % 2), r), 0.22 + 0.26 * p, (kk % 2) ? 0.22 : -0.22);
      // Crisp bamboo-clack (phách tre) accent
      const len = Math.round(0.012 * SR), clack = new Float32Array(len), bp = biquad('bp', 1850 + 850 * (kk % 3), 3.2);
      for (let i = 0; i < len; i++) clack[i] = bp(r() * 2 - 1) * Math.exp(-i / len * 6);
      addAt(c, tt, clack, 0.42 + 0.42 * p, (kk % 2) ? 0.42 : -0.42);
      tt += Math.max(0.055, 0.24 - 0.185 * p * p);
      kk++;
    }
  }

  // ── Act III (6.1–8.76 s): Rising harmonic shimmer riser building real dopamine
  {
    const a = 6.1, len = Math.round((REVEAL - 0.04 - a) * SR), o = new Float32Array(len), nz = noise(len, r);
    let bq = biquad('bp', 2400, 4.2), lu = 0, ph1 = 0, ph2 = 0;
    for (let i = 0; i < len; i++) {
      const p = i / len;
      if (i - lu > 64) { bq = biquad('bp', 2400 + 5800 * p, 4.2); lu = i; }
      ph1 += TAU * (480 + 2300 * p * p) / SR;
      ph2 += TAU * (720 + 3450 * p * p) / SR;
      const tailDip = i > len - 1200 ? (len - i) / 1200 : 1;
      o[i] = (bq(nz[i]) * 1.55 + 0.08 * Math.sin(ph1) + 0.04 * Math.sin(ph2)) * p * p * tailDip;
    }
    addAt(c, a, o, 0.52, 0);
  }

  // ── Act IV (8.80 s): Deep Resonant Trống Đồng / Bronze Gong Reveal Bloom + Wind-Chime Cascade
  addAt(c, REVEAL, trongDongGong(r), 0.72, -0.06);
  addAt(c, REVEAL + 0.015, trongDongGong(r), 0.64, 0.08);

  // Shimmering resolved Cadd9 bell & Đàn Tranh reveal arpeggio
  [72, 74, 76, 79, 84, 86, 88].forEach((m, i) => {
    addAt(c, REVEAL + i * 0.045, partials(mtof(m), 2.5, BELL, 2.0), 0.21, -0.66 + i * 0.22);
    addAt(c, REVEAL + 0.02 + i * 0.04, danTranh(mtof(m), 2.0, r), 0.16, 0.60 - i * 0.20);
  });

  // Cascading wind-chime golden sparkles drifting across Act IV (8.95–11.35 s)
  for (let q = 0; q < 38; q++) {
    const tt = REVEAL + 0.15 + q * 0.058 + r() * 0.03;
    if (tt > 11.45) break;
    const m = SCALE[5 + Math.floor(r() * 8)] + 12 * (r() > 0.55 ? 1 : 0);
    addAt(c, tt, partials(mtof(Math.min(m, 100)), 1.1, BELL, 0.75), 0.11 * Math.exp(-q / 26), r() * 1.8 - 0.9);
  }

  master(c, D, { rev: [2.8, 0.52] });
  writeWav('gift_campfire_meteor_vip', c);
}
if (process.argv[2] === 'vip') campfire(); else { flower(); bicycle(); fireworks(); countryside(); campfire(); }
