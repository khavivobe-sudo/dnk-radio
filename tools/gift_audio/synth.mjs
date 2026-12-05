// DNK Radio gift audio synthesiser. Usage: node tools/gift_audio/synth.mjs
// Pure Node, writes 16-bit stereo 32 kHz WAV files to apps/mobile/assets/gifts/audio/
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const SR = 32000;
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

// ---------- 5. campfire + meteor VIP (15 s) ----------
function campfire() {
  const D = 15, r = rng(55), c = mk(D), n = Math.round(D * SR);
  // phase 1: crackling fire 0-6 (fades under phase 2 to quiet embers)
  const rumble = noise(n, r), rl = biquad('lp', 160, 0.7);
  for (let i = 0; i < n; i++) { const t = i / SR; const v = rl(rumble[i]) * 1.6 * (t < 6 ? 1 : Math.max(0.25, 1 - (t - 6) / 4)); c[0][i] += v * 0.6; c[1][i] += v * 0.6; }
  for (let k = 0; k < 150; k++) {
    const t0 = r() * 8.5, big = r() > 0.85, len = Math.round((big ? 0.012 : 0.004 + r() * 0.006) * SR);
    const g = new Float32Array(len), bp = biquad('bp', 1200 + r() * 3000, 1.5);
    for (let i = 0; i < len; i++) g[i] = bp(r() * 2 - 1) * Math.exp(-i / len * 5);
    addAt(c, t0, g, (big ? 0.9 : 0.35) * (t0 < 6 ? 1 : 0.4), r() * 1.6 - 0.8);
  }
  // strummed acoustic guitar (Am F C G), 0.4-6.4
  const chords = [[45, 52, 57, 60, 64], [41, 48, 53, 57, 60], [48, 55, 60, 64, 67], [43, 50, 55, 59, 62]];
  for (let b = 0; b < 4; b++) {
    const t0 = 0.5 + b * 1.6;
    chords[b].forEach((m, i) => addAt(c, t0 + i * 0.022, karplus(mtof(m), 1.9, 0.5, r), 0.45, -0.3 + i * 0.12));
    chords[b].forEach((m, i) => addAt(c, t0 + 0.8 + (4 - i) * 0.02, karplus(mtof(m + 12 * (i === 0 ? 0 : 0)), 1.2, 0.5, r), 0.25, 0.2 - i * 0.1));
  }
  // soft rhythmic handclaps on beats 2 & 4 (75 BPM-ish 0.8 s) 0.8-6
  for (let t = 0.9; t < 6.2; t += 0.8) {
    for (let j = 0; j < 3; j++) {
      const len = Math.round(0.012 * SR), g = new Float32Array(len), bp = biquad('bp', 1500 + j * 500, 1.2);
      for (let i = 0; i < len; i++) g[i] = bp(r() * 2 - 1) * Math.exp(-i / len * 4);
      const tail = new Float32Array(Math.round(0.05 * SR)); const bt = biquad('bp', 1100, 1);
      for (let i = 0; i < tail.length; i++) tail[i] = bt(r() * 2 - 1) * Math.exp(-i / SR * 55) * 0.3;
      addAt(c, t + j * 0.011, g, 0.18, (j - 1) * 0.4); addAt(c, t + j * 0.011 + 0.01, tail, 0.1, (j - 1) * 0.4);
    }
  }
  // hummed vowel-ish pad: formant-filtered saws, 1-7 s (fades out as strings enter)
  [[45, 0], [52, 0.3], [57, 0.6]].forEach(([m, d]) => {
    const p = pad(mtof(m + 12), 6.5, 1.8, 2.2, 0.8, r); const f1 = biquad('bp', 500, 4), f2 = biquad('bp', 1000, 5);
    const hum = p.map((v) => (f1(v) * 2 + f2(v) * 1.2 + v * 0.3)); addAt(c, 0.7 + d, hum, 0.5, d - 0.3);
  });
  // phase 2 (6-15): strings swell
  const prog = [[57, 60, 64, 69], [53, 57, 60, 65], [48, 55, 60, 64], [55, 59, 62, 67], [57, 60, 64, 72]];
  prog.forEach((ch, b) => {
    const t0 = 5.8 + b * 1.9, dur = b === 4 ? 15 - t0 : 3.2;
    const gain = 0.18 + 0.38 * Math.min(1, (t0 - 5.8) / 6);
    ch.forEach((m, i) => { addAt(c, t0, pad(mtof(m), dur, 1.2, 1.2, 0.55, r), gain, -0.7 + i * 0.45); if (i < 2) addAt(c, t0, pad(mtof(m - 12), dur, 1.4, 1.2, 0.4, r), gain * 0.8, 0); });
  });
  // piano arpeggios (struck: partials + hammer), swelling
  let k = 0;
  for (let t = 6.2; t < 13.6; t += 0.2, k++) {
    const ch = prog[Math.min(4, Math.floor((t - 5.8) / 1.9))], seq = [0, 1, 2, 3, 2, 1][k % 6];
    const m = ch[seq] + 12 + (t > 10 ? 12 * (k % 6 === 3 ? 1 : 0) : 0), vel = 0.3 + 0.7 * Math.min(1, (t - 6.2) / 6);
    const p = partials(mtof(m), 1.6, [[1, 1, 1], [2, 0.45, 0.7], [3, 0.25, 0.5], [4, 0.12, 0.35], [5, 0.06, 0.3]], 0.9, 0.002, 0.0006);
    addAt(c, t, p, 0.42 * vel, -0.4 + (seq / 3) * 0.8);
  }
  // harp glissandos (rapid up-runs on A minor pentatonic)
  [[7.6, 0], [10.2, 5], [12.3, 7]].forEach(([t0, off]) => {
    const sc = [57, 60, 62, 64, 67, 69, 72, 74, 76, 79, 81, 84];
    for (let i = 0; i < sc.length; i++) addAt(c, t0 + i * 0.045, karplus(mtof(sc[i] + 0 * off), 1.8, 0.6, r), 0.3, -0.6 + 1.2 * i / sc.length);
  });
  // shooting-star whooshes: widened bandpassed noise sweeps high -> low
  [[8.2, 1], [10.8, 1.3], [12.6, 1.6]].forEach(([t0, g]) => {
    const len = Math.round(1.1 * SR), L = new Float32Array(len), R = new Float32Array(len), nl = noise(len, r), nr = noise(len, r);
    let fl = 6000, bl = biquad('bp', fl, 3), lastUpd = 0, fr = biquad('bp', fl, 3);
    for (let i = 0; i < len; i++) {
      if (i - lastUpd > 64) { const t = i / len, f = 6500 * Math.pow(0.12, t); bl = biquad('bp', f, 2.5); fr = biquad('bp', f * 1.06, 2.5); lastUpd = i; }
      const e = Math.sin(Math.PI * Math.pow(i / len, 0.6)) ** 2;
      L[i] = bl(nl[i]) * e; R[i] = fr(nr[i]) * e;
    }
    // sparkly head glide
    let ph = 0; for (let i = 0; i < len; i++) { const t = i / len, f = 4800 * Math.pow(0.2, t); ph += TAU * f / SR; const v = Math.sin(ph) * 0.1 * Math.sin(Math.PI * t) ** 2; L[i] += v; R[i] += v; }
    const s0 = Math.round(t0 * SR);
    const flip = t0 > 10 ? -1 : 1;
    for (let i = 0; i < len; i++) { const p = i / len; const pl = flip > 0 ? 1 - p : p, pr = 1 - pl; c[0][s0 + i] += L[i] * g * 0.55 * (0.4 + pl); c[1][s0 + i] += R[i] * g * 0.55 * (0.4 + pr); }
  });
  // final shimmering bell chord
  [81, 84, 88, 93].forEach((m, i) => addAt(c, 12.9 + i * 0.06, partials(mtof(m), 2.0, BELL, 1.6), 0.18, -0.5 + i * 0.33));
  master(c, D, { rev: [2.2, 0.5] });
  writeWav('gift_campfire_meteor_vip', c);
}

flower(); bicycle(); fireworks(); countryside(); campfire();


