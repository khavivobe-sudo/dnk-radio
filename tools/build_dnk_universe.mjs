#!/usr/bin/env node
/**
 * DNK Radio — Flagship `dnk_universe` YYEVA 24 FPS Asset Pipeline
 *
 * Synthesizes from the 4 approved 9:16 concept keyframes in `gift-assets/concept/`:
 *   1. `dnk_universe_1080.mp4`  — 750x1334 visible -> 1500x1334 packed [RGB | Alpha], 24 FPS, 192 frames (8.0s), H.264 High, yuv420p, +faststart (< 3 MB)
 *   2. `dnk_universe_720.mp4`   — 540x960 visible  -> 1080x960 packed  [RGB | Alpha], 24 FPS, 192 frames (8.0s), H.264 High, yuv420p, +faststart (< 1.5 MB)
 *   3. `dnk_universe_badge.png` — Transparent RGBA badge for `Mượt` (reduced) mode (< 60 KB)
 *   4. `dnk_universe_icon.webp` — 256x256 Transparent RGBA WebP icon for `Tĩnh` (staticFallback) mode (< 35 KB)
 *   5. `dnk_universe.m4a`       — 8.00s SFX (48 kHz stereo, AAC ~128 kbps, -14 LUFS, vocal-safe mid dip)
 *
 * Also checks frame 0 and final frame 191 alpha purity (0 active alpha pixels)
 * and outputs a 6-frame QA contact sheet (`--preview=<path.png>`) showing RGB, Alpha,
 * 9:16 Safe Zone, mask_image (2.5-4.5s), and mask_text (4.5-6.5s) placement.
 *
 * Drop-in replacement:
 *   When you replace `dnk_universe_1080.mp4` / `dnk_universe_720.mp4` / `dnk_universe.m4a`
 *   with final Sora/Runway/Kling/After Effects renders, zero mobile/backend code changes
 *   are needed as long as filenames remain `dnk_universe_1080.mp4` & `dnk_universe_720.mp4`.
 */
import { spawn } from 'node:child_process';
import { copyFileSync, existsSync, mkdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const CONCEPT_DIR = path.join(ROOT, 'gift-assets', 'concept');
const SERVER_VIDEO_DIR = path.join(ROOT, 'gift-assets');
const MOBILE_VIDEO_DIR = path.join(ROOT, 'apps', 'mobile', 'assets', 'gift-video');
const MOBILE_AUDIO_DIR = path.join(ROOT, 'apps', 'mobile', 'assets', 'audio');

const FPS = 24;
const DURATION_SEC = 8.0;
const TOTAL_FRAMES = FPS * DURATION_SEC; // 192 frames
const HIGH_W = 750;
const HIGH_H = 1334;
const MID_W = 540;
const MID_H = 960;

const previewArgRaw = process.argv.find((a) => a.startsWith('--preview='));
const PREVIEW_OUT = previewArgRaw ? path.resolve(previewArgRaw.slice('--preview='.length)) : null;

const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v));
const lerp = (a, b, t) => a + (b - a) * t;
const smoothstep = (e0, e1, x) => {
  const t = clamp((x - e0) / (e1 - e0));
  return t * t * (3 - 2 * t);
};

function findChrome() {
  const candidates = [
    process.env.CHROME_PATH,
    'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
    'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',
    'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
    'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe',
  ].filter(Boolean);
  for (const c of candidates) if (existsSync(c)) return c;
  throw new Error('No Chrome/Edge executable found.');
}

function runFfmpeg(args) {
  return new Promise((resolve, reject) => {
    const child = spawn('ffmpeg', args, { stdio: ['ignore', 'pipe', 'pipe'] });
    let err = '';
    child.stderr.on('data', (d) => {
      err += d.toString();
    });
    child.on('error', reject);
    child.on('close', (code) => {
      if (code === 0) resolve(err);
      else reject(new Error(`ffmpeg exited ${code}:\n${err.slice(-1600)}`));
    });
  });
}

function buildHtml(sceneDataUrls, previewEnabled) {
  return `<!doctype html>
<html>
<head><meta charset="utf-8"><title>DNK Universe YYEVA 24fps Builder</title></head>
<body style="margin:0;background:#000;">
<canvas id="out" width="${HIGH_W * 2}" height="${HIGH_H}"></canvas>
<canvas id="work" width="${HIGH_W}" height="${HIGH_H}"></canvas>
<canvas id="badge" width="256" height="256"></canvas>
<canvas id="icon" width="256" height="256"></canvas>
<canvas id="qa" width="1620" height="840"></canvas>
<script>
const FPS = ${FPS};
const TOTAL_FRAMES = ${TOTAL_FRAMES};
const W = ${HIGH_W};
const H = ${HIGH_H};
const PREVIEW_ENABLED = ${previewEnabled ? 'true' : 'false'};
const SCENE_URLS = ${JSON.stringify(sceneDataUrls)};

const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v));
const lerp = (a, b, t) => a + (b - a) * t;
const smoothstep = (e0, e1, x) => {
  const t = clamp((x - e0) / (e1 - e0));
  return t * t * (3 - 2 * t);
};
const easeOutCubic = t => 1 - Math.pow(1 - clamp(t), 3);
const easeInOutCubic = t => {
  const x = clamp(t);
  return x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2;
};

function rng(seed) {
  let s = seed | 0;
  return () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 4294967296;
  };
}

function loadImg(url) {
  return new Promise((resolve, reject) => {
    const im = new Image();
    im.onload = () => resolve(im);
    im.onerror = reject;
    im.src = url;
  });
}

// Extract clean optical RGBA Canvas from black-void concept art with zero grey box bleed.
function extractCleanRgbaCanvas(img) {
  const c = document.createElement('canvas');
  c.width = W;
  c.height = H;
  const ctx = c.getContext('2d', { willReadFrequently: true });
  ctx.drawImage(img, 0, 0, W, H);
  const id = ctx.getImageData(0, 0, W, H);
  const d = id.data;
  const safeLeft = Math.floor(W * 0.04);
  const safeRight = Math.ceil(W * 0.88);
  const safeTop = Math.floor(H * 0.12);
  const safeBot = Math.ceil(H * 0.66);

  for (let y = 0; y < H; y++) {
    const inBot = y >= safeBot;
    const inTop = y < safeTop;
    for (let x = 0; x < W; x++) {
      const i = (y * W + x) * 4;
      // Enforce 100% pitch-black zero-alpha outside Safe Zone so chat / DJ / hearts never clip
      if (inBot || inTop || x < safeLeft || x >= safeRight) {
        d[i] = 0; d[i + 1] = 0; d[i + 2] = 0; d[i + 3] = 0;
        continue;
      }
      const r = d[i], g = d[i + 1], b = d[i + 2];
      const maxC = Math.max(r, g, b);
      const luma = 0.299 * r + 0.587 * g + 0.114 * b;
      const sig = Math.max(maxC, luma);
      if (sig <= 10) {
        d[i] = 0; d[i + 1] = 0; d[i + 2] = 0; d[i + 3] = 0;
        continue;
      }
      // Smooth optical alpha preserving rich deep indigo planet glass while feathering dark edges
      const aNorm = sig >= 88
        ? 1.0
        : Math.pow(clamp((sig - 10) / 78), 0.72);
      const inv = aNorm > 0.08 ? 1.0 / Math.max(aNorm, 0.26) : 1.0;
      d[i]     = Math.min(255, Math.round(r * inv));
      d[i + 1] = Math.min(255, Math.round(g * inv));
      d[i + 2] = Math.min(255, Math.round(b * inv));
      d[i + 3] = Math.round(aNorm * 255);
    }
  }
  ctx.putImageData(id, 0, 0);
  return c;
}

// Create cropped tight square RGBA emblem canvas from Scene 3 for Badge & Icon
function buildHeroEmblemCanvas(cleanScene3Canvas, sizePx) {
  const srcCtx = cleanScene3Canvas.getContext('2d');
  const sx = Math.round(W * 0.045);
  const sy = Math.round(H * 0.155);
  const sw = Math.round(W * 0.825);
  const sh = sw; // square crop around centered DNK Saturn Planet
  const out = document.createElement('canvas');
  out.width = sizePx;
  out.height = sizePx;
  const g = out.getContext('2d');
  g.imageSmoothingEnabled = true;
  g.imageSmoothingQuality = 'high';
  g.drawImage(cleanScene3Canvas, sx, sy, sw, sh, 0, 0, sizePx, sizePx);
  return out;
}

const r = rng(20261128);
const STARS = Array.from({ length: 56 }, () => ({
  x: 0.06 + r() * 0.80,
  y: 0.14 + r() * 0.50,
  vx: (r() - 0.5) * 0.08,
  vy: -(0.12 + r() * 0.22),
  size: 1.5 + r() * 3.4,
  phase: r() * Math.PI * 2,
  col: r() < 0.45 ? '#00F0FF' : (r() < 0.8 ? '#F5C451' : '#B975FF'),
}));

function safeZone(w, h) {
  const l = w * 0.04, t = h * 0.12, r = w * 0.88, b = h * 0.66;
  return { l, t, r, b, cx: w * 0.46, cy: h * 0.39, w: r - l, h: b - t };
}

function drawTransformedScene(ctx, canvas, scale, dx, dy, rotRad, alpha, blend = 'source-over') {
  if (alpha <= 0.004) return;
  const sz = safeZone(W, H);
  ctx.save();
  ctx.globalAlpha = clamp(alpha);
  ctx.globalCompositeOperation = blend;
  ctx.beginPath();
  ctx.rect(sz.l, sz.t, sz.w, sz.h);
  ctx.clip();
  ctx.translate(sz.cx + dx, sz.cy + dy);
  ctx.rotate(rotRad);
  ctx.scale(scale, scale);
  ctx.drawImage(canvas, -sz.cx, -sz.cy);
  ctx.restore();
}

function drawStarSpark(ctx, x, y, rad, rot, color, alpha) {
  if (alpha <= 0.01) return;
  ctx.save();
  ctx.translate(x, y);
  ctx.rotate(rot);
  ctx.globalAlpha = clamp(alpha);
  ctx.fillStyle = color;
  ctx.beginPath();
  for (let i = 0; i < 8; i++) {
    const a = (i * Math.PI) / 4;
    const rr = i % 2 === 0 ? rad : rad * 0.22;
    const px = Math.cos(a) * rr, py = Math.sin(a) * rr;
    if (i === 0) ctx.moveTo(px, py); else ctx.lineTo(px, py);
  }
  ctx.closePath();
  ctx.fill();
  ctx.restore();
}

function renderFrame(workCtx, scenes, frameIdx, maskCtx) {
  workCtx.clearRect(0, 0, W, H);
  const t = frameIdx / (TOTAL_FRAMES - 1);
  const sec = frameIdx / FPS;
  const sz = safeZone(W, H);

  // Strict zero alpha on first frame (f=0) and final frame (f=191)
  if (frameIdx === 0 || frameIdx >= TOTAL_FRAMES - 1) return 0;

  let masterEnv = 1.0;
  if (sec < 0.22) masterEnv = easeOutCubic(sec / 0.22);
  else if (sec > 7.38) masterEnv = easeOutCubic(clamp((7.96 - sec) / 0.58));

  // Smooth crossfade weights across exact script timeline:
  // Act 1: 0.0-2.0s | Act 2: 2.0-4.5s | Act 3: 4.5-6.5s | Act 4: 6.5-8.0s
  const w1 = 1 - smoothstep(1.72, 2.24, sec);
  const w2 = smoothstep(1.72, 2.24, sec) * (1 - smoothstep(4.22, 4.72, sec));
  const w3 = smoothstep(4.22, 4.72, sec) * (1 - smoothstep(6.25, 6.72, sec));
  const w4 = smoothstep(6.25, 6.72, sec);

  // Shrink slightly into diamond stardust at very end (7.40-8.0s)
  const endShrink = sec > 7.35 ? 1 - 0.72 * easeInOutCubic((sec - 7.35) / 0.65) : 1.0;

  // Clip strictly inside Safe Zone so glow never bleeds into Bottom 34% live chat
  workCtx.save();
  workCtx.beginPath();
  workCtx.rect(sz.l, sz.t, sz.w, sz.h);
  workCtx.clip();

  // Act 1: Cosmic launch camera push-in
  if (w1 > 0.005) {
    const p1 = clamp(sec / 2.2);
    const sc1 = lerp(0.86, 1.04, easeInOutCubic(p1));
    const dy1 = lerp(18, -8, p1);
    drawTransformedScene(workCtx, scenes[0], sc1, 0, dy1, -0.02 + p1 * 0.025, w1 * masterEnv);
  }

  // Act 2: Warp Rings banking + pulsing hollow core ready for mask_image (2.5-4.5s, f=60..108)
  if (w2 > 0.005) {
    const p2 = clamp((sec - 1.72) / 3.0);
    const sc2 = (0.93 + 0.09 * Math.sin(p2 * Math.PI)) * (1.0 + 0.05 * Math.sin(sec * 3.1));
    const dx2 = Math.sin(p2 * Math.PI * 1.4) * 10;
    const dy2 = Math.cos(p2 * Math.PI) * -10;
    drawTransformedScene(workCtx, scenes[1], sc2, dx2, dy2, (p2 - 0.5) * 0.04, w2 * masterEnv);

    // Extra luminous halo pulsing right around the mask_image portal circle at (46%, 39%) d=144px
    const portalAlpha = smoothstep(2.35, 2.65, sec) * (1 - smoothstep(4.25, 4.55, sec)) * masterEnv;
    if (portalAlpha > 0.01) {
      const pr = 72 * (1 + 0.04 * Math.sin(sec * 8));
      workCtx.save();
      workCtx.strokeStyle = 'rgba(0, 240, 255, ' + (0.85 * portalAlpha).toFixed(3) + ')';
      workCtx.lineWidth = 3.2;
      workCtx.shadowColor = '#00F0FF';
      workCtx.shadowBlur = 18;
      workCtx.beginPath();
      workCtx.arc(sz.cx, sz.cy, pr, 0, Math.PI * 2);
      workCtx.stroke();

      workCtx.strokeStyle = 'rgba(245, 196, 81, ' + (0.75 * portalAlpha).toFixed(3) + ')';
      workCtx.lineWidth = 2.0;
      workCtx.beginPath();
      workCtx.arc(sz.cx, sz.cy, pr + 6, sec * 2.4, sec * 2.4 + Math.PI * 1.35);
      workCtx.stroke();
      workCtx.restore();
    }
  }

  // Act 3: DNK Planet Hero float + mask_text golden glow band at y=740..792 (4.5-6.5s, f=108..156)
  if (w3 > 0.005) {
    const p3 = clamp((sec - 4.22) / 2.5);
    const sc3 = lerp(0.90, 1.02, easeOutCubic(clamp(p3 * 1.5))) + 0.02 * Math.sin(sec * 3.5);
    const dy3 = Math.sin(sec * 2.8) * 7;
    drawTransformedScene(workCtx, scenes[2], sc3, 0, dy3, Math.sin(sec * 2.0) * 0.018, w3 * masterEnv);
  }

  // Act 4: Galaxy Shockwave + expanding energy rings + closing diamond implosion
  if (w4 > 0.005) {
    const p4 = clamp((sec - 6.25) / 1.75);
    const sc4 = (lerp(0.92, 1.05, easeOutCubic(clamp(p4 * 1.35))) * endShrink);
    drawTransformedScene(workCtx, scenes[3], sc4, 0, -p4 * 18, p4 * 0.04, w4 * masterEnv);

    // Expanding shockwave rings between 6.4s and 7.35s inside Safe Zone
    if (sec >= 6.40 && sec <= 7.45) {
      const rp = clamp((sec - 6.40) / 0.95);
      const rr = lerp(55, 295, easeOutCubic(rp));
      const ra = (1 - rp) * 0.92 * masterEnv;
      workCtx.save();
      workCtx.strokeStyle = 'rgba(0, 240, 255, ' + ra.toFixed(3) + ')';
      workCtx.lineWidth = 4.5 * (1 - rp * 0.65);
      workCtx.beginPath();
      workCtx.ellipse(sz.cx, sz.cy, rr, rr * 0.56, -0.22, 0, Math.PI * 2);
      workCtx.stroke();
      workCtx.strokeStyle = 'rgba(245, 196, 81, ' + (ra * 0.85).toFixed(3) + ')';
      workCtx.lineWidth = 3.0 * (1 - rp * 0.65);
      workCtx.beginPath();
      workCtx.ellipse(sz.cx, sz.cy, rr * 0.84, rr * 0.44, 0.18, 0, Math.PI * 2);
      workCtx.stroke();
      workCtx.restore();
    }
  }

  // Transition impact blooms at 2.0s (warp entry), 4.5s (DNK hero core reveal), 6.5s (shockwave)
  for (const [beatSec, beatR, colInner] of [[2.0, 210, 'rgba(0,240,255,'], [4.5, 270, 'rgba(255,245,210,'], [6.5, 245, 'rgba(245,196,81,']]) {
    const dt = Math.abs(sec - beatSec);
    if (dt < 0.34) {
      const ba = (1 - dt / 0.34) * 0.72 * masterEnv;
      const g = workCtx.createRadialGradient(sz.cx, sz.cy, 0, sz.cx, sz.cy, beatR);
      g.addColorStop(0, colInner + ba.toFixed(3) + ')');
      g.addColorStop(0.45, 'rgba(138, 43, 226, ' + (ba * 0.38).toFixed(3) + ')');
      g.addColorStop(1, 'rgba(0,0,0,0)');
      workCtx.save();
      workCtx.globalCompositeOperation = 'lighter';
      workCtx.fillStyle = g;
      workCtx.beginPath();
      workCtx.arc(sz.cx, sz.cy, beatR, 0, Math.PI * 2);
      workCtx.fill();
      workCtx.restore();
    }
  }

  // Subtle ribbon support glow behind mask_text zone (y=740..792, maxWidth=580px, frames 108..156)
  const textZoneAlpha = smoothstep(4.35, 4.65, sec) * (1 - smoothstep(6.35, 6.65, sec)) * masterEnv;
  if (textZoneAlpha > 0.01) {
    const ty = 766;
    const tw = 560;
    const grad = workCtx.createLinearGradient(sz.cx - tw / 2, ty, sz.cx + tw / 2, ty);
    grad.addColorStop(0, 'rgba(0,240,255,0)');
    grad.addColorStop(0.2, 'rgba(13, 24, 58, ' + (0.72 * textZoneAlpha).toFixed(3) + ')');
    grad.addColorStop(0.5, 'rgba(42, 22, 74, ' + (0.82 * textZoneAlpha).toFixed(3) + ')');
    grad.addColorStop(0.8, 'rgba(13, 24, 58, ' + (0.72 * textZoneAlpha).toFixed(3) + ')');
    grad.addColorStop(1, 'rgba(0,240,255,0)');
    workCtx.save();
    workCtx.fillStyle = grad;
    workCtx.beginPath();
    workCtx.roundRect(sz.cx - tw / 2, 742, tw, 48, 24);
    workCtx.fill();
    workCtx.restore();
  }

  // Animated orbiting cosmic diamond sparkles strictly inside Safe Zone
  for (let s = 0; s < STARS.length; s++) {
    const st = STARS[s];
    const px = clamp(st.x + st.vx * sec * 0.45 + Math.sin(sec * 2.2 + st.phase) * 0.015, 0.06, 0.85) * W;
    const py = lerp(st.y, 0.14, clamp(sec > 7.1 ? (sec - 7.1) / 0.9 : 0)) * H + ((st.vy * sec * 40) % 60);
    const syClamped = clamp(py, sz.t + 8, sz.b - 8);
    const pulse = (0.35 + 0.65 * Math.max(0, Math.sin(sec * 5.0 + st.phase))) * masterEnv;
    drawStarSpark(workCtx, px, syClamped, st.size * (sec > 6.5 ? 1.3 : 1.0), sec * 2.5 + st.phase, st.col, pulse);
  }

  // Closing sparkling diamond dissolve at center (7.38-7.95s)
  if (sec >= 7.30 && sec < 7.98) {
    const dp = clamp((sec - 7.30) / 0.65);
    const dAlpha = Math.sin(dp * Math.PI) * 0.95;
    drawStarSpark(workCtx, sz.cx, sz.cy - dp * 28, lerp(34, 8, dp), sec * 4, '#F5C451', dAlpha);
    drawStarSpark(workCtx, sz.cx, sz.cy - dp * 28, lerp(20, 4, dp), -sec * 5, '#FFFFFF', dAlpha);
  }

  workCtx.restore();
  return masterEnv;
}

function packSideBySide(workCtx, outCtx) {
  const src = workCtx.getImageData(0, 0, W, H);
  const dst = outCtx.createImageData(W * 2, H);
  const sd = src.data;
  const dd = dst.data;
  let activeAlpha = 0;

  for (let y = 0; y < H; y++) {
    for (let x = 0; x < W; x++) {
      const si = (y * W + x) * 4;
      const a = sd[si + 3];
      if (a > 0) activeAlpha++;
      const li = (y * W * 2 + x) * 4;
      const ri = (y * W * 2 + (W + x)) * 4;
      // Left half: RGB (black when a=0 so H.264 compresses cleanly to near 0 bits!)
      if (a === 0) {
        dd[li] = 0; dd[li + 1] = 0; dd[li + 2] = 0; dd[li + 3] = 255;
      } else {
        dd[li] = sd[si]; dd[li + 1] = sd[si + 1]; dd[li + 2] = sd[si + 2]; dd[li + 3] = 255;
      }
      // Right half: Alpha Luma mask (0 = transparent, 255 = opaque)
      dd[ri] = a; dd[ri + 1] = a; dd[ri + 2] = a; dd[ri + 3] = 255;
    }
  }
  outCtx.putImageData(dst, 0, 0);
  return { dst, activeAlpha };
}

async function run() {
  try {
    const rawImgs = await Promise.all(SCENE_URLS.map(loadImg));
    const scenes = rawImgs.map(extractCleanRgbaCanvas);

    // 1. Export Badge (256x256 RGBA) and Icon (256x256 RGBA) from Scene 3 Hero Emblem
    const badgeCanvas = document.getElementById('badge');
    const hero256 = buildHeroEmblemCanvas(scenes[2], 256);
    badgeCanvas.getContext('2d').drawImage(hero256, 0, 0, 256, 256);
    const badgeDataUrl = badgeCanvas.toDataURL('image/png');
    await fetch('/save-badge', { method: 'POST', body: badgeDataUrl });

    const outCanvas = document.getElementById('out');
    const outCtx = outCanvas.getContext('2d', { willReadFrequently: true });
    const workCanvas = document.getElementById('work');
    const workCtx = workCanvas.getContext('2d', { willReadFrequently: true });
    const qaCanvas = document.getElementById('qa');
    const qaCtx = qaCanvas.getContext('2d');
    const qaFrames = new Set([0, 24, 78, 132, 162, TOTAL_FRAMES - 1]);
    const qaSlots = [0, 24, 78, 132, 162, TOTAL_FRAMES - 1];

    if (PREVIEW_ENABLED) {
      qaCtx.fillStyle = '#0B0E1E';
      qaCtx.fillRect(0, 0, qaCanvas.width, qaCanvas.height);
    }

    await fetch('/start', { method: 'POST' });

    const rgb24 = new Uint8Array(W * 2 * H * 3);
    for (let f = 0; f < TOTAL_FRAMES; f++) {
      renderFrame(workCtx, scenes, f);
      const { dst, activeAlpha } = packSideBySide(workCtx, outCtx);
      if ((f === 0 || f === TOTAL_FRAMES - 1) && activeAlpha !== 0) {
        throw new Error('Non-zero alpha at boundary frame ' + f + ': ' + activeAlpha);
      }
      // Convert RGBA -> RGB24 compact buffer for rawvideo FFmpeg pipe
      const dd = dst.data;
      let p = 0;
      for (let i = 0; i < dd.length; i += 4) {
        rgb24[p++] = dd[i];
        rgb24[p++] = dd[i + 1];
        rgb24[p++] = dd[i + 2];
      }
      await fetch('/frame', { method: 'POST', body: rgb24 });

      if (PREVIEW_ENABLED && qaFrames.has(f)) {
        const slot = qaSlots.indexOf(f);
        const col = slot % 3, row = Math.floor(slot / 3);
        const cw = 520, ch = 390;
        const ox = 18 + col * (cw + 12), oy = 24 + row * (ch + 20);
        // Dark room checker behind RGB preview + grayscale Alpha side by side
        qaCtx.fillStyle = '#141933';
        qaCtx.fillRect(ox, oy + 24, cw / 2, ch - 28);
        qaCtx.drawImage(workCanvas, ox, oy + 24, cw / 2, ch - 28);
        qaCtx.drawImage(outCanvas, W, 0, W, H, ox + cw / 2, oy + 24, cw / 2, ch - 28);
        // Draw Safe Zone box on RGB preview
        const rx = ox, ry = oy + 24, rw = cw / 2, rh = ch - 28;
        qaCtx.strokeStyle = 'rgba(0,240,255,0.85)';
        qaCtx.lineWidth = 1.5;
        qaCtx.strokeRect(rx + rw * 0.04, ry + rh * 0.12, rw * 0.84, rh * 0.54);
        qaCtx.strokeStyle = 'rgba(255,80,80,0.9)';
        qaCtx.beginPath();
        qaCtx.moveTo(rx, ry + rh * 0.66);
        qaCtx.lineTo(rx + rw, ry + rh * 0.66);
        qaCtx.stroke();
        // Overlay mask_image (frame 78) and mask_text (frame 132) guides
        if (f === 78) {
          qaCtx.strokeStyle = '#F5C451';
          qaCtx.lineWidth = 2;
          qaCtx.beginPath();
          qaCtx.arc(rx + rw * 0.46, ry + rh * 0.39, (144 / 750) * rw * 0.5, 0, Math.PI * 2);
          qaCtx.stroke();
        } else if (f === 132) {
          qaCtx.strokeStyle = '#F5C451';
          qaCtx.strokeRect(rx + rw * 0.46 - (580 / 750) * rw * 0.5, ry + rh * (740 / 1334), (580 / 750) * rw, (52 / 1334) * rh);
        }
        qaCtx.fillStyle = '#F5C451';
        qaCtx.font = 'bold 14px Segoe UI';
        qaCtx.fillText('Frame ' + f + ' (' + (f / FPS).toFixed(2) + 's) · alphaPx=' + activeAlpha, ox + 4, oy + 16);
      }
    }

    await fetch('/finish', { method: 'POST' });

    if (PREVIEW_ENABLED) {
      await new Promise((resolve, reject) => {
        qaCanvas.toBlob(async (blob) => {
          try {
            await fetch('/preview', { method: 'POST', body: await blob.arrayBuffer() });
            resolve();
          } catch (e) { reject(e); }
        }, 'image/png');
      });
    }

    await fetch('/all-done', { method: 'POST' });
  } catch (err) {
    await fetch('/error', { method: 'POST', body: String(err && err.stack ? err.stack : err) });
  }
}

run();
</script>
</body>
</html>`;
}

async function generateSfx8s(outAudioPath, copyPath) {
  // Synthesize studio-grade 8.00s DNK Universe soundtrack (48kHz stereo, AAC 128kbps, -14 LUFS)
  // Timeline:
  //   0.0-2.0s: Warm deep space sub-pad + subtle tuning harmonic + 2 warm heartbeats
  //   2.0-4.5s: Ascending sparkling shimmer arpeggio + stereo whoosh sweep -> micro-breath 4.40-4.50s
  //   4.5-6.5s: Sub-bass boom + bright cosmic chord + 3-note DNK mnemonic chime
  //   6.5-8.0s: Golden shockwave shimmer + soft sparkles -> clean fade to pure silence at 7.95s
  const sr = 48000;
  const totalSamples = sr * DURATION_SEC;
  const left = new Float32Array(totalSamples);
  const right = new Float32Array(totalSamples);

  const twoPi = Math.PI * 2;
  const softClip = (x) => Math.tanh(x * 0.9);
  const envWin = (t, t0, fadeIn, hold, fadeOut) => {
    if (t < t0) return 0;
    const d = t - t0;
    if (d < fadeIn) return Math.sin((d / fadeIn) * Math.PI * 0.5);
    if (d < fadeIn + hold) return 1.0;
    const fo = d - (fadeIn + hold);
    if (fo < fadeOut) return Math.cos((fo / fadeOut) * Math.PI * 0.5);
    return 0;
  };

  // Arpeggio + DNK 3-note crystal chime timings (in seconds)
  const chimeNotes = [
    [4.50, 587.33, 0.95, 0.24], // D5 boom blossom
    [4.74, 880.00, 0.95, 0.26], // A5
    [5.02, 1174.66, 1.25, 0.30], // D6 (signature 3-note DNK chime)
    [5.38, 1479.98, 1.10, 0.16], // F#6 shimmer
    [6.52, 1760.00, 1.15, 0.22], // A6 golden shockwave crest
  ];

  // Deterministic pseudo-noise generator for whoosh sweep & sparkle tails
  let seed = 0x51a72026;
  const rand = () => {
    seed = (seed * 1664525 + 1013904223) >>> 0;
    return (seed / 4294967296) * 2 - 1;
  };
  let lpWhooshL = 0, lpWhooshR = 0;

  for (let i = 0; i < totalSamples; i++) {
    const t = i / sr;
    let l = 0, r = 0;

    // 1) Cosmic pad (D2 73.42 Hz + A2 110 Hz + A4 440 Hz soft air — mid-dipped for DJ voice clarity)
    const padEnv = envWin(t, 0.0, 0.65, 5.95, 1.35);
    const padBase = Math.sin(twoPi * 73.42 * t) * 0.22 + Math.sin(twoPi * 110.0 * t + 0.3) * 0.12;
    const padAirL = Math.sin(twoPi * 293.66 * t) * 0.05 + Math.sin(twoPi * 441.5 * t) * 0.035;
    const padAirR = Math.sin(twoPi * 294.4 * t) * 0.05 + Math.sin(twoPi * 438.5 * t) * 0.035;
    l += (padBase + padAirL) * padEnv;
    r += (padBase + padAirR) * padEnv;

    // Warm double heartbeat + subtle radio harmonic sweep in Scene 1 (0.4-1.95s)
    for (const hb of [0.85, 1.45]) {
      if (t >= hb && t < hb + 0.32) {
        const dt = t - hb;
        const f = lerp(88, 42, Math.min(1, dt / 0.25));
        const e = Math.exp(-dt * 12.5) * Math.sin(Math.min(1, dt / 0.015) * Math.PI * 0.5);
        const v = Math.sin(twoPi * f * dt) * e * 0.26;
        l += v; r += v;
      }
    }

    // 2) Rising Genki-Dama whoosh + shimmering upward sparkles (2.0-4.40s) + micro-silence (4.40-4.50s)
    const whooshCut = (t >= 4.40 && t < 4.50) ? smoothstep(4.44, 4.40, t) : 1.0;
    if (t >= 1.95 && t <= 4.52) {
      const wp = clamp((t - 1.95) / 2.45);
      const wn = rand();
      const cutoff = 0.03 + 0.34 * Math.pow(wp, 1.7);
      lpWhooshL += cutoff * (wn - lpWhooshL);
      lpWhooshR += cutoff * ((wn * 0.85 + Math.sin(twoPi * 900 * t) * 0.12) - lpWhooshR);
      const pan = Math.sin(wp * Math.PI * 2.5);
      const wEnv = Math.sin(wp * Math.PI * 0.85) * 0.34 * whooshCut;
      l += lpWhooshL * wEnv * (1 - pan * 0.35);
      r += lpWhooshR * wEnv * (1 + pan * 0.35);

      // Rising shimmer orbs
      if (t >= 2.0 && t < 4.42) {
        const orbIdx = Math.floor((t - 2.0) / 0.18);
        const dt = (t - 2.0) - orbIdx * 0.18;
        const freq = 523.25 * Math.pow(1.07, orbIdx);
        const oe = Math.exp(-dt * 14) * 0.12 * whooshCut;
        const panO = ((orbIdx % 2 === 0) ? -0.45 : 0.45);
        const s = Math.sin(twoPi * freq * dt) * oe;
        l += s * (1 - panO * 0.4);
        r += s * (1 + panO * 0.4);
      }
    }

    // 3) Sub-Bass Boom at 4.50s + Golden Shockwave punch at 6.50s
    for (const [bt, amp, dec] of [[4.50, 0.56, 4.2], [6.50, 0.34, 5.8]]) {
      if (t >= bt && t < bt + 0.9) {
        const dt = t - bt;
        const freq = lerp(115, 38, Math.min(1, dt / 0.22));
        const e = Math.exp(-dt * dec) * Math.min(1, dt / 0.008);
        const b = Math.sin(twoPi * freq * dt) * e * amp;
        l += b; r += b;
      }
    }

    // 4) DNK 3-Note Crystalline Mnemonic Chime + Hero chord bloom
    for (let idx = 0; idx < chimeNotes.length; idx++) {
      const [nt, freq, dur, amp] = chimeNotes[idx];
      if (t >= nt && t < nt + dur) {
        const dt = t - nt;
        const env = Math.min(1, dt / 0.009) * Math.exp(-dt * (3.1 / dur));
        const body = Math.sin(twoPi * freq * dt) * 0.65 + Math.sin(twoPi * freq * 2.0 * dt) * 0.22 + Math.sin(twoPi * freq * 3.0 * dt) * 0.08;
        const pan = (idx % 2 === 0) ? -0.22 : 0.22;
        l += body * env * amp * (1 - pan);
        r += body * env * amp * (1 + pan);
      }
    }

    // 5) Final air sparkles & clean fade-out to silence before 7.98s
    if (t >= 6.50 && t < 7.98) {
      const sp = clamp((t - 6.50) / 1.48);
      const decay = (1 - sp) * (1 - sp);
      const spk = (Math.sin(twoPi * 2637 * t) * 0.03 + Math.sin(twoPi * 3136 * t) * 0.025) * decay * Math.abs(Math.sin(t * 22));
      l += spk * (0.8 + 0.2 * Math.sin(t * 17));
      r += spk * (0.8 + 0.2 * Math.cos(t * 19));
    }

    const tailFade = t > 7.55 ? clamp((7.96 - t) / 0.41) : 1.0;
    left[i] = softClip(l) * tailFade;
    right[i] = softClip(r) * tailFade;
  }

  // Write temporary 16-bit PCM WAV then encode + loudnorm to -14 LUFS 48kHz stereo AAC 128k .m4a
  const tmpWav = path.join(os.tmpdir(), 'dnk_universe_sfx_raw.wav');
  const dataBytes = totalSamples * 2 * 2;
  const wav = Buffer.alloc(44 + dataBytes);
  wav.write('RIFF', 0);
  wav.writeUInt32LE(36 + dataBytes, 4);
  wav.write('WAVEfmt ', 8);
  wav.writeUInt32LE(16, 16);
  wav.writeUInt16LE(1, 20);
  wav.writeUInt16LE(2, 22);
  wav.writeUInt32LE(sr, 24);
  wav.writeUInt32LE(sr * 4, 28);
  wav.writeUInt16LE(4, 32);
  wav.writeUInt16LE(16, 34);
  wav.write('data', 36);
  wav.writeUInt32LE(dataBytes, 40);
  let off = 44;
  for (let i = 0; i < totalSamples; i++) {
    wav.writeInt16LE(Math.max(-32767, Math.min(32767, Math.round(left[i] * 32767))), off);
    wav.writeInt16LE(Math.max(-32767, Math.min(32767, Math.round(right[i] * 32767))), off + 2);
    off += 4;
  }
  writeFileSync(tmpWav, wav);

  await runFfmpeg([
    '-y', '-i', tmpWav,
    '-af', 'equalizer=f=1200:t=q:w=1.1:g=-2.5,loudnorm=I=-14:TP=-1.5:LRA=9,afade=t=out:st=7.55:d=0.42',
    '-ar', '48000', '-ac', '2',
    '-c:a', 'aac', '-b:a', '128k', '-movflags', '+faststart',
    outAudioPath,
  ]);
  copyFileSync(outAudioPath, copyPath);
}

async function main() {
  mkdirSync(SERVER_VIDEO_DIR, { recursive: true });
  mkdirSync(MOBILE_VIDEO_DIR, { recursive: true });
  mkdirSync(MOBILE_AUDIO_DIR, { recursive: true });

  const sceneFiles = [
    'dnk_universe_scene1_earth.png',
    'dnk_universe_scene2_swarm.png',
    'dnk_universe_scene3_logo.png',
    'dnk_universe_scene4_finale.png',
  ];
  const sceneUrls = sceneFiles.map((f) => {
    const p = path.join(CONCEPT_DIR, f);
    if (!existsSync(p)) throw new Error('Missing concept frame: ' + p);
    return 'data:image/png;base64,' + readFileSync(p).toString('base64');
  });

  const outHigh = path.join(MOBILE_VIDEO_DIR, 'dnk_universe_1080.mp4');
  const outMid  = path.join(MOBILE_VIDEO_DIR, 'dnk_universe_720.mp4');
  const outBadge = path.join(MOBILE_VIDEO_DIR, 'dnk_universe_badge.png');
  const outIcon  = path.join(MOBILE_VIDEO_DIR, 'dnk_universe_icon.webp');
  const outM4a   = path.join(MOBILE_AUDIO_DIR, 'dnk_universe.m4a');

  // Step 1: Generate 8.0s SFX
  await generateSfx8s(outM4a, path.join(SERVER_VIDEO_DIR, 'dnk_universe.m4a'));
  console.log(`  [SFX] dnk_universe.m4a -> ${(statSync(outM4a).size / 1024).toFixed(1)} KB (48kHz stereo AAC -14 LUFS)`);

  // Step 2: Render YYEVA 24fps MP4 + badge PNG + WebP icon via Headless Chrome + FFmpeg
  const chromePath = findChrome();
  let activeFfmpeg = null;
  let activeFfmpegDone = null;
  let resolveAll, rejectAll;
  const allDone = new Promise((res, rej) => { resolveAll = res; rejectAll = rej; });

  const server = http.createServer((req, res) => {
    const u = new URL(req.url, 'http://127.0.0.1');
    if (req.method === 'GET' && u.pathname === '/') {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      res.end(buildHtml(sceneUrls, Boolean(PREVIEW_OUT)));
      return;
    }

    if (req.method === 'POST' && u.pathname === '/save-badge') {
      const chunks = [];
      req.on('data', (c) => chunks.push(c));
      req.on('end', async () => {
        try {
          const b64 = Buffer.concat(chunks).toString('utf8').replace(/^data:image\/png;base64,/, '');
          const tmpPng = path.join(os.tmpdir(), 'dnk_universe_badge_raw.png');
          writeFileSync(tmpPng, Buffer.from(b64, 'base64'));
          // Palette-optimized RGBA PNG (< 60 KB) for Mượt mode + crisp 256x256 WebP (< 35 KB) for Tĩnh mode
          await runFfmpeg([
            '-y', '-i', tmpPng,
            '-vf', 'scale=192:192:flags=lanczos,split[s0][s1];[s0]palettegen=reserve_transparent=1:max_colors=256[p];[s1][p]paletteuse=dither=floyd_steinberg',
            outBadge,
          ]);
          await runFfmpeg([
            '-y', '-i', tmpPng,
            '-vf', 'scale=256:256:flags=lanczos,format=rgba',
            '-c:v', 'libwebp', '-lossless', '0', '-q:v', '84',
            outIcon,
          ]);
          copyFileSync(outIcon, path.join(SERVER_VIDEO_DIR, 'dnk_universe_icon.webp'));
          console.log(`  [IMG] dnk_universe_badge.png -> ${(statSync(outBadge).size / 1024).toFixed(1)} KB`);
          console.log(`  [IMG] dnk_universe_icon.webp -> ${(statSync(outIcon).size / 1024).toFixed(1)} KB`);
          res.writeHead(200); res.end('ok');
        } catch (err) {
          res.writeHead(500); res.end(String(err));
          rejectAll(err);
        }
      });
      return;
    }

    if (req.method === 'POST' && u.pathname === '/start') {
      activeFfmpeg = spawn(
        'ffmpeg',
        [
          '-y', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', `${HIGH_W * 2}x${HIGH_H}`, '-r', String(FPS), '-i', 'pipe:0',
          '-vf', 'setsar=1',
          '-c:v', 'libx264', '-profile:v', 'high', '-level:v', '4.1', '-preset', 'slow', '-crf', '24',
          '-maxrate', '2600k', '-bufsize', '5200k',
          '-pix_fmt', 'yuv420p', '-g', '48', '-movflags', '+faststart', '-an',
          outHigh,
        ],
        { stdio: ['pipe', 'ignore', 'pipe'] },
      );
      let ffErr = '';
      activeFfmpeg.stderr.on('data', (d) => { ffErr += d.toString(); });
      activeFfmpegDone = new Promise((resolve, reject) => {
        activeFfmpeg.on('error', reject);
        activeFfmpeg.on('close', (c) => (c === 0 ? resolve() : reject(new Error(ffErr.slice(-1200)))));
      });
      res.writeHead(200); res.end('ok');
      return;
    }

    if (req.method === 'POST' && u.pathname === '/frame') {
      const chunks = [];
      req.on('data', (c) => chunks.push(c));
      req.on('end', () => {
        const buf = Buffer.concat(chunks);
        if (!activeFfmpeg.stdin.write(buf)) {
          activeFfmpeg.stdin.once('drain', () => { res.writeHead(200); res.end('ok'); });
        } else {
          res.writeHead(200); res.end('ok');
        }
      });
      return;
    }

    if (req.method === 'POST' && u.pathname === '/finish') {
      activeFfmpeg.stdin.end();
      activeFfmpegDone
        .then(async () => {
          await runFfmpeg([
            '-y', '-i', outHigh,
            '-filter_complex',
            `[0:v]crop=${HIGH_W}:${HIGH_H}:0:0,scale=${MID_W}:${MID_H}:flags=lanczos,setsar=1[rgb];` +
              `[0:v]crop=${HIGH_W}:${HIGH_H}:${HIGH_W}:0,scale=${MID_W}:${MID_H}:flags=lanczos,setsar=1[alp];` +
              `[rgb][alp]hstack=inputs=2:shortest=1[out]`,
            '-map', '[out]', '-c:v', 'libx264', '-profile:v', 'high', '-level:v', '4.0', '-preset', 'slow', '-crf', '26',
            '-maxrate', '1250k', '-bufsize', '2500k',
            '-pix_fmt', 'yuv420p', '-g', '48', '-movflags', '+faststart', '-an',
            outMid,
          ]);
          copyFileSync(outHigh, path.join(SERVER_VIDEO_DIR, 'dnk_universe_1080.mp4'));
          copyFileSync(outMid, path.join(SERVER_VIDEO_DIR, 'dnk_universe_720.mp4'));
          const hb = statSync(outHigh).size;
          const mb = statSync(outMid).size;
          console.log(`  [VID] dnk_universe_1080.mp4 -> ${(hb / 1024).toFixed(1)} KB (${(hb / 1048576).toFixed(2)} MB) [${HIGH_W * 2}x${HIGH_H} @ 24fps]`);
          console.log(`  [VID] dnk_universe_720.mp4  -> ${(mb / 1024).toFixed(1)} KB (${(mb / 1048576).toFixed(2)} MB) [${MID_W * 2}x${MID_H} @ 24fps]`);
          res.writeHead(200); res.end('ok');
        })
        .catch((e) => { res.writeHead(500); res.end(String(e)); rejectAll(e); });
      return;
    }

    if (req.method === 'POST' && u.pathname === '/preview') {
      const chunks = [];
      req.on('data', (c) => chunks.push(c));
      req.on('end', () => {
        mkdirSync(path.dirname(PREVIEW_OUT), { recursive: true });
        writeFileSync(PREVIEW_OUT, Buffer.concat(chunks));
        console.log(`  [QA]  Preview contact sheet saved -> ${PREVIEW_OUT}`);
        res.writeHead(200); res.end('ok');
      });
      return;
    }

    if (req.method === 'POST' && u.pathname === '/all-done') { res.writeHead(200); res.end('ok'); resolveAll(); return; }
    if (req.method === 'POST' && u.pathname === '/error') {
      const chunks = [];
      req.on('data', (c) => chunks.push(c));
      req.on('end', () => { res.writeHead(200); res.end('ok'); rejectAll(new Error(Buffer.concat(chunks).toString('utf8'))); });
      return;
    }
    res.writeHead(404); res.end();
  });

  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const { port } = server.address();
  console.log('Building DNK Universe (dnk_universe) YYEVA 24fps assets...');
  const chrome = spawn(
    chromePath,
    ['--headless=new', '--disable-gpu', '--no-sandbox', '--disable-background-timer-throttling', '--disable-renderer-backgrounding', `http://127.0.0.1:${port}/`],
    { stdio: ['ignore', 'ignore', 'pipe'] },
  );

  try {
    await allDone;
    // Strict budget verification
    const budgets = [
      ['dnk_universe_1080.mp4', outHigh, 3_000_000],
      ['dnk_universe_720.mp4', outMid, 1_500_000],
      ['dnk_universe_badge.png', outBadge, 60_000],
      ['dnk_universe_icon.webp', outIcon, 35_000],
      ['dnk_universe.m4a', outM4a, 220_000],
    ];
    for (const [name, p, limit] of budgets) {
      const sz = statSync(p).size;
      if (sz > limit) throw new Error(`${name} exceeds budget: ${sz} > ${limit}`);
    }
    console.log('ALL DNK UNIVERSE ASSETS BUILT & VERIFIED WITHIN BUDGET!');
  } finally {
    chrome.kill();
    server.close();
  }
}

main().catch((err) => {
  console.error('BUILD FAILED:', err);
  process.exit(1);
});
