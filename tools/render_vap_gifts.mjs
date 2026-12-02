#!/usr/bin/env node
/**
 * DNK Radio v6.1 — True Split-Alpha VAP Vector Video Generator (TikTok / Bigo style)
 *
 * Renders 6 bespoke transparent-background vector animations at 30 FPS via
 * Headless Chrome Canvas2D (GPU anti-aliased Bézier art, gradients, blooms,
 * particles, ZERO opaque background rectangle) and encodes true Tencent VAP
 * side-by-side Split-Alpha H.264 MP4s (`[RGB | ALPHA]`):
 *
 *   - `canhdong_gio`   (Cánh Đồng Hoa Gió, 6.0s)
 *   - `mua_saobang`    (Cơn Mưa Ký Ức, 6.0s)
 *   - `capdoi_tinhyeu` (Đôi Uyên Ương Dưới Trăng, 7.0s)
 *   - `phaohoa_ruc_ro` (Đại Tiệc Pháo Hoa, 7.0s)
 *   - `totinh_langman` (Lời Tỏ Tình Ngọt Ngào, 7.5s)
 *   - `vutru_nganha`   (Dải Ngân Hà Vũ Trụ, 8.0s)
 *
 * Output tiers per gift (copied to BOTH `apps/mobile/assets/gift-video/` & `gift-assets/`):
 *   - `<code>_1080.mp4`: 1440×1280 @ 30fps (720×1280 RGB left + 720×1280 Alpha right)
 *   - `<code>_720.mp4` : 1080×960  @ 30fps (540×960  RGB left + 540×960  Alpha right)
 *
 * Also writes a visual QA contact sheet (`--preview=<path.png>`) showing all 6
 * gifts composited transparently over a mock DNK Live Room alongside their alpha masks.
 *
 * Usage:
 *   node tools/render_vap_gifts.mjs
 *   node tools/render_vap_gifts.mjs --preview="C:/path/to/vap_contact_sheet.png"
 */
import { spawn } from 'node:child_process';
import { copyFileSync, existsSync, mkdirSync, statSync, writeFileSync } from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const MOBILE_VIDEO_DIR = path.join(ROOT, 'apps', 'mobile', 'assets', 'gift-video');
const SERVER_VIDEO_DIR = path.join(ROOT, 'gift-assets');
const FPS = 30;
const W = 720;
const H = 1280;
const MID_W = 540;
const MID_H = 960;

const GIFTS = [
  { code: 'canhdong_gio', name: 'Cánh Đồng Hoa Gió', durationSec: 6.0 },
  { code: 'mua_saobang', name: 'Cơn Mưa Ký Ức', durationSec: 6.0 },
  { code: 'capdoi_tinhyeu', name: 'Đôi Uyên Ương Dưới Trăng', durationSec: 7.0 },
  { code: 'phaohoa_ruc_ro', name: 'Đại Tiệc Pháo Hoa', durationSec: 7.0 },
  { code: 'totinh_langman', name: 'Lời Tỏ Tình Ngọt Ngào', durationSec: 7.5 },
  { code: 'vutru_nganha', name: 'Dải Ngân Hà Vũ Trụ', durationSec: 8.0 },
];

function findChrome() {
  const candidates = [
    process.env.CHROME_PATH,
    'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
    'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',
    'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
    'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe',
  ].filter(Boolean);
  for (const c of candidates) {
    if (existsSync(c)) return c;
  }
  throw new Error('No Chrome/Edge executable found for vector canvas rendering.');
}

function runFfmpeg(args) {
  return new Promise((resolve, reject) => {
    const child = spawn('ffmpeg', args, { stdio: ['ignore', 'pipe', 'pipe'] });
    let err = '';
    child.stderr.on('data', (d) => (err += d));
    child.on('error', reject);
    child.on('close', (code) => {
      if (code === 0) resolve();
      else reject(new Error(`ffmpeg exited ${code}:\n${err.slice(-1400)}`));
    });
  });
}

function buildRendererHtml(previewEnabled) {
  return `<!doctype html>
<html>
<head><meta charset="utf-8"><title>DNK VAP Vector Gift Renderer</title></head>
<body style="margin:0;background:#000;">
<canvas id="src" width="${W}" height="${H}"></canvas>
<canvas id="vap" width="${W * 2}" height="${H}"></canvas>
<canvas id="sheet" width="${3 * 360}" height="${2 * 640}"></canvas>
<script>
const W = ${W}, H = ${H}, FPS = ${FPS};
const GIFTS = ${JSON.stringify(GIFTS)};
const PREVIEW_ENABLED = ${previewEnabled ? 'true' : 'false'};

function rng(seed) {
  let s = seed | 0;
  return () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 4294967296;
  };
}
const clamp = (v, a=0, b=1) => Math.max(a, Math.min(b, v));
const lerp = (a, b, t) => a + (b - a) * t;
const easeOutCubic = t => 1 - Math.pow(1 - clamp(t), 3);
const easeOutBack = t => {
  const c1 = 1.70158, c3 = c1 + 1;
  const x = clamp(t) - 1;
  return 1 + c3 * x * x * x + c1 * x * x;
};
const envelope = t => {
  if (t < 0.08) return easeOutCubic(t / 0.08);
  if (t > 0.88) return easeOutCubic((1 - t) / 0.12);
  return 1;
};

function drawHeartPath(ctx, cx, cy, s) {
  ctx.beginPath();
  ctx.moveTo(cx, cy + s * 0.85);
  ctx.bezierCurveTo(cx - s * 1.35, cy + s * 0.12, cx - s * 1.15, cy - s * 0.92, cx, cy - s * 0.28);
  ctx.bezierCurveTo(cx + s * 1.15, cy - s * 0.92, cx + s * 1.35, cy + s * 0.12, cx, cy + s * 0.85);
  ctx.closePath();
}

function drawStar4(ctx, cx, cy, r, rot=0) {
  ctx.save();
  ctx.translate(cx, cy);
  ctx.rotate(rot);
  ctx.beginPath();
  for (let i = 0; i < 8; i++) {
    const a = (i * Math.PI) / 4;
    const rad = i % 2 === 0 ? r : r * 0.24;
    const x = Math.cos(a) * rad, y = Math.sin(a) * rad;
    if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
  }
  ctx.closePath();
  ctx.fill();
  ctx.restore();
}

function drawGlowDot(ctx, x, y, r, colorInner, colorOuter, alpha=1) {
  if (alpha <= 0.005 || r <= 0.3) return;
  const g = ctx.createRadialGradient(x, y, 0, x, y, r);
  g.addColorStop(0, colorInner);
  g.addColorStop(0.35, colorOuter);
  g.addColorStop(1, 'rgba(0,0,0,0)');
  ctx.save();
  ctx.globalAlpha = clamp(alpha);
  ctx.fillStyle = g;
  ctx.beginPath();
  ctx.arc(x, y, r, 0, Math.PI * 2);
  ctx.fill();
  ctx.restore();
}

// =========================================================================
// 1. CÁNH ĐỒNG HOA GIÓ — Transparent meadow, wheat, dandelions, wind ribbons
// =========================================================================
const meadowSeeds = Array.from({length: 64}, (_, i) => {
  const r = rng(1000 + i * 37);
  return { x: r(), y: 0.45 + r() * 0.55, vx: 0.14 + r() * 0.24, vy: -0.18 - r() * 0.26, s: 7 + r() * 14, ph: r() * 6.28, isGold: r() > 0.45 };
});
const wheatStalks = Array.from({length: 46}, (_, i) => {
  const r = rng(2000 + i * 19);
  return { x: i / 45 + (r() - 0.5) * 0.025, h: 115 + r() * 165, ph: r() * 6.28, layer: i % 3, flower: r() > 0.62 };
});
function renderMeadow(ctx, t) {
  const env = envelope(t);
  const rise = easeOutCubic(clamp(t / 0.22));
  const yOff = (1 - rise) * 260;

  ctx.save();
  ctx.globalAlpha = env;

  // Soft warm golden-hour aura along bottom horizon ONLY (top 65% crystal transparent!)
  const sunG = ctx.createRadialGradient(W * 0.78, H * 0.88 + yOff, 10, W * 0.78, H * 0.88 + yOff, W * 0.78);
  sunG.addColorStop(0, 'rgba(255,224,130,0.72)');
  sunG.addColorStop(0.45, 'rgba(255,168,76,0.34)');
  sunG.addColorStop(1, 'rgba(255,140,60,0)');
  ctx.fillStyle = sunG;
  ctx.fillRect(0, H * 0.35, W, H * 0.65);

  // 3 Parallax swaying emerald-gold vector hill bands at lower third
  const hillDefs = [
    { y: 0.82, amp: 28, c1: '#1E5B45', c2: '#55A863', ph: 0.2 },
    { y: 0.87, amp: 24, c1: '#2A7A4B', c2: '#98D46A', ph: 1.5 },
    { y: 0.92, amp: 18, c1: '#15422B', c2: '#E5B94C', ph: 2.8 },
  ];
  for (const h of hillDefs) {
    const g = ctx.createLinearGradient(0, H * h.y - 60 + yOff, 0, H + yOff);
    g.addColorStop(0, h.c2);
    g.addColorStop(1, h.c1);
    ctx.fillStyle = g;
    ctx.beginPath();
    ctx.moveTo(0, H + 40);
    for (let x = 0; x <= W; x += 24) {
      const nx = x / W;
      const wy = H * h.y + yOff + Math.sin(nx * 4.2 + h.ph + t * 2.8) * h.amp + Math.cos(nx * 2.1 - t * 1.4) * 14;
      ctx.lineTo(x, wy);
    }
    ctx.lineTo(W, H + 40);
    ctx.closePath();
    ctx.fill();
  }

  // Flowing sunlit wheat stalks & wildflowers
  for (const s of wheatStalks) {
    const bx = s.x * W;
    const by = H * (0.88 + s.layer * 0.04) + yOff;
    const sway = Math.sin(t * 5.2 + s.ph + s.x * 4.0) * (22 + s.h * 0.12);
    const tx = bx + sway;
    const ty = by - s.h;
    ctx.strokeStyle = s.layer === 2 ? '#F6D365' : (s.layer === 1 ? '#8CD867' : '#4FA95F');
    ctx.lineWidth = s.layer === 2 ? 3.2 : 2.3;
    ctx.lineCap = 'round';
    ctx.beginPath();
    ctx.moveTo(bx, by);
    ctx.quadraticCurveTo(bx + sway * 0.35, by - s.h * 0.55, tx, ty);
    ctx.stroke();

    if (s.flower) {
      // Glowing white-gold wildflower / dandelion puff
      drawGlowDot(ctx, tx, ty, 20, 'rgba(255,252,225,0.95)', 'rgba(255,214,102,0.55)', 0.9);
      ctx.fillStyle = '#FFFCE6';
      ctx.beginPath();
      ctx.arc(tx, ty, 5.5, 0, Math.PI * 2);
      ctx.fill();
    } else {
      // Golden wheat ear
      ctx.fillStyle = '#FFE082';
      ctx.save();
      ctx.translate(tx, ty);
      ctx.rotate(sway * 0.012);
      ctx.beginPath();
      ctx.ellipse(0, 0, 5.5, 16, 0, 0, Math.PI * 2);
      ctx.fill();
      ctx.restore();
    }
  }

  // Sweeping glowing wind ribbons across the transparent center
  for (let r = 0; r < 3; r++) {
    const prog = clamp((t * 1.35 - r * 0.18) % 1.0);
    const ra = Math.sin(prog * Math.PI) * 0.85;
    ctx.save();
    ctx.strokeStyle = r === 1 ? 'rgba(255,234,158,0.85)' : 'rgba(182,255,212,0.78)';
    ctx.lineWidth = 4.5 - r * 0.8;
    ctx.shadowColor = '#FFE28A';
    ctx.shadowBlur = 18;
    ctx.globalAlpha = env * ra;
    ctx.beginPath();
    const yBase = H * (0.76 - r * 0.16);
    for (let k = 0; k <= 32; k++) {
      const u = k / 32;
      const sx = lerp(-120, W + 140, prog * 1.15 - (1 - u) * 0.45);
      const sy = yBase - u * 180 + Math.sin(u * 6.5 + t * 5 + r) * 38;
      if (k === 0) ctx.moveTo(sx, sy); else ctx.lineTo(sx, sy);
    }
    ctx.stroke();
    ctx.restore();
  }

  // Drifting vector dandelion parachutes & golden fireflies
  for (const p of meadowSeeds) {
    const px = ((p.x + p.vx * t * 1.7 + Math.sin(t * 4 + p.ph) * 0.03) % 1.18 - 0.09) * W;
    const py = ((p.y + p.vy * t * 1.55) % 1.1 + 1.1) % 1.1 * H;
    const pulse = 0.65 + 0.35 * Math.sin(t * 9 + p.ph);
    if (p.isGold) {
      drawGlowDot(ctx, px, py, p.s * 1.7, 'rgba(255,248,185,1)', 'rgba(255,204,77,0.55)', env * pulse);
    } else {
      ctx.save();
      ctx.translate(px, py);
      ctx.rotate(Math.sin(t * 3 + p.ph) * 0.45);
      ctx.strokeStyle = 'rgba(255,253,240,0.92)';
      ctx.lineWidth = 1.6;
      ctx.beginPath();
      ctx.moveTo(0, p.s * 0.9);
      ctx.lineTo(0, -p.s * 0.2);
      for (let k = -3; k <= 3; k++) {
        ctx.moveTo(0, -p.s * 0.2);
        ctx.lineTo(k * p.s * 0.24, -p.s * 0.85);
      }
      ctx.stroke();
      ctx.fillStyle = '#FFF9C4';
      ctx.beginPath();
      ctx.arc(0, p.s * 0.95, 2.4, 0, Math.PI * 2);
      ctx.fill();
      ctx.restore();
    }
  }
  ctx.restore();
}

// =========================================================================
// 2. CƠN MƯA KÝ ỨC — Moonlit cloud, crystal rain, translucent umbrella, ripples
// =========================================================================
const raindrops = Array.from({length: 92}, (_, i) => {
  const r = rng(3000 + i * 29);
  return { x: r(), y: r(), len: 28 + r() * 44, spd: 1.5 + r() * 1.4, w: 1.6 + r() * 1.8, bright: r() > 0.55 };
});
const ripples = Array.from({length: 14}, (_, i) => {
  const r = rng(3500 + i * 41);
  return { x: 0.08 + r() * 0.84, y: 0.84 + r() * 0.13, ph: r(), maxR: 34 + r() * 46 };
});
function renderRain(ctx, t) {
  const env = envelope(t);
  ctx.save();
  ctx.globalAlpha = env;

  // Soft glowing moon & silver clouds floating at top edge ONLY
  const cloudSlide = easeOutCubic(clamp(t / 0.18));
  const cyBase = lerp(-120, 128, cloudSlide);
  // Crescent moon peeking behind cloud
  ctx.save();
  drawGlowDot(ctx, W * 0.78, cyBase - 8, 125, 'rgba(215,242,255,0.85)', 'rgba(110,196,255,0.28)', 0.9);
  ctx.fillStyle = '#EAF7FF';
  ctx.beginPath();
  ctx.arc(W * 0.78, cyBase - 12, 42, 0, Math.PI * 2);
  ctx.fill();
  ctx.globalCompositeOperation = 'destination-out';
  ctx.beginPath();
  ctx.arc(W * 0.78 + 16, cyBase - 22, 36, 0, Math.PI * 2);
  ctx.fill();
  ctx.restore();

  // Layered luminous clouds
  const puffs = [
    [0.18, 0, 78], [0.34, -18, 92], [0.52, -8, 86], [0.68, 4, 72], [0.86, 12, 62]
  ];
  for (const [px, py, rad] of puffs) {
    const x = px * W + Math.sin(t * 2 + px * 8) * 14;
    const y = cyBase + py;
    const cg = ctx.createRadialGradient(x, y - rad * 0.3, 8, x, y, rad);
    cg.addColorStop(0, 'rgba(225,244,255,0.92)');
    cg.addColorStop(0.55, 'rgba(130,188,238,0.68)');
    cg.addColorStop(1, 'rgba(72,118,188,0)');
    ctx.fillStyle = cg;
    ctx.beginPath();
    ctx.arc(x, y, rad, 0, Math.PI * 2);
    ctx.fill();
  }

  // Slanted luminous vector crystal rain streaks
  for (const d of raindrops) {
    const prog = (d.y + t * d.spd * 2.1) % 1.08;
    const x = ((d.x - prog * 0.14) % 1.0 + 1.0) % 1.0 * W;
    const y = (prog * 0.94 + 0.08) * H;
    const gx = x - d.len * 0.2;
    const gy = y + d.len;
    const rg = ctx.createLinearGradient(x, y, gx, gy);
    rg.addColorStop(0, 'rgba(160,230,255,0)');
    rg.addColorStop(0.75, d.bright ? 'rgba(215,248,255,0.95)' : 'rgba(122,206,255,0.72)');
    rg.addColorStop(1, 'rgba(255,255,255,1)');
    ctx.strokeStyle = rg;
    ctx.lineWidth = d.w;
    ctx.lineCap = 'round';
    ctx.beginPath();
    ctx.moveTo(x, y);
    ctx.lineTo(gx, gy);
    ctx.stroke();
    if (d.bright) {
      drawGlowDot(ctx, gx, gy, 8, 'rgba(255,255,255,0.95)', 'rgba(120,224,255,0.45)', 0.85);
    }
  }

  // Luminous translucent pastel-cyan vector umbrella opening gracefully at lower-center
  const openU = easeOutBack(clamp((t - 0.12) / 0.25));
  const ux = W * 0.50;
  const uy = H * 0.72 + Math.sin(t * 3.4) * 10;
  ctx.save();
  ctx.translate(ux, uy);
  ctx.rotate(-0.14 + Math.sin(t * 2.5) * 0.05);
  ctx.scale(openU, openU);
  // Umbrella dome glow
  drawGlowDot(ctx, 0, -25, 195, 'rgba(135,232,255,0.52)', 'rgba(120,164,255,0.18)', 0.9);
  // Handle
  ctx.strokeStyle = '#E8F7FF';
  ctx.lineWidth = 6;
  ctx.lineCap = 'round';
  ctx.beginPath();
  ctx.moveTo(0, -112);
  ctx.lineTo(0, 108);
  ctx.arc(16, 108, 16, Math.PI, 0, true);
  ctx.stroke();
  // Translucent iridescent canopy
  const ug = ctx.createRadialGradient(0, -85, 12, 0, -10, 150);
  ug.addColorStop(0, 'rgba(232,250,255,0.95)');
  ug.addColorStop(0.55, 'rgba(116,214,255,0.82)');
  ug.addColorStop(1, 'rgba(146,120,255,0.88)');
  ctx.fillStyle = ug;
  ctx.beginPath();
  ctx.arc(0, 12, 138, Math.PI, 0, false);
  // Scalloped bottom edge
  for (let s = 3; s >= -3; s--) {
    const x1 = (s / 3) * 138;
    const x2 = ((s - 1) / 3) * 138;
    if (s > -3) ctx.quadraticCurveTo((x1 + x2) / 2, -6, x2, 12);
  }
  ctx.closePath();
  ctx.fill();
  ctx.strokeStyle = 'rgba(255,255,255,0.92)';
  ctx.lineWidth = 2.6;
  ctx.stroke();
  // Canopy ribs
  for (const rx of [-75, -26, 26, 75]) {
    ctx.beginPath();
    ctx.moveTo(0, -124);
    ctx.quadraticCurveTo(rx * 0.72, -62, rx, 10);
    ctx.stroke();
  }
  // Bouncing pearl droplets on umbrella top
  for (let b = 0; b < 7; b++) {
    const bp = (t * 2.8 + b * 0.14) % 1;
    const bx = -95 + b * 32;
    const by = -95 + (bx * bx) / 220 - Math.sin(bp * Math.PI) * 34;
    drawGlowDot(ctx, bx, by, 10, '#FFFFFF', 'rgba(140,235,255,0.6)', 1 - bp);
  }
  ctx.restore();

  // Concentric neon water ripples along bottom puddle strip
  for (const rp of ripples) {
    const p = (t * 2.2 + rp.ph) % 1;
    const a = (1 - p) * 0.85;
    ctx.strokeStyle = 'rgba(166,238,255,' + a.toFixed(3) + ')';
    ctx.lineWidth = 2.6 * (1 - p * 0.5);
    ctx.beginPath();
    ctx.ellipse(rp.x * W, rp.y * H, rp.maxR * p, rp.maxR * p * 0.28, 0, 0, Math.PI * 2);
    ctx.stroke();
  }
  ctx.restore();
}

// =========================================================================
// 3. ĐÔI UYÊN ƯƠNG DƯỚI TRĂNG — Couple on crescent moon swing + silk ribbons
// =========================================================================
const coupleHearts = Array.from({length: 34}, (_, i) => {
  const r = rng(4000 + i * 23);
  return { x: 0.18 + r() * 0.64, y: 0.40 + r() * 0.45, spd: 0.16 + r() * 0.22, s: 8 + r() * 14, ph: r() * 6.28, pink: r() > 0.35 };
});
function renderCouple(ctx, t) {
  const env = envelope(t);
  const entry = easeOutBack(clamp(t / 0.22));
  const swing = Math.sin(t * Math.PI * 2.2) * 0.085;
  const cx = W * 0.5;
  const pivotY = H * 0.04;
  const moonY = H * 0.50;

  ctx.save();
  ctx.globalAlpha = env;

  // Dreamy rose-gold aura centered on the couple (edges stay 100% transparent!)
  drawGlowDot(ctx, cx, moonY, 330 * entry, 'rgba(255,180,224,0.62)', 'rgba(182,110,255,0.22)', 0.92);

  // Orbiting luminous twin silk ribbons
  for (let s = 0; s < 2; s++) {
    ctx.save();
    ctx.strokeStyle = s === 0 ? 'rgba(255,148,205,0.88)' : 'rgba(255,220,132,0.85)';
    ctx.lineWidth = 5.5;
    ctx.shadowColor = s === 0 ? '#FF6DB8' : '#FFD56B';
    ctx.shadowBlur = 22;
    ctx.beginPath();
    for (let k = 0; k <= 64; k++) {
      const a = (k / 64) * Math.PI * 2 + t * (s === 0 ? 3.2 : -2.6) + s * 1.4;
      const rx = 250 * entry;
      const ry = 105 * entry;
      const tilt = s === 0 ? -0.35 : 0.32;
      const lx = Math.cos(a) * rx;
      const ly = Math.sin(a) * ry;
      const px = cx + lx * Math.cos(tilt) - ly * Math.sin(tilt);
      const py = moonY + lx * Math.sin(tilt) + ly * Math.cos(tilt);
      if (k === 0) ctx.moveTo(px, py); else ctx.lineTo(px, py);
    }
    ctx.stroke();
    ctx.restore();
  }

  // Swinging crescent moon + loving couple silhouettes
  ctx.save();
  ctx.translate(cx, pivotY);
  ctx.rotate(swing);
  ctx.translate(0, moonY - pivotY);
  ctx.scale(entry, entry);

  // Starlight suspension thread
  const threadG = ctx.createLinearGradient(0, -(moonY - pivotY), 0, -140);
  threadG.addColorStop(0, 'rgba(255,235,175,0)');
  threadG.addColorStop(1, 'rgba(255,235,175,0.92)');
  ctx.strokeStyle = threadG;
  ctx.lineWidth = 2.6;
  ctx.beginPath();
  ctx.moveTo(0, -(moonY - pivotY));
  ctx.lineTo(0, -148);
  ctx.stroke();

  // Golden sculpted crescent moon
  ctx.save();
  ctx.shadowColor = '#FFD978';
  ctx.shadowBlur = 32;
  const mg = ctx.createLinearGradient(-150, -160, 140, 160);
  mg.addColorStop(0, '#FFF8D6');
  mg.addColorStop(0.5, '#FFD36B');
  mg.addColorStop(1, '#FF9A62');
  ctx.fillStyle = mg;
  ctx.beginPath();
  ctx.arc(0, 0, 162, 0.35 * Math.PI, 1.72 * Math.PI, false);
  ctx.arc(46, -24, 134, 1.62 * Math.PI, 0.44 * Math.PI, true);
  ctx.closePath();
  ctx.fill();
  ctx.restore();

  // Couple seated lovingly together on the crescent curve (rich indigo-plum velvet with rose-gold rim!)
  ctx.save();
  ctx.fillStyle = '#241438';
  ctx.strokeStyle = '#FFD39E';
  ctx.lineWidth = 2.8;
  // Boy (left, leaning gently right)
  ctx.beginPath();
  ctx.arc(-36, -6, 23, 0, Math.PI * 2); // head
  ctx.fill(); ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(-64, 88);
  ctx.quadraticCurveTo(-66, 24, -36, 18);
  ctx.quadraticCurveTo(-8, 20, -2, 82);
  ctx.closePath();
  ctx.fill(); ctx.stroke();
  // Girl (right, resting head on his shoulder)
  ctx.beginPath();
  ctx.arc(10, 0, 21, 0, Math.PI * 2); // head
  ctx.fill(); ctx.stroke();
  // Flowing hair waves in the moonlight breeze
  const hairWave = Math.sin(t * 6.0) * 14;
  ctx.beginPath();
  ctx.moveTo(26, -6);
  ctx.bezierCurveTo(62, 8, 66 + hairWave, 54, 84 + hairWave * 1.4, 72);
  ctx.bezierCurveTo(56 + hairWave, 76, 40, 44, 24, 24);
  ctx.closePath();
  ctx.fillStyle = '#361B52';
  ctx.fill();
  // Girl dress seated on moon
  ctx.fillStyle = '#2B1642';
  ctx.beginPath();
  ctx.moveTo(-8, 86);
  ctx.quadraticCurveTo(-4, 26, 14, 22);
  ctx.quadraticCurveTo(42, 28, 48, 92);
  ctx.closePath();
  ctx.fill(); ctx.stroke();
  // Shared glowing heart floating right above their heads
  const beat = 1 + 0.16 * Math.sin(t * 14);
  ctx.save();
  ctx.translate(-12, -58);
  ctx.scale(beat, beat);
  drawGlowDot(ctx, 0, 0, 48, 'rgba(255,140,198,0.95)', 'rgba(255,72,148,0.35)', 0.95);
  const hg = ctx.createLinearGradient(0, -24, 0, 24);
  hg.addColorStop(0, '#FFF0F7');
  hg.addColorStop(0.5, '#FF6CB5');
  hg.addColorStop(1, '#FF2E7E');
  ctx.fillStyle = hg;
  drawHeartPath(ctx, 0, 0, 22);
  ctx.fill();
  ctx.restore();

  // Hanging gold stars from crescent tips
  for (const [sx, sy, len] of [[68, -144, 52], [92, 128, 44]]) {
    ctx.strokeStyle = 'rgba(255,232,165,0.85)';
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(sx, sy);
    ctx.lineTo(sx, sy + len);
    ctx.stroke();
    ctx.fillStyle = '#FFF3B0';
    drawStar4(ctx, sx, sy + len, 13, t * 2);
  }
  ctx.restore();
  ctx.restore();

  // Rising glowing crystal hearts & stardust
  for (const h of coupleHearts) {
    const p = (t * h.spd * 2.2 + h.ph) % 1;
    const hx = (h.x + Math.sin(p * 6 + h.ph) * 0.045) * W;
    const hy = lerp(H * 0.85, H * 0.12, p);
    const a = Math.sin(p * Math.PI) * env;
    ctx.save();
    ctx.globalAlpha = a;
    ctx.fillStyle = h.pink ? '#FF82C4' : '#FFE08A';
    drawHeartPath(ctx, hx, hy, h.s * (0.7 + 0.3 * Math.sin(p * Math.PI)));
    ctx.fill();
    ctx.restore();
  }
  ctx.restore();
}

// =========================================================================
// 4. ĐẠI TIỆC PHÁO HOA — 7 multi-style fireworks (heart, chrysanthemum, willow)
// =========================================================================
const fwShells = [
  { t0: 0.02, tb: 0.13, x: 0.50, y: 0.30, r: 220, type: 'heart', c1: '#FF70B8', c2: '#FFE58F', n: 72 },
  { t0: 0.12, tb: 0.24, x: 0.24, y: 0.36, r: 175, type: 'chrys', c1: '#FFD54F', c2: '#FF5722', n: 84 },
  { t0: 0.22, tb: 0.34, x: 0.76, y: 0.32, r: 185, type: 'willow', c1: '#64FFDA', c2: '#B388FF', n: 78 },
  { t0: 0.35, tb: 0.47, x: 0.48, y: 0.24, r: 245, type: 'chrys', c1: '#FFF176', c2: '#FF4081', n: 96 },
  { t0: 0.46, tb: 0.58, x: 0.28, y: 0.44, r: 165, type: 'heart', c1: '#FF80AB', c2: '#FFFFFF', n: 64 },
  { t0: 0.54, tb: 0.66, x: 0.72, y: 0.42, r: 180, type: 'willow', c1: '#FFD740', c2: '#FFAB40', n: 80 },
  { t0: 0.62, tb: 0.74, x: 0.50, y: 0.35, r: 255, type: 'chrys', c1: '#80D8FF', c2: '#FF80AB', n: 100 },
];
function renderFireworks(ctx, t) {
  const env = envelope(t);
  ctx.save();
  ctx.globalAlpha = env;

  for (let sIdx = 0; sIdx < fwShells.length; sIdx++) {
    const sh = fwShells[sIdx];
    const bx = sh.x * W, by = sh.y * H;
    if (t >= sh.t0 && t < sh.tb) {
      // Rising comet trail from bottom edge
      const p = (t - sh.t0) / (sh.tb - sh.t0);
      const cy = lerp(H * 0.96, by, easeOutCubic(p));
      const tg = ctx.createLinearGradient(bx, cy, bx, cy + 95);
      tg.addColorStop(0, '#FFFFFF');
      tg.addColorStop(0.35, sh.c1);
      tg.addColorStop(1, 'rgba(255,200,120,0)');
      ctx.strokeStyle = tg;
      ctx.lineWidth = 4.5;
      ctx.lineCap = 'round';
      ctx.beginPath();
      ctx.moveTo(bx, cy);
      ctx.lineTo(bx, cy + 95);
      ctx.stroke();
      drawGlowDot(ctx, bx, cy, 24, '#FFFFFF', sh.c1, 1);
    } else if (t >= sh.tb) {
      const age = (t - sh.tb) / 0.36;
      if (age > 1.15) continue;
      const p = clamp(age);
      // Central burst flash
      if (p < 0.25) {
        drawGlowDot(ctx, bx, by, sh.r * (0.45 + p * 2.2), '#FFFFFF', sh.c1, (1 - p / 0.25) * 0.95);
      }
      const rGen = rng(5000 + sIdx * 97);
      for (let i = 0; i < sh.n; i++) {
        let dx, dy;
        const jitter = 0.82 + rGen() * 0.34;
        if (sh.type === 'heart') {
          const a = (i / sh.n) * Math.PI * 2;
          dx = (16 * Math.pow(Math.sin(a), 3)) / 16 * sh.r * jitter;
          dy = -(13 * Math.cos(a) - 5 * Math.cos(2 * a) - 2 * Math.cos(3 * a) - Math.cos(4 * a)) / 16 * sh.r * jitter;
        } else {
          const a = (i / sh.n) * Math.PI * 2 + (rGen() - 0.5) * 0.08;
          const ring = sh.type === 'chrys' && i % 3 === 0 ? 0.58 : 1.0;
          dx = Math.cos(a) * sh.r * ring * jitter;
          dy = Math.sin(a) * sh.r * ring * jitter;
        }
        const spread = easeOutCubic(p);
        const grav = (sh.type === 'willow' ? 165 : 88) * p * p;
        const px = bx + dx * spread;
        const py = by + dy * spread + grav;
        const pPrev = clamp(p - 0.075);
        const sPrev = easeOutCubic(pPrev);
        const gx = bx + dx * sPrev;
        const gy = by + dy * sPrev + (sh.type === 'willow' ? 165 : 88) * pPrev * pPrev;
        const fade = clamp(1 - Math.pow(p, 1.8));
        const twinkle = 0.72 + 0.28 * Math.sin(t * 48 + i * 3.1);

        ctx.save();
        ctx.globalAlpha = env * fade * twinkle;
        ctx.strokeStyle = i % 2 === 0 ? sh.c1 : sh.c2;
        ctx.lineWidth = (sh.type === 'willow' ? 3.0 : 3.6) * (1 - p * 0.45);
        ctx.lineCap = 'round';
        ctx.beginPath();
        ctx.moveTo(gx, gy);
        ctx.lineTo(px, py);
        ctx.stroke();

        ctx.fillStyle = '#FFFFFF';
        ctx.beginPath();
        ctx.arc(px, py, 2.8 * (1 - p * 0.4), 0, Math.PI * 2);
        ctx.fill();
        ctx.restore();
      }
    }
  }
  ctx.restore();
}

// =========================================================================
// 5. LỜI TỎ TÌNH NGỌT NGÀO — Envelope -> Diamond Ring -> Neon Rose Heart Arch
// =========================================================================
const petals = Array.from({length: 48}, (_, i) => {
  const r = rng(6000 + i * 31);
  return { x: r(), y: -0.1 - r() * 0.6, vx: (r() - 0.5) * 0.14, vy: 0.42 + r() * 0.36, s: 10 + r() * 14, rot: r() * 6.28, hue: r() > 0.5 ? '#FF4F9A' : '#FF99C8' };
});
function renderConfession(ctx, t) {
  const env = envelope(t);
  const cx = W * 0.5, cy = H * 0.48;
  ctx.save();
  ctx.globalAlpha = env;

  // Act 1 (0 .. 0.26): Wax-sealed love letter flies up and opens
  if (t < 0.30) {
    const p = clamp(t / 0.20);
    const fadeOut = t > 0.22 ? 1 - (t - 0.22) / 0.08 : 1;
    const ey = lerp(H * 0.92, cy, easeOutBack(p));
    const open = clamp((t - 0.12) / 0.12);
    ctx.save();
    ctx.globalAlpha = env * fadeOut;
    ctx.translate(cx, ey);
    const sc = 0.7 + 0.35 * easeOutCubic(p);
    ctx.scale(sc, sc);
    drawGlowDot(ctx, 0, 0, 175, 'rgba(255,154,204,0.75)', 'rgba(255,90,152,0.22)', 0.9);
    // Envelope body
    ctx.fillStyle = '#FFF5F8';
    ctx.strokeStyle = '#FFD08A';
    ctx.lineWidth = 4;
    ctx.beginPath();
    ctx.roundRect(-118, -76, 236, 152, 16);
    ctx.fill(); ctx.stroke();
    // Flap opening upward
    ctx.fillStyle = '#FFE3EE';
    ctx.beginPath();
    ctx.moveTo(-118, -76);
    ctx.lineTo(0, lerp(16, -152, open));
    ctx.lineTo(118, -76);
    ctx.closePath();
    ctx.fill(); ctx.stroke();
    // Wax heart seal
    ctx.fillStyle = '#FF3377';
    drawHeartPath(ctx, 0, lerp(12, -138, open), 22);
    ctx.fill();
    ctx.restore();
  }

  // Act 2 & 3 (0.20 .. 1.0): Neon Rose Heart Arch + Rotating Faceted Diamond Ring
  if (t >= 0.18) {
    const p = easeOutBack(clamp((t - 0.18) / 0.22));
    const pulse = 1 + 0.04 * Math.sin(t * 10);

    // Radiant romantic bloom behind arch
    drawGlowDot(ctx, cx, cy, 310 * p, 'rgba(255,140,198,0.68)', 'rgba(255,60,136,0.20)', 0.92);

    // Double neon glowing heart arch
    ctx.save();
    ctx.translate(cx, cy);
    ctx.scale(p * pulse, p * pulse);
    for (let ring = 0; ring < 2; ring++) {
      ctx.strokeStyle = ring === 0 ? '#FF5CA8' : '#FFE39C';
      ctx.lineWidth = ring === 0 ? 10 : 4;
      ctx.shadowColor = ring === 0 ? '#FF3B94' : '#FFD978';
      ctx.shadowBlur = 28;
      drawHeartPath(ctx, 0, 0, ring === 0 ? 195 : 172);
      ctx.stroke();
    }

    // Ring of blooming vector roses along heart rim
    for (let k = 0; k < 14; k++) {
      const a = (k / 14) * Math.PI * 2;
      const rx = (16 * Math.pow(Math.sin(a), 3)) / 16 * 195;
      const ry = -(13 * Math.cos(a) - 5 * Math.cos(2 * a) - 2 * Math.cos(3 * a) - Math.cos(4 * a)) / 16 * 195;
      ctx.save();
      ctx.translate(rx, ry);
      ctx.fillStyle = k % 2 === 0 ? '#FF2A7A' : '#FF7EB6';
      ctx.beginPath(); ctx.arc(0, 0, 14, 0, Math.PI * 2); ctx.fill();
      ctx.fillStyle = '#FFD4E8';
      ctx.beginPath(); ctx.arc(-3, -3, 6, 0, Math.PI * 2); ctx.fill();
      ctx.restore();
    }

    // Center Velvet Box + Faceted Diamond Solitaire Ring
    const ringSpin = Math.sin(t * 5.2) * 0.22;
    ctx.save();
    ctx.translate(0, 14);
    ctx.rotate(ringSpin);
    // Gold ring band
    const bg = ctx.createLinearGradient(-56, -12, 56, 76);
    bg.addColorStop(0, '#FFF6C4');
    bg.addColorStop(0.5, '#F2B84B');
    bg.addColorStop(1, '#FFF3B0');
    ctx.strokeStyle = bg;
    ctx.lineWidth = 14;
    ctx.beginPath();
    ctx.arc(0, 26, 56, 0, Math.PI * 2);
    ctx.stroke();
    // Faceted Diamond crown
    ctx.save();
    ctx.translate(0, -48);
    drawGlowDot(ctx, 0, 0, 86, 'rgba(255,255,255,0.95)', 'rgba(155,235,255,0.48)', 0.95);
    const dg = ctx.createLinearGradient(-44, -36, 44, 42);
    dg.addColorStop(0, '#FFFFFF');
    dg.addColorStop(0.4, '#C8F4FF');
    dg.addColorStop(0.8, '#FFE3F5');
    dg.addColorStop(1, '#9EE8FF');
    ctx.fillStyle = dg;
    ctx.beginPath();
    ctx.moveTo(-36, -24); ctx.lineTo(36, -24);
    ctx.lineTo(54, 0); ctx.lineTo(0, 46); ctx.lineTo(-54, 0);
    ctx.closePath();
    ctx.fill();
    ctx.strokeStyle = '#FFFFFF';
    ctx.lineWidth = 2.4;
    ctx.stroke();
    // Internal diamond facets
    ctx.beginPath();
    ctx.moveTo(-54, 0); ctx.lineTo(54, 0);
    ctx.moveTo(-36, -24); ctx.lineTo(-18, 0); ctx.lineTo(0, 46);
    ctx.moveTo(36, -24); ctx.lineTo(18, 0); ctx.lineTo(0, 46);
    ctx.moveTo(-18, 0); ctx.lineTo(0, -24); ctx.lineTo(18, 0);
    ctx.stroke();
    // Sparkle star flares
    ctx.fillStyle = '#FFFFFF';
    drawStar4(ctx, -38, -28, 22 + 8 * Math.sin(t * 16), t * 3);
    drawStar4(ctx, 42, -14, 18 + 6 * Math.cos(t * 14), -t * 2.5);
    ctx.restore();
    ctx.restore();
    ctx.restore();
  }

  // Falling vector rose petals across the room
  for (const pt of petals) {
    const p = clamp((t - 0.16) * 1.15);
    if (p <= 0) continue;
    const x = ((pt.x + pt.vx * p * 3 + Math.sin(t * 5 + pt.rot) * 0.04) % 1 + 1) % 1 * W;
    const y = ((pt.y + pt.vy * p * 2.1) % 1.25) * H;
    ctx.save();
    ctx.translate(x, y);
    ctx.rotate(pt.rot + t * 4);
    ctx.fillStyle = pt.hue;
    ctx.beginPath();
    ctx.ellipse(0, 0, pt.s * 0.52, pt.s, 0, 0, Math.PI * 2);
    ctx.fill();
    ctx.restore();
  }
  ctx.restore();
}

// =========================================================================
// 6. DẢI NGÂN HÀ VŨ TRỤ — Crystal Saturn, 3D dual rings, spiral nebula, meteors
// =========================================================================
const cosmosStars = Array.from({length: 75}, (_, i) => {
  const r = rng(7000 + i * 17);
  return { a: r() * 6.28, rad: 90 + r() * 270, s: 2 + r() * 5, ph: r() * 6.28, c: r() > 0.5 ? '#9BE8FF' : (r() > 0.5 ? '#FF9CF6' : '#FFF4C2') };
});
const meteors = Array.from({length: 10}, (_, i) => {
  const r = rng(7600 + i * 43);
  return { t0: 0.05 + i * 0.085, x0: 0.25 + r() * 0.75, y0: 0.05 + r() * 0.45, len: 140 + r() * 140 };
});
function renderCosmos(ctx, t) {
  const env = envelope(t);
  const entry = easeOutBack(clamp(t / 0.20));
  const cx = W * 0.5, cy = H * 0.47;
  const tilt = -0.34;
  ctx.save();
  ctx.globalAlpha = env;

  // Feathered translucent spiral nebula glow (edges 100% transparent over Live Room!)
  for (let arm = 0; arm < 3; arm++) {
    ctx.save();
    ctx.translate(cx, cy);
    ctx.rotate(t * 0.65 + (arm * Math.PI * 2) / 3);
    ctx.scale(entry, entry);
    for (let k = 0; k < 18; k++) {
      const u = k / 18;
      const a = u * 2.7;
      const d = 55 + u * 245;
      const nx = Math.cos(a) * d;
      const ny = Math.sin(a) * d * 0.68;
      const col = arm === 0 ? 'rgba(130,90,255,0.34)' : (arm === 1 ? 'rgba(62,216,255,0.30)' : 'rgba(255,100,208,0.30)');
      drawGlowDot(ctx, nx, ny, 78 * (1 - u * 0.45), col, 'rgba(70,40,160,0.06)', 0.9);
    }
    ctx.restore();
  }

  // BACK HALF of Saturn's iridescent 3D rings
  function drawSaturnRing(front) {
    ctx.save();
    ctx.translate(cx, cy);
    ctx.rotate(tilt);
    ctx.scale(entry, entry);
    const startA = front ? 0 : Math.PI;
    const endA = front ? Math.PI : Math.PI * 2;
    for (const [rx, ry, w, col] of [
      [255, 76, 18, 'rgba(128,236,255,0.82)'],
      [226, 66, 12, 'rgba(255,160,234,0.88)'],
      [198, 56, 7, 'rgba(255,235,160,0.92)'],
    ]) {
      ctx.strokeStyle = col;
      ctx.lineWidth = w;
      ctx.shadowColor = col;
      ctx.shadowBlur = 16;
      ctx.beginPath();
      ctx.ellipse(0, 0, rx, ry, 0, startA, endA);
      ctx.stroke();
    }
    ctx.restore();
  }
  drawSaturnRing(false);

  // 3D-shaded Crystal Cosmic Planet
  ctx.save();
  ctx.translate(cx, cy);
  ctx.scale(entry, entry);
  const pg = ctx.createRadialGradient(-44, -48, 12, 0, 0, 128);
  pg.addColorStop(0, '#E8FBFF');
  pg.addColorStop(0.28, '#6BD8FF');
  pg.addColorStop(0.65, '#6C4BFF');
  pg.addColorStop(1, '#261059');
  ctx.fillStyle = pg;
  ctx.shadowColor = '#7CD8FF';
  ctx.shadowBlur = 32;
  ctx.beginPath();
  ctx.arc(0, 0, 118, 0, Math.PI * 2);
  ctx.fill();
  // Atmospheric planetary bands clipped inside sphere
  ctx.save();
  ctx.beginPath(); ctx.arc(0, 0, 118, 0, Math.PI * 2); ctx.clip();
  ctx.rotate(tilt);
  for (let b = -3; b <= 3; b++) {
    ctx.fillStyle = b % 2 === 0 ? 'rgba(255,255,255,0.16)' : 'rgba(255,140,230,0.15)';
    ctx.fillRect(-140, b * 28 + Math.sin(t * 2 + b) * 6, 280, 12);
  }
  ctx.restore();
  // Rim highlight
  ctx.strokeStyle = 'rgba(210,248,255,0.85)';
  ctx.lineWidth = 3;
  ctx.beginPath();
  ctx.arc(0, 0, 118, 0, Math.PI * 2);
  ctx.stroke();
  ctx.restore();

  // FRONT HALF of Saturn's 3D rings (occludes planet cleanly!)
  drawSaturnRing(true);

  // Orbiting glowing moon + swirling stardust
  const moonA = t * Math.PI * 2.4;
  const mx = cx + Math.cos(moonA) * 285 * entry;
  const my = cy + Math.sin(moonA) * 115 * entry;
  drawGlowDot(ctx, mx, my, 36, '#FFFFFF', 'rgba(255,226,138,0.65)', 1);
  ctx.fillStyle = '#FFF9D6';
  ctx.beginPath(); ctx.arc(mx, my, 12 * entry, 0, Math.PI * 2); ctx.fill();

  for (const st of cosmosStars) {
    const a = st.a + t * 1.15;
    const sx = cx + Math.cos(a) * st.rad * entry;
    const sy = cy + Math.sin(a) * st.rad * 0.72 * entry;
    const tw = 0.55 + 0.45 * Math.sin(t * 11 + st.ph);
    ctx.fillStyle = st.c;
    ctx.globalAlpha = env * tw;
    drawStar4(ctx, sx, sy, st.s * 1.9, a);
  }
  ctx.globalAlpha = env;

  // Shooting meteors slashing diagonally across the room
  for (const m of meteors) {
    const p = (t - m.t0) / 0.22;
    if (p < 0 || p > 1) continue;
    const sx = m.x0 * W - p * 420;
    const sy = m.y0 * H + p * 310;
    const ex = sx + m.len * 0.80;
    const ey = sy - m.len * 0.60;
    const mg = ctx.createLinearGradient(sx, sy, ex, ey);
    mg.addColorStop(0, '#FFFFFF');
    mg.addColorStop(0.35, '#8CEBFF');
    mg.addColorStop(1, 'rgba(140,235,255,0)');
    ctx.strokeStyle = mg;
    ctx.lineWidth = 4.2;
    ctx.lineCap = 'round';
    ctx.beginPath(); ctx.moveTo(sx, sy); ctx.lineTo(ex, ey); ctx.stroke();
    drawGlowDot(ctx, sx, sy, 22, '#FFFFFF', 'rgba(130,230,255,0.75)', Math.sin(p * Math.PI));
  }
  ctx.restore();
}

const RENDERERS = {
  canhdong_gio: renderMeadow,
  mua_saobang: renderRain,
  capdoi_tinhyeu: renderCouple,
  phaohoa_ruc_ro: renderFireworks,
  totinh_langman: renderConfession,
  vutru_nganha: renderCosmos,
};

async function runAll() {
  const src = document.getElementById('src');
  const sctx = src.getContext('2d', { willReadFrequently: true });
  const vap = document.getElementById('vap');
  const vctx = vap.getContext('2d');
  const outImg = vctx.createImageData(W * 2, H);
  const outBuf = outImg.data;

  const sheet = document.getElementById('sheet');
  const shCtx = sheet.getContext('2d');

  for (let gIdx = 0; gIdx < GIFTS.length; gIdx++) {
    const gift = GIFTS[gIdx];
    const totalFrames = Math.round(gift.durationSec * FPS);
    const fn = RENDERERS[gift.code];
    await fetch('/start?code=' + gift.code + '&frames=' + totalFrames, { method: 'POST' });

    for (let f = 0; f < totalFrames; f++) {
      const t = f / Math.max(1, totalFrames - 1);
      sctx.clearRect(0, 0, W, H);
      fn(sctx, t);

      // Build Split-Alpha VAP buffer: Left [0..W) = straight RGB, Right [W..2W) = Alpha mask
      const img = sctx.getImageData(0, 0, W, H).data;
      for (let y = 0; y < H; y++) {
        const srcRow = y * W * 4;
        const dstRowL = y * (W * 2) * 4;
        const dstRowR = dstRowL + W * 4;
        for (let x = 0; x < W; x++) {
          const si = srcRow + x * 4;
          const a = img[si + 3];
          const li = dstRowL + x * 4;
          const ri = dstRowR + x * 4;
          if (a > 0) {
            outBuf[li] = img[si];
            outBuf[li + 1] = img[si + 1];
            outBuf[li + 2] = img[si + 2];
            outBuf[li + 3] = 255;
            outBuf[ri] = a;
            outBuf[ri + 1] = a;
            outBuf[ri + 2] = a;
            outBuf[ri + 3] = 255;
          } else {
            outBuf[li] = 0; outBuf[li + 1] = 0; outBuf[li + 2] = 0; outBuf[li + 3] = 255;
            outBuf[ri] = 0; outBuf[ri + 1] = 0; outBuf[ri + 2] = 0; outBuf[ri + 3] = 255;
          }
        }
      }

      // Send raw RGB24 (strip alpha byte to save 25% localhost IPC bandwidth)
      const rgb24 = new Uint8Array(W * 2 * H * 3);
      for (let p = 0, q = 0; p < outBuf.length; p += 4, q += 3) {
        rgb24[q] = outBuf[p];
        rgb24[q + 1] = outBuf[p + 1];
        rgb24[q + 2] = outBuf[p + 2];
      }
      await fetch('/frame?code=' + gift.code + '&f=' + f, {
        method: 'POST',
        headers: { 'Content-Type': 'application/octet-stream' },
        body: rgb24,
      });

      // Capture hero mid-frame over mock Live Room for visual contact sheet QA
      if (PREVIEW_ENABLED && f === Math.floor(totalFrames * 0.48)) {
        const col = gIdx % 3;
        const row = Math.floor(gIdx / 3);
        const ox = col * 360, oy = row * 640;
        // Draw simulated DNK Radio Live Room behind the transparent vector gift!
        const bg = shCtx.createLinearGradient(ox, oy, ox, oy + 640);
        bg.addColorStop(0, '#1B1130');
        bg.addColorStop(1, '#0B0714');
        shCtx.fillStyle = bg;
        shCtx.fillRect(ox, oy, 360, 640);
        // Mock DJ & 4 guest seats to PROVE transparent background!
        shCtx.fillStyle = 'rgba(255,255,255,0.12)';
        shCtx.beginPath(); shCtx.arc(ox + 180, oy + 125, 34, 0, Math.PI * 2); shCtx.fill();
        for (let k = 0; k < 4; k++) {
          shCtx.beginPath(); shCtx.arc(ox + 60 + k * 80, oy + 225, 22, 0, Math.PI * 2); shCtx.fill();
        }
        // Mock chat lines
        for (let k = 0; k < 3; k++) {
          shCtx.fillStyle = 'rgba(255,255,255,0.10)';
          shCtx.fillRect(ox + 16, oy + 495 + k * 28, 195 - k * 24, 18);
        }
        // Composite the transparent vector gift directly on top!
        shCtx.drawImage(src, ox, oy, 360, 640);
        // Label
        shCtx.fillStyle = 'rgba(10,6,20,0.72)';
        shCtx.fillRect(ox + 8, oy + 8, 344, 30);
        shCtx.fillStyle = '#FFD978';
        shCtx.font = 'bold 15px sans-serif';
        shCtx.fillText(gift.name + ' (' + gift.code + ')', ox + 16, oy + 28);
      }
    }
    await fetch('/finish?code=' + gift.code, { method: 'POST' });
  }

  if (PREVIEW_ENABLED) {
    const blob = await new Promise(r => sheet.toBlob(r, 'image/png'));
    await fetch('/preview', { method: 'POST', body: blob });
  }
  await fetch('/all-done', { method: 'POST' });
}

runAll().catch(async (err) => {
  await fetch('/error', { method: 'POST', body: String(err && err.stack || err) });
});
</script>
</body>
</html>`;
}

async function main() {
  mkdirSync(MOBILE_VIDEO_DIR, { recursive: true });
  mkdirSync(SERVER_VIDEO_DIR, { recursive: true });

  const previewArg = process.argv.find((a) => a.startsWith('--preview='))?.split('=')[1] ?? '';
  const chromePath = findChrome();

  let activeFfmpeg = null;
  let activeFfmpegDone = null;
  const results = [];
  let resolveAll;
  let rejectAll;
  const allDone = new Promise((res, rej) => {
    resolveAll = res;
    rejectAll = rej;
  });

  const server = http.createServer((req, res) => {
    const u = new URL(req.url, 'http://127.0.0.1');
    if (req.method === 'GET' && u.pathname === '/') {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      res.end(buildRendererHtml(Boolean(previewArg)));
      return;
    }

    if (req.method === 'POST' && u.pathname === '/start') {
      const code = u.searchParams.get('code');
      const outHigh = path.join(MOBILE_VIDEO_DIR, `${code}_1080.mp4`);
      activeFfmpeg = spawn(
        'ffmpeg',
        [
          '-y',
          '-f', 'rawvideo',
          '-pix_fmt', 'rgb24',
          '-s', `${W * 2}x${H}`,
          '-r', String(FPS),
          '-i', 'pipe:0',
          '-c:v', 'libx264',
          '-preset', 'medium',
          '-crf', '22',
          '-pix_fmt', 'yuv420p',
          '-movflags', '+faststart',
          '-an',
          outHigh,
        ],
        { stdio: ['pipe', 'ignore', 'pipe'] },
      );
      let ffErr = '';
      activeFfmpeg.stderr.on('data', (d) => (ffErr += d));
      activeFfmpegDone = new Promise((resolve, reject) => {
        activeFfmpeg.on('error', reject);
        activeFfmpeg.on('close', (c) => (c === 0 ? resolve() : reject(new Error(ffErr.slice(-1200)))));
      });
      res.writeHead(200);
      res.end('ok');
      return;
    }

    if (req.method === 'POST' && u.pathname === '/frame') {
      const chunks = [];
      req.on('data', (c) => chunks.push(c));
      req.on('end', () => {
        const buf = Buffer.concat(chunks);
        if (!activeFfmpeg.stdin.write(buf)) {
          activeFfmpeg.stdin.once('drain', () => {
            res.writeHead(200);
            res.end('ok');
          });
        } else {
          res.writeHead(200);
          res.end('ok');
        }
      });
      return;
    }

    if (req.method === 'POST' && u.pathname === '/finish') {
      const code = u.searchParams.get('code');
      const outHigh = path.join(MOBILE_VIDEO_DIR, `${code}_1080.mp4`);
      const outMid = path.join(MOBILE_VIDEO_DIR, `${code}_720.mp4`);
      activeFfmpeg.stdin.end();
      activeFfmpegDone
        .then(async () => {
          // Produce mid tier (1080×960 = 540×960 RGB | 540×960 Alpha) scaling halves separately to keep seam crisp
          await runFfmpeg([
            '-y',
            '-i', outHigh,
            '-filter_complex',
            `[0:v]crop=${W}:${H}:0:0,scale=${MID_W}:${MID_H}:flags=lanczos[rgb];` +
              `[0:v]crop=${W}:${H}:${W}:0,scale=${MID_W}:${MID_H}:flags=lanczos[alp];` +
              `[rgb][alp]hstack=inputs=2[out]`,
            '-map', '[out]',
            '-c:v', 'libx264',
            '-preset', 'medium',
            '-crf', '24',
            '-pix_fmt', 'yuv420p',
            '-movflags', '+faststart',
            '-an',
            outMid,
          ]);
          copyFileSync(outHigh, path.join(SERVER_VIDEO_DIR, `${code}_1080.mp4`));
          copyFileSync(outMid, path.join(SERVER_VIDEO_DIR, `${code}_720.mp4`));
          const highBytes = statSync(outHigh).size;
          const midBytes = statSync(outMid).size;
          results.push({ code, highBytes, midBytes });
          console.log(
            `  [OK] ${code.padEnd(16)} 1080=${(highBytes / 1024).toFixed(0).padStart(5)} KB  ` +
              `720=${(midBytes / 1024).toFixed(0).padStart(4)} KB  (Split-Alpha VAP ${W * 2}x${H} / ${MID_W * 2}x${MID_H})`,
          );
          res.writeHead(200);
          res.end('ok');
        })
        .catch((e) => {
          res.writeHead(500);
          res.end(String(e));
          rejectAll(e);
        });
      return;
    }

    if (req.method === 'POST' && u.pathname === '/preview') {
      const chunks = [];
      req.on('data', (c) => chunks.push(c));
      req.on('end', () => {
        mkdirSync(path.dirname(previewArg), { recursive: true });
        writeFileSync(previewArg, Buffer.concat(chunks));
        console.log(`  [QA] Preview contact sheet saved -> ${previewArg}`);
        res.writeHead(200);
        res.end('ok');
      });
      return;
    }

    if (req.method === 'POST' && u.pathname === '/all-done') {
      res.writeHead(200);
      res.end('ok');
      resolveAll();
      return;
    }

    if (req.method === 'POST' && u.pathname === '/error') {
      const chunks = [];
      req.on('data', (c) => chunks.push(c));
      req.on('end', () => {
        const msg = Buffer.concat(chunks).toString('utf8');
        res.writeHead(200);
        res.end('ok');
        rejectAll(new Error(`Browser renderer failed:\n${msg}`));
      });
      return;
    }

    res.writeHead(404);
    res.end();
  });

  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const { port } = server.address();
  console.log(`Rendering 6 Split-Alpha VAP Vector Gifts via Chrome (${chromePath})...`);

  const chrome = spawn(
    chromePath,
    [
      '--headless=new',
      '--disable-gpu',
      '--no-sandbox',
      '--disable-background-timer-throttling',
      '--disable-renderer-backgrounding',
      '--autoplay-policy=no-user-gesture-required',
      `http://127.0.0.1:${port}/`,
    ],
    { stdio: ['ignore', 'ignore', 'pipe'] },
  );

  try {
    await allDone;
    console.log('\nExact byte table for backend/src/db/seed.ts:');
    console.log(JSON.stringify(results, null, 2));
  } finally {
    chrome.kill();
    server.close();
  }
}

main().catch((e) => {
  console.error('RENDER FAILED:', e);
  process.exit(1);
});
