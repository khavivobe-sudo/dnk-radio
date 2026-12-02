#!/usr/bin/env node
/**
 * DNK Radio v6.2 — Wave 2 Split-Alpha VAP Vector Video Generator (6 New Mega/Story Gifts)
 *
 * Renders 6 transparent-background vector animations at 30 FPS via Headless Chrome
 * Canvas2D and encodes true Tencent VAP side-by-side Split-Alpha H.264 MP4s
 * (`[RGB left | Alpha mask right]`):
 *
 *   1. `hoiuc_muathu`       (Hồi Ức Mùa Thu — 6.5s)
 *   2. `chuyendoita`        (Chuyện Đôi Ta — 7.5s)
 *   3. `thienduong_cotich`  (Thiên Đường Cổ Tích — 8.0s)
 *   4. `sieuxe_neon`        (Siêu Xe Thể Thao Neon — 7.5s)
 *   5. `duthuyen_hoanggia`  (Du Thuyền Hoàng Gia — 8.0s)
 *   6. `rong_anhsang`       (Rồng Ánh Sáng Vũ Trụ — 8.5s)
 *
 * Usage:
 *   node tools/render_vap_gifts_wave2.mjs --preview="C:/path/to/vap_gifts_wave2_preview.png"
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
  { code: 'hoiuc_muathu', name: 'Hồi Ức Mùa Thu', durationSec: 6.5 },
  { code: 'chuyendoita', name: 'Chuyện Đôi Ta', durationSec: 7.5 },
  { code: 'thienduong_cotich', name: 'Thiên Đường Cổ Tích', durationSec: 8.0 },
  { code: 'sieuxe_neon', name: 'Siêu Xe Thể Thao Neon', durationSec: 7.5 },
  { code: 'duthuyen_hoanggia', name: 'Du Thuyền Hoàng Gia', durationSec: 8.0 },
  { code: 'rong_anhsang', name: 'Rồng Ánh Sáng Vũ Trụ', durationSec: 8.5 },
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
  throw new Error('No Chrome/Edge executable found.');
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
<head><meta charset="utf-8"><title>DNK VAP Wave 2 Renderer</title></head>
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
  return () => { s = (s * 1664525 + 1013904223) >>> 0; return s / 4294967296; };
}
const clamp = (v, a=0, b=1) => Math.max(a, Math.min(b, v));
const lerp = (a, b, t) => a + (b - a) * t;
const easeOutCubic = t => 1 - Math.pow(1 - clamp(t), 3);
const easeInOutCubic = t => {
  const x = clamp(t);
  return x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2;
};
const easeOutBack = t => {
  const c1 = 1.70158, c3 = c1 + 1, x = clamp(t) - 1;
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
  g.addColorStop(0.38, colorOuter);
  g.addColorStop(1, 'rgba(0,0,0,0)');
  ctx.save();
  ctx.globalAlpha = clamp(alpha);
  ctx.fillStyle = g;
  ctx.beginPath();
  ctx.arc(x, y, r, 0, Math.PI * 2);
  ctx.fill();
  ctx.restore();
}

function drawMapleLeaf(ctx, x, y, s, rot, col) {
  ctx.save();
  ctx.translate(x, y);
  ctx.rotate(rot);
  ctx.fillStyle = col;
  ctx.beginPath();
  ctx.moveTo(0, -s);
  ctx.lineTo(s * 0.26, -s * 0.35);
  ctx.lineTo(s * 0.88, -s * 0.48);
  ctx.lineTo(s * 0.52, 0.05 * s);
  ctx.lineTo(s * 0.85, s * 0.42);
  ctx.lineTo(s * 0.18, s * 0.36);
  ctx.lineTo(0, s * 0.78);
  ctx.lineTo(-s * 0.18, s * 0.36);
  ctx.lineTo(-s * 0.85, s * 0.42);
  ctx.lineTo(-s * 0.52, 0.05 * s);
  ctx.lineTo(-s * 0.88, -s * 0.48);
  ctx.lineTo(-s * 0.26, -s * 0.35);
  ctx.closePath();
  ctx.fill();
  ctx.restore();
}

// =========================================================================
// 1. HỒI ỨC MÙA THU — Polaroid memories, golden filmstrip, camera flash & maple leaves
// =========================================================================
const autumnLeaves = Array.from({length: 44}, (_, i) => {
  const r = rng(8100 + i * 29);
  return { x: r(), y: -0.15 - r() * 0.6, vx: (r() - 0.35) * 0.20, vy: 0.35 + r() * 0.34, s: 14 + r() * 16, rot: r() * 6.28, col: r() > 0.55 ? '#FF5E3A' : (r() > 0.5 ? '#FFB732' : '#E63946') };
});
function renderMemory(ctx, t) {
  const env = envelope(t);
  const entry = easeOutBack(clamp(t / 0.22));
  const cx = W * 0.5, cy = H * 0.48;
  ctx.save();
  ctx.globalAlpha = env;

  // Warm nostalgic amber glow centered behind polaroids (transparent Live Room around!)
  drawGlowDot(ctx, cx, cy, 320 * entry, 'rgba(255,212,132,0.58)', 'rgba(255,120,66,0.18)', 0.92);

  // Flowing golden vintage filmstrip ribbon curving in an S-wave
  ctx.save();
  ctx.strokeStyle = 'rgba(255,210,122,0.92)';
  ctx.lineWidth = 34;
  ctx.shadowColor = '#FFB84D';
  ctx.shadowBlur = 18;
  ctx.beginPath();
  for (let k = 0; k <= 40; k++) {
    const u = k / 40;
    const x = lerp(-40, W + 40, u);
    const y = cy + 95 + Math.sin(u * Math.PI * 2.2 - t * 3.8) * 145 * entry;
    if (k === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
  }
  ctx.stroke();
  ctx.strokeStyle = 'rgba(65,30,18,0.85)';
  ctx.lineWidth = 22;
  ctx.setLineDash([16, 10]);
  ctx.stroke();
  ctx.restore();

  // 3 floating glowing Polaroid memory frames fanning out
  const cards = [
    { dx: -145, dy: -42, ang: -0.22, sc: 0.86, hue1: '#FF9E64', hue2: '#6B2D5C' },
    { dx: 145, dy: -26, ang: 0.20, sc: 0.86, hue1: '#FFD166', hue2: '#8E3B46' },
    { dx: 0, dy: -66, ang: Math.sin(t * 2.8) * 0.05, sc: 1.04, hue1: '#FF758F', hue2: '#3B1F52' },
  ];
  for (const cd of cards) {
    ctx.save();
    ctx.translate(cx + cd.dx * entry, cy + cd.dy * entry + Math.sin(t * 3 + cd.dx) * 8);
    ctx.rotate(cd.ang * entry);
    ctx.scale(cd.sc * entry, cd.sc * entry);
    ctx.shadowColor = 'rgba(255,196,110,0.65)';
    ctx.shadowBlur = 22;
    ctx.fillStyle = '#FFF9EE';
    ctx.beginPath(); ctx.roundRect(-84, -98, 168, 198, 12); ctx.fill();
    // Photo window inside Polaroid
    const pg = ctx.createLinearGradient(-70, -84, 70, 52);
    pg.addColorStop(0, cd.hue1);
    pg.addColorStop(1, cd.hue2);
    ctx.fillStyle = pg;
    ctx.fillRect(-70, -84, 140, 136);
    // Warm golden sunset + tiny heart silhouette inside photo
    ctx.fillStyle = '#FFF3C4';
    ctx.beginPath(); ctx.arc(0, -18, 28, 0, Math.PI * 2); ctx.fill();
    ctx.fillStyle = '#FFE0EB';
    drawHeartPath(ctx, 0, 18, 14); ctx.fill();
    // Tiny vintage tape strip on top
    ctx.fillStyle = 'rgba(255,224,150,0.85)';
    ctx.fillRect(-26, -106, 52, 16);
    ctx.restore();
  }

  // Brief warm vintage camera flash burst at t = 0.08..0.18
  if (t > 0.07 && t < 0.22) {
    const fp = Math.sin(((t - 0.07) / 0.15) * Math.PI);
    drawGlowDot(ctx, cx, cy - 60, 260 * fp, '#FFFFFF', 'rgba(255,226,158,0.65)', fp * 0.9);
  }

  // Swirling autumn maple leaves drifting across the entire room
  for (const lf of autumnLeaves) {
    const x = ((lf.x + lf.vx * t * 3.0 + Math.sin(t * 4.5 + lf.rot) * 0.05) % 1.15 + 1.15) % 1.15 * W - 40;
    const y = ((lf.y + lf.vy * t * 2.2) % 1.25 + 1.25) % 1.25 * H - 40;
    drawMapleLeaf(ctx, x, y, lf.s, lf.rot + t * 3.6, lf.col);
  }
  ctx.restore();
}

// =========================================================================
// 2. CHUYỆN ĐÔI TA — Glowing starlight rainbow bridge, lantern boat & twin hearts
// =========================================================================
const lanterns = Array.from({length: 22}, (_, i) => {
  const r = rng(8200 + i * 31);
  return { x: 0.08 + r() * 0.84, y: 0.45 + r() * 0.55, spd: 0.16 + r() * 0.18, s: 12 + r() * 14, ph: r() * 6.28 };
});
function renderLoveStory(ctx, t) {
  const env = envelope(t);
  const entry = easeOutCubic(clamp(t / 0.22));
  const cx = W * 0.5, cy = H * 0.52;
  ctx.save();
  ctx.globalAlpha = env;

  // Starlight pastel rainbow arch bridge spanning left-to-right across mid screen
  const archColors = ['rgba(255,115,179,0.85)', 'rgba(255,204,112,0.88)', 'rgba(130,224,255,0.82)'];
  for (let i = 0; i < 3; i++) {
    ctx.save();
    ctx.strokeStyle = archColors[i];
    ctx.lineWidth = 10 - i * 2;
    ctx.shadowColor = archColors[i];
    ctx.shadowBlur = 22;
    ctx.beginPath();
    ctx.arc(cx, cy + 280, 420 - i * 16, Math.PI * 1.18, lerp(Math.PI * 1.18, Math.PI * 1.82, entry));
    ctx.stroke();
    ctx.restore();
  }

  // Luminous golden paper boat gliding smoothly along the starlight arc!
  const sailT = easeInOutCubic(clamp((t - 0.08) / 0.80));
  const arcA = lerp(Math.PI * 1.24, Math.PI * 1.76, sailT);
  const bx = cx + Math.cos(arcA) * 412;
  const by = cy + 280 + Math.sin(arcA) * 412 - 22;

  ctx.save();
  ctx.translate(bx, by);
  ctx.rotate((arcA - Math.PI * 1.5) * 0.45);
  drawGlowDot(ctx, 0, -10, 175, 'rgba(255,206,232,0.72)', 'rgba(255,152,196,0.22)', 0.95);
  // Origami glowing boat hull
  const hullG = ctx.createLinearGradient(-115, 0, 115, 50);
  hullG.addColorStop(0, '#FFF8E7');
  hullG.addColorStop(0.5, '#FFD384');
  hullG.addColorStop(1, '#FF99C8');
  ctx.fillStyle = hullG;
  ctx.strokeStyle = '#FFFFFF';
  ctx.lineWidth = 3;
  ctx.beginPath();
  ctx.moveTo(-112, 8); ctx.lineTo(112, 8); ctx.lineTo(74, 54); ctx.lineTo(-74, 54); ctx.closePath();
  ctx.fill(); ctx.stroke();
  // Origami translucent sail behind the couple
  ctx.fillStyle = 'rgba(255,244,250,0.88)';
  ctx.beginPath();
  ctx.moveTo(-64, 8); ctx.lineTo(0, -112); ctx.lineTo(64, 8); ctx.closePath();
  ctx.fill(); ctx.stroke();
  // Couple holding hands inside boat
  ctx.fillStyle = '#2B1542';
  ctx.strokeStyle = '#FFE0A3';
  ctx.lineWidth = 2.4;
  ctx.beginPath(); ctx.arc(-22, -32, 16, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
  ctx.beginPath(); ctx.arc(22, -28, 15, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
  ctx.beginPath(); ctx.roundRect(-36, -15, 28, 28, 10); ctx.fill(); ctx.stroke();
  ctx.beginPath(); ctx.roundRect(8, -12, 28, 26, 10); ctx.fill(); ctx.stroke();
  // Glowing joined heart right between them
  const beat = 1 + 0.18 * Math.sin(t * 14);
  ctx.save();
  ctx.translate(0, -68);
  ctx.scale(beat, beat);
  ctx.fillStyle = '#FF4D94';
  ctx.shadowColor = '#FF4D94';
  ctx.shadowBlur = 16;
  drawHeartPath(ctx, 0, 0, 20); ctx.fill();
  ctx.restore();
  ctx.restore();

  // Rising golden sky lanterns & pink sparkle hearts
  for (const ln of lanterns) {
    const p = (t * ln.spd * 2.0 + ln.ph) % 1;
    const lx = (ln.x + Math.sin(p * 5 + ln.ph) * 0.04) * W;
    const ly = lerp(H * 0.92, H * 0.08, p);
    const a = Math.sin(p * Math.PI) * env;
    drawGlowDot(ctx, lx, ly, ln.s * 2.2, 'rgba(255,232,155,0.9)', 'rgba(255,148,66,0.35)', a);
    ctx.save();
    ctx.globalAlpha = a;
    ctx.fillStyle = '#FFCF70';
    ctx.beginPath(); ctx.roundRect(lx - ln.s * 0.45, ly - ln.s * 0.65, ln.s * 0.9, ln.s * 1.25, 6); ctx.fill();
    ctx.fillStyle = '#FFF8DC';
    ctx.beginPath(); ctx.arc(lx, ly + ln.s * 0.3, ln.s * 0.25, 0, Math.PI * 2); ctx.fill();
    ctx.restore();
  }
  ctx.restore();
}

// =========================================================================
// 3. THIÊN ĐƯỜNG CỔ TÍCH — Crystal floating castle, cloud island, rainbow & fairy butterflies
// =========================================================================
const butterflies = Array.from({length: 18}, (_, i) => {
  const r = rng(8300 + i * 37);
  return { a0: r() * 6.28, rad: 150 + r() * 190, spd: 0.7 + r() * 0.8, s: 12 + r() * 11, col: i % 3 === 0 ? '#7CEBFF' : (i % 3 === 1 ? '#FF9CE6' : '#FFE484') };
});
function renderFairyCastle(ctx, t) {
  const env = envelope(t);
  const entry = easeOutBack(clamp(t / 0.22));
  const cx = W * 0.5, cy = H * 0.52 + Math.sin(t * 2.6) * 12;
  ctx.save();
  ctx.globalAlpha = env;

  // Ethereal magical aura around castle (edges stay crystal transparent!)
  drawGlowDot(ctx, cx, cy - 40, 355 * entry, 'rgba(218,178,255,0.68)', 'rgba(116,214,255,0.22)', 0.95);

  ctx.save();
  ctx.translate(cx, cy);
  ctx.scale(entry, entry);

  // Magic pastel rainbow halo arcing behind the towers
  for (let i = 0; i < 4; i++) {
    const cols = ['rgba(255,134,200,0.82)', 'rgba(255,222,130,0.82)', 'rgba(130,245,215,0.82)', 'rgba(155,165,255,0.82)'];
    ctx.strokeStyle = cols[i];
    ctx.lineWidth = 8;
    ctx.beginPath();
    ctx.arc(0, 30, 232 - i * 11, Math.PI * 1.05, Math.PI * 1.95);
    ctx.stroke();
  }

  // Crystal Fairytale Castle Spires (5 multi-tiered iridescent towers)
  const towers = [
    [-128, -56, 36, 118, '#B8E8FF', '#FF8AD4'],
    [-72, -108, 44, 170, '#E8DCFF', '#A08CFF'],
    [0, -168, 56, 230, '#FFF6FF', '#FFD56B'],
    [72, -108, 44, 170, '#E8DCFF', '#A08CFF'],
    [128, -56, 36, 118, '#B8E8FF', '#FF8AD4'],
  ];
  for (const [tx, ty, tw, th, bodyC, roofC] of towers) {
    const bg = ctx.createLinearGradient(tx - tw / 2, ty, tx + tw / 2, ty + th);
    bg.addColorStop(0, '#FFFFFF');
    bg.addColorStop(0.5, bodyC);
    bg.addColorStop(1, '#7B68EE');
    ctx.fillStyle = bg;
    ctx.strokeStyle = 'rgba(255,255,255,0.92)';
    ctx.lineWidth = 2.2;
    ctx.fillRect(tx - tw / 2, ty, tw, th);
    ctx.strokeRect(tx - tw / 2, ty, tw, th);
    // Pointed fairytale spire roof
    ctx.fillStyle = roofC;
    ctx.beginPath();
    ctx.moveTo(tx - tw * 0.68, ty);
    ctx.lineTo(tx, ty - tw * 1.42);
    ctx.lineTo(tx + tw * 0.68, ty);
    ctx.closePath();
    ctx.fill(); ctx.stroke();
    // Glowing arched castle windows
    ctx.fillStyle = '#FFF5B8';
    ctx.beginPath();
    ctx.arc(tx, ty + 34, tw * 0.19, Math.PI, 0);
    ctx.lineTo(tx + tw * 0.19, ty + 52);
    ctx.lineTo(tx - tw * 0.19, ty + 52);
    ctx.closePath();
    ctx.fill();
    // Pennant flag fluttering on spire top
    ctx.fillStyle = '#FFE484';
    ctx.beginPath();
    ctx.moveTo(tx, ty - tw * 1.42);
    ctx.lineTo(tx + 24, ty - tw * 1.32 + Math.sin(t * 10 + tx) * 5);
    ctx.lineTo(tx, ty - tw * 1.22);
    ctx.closePath();
    ctx.fill();
  }

  // Golden castle gate arch
  ctx.fillStyle = '#FFF2A6';
  ctx.shadowColor = '#FFD970';
  ctx.shadowBlur = 22;
  ctx.beginPath();
  ctx.arc(0, 32, 30, Math.PI, 0);
  ctx.lineTo(30, 68);
  ctx.lineTo(-30, 68);
  ctx.closePath();
  ctx.fill();
  ctx.shadowBlur = 0;

  // Floating luminous white-lavender cloud island cradling the castle base
  const cloudPuffs = [
    [-168, 74, 58], [-102, 86, 74], [-28, 92, 82], [44, 90, 78], [116, 84, 68], [172, 72, 54],
  ];
  for (const [px, py, r] of cloudPuffs) {
    const cg = ctx.createRadialGradient(px, py - r * 0.25, 8, px, py, r);
    cg.addColorStop(0, '#FFFFFF');
    cg.addColorStop(0.65, 'rgba(232,226,255,0.94)');
    cg.addColorStop(1, 'rgba(168,196,255,0)');
    ctx.fillStyle = cg;
    ctx.beginPath(); ctx.arc(px, py, r, 0, Math.PI * 2); ctx.fill();
  }
  ctx.restore();

  // Glowing fairy butterflies fluttering around the castle
  for (const bf of butterflies) {
    const a = bf.a0 + t * bf.spd * 2.5;
    const bx = cx + Math.cos(a) * bf.rad * entry;
    const by = cy - 40 + Math.sin(a) * bf.rad * 0.72 * entry;
    const flap = 0.35 + 0.65 * Math.abs(Math.sin(t * 18 + bf.a0));
    ctx.save();
    ctx.translate(bx, by);
    ctx.rotate(Math.atan2(Math.cos(a), -Math.sin(a)) * 0.25);
    ctx.fillStyle = bf.col;
    ctx.shadowColor = bf.col;
    ctx.shadowBlur = 12;
    ctx.beginPath(); ctx.ellipse(-bf.s * 0.55 * flap, -bf.s * 0.2, bf.s * 0.65 * flap, bf.s * 0.45, -0.3, 0, Math.PI * 2); ctx.fill();
    ctx.beginPath(); ctx.ellipse(bf.s * 0.55 * flap, -bf.s * 0.2, bf.s * 0.65 * flap, bf.s * 0.45, 0.3, 0, Math.PI * 2); ctx.fill();
    ctx.fillStyle = '#FFFFFF';
    ctx.beginPath(); ctx.arc(0, 0, 2.4, 0, Math.PI * 2); ctx.fill();
    ctx.restore();
  }
  ctx.restore();
}

// =========================================================================
// 4. SIÊU XE THỂ THAO NEON — Cyber Hypercar diagonal drift, laser lights & speed streaks
// =========================================================================
function renderSupercar(ctx, t) {
  const env = envelope(t);
  ctx.save();
  ctx.globalAlpha = env;

  // Drift trajectory: enters bottom-left -> power-drifts center (0.28..0.72) -> blasts out top-right!
  let px, py, rot, sc;
  if (t < 0.28) {
    const p = easeOutCubic(t / 0.28);
    px = lerp(-240, W * 0.48, p);
    py = lerp(H * 0.80, H * 0.54, p);
    rot = lerp(-0.28, -0.10, p);
    sc = lerp(0.68, 1.05, p);
  } else if (t < 0.72) {
    const p = (t - 0.28) / 0.44;
    px = W * 0.48 + Math.sin(p * Math.PI * 2) * 18;
    py = H * 0.54 + Math.cos(p * Math.PI * 4) * 6;
    rot = -0.10 + Math.sin(p * Math.PI * 2) * 0.04;
    sc = 1.05 + 0.04 * Math.sin(p * Math.PI);
  } else {
    const p = easeInOutCubic((t - 0.72) / 0.28);
    px = lerp(W * 0.48, W + 320, p);
    py = lerp(H * 0.54, H * 0.26, p);
    rot = lerp(-0.10, -0.26, p);
    sc = lerp(1.05, 1.22, p);
  }

  // Diagonal neon speed-lines & tire fire trails
  for (let k = 0; k < 14; k++) {
    const prog = (t * 2.6 + k * 0.07) % 1;
    const lx = lerp(-120, W + 160, prog);
    const ly = H * (0.34 + (k % 7) * 0.075) - (lx - W * 0.5) * 0.22;
    const sg = ctx.createLinearGradient(lx, ly, lx - 160, ly + 36);
    sg.addColorStop(0, k % 2 === 0 ? 'rgba(64,238,255,0.92)' : 'rgba(255,66,184,0.88)');
    sg.addColorStop(1, 'rgba(0,0,0,0)');
    ctx.strokeStyle = sg;
    ctx.lineWidth = 3.5;
    ctx.beginPath(); ctx.moveTo(lx, ly); ctx.lineTo(lx - 160, ly + 36); ctx.stroke();
  }

  ctx.save();
  ctx.translate(px, py);
  ctx.rotate(rot);
  ctx.scale(sc, sc);

  // Underglow cyber pulse beneath car
  drawGlowDot(ctx, 0, 56, 230, 'rgba(34,232,255,0.72)', 'rgba(186,62,255,0.32)', 0.95);

  // Twin rear nitro exhaust flames
  const flameLen = 85 + Math.sin(t * 60) * 32;
  const fg = ctx.createLinearGradient(-208, 22, -208 - flameLen, 22);
  fg.addColorStop(0, '#FFFFFF');
  fg.addColorStop(0.35, '#4CEEFF');
  fg.addColorStop(0.75, '#FF3CA6');
  fg.addColorStop(1, 'rgba(255,60,166,0)');
  ctx.fillStyle = fg;
  ctx.beginPath();
  ctx.moveTo(-195, 10); ctx.lineTo(-195 - flameLen, 22); ctx.lineTo(-195, 36); ctx.closePath();
  ctx.fill();

  // Twin front laser headlight beams
  const lg = ctx.createLinearGradient(195, 6, 460, -28);
  lg.addColorStop(0, 'rgba(235,252,255,0.95)');
  lg.addColorStop(0.5, 'rgba(72,226,255,0.42)');
  lg.addColorStop(1, 'rgba(72,226,255,0)');
  ctx.fillStyle = lg;
  ctx.beginPath();
  ctx.moveTo(195, -4); ctx.lineTo(460, -68); ctx.lineTo(460, 48); ctx.lineTo(195, 22); ctx.closePath();
  ctx.fill();

  // Sleek Hypercar Body (metallic deep violet -> electric cyan-gold trim)
  const bodyG = ctx.createLinearGradient(-210, -78, 210, 48);
  bodyG.addColorStop(0, '#1C0D38');
  bodyG.addColorStop(0.45, '#5928B8');
  bodyG.addColorStop(0.8, '#26A8E8');
  bodyG.addColorStop(1, '#120A28');
  ctx.fillStyle = bodyG;
  ctx.strokeStyle = '#6CF2FF';
  ctx.lineWidth = 4;
  ctx.shadowColor = '#3BE8FF';
  ctx.shadowBlur = 22;
  ctx.beginPath();
  ctx.moveTo(-210, 28);
  ctx.lineTo(-200, -16);
  ctx.lineTo(-132, -26);
  ctx.quadraticCurveTo(-56, -86, 48, -74); // aerodynamic cockpit canopy
  ctx.lineTo(148, -22);
  ctx.quadraticCurveTo(214, -10, 216, 28);
  ctx.lineTo(196, 42);
  ctx.lineTo(-196, 42);
  ctx.closePath();
  ctx.fill(); ctx.stroke();

  // Rear carbon wing spoiler
  ctx.fillStyle = '#FF3FA4';
  ctx.beginPath();
  ctx.moveTo(-202, -16); ctx.lineTo(-228, -56); ctx.lineTo(-170, -52); ctx.lineTo(-172, -22); ctx.closePath();
  ctx.fill();

  // Iridescent windshield glass
  const glassG = ctx.createLinearGradient(-85, -72, 90, -18);
  glassG.addColorStop(0, '#C4F7FF');
  glassG.addColorStop(0.5, '#68A8FF');
  glassG.addColorStop(1, '#2D1A5E');
  ctx.fillStyle = glassG;
  ctx.beginPath();
  ctx.moveTo(-98, -24);
  ctx.quadraticCurveTo(-36, -68, 42, -62);
  ctx.lineTo(106, -24);
  ctx.closePath();
  ctx.fill();

  // Glowing gold side accent & headlights
  ctx.strokeStyle = '#FFD966';
  ctx.lineWidth = 3.5;
  ctx.beginPath(); ctx.moveTo(-140, 8); ctx.lineTo(165, 2); ctx.stroke();
  ctx.fillStyle = '#FFFFFF';
  ctx.beginPath(); ctx.ellipse(196, 6, 16, 7, -0.1, 0, Math.PI * 2); ctx.fill();
  ctx.fillStyle = '#FF2A6D';
  ctx.beginPath(); ctx.roundRect(-204, -6, 22, 10, 4); ctx.fill();

  // Spinning Neon Alloy Wheels
  for (const wx of [-126, 128]) {
    ctx.save();
    ctx.translate(wx, 40);
    ctx.fillStyle = '#0D0818';
    ctx.strokeStyle = '#5CF2FF';
    ctx.lineWidth = 5;
    ctx.beginPath(); ctx.arc(0, 0, 38, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
    ctx.rotate(t * 28);
    ctx.strokeStyle = '#FFD970';
    ctx.lineWidth = 3.2;
    for (let sp = 0; sp < 5; sp++) {
      const a = (sp * Math.PI * 2) / 5;
      ctx.beginPath(); ctx.moveTo(0, 0); ctx.lineTo(Math.cos(a) * 26, Math.sin(a) * 26); ctx.stroke();
    }
    ctx.fillStyle = '#FFFFFF';
    ctx.beginPath(); ctx.arc(0, 0, 7, 0, Math.PI * 2); ctx.fill();
    ctx.restore();
  }
  ctx.restore();
  ctx.restore();
}

// =========================================================================
// 5. DU THUYỀN HOÀNG GIA — Golden-white luxury yacht slicing cyan neon ocean waves
// =========================================================================
function renderYacht(ctx, t) {
  const env = envelope(t);
  ctx.save();
  ctx.globalAlpha = env;

  // Yacht glides grandly right -> center showcase -> left
  let yx;
  if (t < 0.25) yx = lerp(W + 260, W * 0.50, easeOutCubic(t / 0.25));
  else if (t < 0.78) yx = W * 0.50 - (t - 0.25) * 45;
  else yx = lerp(W * 0.50 - 24, -300, easeInOutCubic((t - 0.78) / 0.22));
  const yy = H * 0.58 + Math.sin(t * 4.5) * 10;

  // Luminous turquoise ocean waves ONLY along lower strip (upper Live Room 100% clear!)
  const waveRise = easeOutCubic(clamp(t / 0.20));
  const wyOff = (1 - waveRise) * 200;
  for (let l = 0; l < 2; l++) {
    const wg = ctx.createLinearGradient(0, H * 0.64 + wyOff, 0, H * 0.88 + wyOff);
    wg.addColorStop(0, l === 0 ? 'rgba(64,232,255,0.78)' : 'rgba(28,158,238,0.88)');
    wg.addColorStop(1, 'rgba(10,48,118,0)');
    ctx.fillStyle = wg;
    ctx.beginPath();
    ctx.moveTo(0, H * 0.90 + wyOff);
    for (let x = 0; x <= W; x += 24) {
      const y = H * (0.67 + l * 0.04) + wyOff + Math.sin(x * 0.018 + t * (4.2 + l * 1.4) + l) * 16;
      ctx.lineTo(x, y);
    }
    ctx.lineTo(W, H * 0.90 + wyOff);
    ctx.closePath();
    ctx.fill();
  }

  // Luxury Multi-Deck Royal Yacht
  ctx.save();
  ctx.translate(yx, yy);
  ctx.rotate(Math.sin(t * 4.5) * 0.025);
  drawGlowDot(ctx, 0, -20, 260, 'rgba(255,236,172,0.52)', 'rgba(68,220,255,0.20)', 0.92);

  // Upper royal golden sun-deck & radar arch
  ctx.fillStyle = '#FFF9EC';
  ctx.strokeStyle = '#FFD166';
  ctx.lineWidth = 3;
  ctx.beginPath();
  ctx.moveTo(-64, -84); ctx.lineTo(96, -84); ctx.lineTo(132, -46); ctx.lineTo(-104, -46); ctx.closePath();
  ctx.fill(); ctx.stroke();
  // Radar mast + crown beacon
  ctx.strokeStyle = '#FFE484';
  ctx.lineWidth = 4;
  ctx.beginPath(); ctx.moveTo(22, -84); ctx.lineTo(46, -134); ctx.lineTo(64, -84); ctx.stroke();
  drawGlowDot(ctx, 46, -138, 28, '#FFFFFF', '#FFD966', 0.8 + 0.2 * Math.sin(t * 14));

  // Mid panoramic glass lounge deck
  ctx.fillStyle = '#FFFFFF';
  ctx.beginPath();
  ctx.moveTo(-142, -46); ctx.lineTo(156, -46); ctx.lineTo(188, 0); ctx.lineTo(-180, 0); ctx.closePath();
  ctx.fill(); ctx.stroke();
  // Illuminated warm gold cabin windows
  const winG = ctx.createLinearGradient(-130, -34, 140, -10);
  winG.addColorStop(0, '#FFE999');
  winG.addColorStop(0.5, '#6AEBFF');
  winG.addColorStop(1, '#FFD166');
  ctx.fillStyle = winG;
  ctx.beginPath(); ctx.roundRect(-124, -36, 256, 22, 10); ctx.fill();

  // Sweeping sharp-bow Royal Yacht Hull (pearl white + royal gold + sapphire waterline)
  const hullG = ctx.createLinearGradient(-240, 0, 220, 68);
  hullG.addColorStop(0, '#FFFFFF');
  hullG.addColorStop(0.65, '#E4F4FF');
  hullG.addColorStop(1, '#B4D8FF');
  ctx.fillStyle = hullG;
  ctx.strokeStyle = '#FFD166';
  ctx.lineWidth = 3.5;
  ctx.beginPath();
  ctx.moveTo(-252, -4);
  ctx.lineTo(222, -4);
  ctx.lineTo(206, 62);
  ctx.lineTo(-174, 62);
  ctx.quadraticCurveTo(-222, 40, -252, -4);
  ctx.closePath();
  ctx.fill(); ctx.stroke();

  // Golden royal trim stripe & glowing portholes
  ctx.strokeStyle = '#F5B841';
  ctx.lineWidth = 5;
  ctx.beginPath(); ctx.moveTo(-226, 18); ctx.lineTo(212, 18); ctx.stroke();
  ctx.fillStyle = '#FFF5B8';
  for (let p = -110; p <= 140; p += 50) {
    ctx.beginPath(); ctx.arc(p, 36, 7.5, 0, Math.PI * 2); ctx.fill();
  }

  // Sparkling bow spray foam & deck celebration sparks
  for (let k = 0; k < 12; k++) {
    const sp = (t * 3.0 + k * 0.08) % 1;
    const fx = -238 + sp * 95;
    const fy = 44 - Math.sin(sp * Math.PI) * (35 + (k % 3) * 18);
    drawGlowDot(ctx, fx, fy, 14 * (1 - sp * 0.4), '#FFFFFF', 'rgba(130,242,255,0.65)', 1 - sp);
  }
  ctx.restore();

  // Festive champagne golden sparkles bursting above the yacht deck
  for (let s = 0; s < 16; s++) {
    const r = rng(8500 + s * 23);
    const p = (t * 1.6 + r()) % 1;
    const sx = yx + (r() - 0.5) * 340;
    const sy = yy - 70 - p * 230;
    ctx.fillStyle = s % 2 === 0 ? '#FFE68A' : '#8CF2FF';
    ctx.globalAlpha = env * Math.sin(p * Math.PI);
    drawStar4(ctx, sx, sy, 10 + (s % 4) * 3, t * 4 + s);
  }
  ctx.restore();
}

// =========================================================================
// 6. RỒNG ÁNH SÁNG VŨ TRỤ — Luminous Golden-Jade Dragon coiling around cosmic pearl
// =========================================================================
function renderLightDragon(ctx, t) {
  const env = envelope(t);
  const cx = W * 0.5, cy = H * 0.48;
  ctx.save();
  ctx.globalAlpha = env;

  // Radiant Sacred Dragon Energy Pearl pulsing at center
  const pearlScale = easeOutBack(clamp(t / 0.20)) * (1 + 0.08 * Math.sin(t * 12));
  drawGlowDot(ctx, cx, cy, 175 * pearlScale, '#FFFFFF', 'rgba(72,240,255,0.52)', 0.95);
  const pearlG = ctx.createRadialGradient(cx - 12, cy - 12, 4, cx, cy, 44 * pearlScale);
  pearlG.addColorStop(0, '#FFFFFF');
  pearlG.addColorStop(0.45, '#86F6FF');
  pearlG.addColorStop(1, '#FFD54F');
  ctx.fillStyle = pearlG;
  ctx.beginPath(); ctx.arc(cx, cy, 42 * pearlScale, 0, Math.PI * 2); ctx.fill();

  // Expanding shockwave energy rings from the dragon pearl
  for (let r = 0; r < 2; r++) {
    const rp = (t * 1.8 + r * 0.5) % 1;
    ctx.strokeStyle = 'rgba(255,224,125,' + ((1 - rp) * 0.72).toFixed(3) + ')';
    ctx.lineWidth = 4 * (1 - rp * 0.5);
    ctx.beginPath(); ctx.arc(cx, cy, 50 + rp * 270, 0, Math.PI * 2); ctx.stroke();
  }

  // Coiling Luminous Golden-Jade Eastern Dragon (58 articulated overlapping scale segments!)
  const segCount = 58;
  const pts = [];
  for (let i = 0; i < segCount; i++) {
    const u = i / (segCount - 1); // 0 = head, 1 = tail tip
    const phase = t * 5.8 - u * 4.4;
    const rad = lerp(215, 255, Math.sin(u * Math.PI)) * (0.85 + 0.15 * Math.sin(phase * 0.5));
    const x = cx + Math.cos(phase) * rad + Math.sin(phase * 2.0) * 42;
    const y = cy + Math.sin(phase) * rad * 1.18 + Math.cos(u * 4.0 - t * 3.0) * 55;
    pts.push({ x, y, u });
  }

  // Draw from tail -> head so head overlaps cleanly on top!
  for (let i = segCount - 1; i >= 1; i--) {
    const p = pts[i];
    const prev = pts[i - 1];
    const ang = Math.atan2(prev.y - p.y, prev.x - p.x);
    const radius = lerp(34, 6, Math.pow(p.u, 0.85));

    ctx.save();
    ctx.translate(p.x, p.y);
    ctx.rotate(ang);

    // Outer luminous golden-cyan energy aura
    if (i % 3 === 0) {
      drawGlowDot(ctx, 0, 0, radius * 2.4, 'rgba(255,228,128,0.48)', 'rgba(64,235,255,0.18)', 0.9);
    }

    // Dragon scale body segment
    const sg = ctx.createRadialGradient(0, -radius * 0.3, 2, 0, 0, radius);
    sg.addColorStop(0, '#FFFCE0');
    sg.addColorStop(0.45, i % 4 === 0 ? '#68F6FF' : '#FFD24C');
    sg.addColorStop(1, '#D97706');
    ctx.fillStyle = sg;
    ctx.strokeStyle = 'rgba(255,250,210,0.9)';
    ctx.lineWidth = 1.8;
    ctx.beginPath();
    ctx.ellipse(0, 0, radius * 1.18, radius, 0, 0, Math.PI * 2);
    ctx.fill(); ctx.stroke();

    // Glowing dorsal flame fins along back
    if (i % 2 === 0 && i < segCount - 4) {
      ctx.fillStyle = i % 4 === 0 ? '#62F4FF' : '#FF8A3D';
      ctx.beginPath();
      ctx.moveTo(-radius * 0.4, -radius * 0.8);
      ctx.lineTo(-radius * 1.35, -radius * 1.75);
      ctx.lineTo(radius * 0.45, -radius * 0.85);
      ctx.closePath();
      ctx.fill();
    }
    ctx.restore();
  }

  // Majestic Sculpted Dragon Head (at pts[0])
  const head = pts[0], neck = pts[1];
  const hAng = Math.atan2(head.y - neck.y, head.x - neck.x);
  ctx.save();
  ctx.translate(head.x, head.y);
  ctx.rotate(hAng);
  drawGlowDot(ctx, 10, 0, 110, 'rgba(255,244,175,0.85)', 'rgba(82,238,255,0.35)', 1);

  // Flowing luminous whiskers
  ctx.strokeStyle = '#9BF8FF';
  ctx.lineWidth = 3.5;
  ctx.shadowColor = '#60F2FF';
  ctx.shadowBlur = 14;
  for (const dir of [-1, 1]) {
    ctx.beginPath();
    ctx.moveTo(28, dir * 14);
    ctx.bezierCurveTo(64, dir * 48, 22, dir * 92, -32, dir * (78 + Math.sin(t * 14) * 14));
    ctx.stroke();
  }
  // Golden antlers / horns
  ctx.strokeStyle = '#FFF3B0';
  ctx.lineWidth = 5;
  for (const dir of [-1, 1]) {
    ctx.beginPath();
    ctx.moveTo(-12, dir * 18);
    ctx.lineTo(-56, dir * 56);
    ctx.moveTo(-34, dir * 36);
    ctx.lineTo(-30, dir * 64);
    ctx.stroke();
  }
  // Sculpted dragon snout & mane
  const hg = ctx.createLinearGradient(-34, -34, 54, 34);
  hg.addColorStop(0, '#FFF8CC');
  hg.addColorStop(0.5, '#FFD048');
  hg.addColorStop(1, '#E07A16');
  ctx.fillStyle = hg;
  ctx.strokeStyle = '#FFFFFF';
  ctx.lineWidth = 2.6;
  ctx.beginPath();
  ctx.moveTo(-34, -26);
  ctx.lineTo(14, -24);
  ctx.lineTo(54, -10);
  ctx.lineTo(58, 8);
  ctx.lineTo(18, 24);
  ctx.lineTo(-34, 26);
  ctx.closePath();
  ctx.fill(); ctx.stroke();
  // Fierce glowing cyan-white dragon eye
  ctx.fillStyle = '#5CF8FF';
  ctx.beginPath(); ctx.ellipse(8, -10, 9, 5, -0.2, 0, Math.PI * 2); ctx.fill();
  ctx.fillStyle = '#FFFFFF';
  ctx.beginPath(); ctx.arc(10, -10, 3.2, 0, Math.PI * 2); ctx.fill();
  ctx.restore();
  ctx.restore();
}

const RENDERERS = {
  hoiuc_muathu: renderMemory,
  chuyendoita: renderLoveStory,
  thienduong_cotich: renderFairyCastle,
  sieuxe_neon: renderSupercar,
  duthuyen_hoanggia: renderYacht,
  rong_anhsang: renderLightDragon,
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
            outBuf[li] = img[si]; outBuf[li + 1] = img[si + 1]; outBuf[li + 2] = img[si + 2]; outBuf[li + 3] = 255;
            outBuf[ri] = a; outBuf[ri + 1] = a; outBuf[ri + 2] = a; outBuf[ri + 3] = 255;
          } else {
            outBuf[li] = 0; outBuf[li + 1] = 0; outBuf[li + 2] = 0; outBuf[li + 3] = 255;
            outBuf[ri] = 0; outBuf[ri + 1] = 0; outBuf[ri + 2] = 0; outBuf[ri + 3] = 255;
          }
        }
      }

      const rgb24 = new Uint8Array(W * 2 * H * 3);
      for (let p = 0, q = 0; p < outBuf.length; p += 4, q += 3) {
        rgb24[q] = outBuf[p]; rgb24[q + 1] = outBuf[p + 1]; rgb24[q + 2] = outBuf[p + 2];
      }
      await fetch('/frame?code=' + gift.code + '&f=' + f, {
        method: 'POST',
        headers: { 'Content-Type': 'application/octet-stream' },
        body: rgb24,
      });

      if (PREVIEW_ENABLED && f === Math.floor(totalFrames * 0.48)) {
        const col = gIdx % 3;
        const row = Math.floor(gIdx / 3);
        const ox = col * 360, oy = row * 640;
        const bg = shCtx.createLinearGradient(ox, oy, ox, oy + 640);
        bg.addColorStop(0, '#1B1130'); bg.addColorStop(1, '#0B0714');
        shCtx.fillStyle = bg; shCtx.fillRect(ox, oy, 360, 640);
        shCtx.fillStyle = 'rgba(255,255,255,0.12)';
        shCtx.beginPath(); shCtx.arc(ox + 180, oy + 125, 34, 0, Math.PI * 2); shCtx.fill();
        for (let k = 0; k < 4; k++) {
          shCtx.beginPath(); shCtx.arc(ox + 60 + k * 80, oy + 225, 22, 0, Math.PI * 2); shCtx.fill();
        }
        for (let k = 0; k < 3; k++) {
          shCtx.fillStyle = 'rgba(255,255,255,0.10)';
          shCtx.fillRect(ox + 16, oy + 495 + k * 28, 195 - k * 24, 18);
        }
        shCtx.drawImage(src, ox, oy, 360, 640);
        shCtx.fillStyle = 'rgba(10,6,20,0.72)';
        shCtx.fillRect(ox + 8, oy + 8, 344, 30);
        shCtx.fillStyle = '#FFD978';
        shCtx.font = 'bold 14px sans-serif';
        shCtx.fillText(gift.name + ' (' + gift.code + ')', ox + 14, oy + 28);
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
          '-y', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', `${W * 2}x${H}`, '-r', String(FPS), '-i', 'pipe:0',
          '-c:v', 'libx264', '-preset', 'medium', '-crf', '24', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', '-an',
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
          activeFfmpeg.stdin.once('drain', () => { res.writeHead(200); res.end('ok'); });
        } else {
          res.writeHead(200); res.end('ok');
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
          await runFfmpeg([
            '-y', '-i', outHigh,
            '-filter_complex',
            `[0:v]crop=${W}:${H}:0:0,scale=${MID_W}:${MID_H}:flags=lanczos[rgb];` +
              `[0:v]crop=${W}:${H}:${W}:0,scale=${MID_W}:${MID_H}:flags=lanczos[alp];` +
              `[rgb][alp]hstack=inputs=2[out]`,
            '-map', '[out]', '-c:v', 'libx264', '-preset', 'medium', '-crf', '26',
            '-pix_fmt', 'yuv420p', '-movflags', '+faststart', '-an', outMid,
          ]);
          copyFileSync(outHigh, path.join(SERVER_VIDEO_DIR, `${code}_1080.mp4`));
          copyFileSync(outMid, path.join(SERVER_VIDEO_DIR, `${code}_720.mp4`));
          const highBytes = statSync(outHigh).size;
          const midBytes = statSync(outMid).size;
          results.push({ code, highBytes, midBytes });
          console.log(
            `  [OK] ${code.padEnd(18)} 1080=${(highBytes / 1024).toFixed(0).padStart(5)} KB  ` +
              `720=${(midBytes / 1024).toFixed(0).padStart(4)} KB  (Split-Alpha VAP)`,
          );
          res.writeHead(200);
          res.end('ok');
        })
        .catch((e) => { res.writeHead(500); res.end(String(e)); rejectAll(e); });
      return;
    }

    if (req.method === 'POST' && u.pathname === '/preview') {
      const chunks = [];
      req.on('data', (c) => chunks.push(c));
      req.on('end', () => {
        mkdirSync(path.dirname(previewArg), { recursive: true });
        writeFileSync(previewArg, Buffer.concat(chunks));
        console.log(`  [QA] Wave 2 preview saved -> ${previewArg}`);
        res.writeHead(200); res.end('ok');
      });
      return;
    }

    if (req.method === 'POST' && u.pathname === '/all-done') {
      res.writeHead(200); res.end('ok'); resolveAll(); return;
    }

    if (req.method === 'POST' && u.pathname === '/error') {
      const chunks = [];
      req.on('data', (c) => chunks.push(c));
      req.on('end', () => {
        res.writeHead(200); res.end('ok');
        rejectAll(new Error(Buffer.concat(chunks).toString('utf8')));
      });
      return;
    }
    res.writeHead(404); res.end();
  });

  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const { port } = server.address();
  console.log(`Rendering 6 Wave 2 Split-Alpha VAP Gifts via Chrome...`);

  const chrome = spawn(
    chromePath,
    [
      '--headless=new', '--disable-gpu', '--no-sandbox',
      '--disable-background-timer-throttling', '--disable-renderer-backgrounding',
      '--autoplay-policy=no-user-gesture-required',
      `http://127.0.0.1:${port}/`,
    ],
    { stdio: ['ignore', 'ignore', 'pipe'] },
  );

  try {
    await allDone;
    console.log('\nExact Wave 2 byte table for backend/src/db/seed.ts:');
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
