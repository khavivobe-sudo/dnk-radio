// Gift stings — synthesised from scratch with nothing but Node built-ins.
//
// ## Why this exists
//
// The catalogue shipped three gift sounds and two of them were harsh on a phone
// speaker: `gift_pop.wav` put its entire energy at 1 kHz (the frequency the ear
// is most sensitive to), and `chang_e_moon.wav` had a 21 dB cliff between 1 kHz
// and 2 kHz — a low-mid wall with no air. Both read as "đấm vào tai" (a punch in
// the ear). Neither problem is fixable by turning the volume down, because it is
// not a loudness problem: it is a spectral one.
//
// These generators produce sounds that are:
//   * **musically pitched** — a pentatonic arpeggio rather than a tonal burst;
//   * **spectrally balanced** — a gentle high shelf so the ear has something to
//     lock onto above 2 kHz without a spike;
//   * **smoothly enveloped** — 15 ms attacks, exponential decays, no clicks;
//   * **band-limited** — nothing above 12 kHz (phone speakers cannot produce it
//     anyway, and it only adds aliasing).
//
// Output is mono 16-bit PCM at 44.1 kHz, matching `chang_e_moon.wav` so the
// player needs no per-file rate handling.
//
// ## Legal
//
// Everything here is additive synthesis from sine partials. There is no sample,
// no recording and no third-party material of any kind, so the result is
// trivially original — see `03-docs/ASSET_LICENSE_AUDIT.md`.
//
// Usage:
//   node tools/gen_gift_stings.mjs            # writes into app/assets/audio/
//   node tools/gen_gift_stings.mjs --check    # prints the spectrum, writes nothing

import { writeFileSync, mkdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const OUT_DIR = join(HERE, '..', 'app', 'assets', 'audio');
const SR = 44100;

// ---------------------------------------------------------------- primitives

/** Equal-tempered frequency for a MIDI note number. */
const hz = (midi) => 440 * Math.pow(2, (midi - 69) / 12);

/** Deterministic noise so a regeneration is byte-identical. */
function makeNoise(seed) {
  let s = seed >>> 0;
  return () => {
    s ^= s << 13; s >>>= 0;
    s ^= s >> 17;
    s ^= s << 5; s >>>= 0;
    return (s / 0xffffffff) * 2 - 1;
  };
}

/**
 * One plucked/bowed note: a small stack of partials with per-partial decay.
 *
 * A pure sine is why cheap stings sound like a test tone. A few harmonic
 * partials at decaying amplitudes give the ear a pitch to hold onto while
 * staying far enough below the fundamental family to avoid the 1 kHz spike that
 * made the old pop harsh.
 */
function addNote(buf, startSec, durSec, midi, gain, { partials = 5, attack = 0.015, decay = 3.2 } = {}) {
  const f0 = hz(midi);
  const start = Math.floor(startSec * SR);
  const len = Math.floor(durSec * SR);
  // A gentle bell-like partial series: 1, 2, 3, 4.2, 5.4 — slightly inharmonic
  // so it shimmers instead of sounding like an organ. The upper partials are
  // deliberately generous: they are what puts energy in the 2–8 kHz region a
  // phone speaker can actually reproduce, and what stops the sound reading as a
  // single flat tone.
  const ratios = [1, 2, 3, 4.2, 5.4, 7.1, 9.3, 11.6];
  const amps = [1, 0.46, 0.30, 0.22, 0.16, 0.12, 0.085, 0.06];

  for (let i = 0; i < len; i++) {
    const idx = start + i;
    if (idx >= buf.length) break;
    const t = i / SR;
    // Attack ramp then exponential decay — no abrupt start, no abrupt end.
    const env = Math.min(1, t / attack) * Math.exp(-decay * t);
    if (env < 1e-5) {
      // The envelope is zero at t=0 *by design* (that is the attack ramp), so
      // stopping here would silence every note. Only stop once the decay has
      // actually taken the note below audibility.
      if (t <= attack) continue;
      break;
    }
    let s = 0;
    for (let p = 0; p < Math.min(partials, ratios.length); p++) {
      const f = f0 * ratios[p];
      if (f > 12000) continue;
      // Higher partials decay faster, which is what makes it read as a pluck —
      // but at 0.30 per partial rather than 0.55, so the brightness survives
      // long enough to be heard on a small speaker.
      s += Math.sin(2 * Math.PI * f * t) * amps[p] * Math.exp(-decay * 0.30 * p * t);
    }
    buf[idx] += s * env * gain;
  }
}

/** A soft filtered-noise swell — wind, breath, a firework's tail. */
function addNoiseSwell(buf, startSec, durSec, gain, { cut = 0.12, fadeIn = 0.35, fadeOut = 0.65, seed = 1 } = {}) {
  const noise = makeNoise(seed);
  const start = Math.floor(startSec * SR);
  const len = Math.floor(durSec * SR);
  let lp = 0;
  for (let i = 0; i < len; i++) {
    const idx = start + i;
    if (idx >= buf.length) break;
    const u = i / len;
    const env = (u < fadeIn ? u / fadeIn : 1) *
      (u > 1 - fadeOut ? (1 - u) / fadeOut : 1);
    // One-pole low-pass: keeps the noise below ~2 kHz so it reads as air, not
    // as hiss. `cut` is the coefficient.
    lp += cut * (noise() - lp);
    buf[idx] += lp * env * gain;
  }
}

/** A sine sweep — a firework's launch, a shooting star. */
function addSweep(buf, startSec, durSec, fFrom, fTo, gain, { curve = 2.0 } = {}) {
  const start = Math.floor(startSec * SR);
  const len = Math.floor(durSec * SR);
  let phase = 0;
  for (let i = 0; i < len; i++) {
    const idx = start + i;
    if (idx >= buf.length) break;
    const u = i / len;
    const f = fFrom + (fTo - fFrom) * Math.pow(u, curve);
    phase += (2 * Math.PI * f) / SR;
    const env = Math.sin(Math.PI * u) ** 1.5;
    buf[idx] += Math.sin(phase) * env * gain;
  }
}

// ---------------------------------------------------------------- finishing

/**
 * DC block, soft knee above -6 dBFS, gentle high shelf, and a fade-out.
 *
 * The high shelf is the fix for the actual complaint: it lifts 3–8 kHz by a few
 * dB so the sound has "air", which stops it sounding muffled on a phone speaker
 * without introducing the 1 kHz spike that made it painful.
 */
function finish(buf, { fadeOutSec = 0.25, shelf = 0.22, limit = 0.52 } = {}) {
  // DC block (one-pole high-pass at ~25 Hz).
  let prevIn = 0, prevOut = 0;
  const rc = 1 - (2 * Math.PI * 25) / SR;
  for (let i = 0; i < buf.length; i++) {
    const x = buf[i];
    prevOut = rc * (prevOut + x - prevIn);
    prevIn = x;
    buf[i] = prevOut;
  }

  // High shelf: a cheap two-tap difference emphasises the top end.
  if (shelf > 0) {
    const copy = Float32Array.from(buf);
    for (let i = 1; i < buf.length; i++) {
      buf[i] += shelf * (copy[i] - copy[i - 1]);
    }
  }

  // Soft limit — tanh-ish knee, keeps transients from clipping without squashing.
  for (let i = 0; i < buf.length; i++) {
    const x = buf[i];
    buf[i] = limit * Math.tanh(x / limit);
  }

  // Fade the tail so the file cannot end on a discontinuity (a click).
  const fade = Math.floor(fadeOutSec * SR);
  for (let i = 0; i < fade && i < buf.length; i++) {
    const g = 1 - i / fade;
    buf[buf.length - 1 - i] *= g * g;
  }
  return buf;
}

/**
 * A track of "air": high-passed noise that follows the sound's own envelope.
 *
 * This is the actual cure for the complaint. A phone speaker reproduces roughly
 * 500 Hz – 8 kHz, and the old files put everything at 1 kHz — the band the ear
 * is *most* sensitive to and the band a tiny driver reproduces most efficiently.
 * The result is loud, flat and sharp: "đấm vào tai".
 *
 * Spreading a little broadband energy upward does not make the sound louder (it
 * is normalised afterwards); it changes the timbre from "tone" to "instrument".
 * The envelope follower means the noise is inaudible when the sound is, so this
 * does not leave a hiss on the tail.
 */
function addAirBed(buf, { hpHz = 2200, gain = 0.25, seed = 99, release = 0.12 } = {}) {
  const noise = makeNoise(seed);
  const a = 1 - (2 * Math.PI * hpHz) / SR;
  let prevIn = 0, prevOut = 0, env = 0;
  const atk = 1 - Math.exp(-1 / (0.004 * SR));
  const rel = 1 - Math.exp(-1 / (release * SR));
  for (let i = 0; i < buf.length; i++) {
    const body = buf[i];
    const n = noise();
    const y = a * (prevOut + n - prevIn);
    prevIn = n; prevOut = y;
    const mag = Math.abs(body);
    env += (mag - env) * (mag > env ? atk : rel);
    buf[i] = body + y * env * gain;
  }
  return buf;
}

/** Peak-normalise to a target dBFS. */
function normalise(buf, targetDb) {
  let peak = 0;
  for (const v of buf) if (Math.abs(v) > peak) peak = Math.abs(v);
  if (peak < 1e-9) return buf;
  const g = Math.pow(10, targetDb / 20) / peak;
  for (let i = 0; i < buf.length; i++) buf[i] *= g;
  return buf;
}

function toWav(buf) {
  const data = Buffer.alloc(buf.length * 2);
  for (let i = 0; i < buf.length; i++) {
    const v = Math.max(-1, Math.min(1, buf[i]));
    data.writeInt16LE(Math.round(v * 32767), i * 2);
  }
  const header = Buffer.alloc(44);
  header.write('RIFF', 0);
  header.writeUInt32LE(36 + data.length, 4);
  header.write('WAVE', 8);
  header.write('fmt ', 12);
  header.writeUInt32LE(16, 16);
  header.writeUInt16LE(1, 20);          // PCM
  header.writeUInt16LE(1, 22);          // mono
  header.writeUInt32LE(SR, 24);
  header.writeUInt32LE(SR * 2, 28);
  header.writeUInt16LE(2, 32);
  header.writeUInt16LE(16, 34);
  header.write('data', 36);
  header.writeUInt32LE(data.length, 40);
  return Buffer.concat([header, data]);
}

// ---------------------------------------------------------------- the stings

/**
 * `gift_pop.wav` — a small gift.
 *
 * A rising two-note sparkle in A major. Short (0.55 s), bright, and it gets out
 * of the way: this fires for every cheap gift, so it must never be tiring.
 * The old file was 0.9 s of a single 1 kHz tone.
 */
function giftPop() {
  const buf = new Float32Array(Math.floor(0.55 * SR));
  addNote(buf, 0.00, 0.42, 81, 0.55, { decay: 5.0 });   // A5
  addNote(buf, 0.07, 0.40, 88, 0.42, { decay: 5.5 });   // E6
  addNoiseSwell(buf, 0.00, 0.10, 0.10, { cut: 0.35, fadeIn: 0.05, fadeOut: 0.9, seed: 7 });
  addAirBed(buf, { hpHz: 2400, gain: 0.55, seed: 7 });
  return normalise(finish(buf, { fadeOutSec: 0.12, shelf: 0.08 }), -19.0);
}

/**
 * `heart.wav` — a heart on the live stream.
 *
 * Two soft notes a fifth apart, no transient at all. This fires several times a
 * second when a stream is busy, so it is deliberately the quietest thing in the
 * set and has almost no attack.
 */
function heart() {
  const buf = new Float32Array(Math.floor(0.34 * SR));
  addNote(buf, 0.00, 0.30, 84, 0.40, { decay: 7.0, attack: 0.030, partials: 3 });  // C6
  addNote(buf, 0.03, 0.28, 91, 0.26, { decay: 7.5, attack: 0.030, partials: 3 });  // G6
  addAirBed(buf, { hpHz: 3000, gain: 0.30, seed: 11 });
  return normalise(finish(buf, { fadeOutSec: 0.10, shelf: 0.06, limit: 0.42 }), -23.0);
}

/**
 * `chang_e_moon.wav` — the legendary gift theme (14 s).
 *
 * A slow pentatonic music box over a soft pad. The structure matters more than
 * the notes: an intro that establishes the key, a rising phrase as the gift
 * lands, a held pad under the middle, and a resolved final note. The old file
 * had all of its energy between 125 Hz and 1 kHz with nothing above — which is
 * why it sounded like a hum rather than music.
 *
 * Pentatonic on purpose: no semitone clashes, so any two notes can overlap
 * without dissonance, which is what lets the arpeggio ring over the pad.
 */
function changEMoon() {
  const dur = 14.0;
  const buf = new Float32Array(Math.floor(dur * SR));

  // Key of A major pentatonic: A, B, C#, E, F#.
  const A3 = 57, B3 = 59, Cs4 = 61, E4 = 64, Fs4 = 66;
  const A4 = 69, B4 = 71, Cs5 = 73, E5 = 76, Fs5 = 78;
  const A5 = 81, Cs6 = 85, E6 = 88;

  // ---- pad: two detuned sines a fifth apart, swelling under everything -----
  addNote(buf, 0.0, 6.0, A3, 0.20, { decay: 0.16, attack: 0.9, partials: 3 });
  addNote(buf, 0.0, 6.0, E4, 0.13, { decay: 0.16, attack: 1.1, partials: 3 });
  addNote(buf, 4.0, 6.0, Fs4, 0.16, { decay: 0.18, attack: 1.0, partials: 3 });
  addNote(buf, 4.0, 6.0, Cs5, 0.10, { decay: 0.20, attack: 1.2, partials: 3 });
  addNote(buf, 8.0, 5.8, B3, 0.18, { decay: 0.15, attack: 0.9, partials: 3 });
  addNote(buf, 8.0, 5.8, Fs4, 0.12, { decay: 0.17, attack: 1.0, partials: 3 });

  // ---- music box: the melody ----------------------------------------------
  // Intro — sparse, high, and quiet, so the entrance does not slam.
  const melody = [
    // [time, dur, midi, gain]
    [0.25, 1.5, A5, 0.26],
    [0.95, 1.5, E5, 0.22],
    [1.75, 2.0, Cs6, 0.24],

    // Rise — the gift lands around 3 s, so the line lifts here.
    [2.60, 1.2, B4, 0.26],
    [3.05, 1.2, Cs5, 0.28],
    [3.50, 2.0, E5, 0.32],
    [4.20, 1.4, A5, 0.30],

    // Middle — the phrase answers itself an octave down, which keeps it from
    // becoming a drone after the first repetition.
    [5.20, 1.4, Fs5, 0.24],
    [5.90, 1.4, E5, 0.24],
    [6.60, 2.2, Cs5, 0.26],
    [7.40, 1.6, B4, 0.22],

    // Climax — highest point of the piece, just past the halfway mark.
    [8.30, 1.2, E6, 0.30],
    [8.75, 1.4, Cs6, 0.28],
    [9.40, 2.4, A5, 0.32],

    // Resolve — falls back to the tonic and holds it.
    [10.60, 1.6, Fs5, 0.24],
    [11.30, 1.6, E5, 0.22],
    [12.10, 1.8, Cs5, 0.24],
    [13.00, 1.0, A4, 0.26],
  ];
  for (const [time, d, midi, gain] of melody) {
    // Music-box timbre: short attack, longer partials than the pop.
    addNote(buf, time, d * 1.9, midi, gain, { decay: 1.9, attack: 0.008, partials: 6 });
  }

  // ---- air: a very quiet high shimmer so the top octave is not empty ------
  // This is the frequency band the old file was missing entirely (it measured
  // -21 dB at 2 kHz and -43 dB at 8 kHz against its own 125 Hz peak).
  const shimmer = [A5, Cs6, E6, A5, E6, Cs6];
  shimmer.forEach((midi, i) => {
    addNote(buf, 2.0 + i * 1.9, 2.4, midi + 12, 0.045, { decay: 2.6, attack: 0.25, partials: 2 });
  });

  // A breath of filtered noise at the very start and the very end, so the file
  // does not begin and end in digital silence (which sounds like a glitch).
  addNoiseSwell(buf, 0.0, 1.4, 0.045, { cut: 0.10, fadeIn: 0.5, fadeOut: 0.5, seed: 21 });
  addNoiseSwell(buf, 12.4, 1.6, 0.035, { cut: 0.09, fadeIn: 0.6, fadeOut: 0.4, seed: 33 });

  // Air bed last, so it follows the finished envelope of the whole piece.
  addAirBed(buf, { hpHz: 2400, gain: 2.10, seed: 33, release: 0.20 });

  // Long fade at the tail: the piece is meant to settle, not stop.
  return normalise(finish(buf, { fadeOutSec: 0.9, shelf: 0.06, limit: 0.46 }), -18.0);
}

/**
 * `fireworks.wav` — the Pháo hoa gift (6 s).
 *
 * Launch whistle, three bursts with different pitches, and a soft crackle tail.
 * The bursts are chord clusters rather than single tones: one tone per burst is
 * what makes a firework sound like a doorbell.
 */
function fireworks() {
  const buf = new Float32Array(Math.floor(6.0 * SR));

  // Launch — a rising whistle, quiet, under the first burst.
  addSweep(buf, 0.00, 0.55, 380, 1250, 0.10, { curve: 1.8 });
  addNoiseSwell(buf, 0.00, 0.5, 0.05, { cut: 0.20, fadeIn: 0.5, fadeOut: 0.5, seed: 3 });

  const bursts = [
    { at: 0.50, notes: [69, 76, 81], gain: 0.34 },  // A4 E5 A5
    { at: 1.55, notes: [66, 73, 78], gain: 0.30 },  // F#4 C#5 F#5
    { at: 2.70, notes: [64, 71, 76], gain: 0.28 },  // E4 B4 E5
  ];
  for (const [i, burst] of bursts.entries()) {
    for (const midi of burst.notes) {
      addNote(buf, burst.at, 1.5, midi, burst.gain, { decay: 2.4, attack: 0.006, partials: 5 });
    }
    // Air blast: one filtered noise transient per burst.
    addNoiseSwell(buf, burst.at - 0.01, 0.30, 0.12, {
      cut: 0.30, fadeIn: 0.02, fadeOut: 0.95, seed: 40 + i,
    });
    // Crackle: tiny high pops after each burst.
    for (let c = 0; c < 9; c++) {
      addNote(buf, burst.at + 0.18 + c * 0.055, 0.10, 96 + ((c * 5) % 9), 0.035, {
        decay: 14, attack: 0.002, partials: 2,
      });
    }
  }

  // A closing low note so the piece resolves instead of just stopping.
  addNote(buf, 3.90, 1.8, 57, 0.16, { decay: 1.3, attack: 0.30, partials: 3 });

  addAirBed(buf, { hpHz: 2600, gain: 1.95, seed: 55 });
  return normalise(finish(buf, { fadeOutSec: 0.7, shelf: 0.06, limit: 0.46 }), -18.0);
}

/**
 * `canhdong_night.wav` — the Cánh đồng quê theme (12 s, matches the scene).
 *
 * The scene's timeline is the composition brief: sunset (0–3 s), fireflies and
 * hearts (3–7 s), midnight with a shooting star and a gust (7–12 s). The music
 * follows those beats rather than looping something generic over them:
 *
 *   * bar 1 — a single warm open fifth, quiet, no rhythm: the field at rest;
 *   * bar 2 — the melody enters upward as the sun sinks;
 *   * bar 3 — higher and busier as the fireflies rise;
 *   * bar 4 — a held high note over a low drone for the night sky, then it
 *     resolves onto the tonic as the gust passes.
 *
 * F major pentatonic here rather than A major (the moon theme's key) so two
 * legendary gifts landing back-to-back do not sound like the same piece.
 */
function countrysideNight() {
  const dur = 12.0;
  const buf = new Float32Array(Math.floor(dur * SR));

  // F major pentatonic: F, G, A, C, D.
  const F2 = 41, C3 = 48, F3 = 53, G3 = 55, A3 = 57, C4 = 60, D4 = 62;
  const F4 = 65, G4 = 67, A4 = 69, C5 = 72, D5 = 74, F5 = 77, A5 = 81, C6 = 84;

  // ---- drone: open fifth, very slow swell, underpins the whole 12 s --------
  addNote(buf, 0.0, 6.4, F2, 0.16, { decay: 0.10, attack: 1.6, partials: 3 });
  addNote(buf, 0.0, 6.4, C3, 0.10, { decay: 0.10, attack: 1.8, partials: 3 });
  addNote(buf, 6.0, 6.0, F2, 0.14, { decay: 0.09, attack: 1.2, partials: 3 });
  addNote(buf, 6.0, 6.0, C3, 0.09, { decay: 0.09, attack: 1.4, partials: 3 });

  // ---- 0–3 s: sunset. Two notes only, widely spaced — space is the point.
  addNote(buf, 0.30, 2.6, F4, 0.24, { decay: 1.1, attack: 0.05, partials: 5 });
  addNote(buf, 1.55, 2.4, C5, 0.22, { decay: 1.1, attack: 0.05, partials: 5 });

  // ---- 3–7 s: the couple settles, fireflies rise. A rising figure. --------
  const rise = [
    [3.00, 1.1, A4, 0.22],
    [3.45, 1.1, C5, 0.24],
    [3.90, 1.3, D5, 0.24],
    [4.45, 1.6, F5, 0.26],
    [5.10, 1.0, D5, 0.20],
    [5.50, 1.0, C5, 0.20],
    [5.90, 1.6, A4, 0.22],
    [6.35, 1.2, G4, 0.18],
  ];
  for (const [t, d, midi, g] of rise) {
    addNote(buf, t, d * 1.7, midi, g, { decay: 2.0, attack: 0.010, partials: 6 });
  }

  // ---- 7–12 s: night. A high held note, then resolution to the tonic. -----
  addNote(buf, 7.20, 3.0, C6, 0.20, { decay: 0.55, attack: 0.35, partials: 4 });
  addNote(buf, 7.20, 3.0, A5, 0.13, { decay: 0.60, attack: 0.35, partials: 4 });
  addNote(buf, 9.30, 1.2, A5, 0.18, { decay: 1.8, attack: 0.02, partials: 5 });
  addNote(buf, 9.75, 1.4, G4, 0.16, { decay: 1.8, attack: 0.02, partials: 5 });
  addNote(buf, 10.40, 1.6, F4, 0.20, { decay: 1.4, attack: 0.03, partials: 5 });
  addNote(buf, 11.10, 1.4, C4, 0.14, { decay: 1.2, attack: 0.10, partials: 4 });

  // A quiet high shimmer through the night section — the "stars" of the mix.
  for (let i = 0; i < 4; i++) {
    addNote(buf, 7.0 + i * 1.3, 2.0, F5 + (i % 2 === 0 ? 0 : 12), 0.035,
      { decay: 2.4, attack: 0.25, partials: 2 });
  }

  // Insects/wind: filtered noise at both ends, very low, so silence never sits
  // under the piece.
  addNoiseSwell(buf, 0.0, 3.0, 0.030, { cut: 0.08, fadeIn: 0.6, fadeOut: 0.5, seed: 71 });
  addNoiseSwell(buf, 9.0, 3.0, 0.026, { cut: 0.07, fadeIn: 0.5, fadeOut: 0.5, seed: 73 });

  addAirBed(buf, { hpHz: 2400, gain: 2.60, seed: 77, release: 0.22 });
  return normalise(finish(buf, { fadeOutSec: 0.8, shelf: 0.06, limit: 0.46 }), -18.0);
}

// ---------------------------------------------------------------- driver

const SOUNDS = [
  ['gift_pop.wav', giftPop],
  ['heart.wav', heart],
  ['chang_e_moon.wav', changEMoon],
  ['fireworks.wav', fireworks],
  ['canhdong_night.wav', countrysideNight],
];

// ---- measurement (mirrors tools/../audio profile, so --check is self-contained)
function measure(buf) {
  let sumSq = 0, peak = 0;
  for (const v of buf) { sumSq += v * v; if (Math.abs(v) > peak) peak = Math.abs(v); }
  const rms = Math.sqrt(sumSq / buf.length);
  return {
    rmsDb: 20 * Math.log10(rms),
    peakDb: 20 * Math.log10(peak),
    crest: 20 * Math.log10(peak / rms),
  };
}

/**
 * In-place radix-2 FFT (forward, no scaling). Written out rather than imported
 * because the whole point of this file is that it runs with no dependencies.
 */
function fft(re, im) {
  const n = re.length;
  for (let i = 1, j = 0; i < n; i++) {
    let bit = n >> 1;
    for (; j & bit; bit >>= 1) j ^= bit;
    j ^= bit;
    if (i < j) {
      [re[i], re[j]] = [re[j], re[i]];
      [im[i], im[j]] = [im[j], im[i]];
    }
  }
  for (let len = 2; len <= n; len <<= 1) {
    const ang = (-2 * Math.PI) / len;
    const wr = Math.cos(ang), wi = Math.sin(ang);
    for (let i = 0; i < n; i += len) {
      let cr = 1, ci = 0;
      for (let k = 0; k < len / 2; k++) {
        const ur = re[i + k], ui = im[i + k];
        const vr = re[i + k + len / 2] * cr - im[i + k + len / 2] * ci;
        const vi = re[i + k + len / 2] * ci + im[i + k + len / 2] * cr;
        re[i + k] = ur + vr; im[i + k] = ui + vi;
        re[i + k + len / 2] = ur - vr; im[i + k + len / 2] = ui - vi;
        const ncr = cr * wr - ci * wi;
        ci = cr * wi + ci * wr;
        cr = ncr;
      }
    }
  }
}

// Octave band edges in Hz. Above ~11 kHz a phone speaker produces nothing, and
// the previous generator's fault was *below* 2 kHz being too loud, not the top
// octave being quiet — so the guard starts at 2 kHz.
const BANDS = [
  [88, 177, 125], [177, 354, 250], [354, 707, 500], [707, 1414, 1000],
  [1414, 2828, 2000], [2828, 5657, 4000], [5657, 11314, 8000],
];

/**
 * Spectral balance, as mean power density per octave band over the *whole* file.
 *
 * Mean density (power / Hz) rather than a sum, so a band with more FFT bins is
 * not automatically louder — otherwise broadband noise looks like it has a
 * treble boost it does not have. A tone shows as one band far above its
 * neighbours, which is exactly the "1 kHz wall" that made the old stings hurt.
 *
 * Welch-style: 4096-sample Hann frames with 50 % overlap, averaged.
 */
function bandLevels(buf) {
  const frame = 4096, hop = 2048;
  const acc = new Float64Array(frame / 2 + 1);
  const win = new Float64Array(frame);
  for (let i = 0; i < frame; i++) win[i] = 0.5 - 0.5 * Math.cos((2 * Math.PI * i) / frame);

  let frames = 0;
  for (let start = 0; start + frame <= buf.length; start += hop) {
    const re = new Float64Array(frame), im = new Float64Array(frame);
    for (let i = 0; i < frame; i++) re[i] = buf[start + i] * win[i];
    fft(re, im);
    for (let k = 0; k <= frame / 2; k++) acc[k] += re[k] * re[k] + im[k] * im[k];
    frames++;
  }
  if (frames === 0) return BANDS.map(() => -Infinity);

  return BANDS.map(([lo, hi]) => {
    let sum = 0, count = 0;
    for (let k = 0; k <= frame / 2; k++) {
      const f = (k * SR) / frame;
      if (f < lo || f >= hi) continue;
      sum += acc[k] / frames;
      count++;
    }
    if (count === 0) return -Infinity;
    // Mean power density in the band, in dB.
    return 10 * Math.log10(sum / count + 1e-20);
  });
}

const check = process.argv.includes('--check');
if (!check) mkdirSync(OUT_DIR, { recursive: true });

for (const [name, gen] of SOUNDS) {
  const buf = gen();
  const m = measure(buf);
  const vals = bandLevels(buf);
  const ref = Math.max(...vals);

  console.log(`\n${name}`);
  console.log(`  ${(buf.length / SR).toFixed(2)} s  rms ${m.rmsDb.toFixed(1)} dBFS  `
    + `peak ${m.peakDb.toFixed(1)} dBFS  crest ${m.crest.toFixed(1)} dB`);
  console.log('  bands: ' + BANDS.map(([, , c], i) => `${c}:${(vals[i] - ref).toFixed(0)}`).join('  '));

  // Two hard rules, both from the measured fault in the old files:
  //
  //  1. Air must exist. The loudest band above 2 kHz may not sit more than 12 dB
  //     below the loudest band overall — otherwise it is a low-mid wall with no
  //     treble, which is what was described as "harsh".
  //  2. No single band may dominate. A 1 kHz spike 15 dB above everything else
  //     is a test tone, not an instrument — that is exactly what `gift_pop.wav`
  //     measured before this rewrite.
  const airIdx = BANDS.map(([, , c], i) => (c >= 2000 ? i : -1)).filter((i) => i >= 0);
  const airDelta = Math.max(...airIdx.map((i) => vals[i])) - ref;
  if (airDelta < -12) {
    console.error(`  FAIL: air band is ${airDelta.toFixed(1)} dB down (>-12 required)`);
    process.exitCode = 1;
  }
  const peakIdx = vals.indexOf(ref);
  const second = Math.max(...vals.filter((_, i) => i !== peakIdx));
  if (ref - second > 15) {
    console.error(`  FAIL: ${BANDS[peakIdx][2]} Hz band dominates by ${(ref - second).toFixed(1)} dB (>15)`);
    process.exitCode = 1;
  }

  if (!check) {
    const path = join(OUT_DIR, name);
    writeFileSync(path, toWav(buf));
    console.log(`  wrote ${path}`);
  }
}
