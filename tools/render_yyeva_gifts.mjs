#!/usr/bin/env node
/**
 * DNK Radio v6.3 — Industry-Standard YYEVA Alpha-Separated MP4 Generator (24 FPS + 9:16 Safe Zone)
 *
 * Strictly complies with the TikTok LIVE / Bigo Live / YYEVA Virtual Gifting Pipeline:
 *  - Frame rate: 24 FPS (15–24 fps industry ceiling, keeps files compact & GPU-friendly).
 *  - Virtual Gift Ladder (16 YYEVA gifts across 3 tiers):
 *      * Small Tier  (4 gifts, 3.0–4.5s, 512×512 or 750×750, target < 500 KB)
 *      * Medium Tier (5 gifts, 5.5–6.0s, 750×1334 high / 540×960 mid, target < 1.5 MB)
 *      * Luxury Tier (7 gifts, 6.5–8.0s, 750×1334 high / 540×960 mid, target < 2.5 MB)
 *  - Strict 9:16 Livestream Safe Zone (Medium & Luxury):
 *      * Top    12% excluded (DJ host bar + viewer count)
 *      * Bottom 34% excluded (live chat comments + action bar + gift tray)
 *      * Right  12% excluded (floating hearts + right utility column)
 *      * Hero Safe Box: x ∈ [0.04..0.88] (cx = 0.46*W), y ∈ [0.12..0.66] (cy = 0.39*H)
 *  - Exact FFmpeg YYEVA filtergraph:
 *      * Side-by-side `[RGB | Alpha]` via `hstack=inputs=2:shortest=1`
 *      * `setsar=1`, even pixel dimensions, `-pix_fmt yuv420p`, `-movflags +faststart`
 *  - Clean alpha = 0 on first/last frames so overlays never hard-cut or leave ghosts.
 *  - Outputs a 4×4 Safe-Zone QA Contact Sheet (`--preview=<path.png>`) with dashed
 *    Safe Zone & Exclusion guides for visual verification.
 *
 * Usage:
 *   node tools/render_yyeva_gifts.mjs --preview="C:/path/to/yyeva_safezone_qa.png"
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
const FPS = 24;

// Even-dimension specs per Virtual Gift Ladder Tier
const GIFTS = [
  // ---- Small Tier (< 500 KB, 512×512 or 750×750, 3.0–4.5s) ----
  { code: 'hoahong', name: 'Bông Hồng Đỏ', tier: 'small', durationSec: 3.0, w: 512, h: 512, midW: 384, midH: 384, crfH: 24, crfM: 26 },
  { code: 'timbay', name: 'Chùm Tim Bay', tier: 'small', durationSec: 3.5, w: 512, h: 512, midW: 384, midH: 384, crfH: 24, crfM: 26 },
  { code: 'bongbay_tinhyeu', name: 'Bóng Bay Tình Yêu', tier: 'small', durationSec: 4.0, w: 512, h: 512, midW: 384, midH: 384, crfH: 24, crfM: 26 },
  { code: 'hopnhan_nho', name: 'Hộp Nhẫn Lấp Lánh', tier: 'small', durationSec: 4.5, w: 750, h: 750, midW: 512, midH: 512, crfH: 24, crfM: 26 },
  { code: 'tang_hoa', name: 'Dâng Hoa Nguyệt Quế', tier: 'small', durationSec: 4.5, w: 512, h: 512, midW: 384, midH: 384, crfH: 24, crfM: 26 },
  { code: 'hoa_anh_dao', name: 'Hoa Anh Đào Bay', tier: 'small', durationSec: 4.5, w: 512, h: 512, midW: 384, midH: 384, crfH: 24, crfM: 26 },

  // ---- Medium Tier (< 1.5 MB, 750×1334 high / 540×960 mid, 5.5–6.0s, Strict Safe Zone) ----
  { code: 'canhdong_gio', name: 'Cánh Đồng Hoa Gió', tier: 'medium', durationSec: 5.5, w: 750, h: 1334, midW: 540, midH: 960, crfH: 25, crfM: 27 },
  { code: 'mua_saobang', name: 'Cơn Mưa Ký Ức', tier: 'medium', durationSec: 5.5, w: 750, h: 1334, midW: 540, midH: 960, crfH: 25, crfM: 27 },
  { code: 'hoiuc_muathu', name: 'Hồi Ức Mùa Thu', tier: 'medium', durationSec: 6.0, w: 750, h: 1334, midW: 540, midH: 960, crfH: 25, crfM: 27 },
  { code: 'capdoi_tinhyeu', name: 'Đôi Uyên Ương', tier: 'medium', durationSec: 6.0, w: 750, h: 1334, midW: 540, midH: 960, crfH: 24, crfM: 26 },
  { code: 'chuyendoita', name: 'Chuyện Đôi Ta', tier: 'medium', durationSec: 6.0, w: 750, h: 1334, midW: 540, midH: 960, crfH: 24, crfM: 26 },
  { code: 'soi_trang', name: 'Soi Trăng Sáng', tier: 'medium', durationSec: 6.0, w: 750, h: 1334, midW: 540, midH: 960, crfH: 24, crfM: 26 },

  // ---- Big / Luxury Tier (< 2.5 MB, 750×1334 high / 540×960 mid, 6.5–8.0s, Strict Safe Zone) ----
  { code: 'phaohoa_ruc_ro', name: 'Đại Tiệc Pháo Hoa', tier: 'luxury', durationSec: 6.5, w: 750, h: 1334, midW: 540, midH: 960, crfH: 24, crfM: 26 },
  { code: 'totinh_langman', name: 'Lời Tỏ Tình Ngọt Ngào', tier: 'luxury', durationSec: 7.0, w: 750, h: 1334, midW: 540, midH: 960, crfH: 24, crfM: 26 },
  { code: 'thienduong_cotich', name: 'Thiên Đường Cổ Tích', tier: 'luxury', durationSec: 7.5, w: 750, h: 1334, midW: 540, midH: 960, crfH: 24, crfM: 26 },
  { code: 'sieuxe_neon', name: 'Siêu Xe Thể Thao Neon', tier: 'luxury', durationSec: 7.0, w: 750, h: 1334, midW: 540, midH: 960, crfH: 24, crfM: 26 },
  { code: 'vutru_nganha', name: 'Dải Ngân Hà Vũ Trụ', tier: 'luxury', durationSec: 7.5, w: 750, h: 1334, midW: 540, midH: 960, crfH: 24, crfM: 26 },
  { code: 'duthuyen_hoanggia', name: 'Du Thuyền Hoàng Gia', tier: 'luxury', durationSec: 7.5, w: 750, h: 1334, midW: 540, midH: 960, crfH: 24, crfM: 26 },
  { code: 'rong_anhsang', name: 'Rồng Ánh Sáng Vũ Trụ', tier: 'luxury', durationSec: 8.0, w: 750, h: 1334, midW: 540, midH: 960, crfH: 24, crfM: 26 },
  { code: 'co_trang_mua', name: 'Vũ Khúc Cổ Trang', tier: 'luxury', durationSec: 7.5, w: 750, h: 1334, midW: 540, midH: 960, crfH: 24, crfM: 26 },
  { code: 'phao_dang', name: 'Pháo Đăng Trời', tier: 'luxury', durationSec: 7.5, w: 750, h: 1334, midW: 540, midH: 960, crfH: 24, crfM: 26 },
  { code: 'cau_vong_sao', name: 'Cầu Vồng Sao', tier: 'luxury', durationSec: 7.0, w: 750, h: 1334, midW: 540, midH: 960, crfH: 24, crfM: 26 },
  { code: 'den_long', name: 'Đèn Lồng Đêm Trăng', tier: 'luxury', durationSec: 8.0, w: 750, h: 1334, midW: 540, midH: 960, crfH: 24, crfM: 26 },
];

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
    child.stderr.on('data', (d) => (err += d));
    child.on('error', reject);
    child.on('close', (code) => (code === 0 ? resolve() : reject(new Error(`ffmpeg exited ${code}:\n${err.slice(-1400)}`))));
  });
}

// Codes to render, from `--only=a,b`. Empty string means "every gift".
// Declared at module scope because the page's script is built by
// `buildRendererHtml`, which runs before any per-run state exists.
const ONLY_ARG = process.argv.find((a) => a.startsWith('--only='))?.split('=')[1] ?? '';
const ONLY = ONLY_ARG.split(',').map((s) => s.trim()).filter(Boolean);

function buildRendererHtml(previewEnabled) {
  return `<!doctype html>
<html>
<head><meta charset="utf-8"><title>DNK YYEVA 24fps Safe-Zone Renderer</title></head>
<body style="margin:0;background:#000;">
<canvas id="src"></canvas>
<canvas id="sheet" width="${4 * 270}" height="${4 * 480}"></canvas>
<script>
const FPS = ${FPS};
// --only=a,b narrows the batch; rendered into the page so the browser loop and
// the Node driver agree on the same ordered subset.
const ONLY = ${JSON.stringify(ONLY)};
const GIFTS = ${JSON.stringify(GIFTS)}.filter((g) => ONLY.length === 0 || ONLY.includes(g.code));
const PREVIEW_ENABLED = ${previewEnabled ? 'true' : 'false'};

function rng(seed) {
  let s = seed | 0;
  return () => { s = (s * 1664525 + 1013904223) >>> 0; return s / 4294967296; };
}
const clamp = (v, a=0, b=1) => Math.max(a, Math.min(b, v));
const lerp = (a, b, t) => a + (b - a) * t;
const easeOutCubic = t => 1 - Math.pow(1 - clamp(t), 3);
const easeInOutCubic = t => { const x = clamp(t); return x < 0.5 ? 4*x*x*x : 1 - Math.pow(-2*x + 2, 3)/2; };
const easeOutBack = t => { const c1=1.70158, c3=c1+1, x=clamp(t)-1; return 1 + c3*x*x*x + c1*x*x; };

// 3-Act Envelope: 0.0 at t=0 and 0.0 at t=1 (zero ghosting / hard-cut on final frame!)
const envelope = t => {
  if (t <= 0.001 || t >= 0.999) return 0;
  if (t < 0.10) return easeOutCubic(t / 0.10);
  if (t > 0.86) return easeOutCubic((1 - t) / 0.14);
  return 1;
};

// Strict 9:16 Livestream Safe Zone (top 12%, bottom 34%, right 12%, left 4%)
function safeZone(W, H, isSquare) {
  if (isSquare) {
    return { left: W * 0.06, top: H * 0.06, right: W * 0.94, bottom: H * 0.94, cx: W * 0.50, cy: H * 0.50, sw: W * 0.88, sh: H * 0.88, u: Math.min(W, H) / 750 };
  }
  const left = W * 0.04, right = W * 0.88, top = H * 0.12, bottom = H * 0.66;
  return {
    left, right, top, bottom,
    cx: (left + right) * 0.5, // 0.46 * W (avoids right 12% heart column!)
    cy: (top + bottom) * 0.5, // 0.39 * H (avoids top 12% DJ bar & bottom 34% chat!)
    sw: right - left,         // 0.84 * W
    sh: bottom - top,         // 0.54 * H
    u: (right - left) / 630,  // normalized hero scale unit
  };
}

function drawHeart(ctx, cx, cy, s) {
  ctx.beginPath();
  ctx.moveTo(cx, cy + s * 0.85);
  ctx.bezierCurveTo(cx - s * 1.35, cy + s * 0.12, cx - s * 1.15, cy - s * 0.92, cx, cy - s * 0.28);
  ctx.bezierCurveTo(cx + s * 1.15, cy - s * 0.92, cx + s * 1.35, cy + s * 0.12, cx, cy + s * 0.85);
  ctx.closePath();
}

function drawStar4(ctx, cx, cy, r, rot=0) {
  ctx.save(); ctx.translate(cx, cy); ctx.rotate(rot);
  ctx.beginPath();
  for (let i = 0; i < 8; i++) {
    const a = (i * Math.PI) / 4, rad = i % 2 === 0 ? r : r * 0.24;
    if (i === 0) ctx.moveTo(Math.cos(a)*rad, Math.sin(a)*rad);
    else ctx.lineTo(Math.cos(a)*rad, Math.sin(a)*rad);
  }
  ctx.closePath(); ctx.fill(); ctx.restore();
}

function glow(ctx, x, y, r, cIn, cOut, a=1) {
  if (a <= 0.004 || r <= 0.4) return;
  const g = ctx.createRadialGradient(x, y, 0, x, y, r);
  g.addColorStop(0, cIn); g.addColorStop(0.4, cOut); g.addColorStop(1, 'rgba(0,0,0,0)');
  ctx.save(); ctx.globalAlpha = clamp(a); ctx.fillStyle = g;
  ctx.beginPath(); ctx.arc(x, y, r, 0, Math.PI * 2); ctx.fill(); ctx.restore();
}

function drawMaple(ctx, x, y, s, rot, col) {
  ctx.save(); ctx.translate(x, y); ctx.rotate(rot); ctx.fillStyle = col;
  ctx.beginPath();
  ctx.moveTo(0,-s); ctx.lineTo(s*.26,-s*.35); ctx.lineTo(s*.88,-s*.48); ctx.lineTo(s*.52,s*.05);
  ctx.lineTo(s*.85,s*.42); ctx.lineTo(s*.18,s*.36); ctx.lineTo(0,s*.78); ctx.lineTo(-s*.18,s*.36);
  ctx.lineTo(-s*.85,s*.42); ctx.lineTo(-s*.52,s*.05); ctx.lineTo(-s*.88,-s*.48); ctx.lineTo(-s*.26,-s*.35);
  ctx.closePath(); ctx.fill(); ctx.restore();
}

// =========================================================================
// SMALL TIER (4 Local Transparent Gifts: 512×512 & 750×750)
// =========================================================================
function renderRose(ctx, W, H, t, sz) {
  const env = envelope(t), e = easeOutBack(clamp(t / 0.25)), cx = sz.cx, cy = sz.cy, u = sz.u;
  ctx.save(); ctx.globalAlpha = env;
  glow(ctx, cx, cy - 30*u, 220*u*e, 'rgba(255,110,164,0.68)', 'rgba(255,40,104,0.18)', 1);
  ctx.translate(cx, cy); ctx.rotate(Math.sin(t * 5) * 0.08); ctx.scale(e, e);
  // Emerald stem & leaves
  ctx.strokeStyle = '#38C172'; ctx.lineWidth = 14*u; ctx.lineCap = 'round';
  ctx.beginPath(); ctx.moveTo(0, 18*u); ctx.quadraticCurveTo(18*u, 110*u, -10*u, 195*u); ctx.stroke();
  ctx.fillStyle = '#52DE89';
  ctx.beginPath(); ctx.ellipse(-52*u, 108*u, 48*u, 22*u, -0.45, 0, Math.PI*2); ctx.fill();
  ctx.beginPath(); ctx.ellipse(54*u, 128*u, 44*u, 20*u, 0.42, 0, Math.PI*2); ctx.fill();
  // Layered blooming crimson-rose petals
  const bloom = 0.85 + 0.18 * Math.sin(t * Math.PI);
  ctx.scale(bloom, bloom);
  for (let ring = 2; ring >= 0; ring--) {
    const cnt = ring === 2 ? 7 : (ring === 1 ? 5 : 4);
    const rad = (ring === 2 ? 74 : (ring === 1 ? 50 : 28)) * u;
    const col = ring === 2 ? '#C81D4E' : (ring === 1 ? '#FF3874' : '#FF85B3');
    for (let i = 0; i < cnt; i++) {
      const a = (i / cnt) * Math.PI * 2 + ring * 0.4 + t * 0.4;
      ctx.save(); ctx.translate(Math.cos(a)*rad*0.55, -44*u + Math.sin(a)*rad*0.48); ctx.rotate(a);
      ctx.fillStyle = col; ctx.strokeStyle = '#FFD1E3'; ctx.lineWidth = 2*u;
      ctx.beginPath(); ctx.ellipse(0, 0, rad*0.62, rad*0.46, 0, 0, Math.PI*2); ctx.fill(); ctx.stroke();
      ctx.restore();
    }
  }
  // Orbiting mini hearts & golden sparkles
  for (let i = 0; i < 6; i++) {
    const a = t * 4.5 + i * 1.05;
    ctx.fillStyle = i % 2 === 0 ? '#FFE28A' : '#FF85B8';
    drawStar4(ctx, Math.cos(a)*165*u, -30*u + Math.sin(a)*125*u, 16*u, a);
  }
  ctx.restore();
}

function renderHearts(ctx, W, H, t, sz) {
  const env = envelope(t), e = easeOutBack(clamp(t / 0.22)), cx = sz.cx, cy = sz.cy, u = sz.u;
  ctx.save(); ctx.globalAlpha = env;
  glow(ctx, cx, cy, 240*u*e, 'rgba(255,130,196,0.72)', 'rgba(255,50,130,0.18)', 1);
  // Hero pulsing twin crystal hearts
  const beat = 1 + 0.14 * Math.sin(t * 14);
  ctx.save(); ctx.translate(cx - 28*u, cy + 12*u); ctx.rotate(-0.18); ctx.scale(e*beat, e*beat);
  const g1 = ctx.createLinearGradient(0, -110*u, 0, 110*u);
  g1.addColorStop(0, '#FFF0F7'); g1.addColorStop(0.45, '#FF5AA8'); g1.addColorStop(1, '#E01A68');
  ctx.fillStyle = g1; ctx.strokeStyle = '#FFE39C'; ctx.lineWidth = 5*u;
  drawHeart(ctx, 0, 0, 118*u); ctx.fill(); ctx.stroke(); ctx.restore();

  ctx.save(); ctx.translate(cx + 68*u, cy - 38*u); ctx.rotate(0.22); ctx.scale(e*0.72*beat, e*0.72*beat);
  ctx.fillStyle = '#FF94C8'; ctx.strokeStyle = '#FFFFFF'; ctx.lineWidth = 4*u;
  drawHeart(ctx, 0, 0, 96*u); ctx.fill(); ctx.stroke(); ctx.restore();

  // Rising sparkling heart fountain
  const r = rng(102);
  for (let i = 0; i < 16; i++) {
    const p = (t * (1.2 + r()*0.8) + r()) % 1;
    const x = cx + (r() - 0.5) * 420 * u + Math.sin(p * 7 + i) * 28 * u;
    const y = lerp(sz.bottom - 30*u, sz.top + 30*u, p);
    ctx.save(); ctx.globalAlpha = env * Math.sin(p * Math.PI);
    ctx.fillStyle = i % 2 === 0 ? '#FF66B2' : '#FFE082';
    drawHeart(ctx, x, y, (14 + (i%4)*5) * u); ctx.fill(); ctx.restore();
  }
  ctx.restore();
}

function renderBalloons(ctx, W, H, t, sz) {
  const env = envelope(t), rise = easeOutBack(clamp(t / 0.25)), cx = sz.cx, cy = sz.cy, u = sz.u;
  ctx.save(); ctx.globalAlpha = env;
  const defs = [
    [-95, -45, 76, '#FF5C9E', '#FFB3D9'],
    [92, -32, 72, '#6CE4FF', '#D6F8FF'],
    [0, -92, 92, '#FFD166', '#FFF6CC'],
  ];
  for (const [dx, dy, rad, c1, c2] of defs) {
    const bx = cx + dx * u + Math.sin(t * 4 + dx) * 14 * u;
    const by = cy + lerp(220*u, dy*u, rise) + Math.cos(t * 3 + dy) * 10 * u;
    // Ribbon string
    ctx.strokeStyle = 'rgba(255,244,210,0.88)'; ctx.lineWidth = 3.5*u;
    ctx.beginPath(); ctx.moveTo(bx, by + rad*1.12*u);
    ctx.quadraticCurveTo(bx + Math.sin(t*6+dx)*24*u, by + rad*1.85*u, cx, cy + 215*u);
    ctx.stroke();
    // Glossy balloon body
    const bg = ctx.createRadialGradient(bx - rad*0.3*u, by - rad*0.35*u, 6*u, bx, by, rad*1.2*u);
    bg.addColorStop(0, '#FFFFFF'); bg.addColorStop(0.28, c2); bg.addColorStop(1, c1);
    ctx.fillStyle = bg; ctx.strokeStyle = 'rgba(255,255,255,0.85)'; ctx.lineWidth = 2.5*u;
    ctx.beginPath(); ctx.ellipse(bx, by, rad*0.92*u, rad*1.12*u, 0, 0, Math.PI*2); ctx.fill(); ctx.stroke();
  }
  // Golden bow tie at bottom knot
  ctx.fillStyle = '#FF4D94';
  drawHeart(ctx, cx, cy + 210*u, 28*u); ctx.fill();
  ctx.restore();
}

function renderRingBox(ctx, W, H, t, sz) {
  const env = envelope(t), e = easeOutBack(clamp(t / 0.22)), cx = sz.cx, cy = sz.cy, u = sz.u;
  const open = easeOutBack(clamp((t - 0.16) / 0.24));
  ctx.save(); ctx.globalAlpha = env;
  glow(ctx, cx, cy - 20*u, 270*u*e, 'rgba(175,240,255,0.75)', 'rgba(255,112,184,0.22)', 1);
  ctx.translate(cx, cy + 40*u); ctx.scale(e, e);
  // Velvet box base
  ctx.fillStyle = '#521442'; ctx.strokeStyle = '#FFD978'; ctx.lineWidth = 5*u;
  ctx.beginPath(); ctx.roundRect(-135*u, 18*u, 270*u, 118*u, 24*u); ctx.fill(); ctx.stroke();
  // Opening velvet lid
  ctx.save(); ctx.translate(0, 18*u); ctx.scale(1, lerp(0.2, 1.0, open));
  ctx.fillStyle = '#751D5E';
  ctx.beginPath(); ctx.roundRect(-135*u, -120*u, 270*u, 118*u, 24*u); ctx.fill(); ctx.stroke();
  ctx.restore();
  // Rising radiant diamond ring
  const ry = lerp(35*u, -68*u, open);
  ctx.save(); ctx.translate(0, ry); ctx.rotate(Math.sin(t * 5) * 0.14);
  ctx.strokeStyle = '#FFD970'; ctx.lineWidth = 14*u;
  ctx.beginPath(); ctx.arc(0, 26*u, 52*u, 0, Math.PI*2); ctx.stroke();
  const dg = ctx.createLinearGradient(-46*u, -58*u, 46*u, 12*u);
  dg.addColorStop(0, '#FFFFFF'); dg.addColorStop(0.5, '#BFF4FF'); dg.addColorStop(1, '#FFD6F0');
  ctx.fillStyle = dg; ctx.strokeStyle = '#FFFFFF'; ctx.lineWidth = 3*u;
  ctx.beginPath();
  ctx.moveTo(-36*u,-52*u); ctx.lineTo(36*u,-52*u); ctx.lineTo(54*u,-26*u); ctx.lineTo(0,18*u); ctx.lineTo(-54*u,-26*u);
  ctx.closePath(); ctx.fill(); ctx.stroke();
  ctx.fillStyle = '#FFFFFF';
  drawStar4(ctx, -46*u, -56*u, (24 + 8*Math.sin(t*14))*u, t*3);
  drawStar4(ctx, 50*u, -36*u, (18 + 6*Math.cos(t*12))*u, -t*3);
  ctx.restore();
  ctx.restore();
}

// =========================================================================
// MEDIUM & LUXURY TIERS — 100% FRAMED INSIDE 9:16 SAFE ZONE (cx=46%, cy=39%)
// =========================================================================

// 5. CÁNH ĐỒNG HOA GIÓ — Floating sunlit meadow island inside Safe Zone!
const mSeeds = Array.from({length: 44}, (_, i) => { const r = rng(1000+i*37); return { x: r(), y: r(), vx: 0.16+r()*0.22, vy: -0.15-r()*0.20, s: 6+r()*10, ph: r()*6.28, gold: r()>0.45 }; });
function renderMeadow(ctx, W, H, t, sz) {
  const env = envelope(t), e = easeOutBack(clamp(t / 0.22)), cx = sz.cx, cy = sz.cy, u = sz.u;
  ctx.save(); ctx.globalAlpha = env;
  // Soft warm golden-hour aura centered in Safe Zone
  glow(ctx, cx + 80*u, cy + 50*u, 290*u*e, 'rgba(255,224,130,0.68)', 'rgba(255,160,72,0.18)', 1);

  // Floating sunlit emerald-gold meadow island anchored cleanly at bottom of Safe Zone (y ≈ 58% — ABOVE bottom 34% chat!)
  ctx.save(); ctx.translate(cx, cy + 165*u); ctx.scale(e, e);
  const islG = ctx.createLinearGradient(0, -85*u, 0, 58*u);
  islG.addColorStop(0, '#96DE6A'); islG.addColorStop(0.55, '#2E8B57'); islG.addColorStop(1, 'rgba(20,66,42,0)');
  ctx.fillStyle = islG;
  ctx.beginPath(); ctx.ellipse(0, 0, 278*u, 62*u, 0, 0, Math.PI*2); ctx.fill();

  // Swaying sunlit golden wheat & wildflowers inside Safe Zone
  const r = rng(2001);
  for (let i = 0; i < 36; i++) {
    const bx = lerp(-238*u, 238*u, i / 35) + (r()-0.5)*10*u;
    const by = (r()-0.5)*26*u;
    const sh = (95 + r()*140) * u;
    const sway = Math.sin(t * 5.2 + i * 0.45) * (18 + sh * 0.1);
    ctx.strokeStyle = i % 3 === 0 ? '#FFE082' : '#78DC6C';
    ctx.lineWidth = (i % 3 === 0 ? 3.2 : 2.2) * u; ctx.lineCap = 'round';
    ctx.beginPath(); ctx.moveTo(bx, by); ctx.quadraticCurveTo(bx + sway*0.4, by - sh*0.55, bx + sway, by - sh); ctx.stroke();
    if (i % 2 === 0) {
      glow(ctx, bx + sway, by - sh, 16*u, '#FFFCE6', 'rgba(255,212,96,0.55)', 0.9);
      ctx.fillStyle = '#FFFCE6'; ctx.beginPath(); ctx.arc(bx + sway, by - sh, 4.5*u, 0, Math.PI*2); ctx.fill();
    } else {
      ctx.fillStyle = '#FFE082'; ctx.beginPath(); ctx.ellipse(bx + sway, by - sh, 4.5*u, 12*u, sway*0.01, 0, Math.PI*2); ctx.fill();
    }
  }
  ctx.restore();

  // Sweeping glowing wind ribbons & dandelion seeds inside Safe Zone
  for (let k = 0; k < 3; k++) {
    const prog = (t * 1.4 - k * 0.22 + 1) % 1;
    ctx.save(); ctx.globalAlpha = env * Math.sin(prog * Math.PI) * 0.85;
    ctx.strokeStyle = k === 1 ? '#FFEA9E' : '#B6FFD4'; ctx.lineWidth = (4 - k*0.7)*u;
    ctx.shadowColor = '#FFE28A'; ctx.shadowBlur = 14;
    ctx.beginPath();
    for (let j = 0; j <= 24; j++) {
      const f = j / 24;
      const sx = lerp(sz.left, sz.right, clamp(prog * 1.15 - (1 - f) * 0.45));
      const sy = cy + (80 - k * 95)*u - f * 95*u + Math.sin(f * 6 + t * 5 + k) * 24*u;
      if (j === 0) ctx.moveTo(sx, sy); else ctx.lineTo(sx, sy);
    }
    ctx.stroke(); ctx.restore();
  }
  for (const p of mSeeds) {
    const px = sz.left + ((p.x + p.vx * t * 1.6) % 1) * sz.sw;
    const py = sz.top + (((p.y + p.vy * t * 1.4) % 1 + 1) % 1) * sz.sh;
    const a = env * Math.sin(clamp((py - sz.top) / sz.sh) * Math.PI);
    if (p.gold) glow(ctx, px, py, p.s * 1.5 * u, '#FFF8B8', 'rgba(255,204,77,0.55)', a);
    else { ctx.save(); ctx.globalAlpha = a; ctx.fillStyle = '#FFFCE6'; drawStar4(ctx, px, py, p.s*0.65*u, t*3+p.ph); ctx.restore(); }
  }
  ctx.restore();
}

// 6. CƠN MƯA KÝ ỨC — Moonlit cloud at top of Safe Zone (y=18%) + umbrella at y=50% + ripples at y=61%
const rDrops = Array.from({length: 68}, (_, i) => { const r = rng(3000+i*29); return { x: r(), y: r(), len: 20+r()*30, spd: 1.5+r()*1.2, bright: r()>0.55 }; });
function renderRain(ctx, W, H, t, sz) {
  const env = envelope(t), e = easeOutCubic(clamp(t / 0.20)), cx = sz.cx, cy = sz.cy, u = sz.u;
  ctx.save(); ctx.globalAlpha = env;
  const cloudY = sz.top + 68 * u;
  // Crescent moon & luminous silver cloud inside Safe Zone top
  glow(ctx, cx + 148*u, cloudY - 12*u, 85*u, 'rgba(215,242,255,0.85)', 'rgba(110,196,255,0.25)', e);
  ctx.save(); ctx.fillStyle = '#EAF7FF'; ctx.beginPath(); ctx.arc(cx + 148*u, cloudY - 12*u, 32*u, 0, Math.PI*2); ctx.fill();
  ctx.globalCompositeOperation = 'destination-out'; ctx.beginPath(); ctx.arc(cx + 160*u, cloudY - 20*u, 27*u, 0, Math.PI*2); ctx.fill(); ctx.restore();
  for (const [dx, dy, r] of [[-165, 8, 56], [-85, -8, 68], [0, -14, 72], [85, -4, 64], [158, 10, 50]]) {
    glow(ctx, cx + dx*u + Math.sin(t*2+dx)*8*u, cloudY + dy*u, r*u*e, 'rgba(225,244,255,0.92)', 'rgba(120,180,235,0.55)', 1);
  }
  // Crystal slanted rain confined cleanly to Safe Zone vertical span
  for (const d of rDrops) {
    const p = (d.y + t * d.spd * 2.0) % 1;
    const x = sz.left + (((d.x - p * 0.12) % 1 + 1) % 1) * sz.sw;
    const y = lerp(cloudY + 12*u, sz.bottom - 26*u, p);
    const a = env * Math.sin(p * Math.PI);
    ctx.strokeStyle = (d.bright ? 'rgba(225,250,255,' : 'rgba(128,208,255,') + a.toFixed(3) + ')';
    ctx.lineWidth = (d.bright ? 2.2 : 1.5) * u; ctx.lineCap = 'round';
    ctx.beginPath(); ctx.moveTo(x, y); ctx.lineTo(x - d.len*0.2*u, y + d.len*u); ctx.stroke();
  }
  // Iridescent cyan umbrella centered inside lower-middle Safe Zone (y ≈ 48%)
  const openU = easeOutBack(clamp((t - 0.10) / 0.24));
  const uy = cy + 88 * u + Math.sin(t * 3.4) * 8 * u;
  ctx.save(); ctx.translate(cx, uy); ctx.rotate(-0.12 + Math.sin(t * 2.5) * 0.05); ctx.scale(openU, openU);
  glow(ctx, 0, -18*u, 155*u, 'rgba(135,232,255,0.55)', 'rgba(120,164,255,0.18)', 1);
  ctx.strokeStyle = '#E8F7FF'; ctx.lineWidth = 5*u; ctx.lineCap = 'round';
  ctx.beginPath(); ctx.moveTo(0, -92*u); ctx.lineTo(0, 82*u); ctx.arc(13*u, 82*u, 13*u, Math.PI, 0, true); ctx.stroke();
  const ug = ctx.createRadialGradient(0, -65*u, 10*u, 0, -8*u, 122*u);
  ug.addColorStop(0, 'rgba(232,250,255,0.95)'); ug.addColorStop(0.55, 'rgba(116,214,255,0.84)'); ug.addColorStop(1, 'rgba(146,120,255,0.88)');
  ctx.fillStyle = ug; ctx.beginPath(); ctx.arc(0, 10*u, 114*u, Math.PI, 0); ctx.closePath(); ctx.fill();
  ctx.strokeStyle = '#FFFFFF'; ctx.lineWidth = 2.4*u; ctx.stroke();
  ctx.restore();
  // Neon puddle ripples right at bottom of Safe Zone (y ≈ 62%, ABOVE chat!)
  for (let i = 0; i < 8; i++) {
    const p = (t * 2.0 + i * 0.125) % 1;
    const rx = lerp(sz.left + 40*u, sz.right - 40*u, (i + 0.5) / 8);
    const ry = sz.bottom - 28 * u + (i % 2) * 14 * u;
    ctx.strokeStyle = 'rgba(166,238,255,' + ((1 - p) * 0.85 * env).toFixed(3) + ')';
    ctx.lineWidth = 2.2*u; ctx.beginPath(); ctx.ellipse(rx, ry, 42*u*p, 12*u*p, 0, 0, Math.PI*2); ctx.stroke();
  }
  ctx.restore();
}

// 7. HỒI ỨC MÙA THU — Polaroids + filmstrip + maple leaves strictly inside Safe Zone!
const aLeaves = Array.from({length: 34}, (_, i) => { const r = rng(8100+i*29); return { x: r(), y: r(), vx: (r()-0.35)*0.18, vy: 0.30+r()*0.26, s: 12+r()*12, rot: r()*6.28, col: r()>0.55 ? '#FF5E3A' : (r()>0.5 ? '#FFB732' : '#E63946') }; });
function renderMemory(ctx, W, H, t, sz) {
  const env = envelope(t), e = easeOutBack(clamp(t / 0.22)), cx = sz.cx, cy = sz.cy, u = sz.u;
  ctx.save(); ctx.globalAlpha = env;
  glow(ctx, cx, cy, 270*u*e, 'rgba(255,212,132,0.58)', 'rgba(255,120,66,0.18)', 1);
  // S-wave golden vintage filmstrip across Safe Zone
  ctx.save(); ctx.strokeStyle = 'rgba(255,210,122,0.92)'; ctx.lineWidth = 28*u; ctx.shadowColor = '#FFB84D'; ctx.shadowBlur = 16;
  ctx.beginPath();
  for (let k = 0; k <= 32; k++) {
    const f = k / 32;
    const x = lerp(sz.left, sz.right, f);
    const y = cy + 78*u + Math.sin(f * Math.PI * 2.2 - t * 3.8) * 105*u * e;
    if (k === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
  }
  ctx.stroke();
  ctx.strokeStyle = 'rgba(65,30,18,0.85)'; ctx.lineWidth = 18*u; ctx.setLineDash([14*u, 9*u]); ctx.stroke();
  ctx.restore();
  // 3 Polaroid memory frames
  for (const [dx, dy, ang, sc, c1, c2] of [[-128,-25,-0.20,0.84,'#FF9E64','#6B2D5C'], [128,-16,0.18,0.84,'#FFD166','#8E3B46'], [0,-48,0,1.0,'#FF758F','#3B1F52']]) {
    ctx.save(); ctx.translate(cx + dx*u*e, cy + dy*u*e + Math.sin(t*3+dx)*6*u);
    ctx.rotate((ang === 0 ? Math.sin(t*2.8)*0.05 : ang) * e); ctx.scale(sc*e, sc*e);
    ctx.fillStyle = '#FFF9EE'; ctx.beginPath(); ctx.roundRect(-72*u, -84*u, 144*u, 170*u, 10*u); ctx.fill();
    const pg = ctx.createLinearGradient(-60*u,-72*u,60*u,44*u); pg.addColorStop(0, c1); pg.addColorStop(1, c2);
    ctx.fillStyle = pg; ctx.fillRect(-60*u, -72*u, 120*u, 116*u);
    ctx.fillStyle = '#FFF3C4'; ctx.beginPath(); ctx.arc(0, -16*u, 22*u, 0, Math.PI*2); ctx.fill();
    ctx.fillStyle = '#FFE0EB'; drawHeart(ctx, 0, 14*u, 12*u); ctx.fill();
    ctx.restore();
  }
  for (const lf of aLeaves) {
    const p = (lf.y + lf.vy * t * 1.8) % 1;
    const x = sz.left + (((lf.x + lf.vx * t * 2.4) % 1 + 1) % 1) * sz.sw;
    const y = lerp(sz.top, sz.bottom, p);
    ctx.save(); ctx.globalAlpha = env * Math.sin(p * Math.PI);
    drawMaple(ctx, x, y, lf.s*u, lf.rot + t*3.5, lf.col); ctx.restore();
  }
  ctx.restore();
}

// 8. ĐÔI UYÊN ƯƠNG DƯỚI TRĂNG — Crescent moon couple swing inside Safe Zone!
function renderCouple(ctx, W, H, t, sz) {
  const env = envelope(t), e = easeOutBack(clamp(t / 0.22)), cx = sz.cx, cy = sz.cy, u = sz.u;
  ctx.save(); ctx.globalAlpha = env;
  glow(ctx, cx, cy, 275*u*e, 'rgba(255,180,224,0.62)', 'rgba(182,110,255,0.22)', 1);
  // Twin orbiting silk ribbons
  for (let s = 0; s < 2; s++) {
    ctx.save(); ctx.strokeStyle = s === 0 ? 'rgba(255,148,205,0.88)' : 'rgba(255,220,132,0.85)';
    ctx.lineWidth = 4.5*u; ctx.shadowColor = s === 0 ? '#FF6DB8' : '#FFD56B'; ctx.shadowBlur = 18;
    ctx.beginPath();
    for (let k = 0; k <= 56; k++) {
      const a = (k / 56)*Math.PI*2 + t*(s===0 ? 3.2 : -2.6) + s*1.4, tilt = s===0 ? -0.35 : 0.32;
      const lx = Math.cos(a)*215*u*e, ly = Math.sin(a)*88*u*e;
      const px = cx + lx*Math.cos(tilt) - ly*Math.sin(tilt), py = cy + lx*Math.sin(tilt) + ly*Math.cos(tilt);
      if (k === 0) ctx.moveTo(px, py); else ctx.lineTo(px, py);
    }
    ctx.stroke(); ctx.restore();
  }
  // Swinging crescent moon anchored inside Safe Zone
  ctx.save(); ctx.translate(cx, sz.top); ctx.rotate(Math.sin(t * Math.PI * 2.2) * 0.08); ctx.translate(0, cy - sz.top); ctx.scale(e, e);
  ctx.strokeStyle = 'rgba(255,235,175,0.88)'; ctx.lineWidth = 2.4*u;
  ctx.beginPath(); ctx.moveTo(0, -(cy - sz.top)); ctx.lineTo(0, -124*u); ctx.stroke();
  const mg = ctx.createLinearGradient(-130*u,-130*u,120*u,130*u);
  mg.addColorStop(0,'#FFF8D6'); mg.addColorStop(0.5,'#FFD36B'); mg.addColorStop(1,'#FF9A62');
  ctx.fillStyle = mg; ctx.beginPath(); ctx.arc(0,0,136*u,0.35*Math.PI,1.72*Math.PI,false); ctx.arc(38*u,-20*u,112*u,1.62*Math.PI,0.44*Math.PI,true); ctx.closePath(); ctx.fill();
  ctx.fillStyle = '#241438'; ctx.strokeStyle = '#FFD39E'; ctx.lineWidth = 2.4*u;
  ctx.beginPath(); ctx.arc(-30*u,-5*u,19*u,0,Math.PI*2); ctx.fill(); ctx.stroke();
  ctx.beginPath(); ctx.roundRect(-52*u, 15*u, 44*u, 58*u, 16*u); ctx.fill(); ctx.stroke();
  ctx.beginPath(); ctx.arc(10*u,0,17*u,0,Math.PI*2); ctx.fill(); ctx.stroke();
  ctx.beginPath(); ctx.roundRect(-6*u, 18*u, 40*u, 55*u, 16*u); ctx.fill(); ctx.stroke();
  const beat = 1 + 0.16 * Math.sin(t * 14);
  ctx.save(); ctx.translate(-10*u, -48*u); ctx.scale(beat, beat);
  ctx.fillStyle = '#FF4D94'; drawHeart(ctx, 0, 0, 19*u); ctx.fill(); ctx.restore();
  ctx.restore(); ctx.restore();
}

// 9. CHUYỆN ĐÔI TA — Starlight rainbow bridge + origami boat + sky lanterns inside Safe Zone!
function renderLoveStory(ctx, W, H, t, sz) {
  const env = envelope(t), e = easeOutCubic(clamp(t / 0.22)), cx = sz.cx, cy = sz.cy, u = sz.u;
  ctx.save(); ctx.globalAlpha = env;
  const arcY = cy + 250*u, arcR = 315*u;
  for (let i = 0; i < 3; i++) {
    const col = ['rgba(255,115,179,0.88)', 'rgba(255,204,112,0.9)', 'rgba(130,224,255,0.85)'][i];
    ctx.strokeStyle = col; ctx.lineWidth = (9 - i*2)*u;
    ctx.beginPath(); ctx.arc(cx, arcY, arcR - i*13*u, Math.PI*1.22, lerp(Math.PI*1.22, Math.PI*1.78, e)); ctx.stroke();
  }
  const sailT = easeInOutCubic(clamp((t - 0.08) / 0.80));
  const arcA = lerp(Math.PI*1.26, Math.PI*1.74, sailT);
  const bx = cx + Math.cos(arcA)*(arcR - 4*u), by = arcY + Math.sin(arcA)*(arcR - 4*u) - 18*u;
  ctx.save(); ctx.translate(bx, by); ctx.rotate((arcA - Math.PI*1.5)*0.45);
  glow(ctx, 0, -10*u, 135*u, 'rgba(255,206,232,0.72)', 'rgba(255,152,196,0.22)', 1);
  ctx.fillStyle = '#FFD98A'; ctx.strokeStyle = '#FFFFFF'; ctx.lineWidth = 2.6*u;
  ctx.beginPath(); ctx.moveTo(-88*u,6*u); ctx.lineTo(88*u,6*u); ctx.lineTo(58*u,42*u); ctx.lineTo(-58*u,42*u); ctx.closePath(); ctx.fill(); ctx.stroke();
  ctx.fillStyle = 'rgba(255,244,250,0.88)';
  ctx.beginPath(); ctx.moveTo(-50*u,6*u); ctx.lineTo(0,-88*u); ctx.lineTo(50*u,6*u); ctx.closePath(); ctx.fill(); ctx.stroke();
  ctx.fillStyle = '#2B1542';
  ctx.beginPath(); ctx.arc(-18*u,-24*u,13*u,0,Math.PI*2); ctx.fill();
  ctx.beginPath(); ctx.arc(18*u,-22*u,12*u,0,Math.PI*2); ctx.fill();
  ctx.fillStyle = '#FF4D94'; drawHeart(ctx, 0, -54*u, 16*u); ctx.fill();
  ctx.restore();
  // Sky lanterns drifting inside Safe Zone
  const r = rng(8201);
  for (let i = 0; i < 16; i++) {
    const p = (t * (0.35 + r()*0.3) + r()) % 1;
    const lx = sz.left + (0.08 + r()*0.84) * sz.sw;
    const ly = lerp(sz.bottom - 18*u, sz.top + 18*u, p);
    const a = env * Math.sin(p * Math.PI);
    glow(ctx, lx, ly, 24*u, 'rgba(255,232,155,0.9)', 'rgba(255,148,66,0.35)', a);
    ctx.save(); ctx.globalAlpha = a; ctx.fillStyle = '#FFCF70'; ctx.beginPath(); ctx.roundRect(lx-6*u, ly-8*u, 12*u, 16*u, 4*u); ctx.fill(); ctx.restore();
  }
  ctx.restore();
}

// 10. ĐẠI TIỆC PHÁO HOA — 7 multi-style fireworks strictly bursting inside Safe Zone!
const fwShells = [
  { t0:0.02, tb:0.12, fx:0.50, fy:0.42, r:175, type:'heart', c1:'#FF70B8', c2:'#FFE58F', n:64 },
  { t0:0.12, tb:0.22, fx:0.24, fy:0.48, r:140, type:'chrys', c1:'#FFD54F', c2:'#FF5722', n:72 },
  { t0:0.22, tb:0.32, fx:0.76, fy:0.44, r:148, type:'willow', c1:'#64FFDA', c2:'#B388FF', n:68 },
  { t0:0.35, tb:0.45, fx:0.48, fy:0.34, r:195, type:'chrys', c1:'#FFF176', c2:'#FF4081', n:84 },
  { t0:0.46, tb:0.56, fx:0.28, fy:0.58, r:132, type:'heart', c1:'#FF80AB', c2:'#FFFFFF', n:58 },
  { t0:0.54, tb:0.64, fx:0.72, fy:0.54, r:144, type:'willow', c1:'#FFD740', c2:'#FFAB40', n:72 },
  { t0:0.62, tb:0.72, fx:0.50, fy:0.46, r:200, type:'chrys', c1:'#80D8FF', c2:'#FF80AB', n:88 },
];
function renderFireworks(ctx, W, H, t, sz) {
  const env = envelope(t), u = sz.u;
  ctx.save(); ctx.globalAlpha = env;
  for (let sIdx = 0; sIdx < fwShells.length; sIdx++) {
    const sh = fwShells[sIdx];
    const bx = sz.left + sh.fx * sz.sw, by = sz.top + sh.fy * sz.sh, rad = sh.r * u;
    if (t >= sh.t0 && t < sh.tb) {
      const p = (t - sh.t0) / (sh.tb - sh.t0), cy = lerp(sz.bottom, by, easeOutCubic(p));
      ctx.strokeStyle = sh.c1; ctx.lineWidth = 4*u; ctx.lineCap = 'round';
      ctx.beginPath(); ctx.moveTo(bx, cy); ctx.lineTo(bx, cy + 56*u); ctx.stroke();
      glow(ctx, bx, cy, 22*u, '#FFFFFF', sh.c1, 1);
    } else if (t >= sh.tb) {
      const age = (t - sh.tb) / 0.36; if (age > 1.1) continue;
      const p = clamp(age);
      if (p < 0.25) glow(ctx, bx, by, rad*(0.45 + p*2), '#FFFFFF', sh.c1, (1 - p/0.25)*0.9);
      const rg = rng(5000 + sIdx*97);
      for (let i = 0; i < sh.n; i++) {
        let dx, dy; const j = 0.82 + rg()*0.34;
        if (sh.type === 'heart') {
          const a = (i/sh.n)*Math.PI*2;
          dx = (16*Math.pow(Math.sin(a),3))/16 * rad * j;
          dy = -(13*Math.cos(a)-5*Math.cos(2*a)-2*Math.cos(3*a)-Math.cos(4*a))/16 * rad * j;
        } else {
          const a = (i/sh.n)*Math.PI*2 + (rg()-0.5)*0.08, ring = sh.type==='chrys' && i%3===0 ? 0.58 : 1;
          dx = Math.cos(a)*rad*ring*j; dy = Math.sin(a)*rad*ring*j;
        }
        const sp = easeOutCubic(p), sp0 = easeOutCubic(clamp(p - 0.08)), gMul = (sh.type==='willow'?110:64)*u;
        const px = bx + dx*sp, py = by + dy*sp + gMul*p*p;
        const gx = bx + dx*sp0, gy = by + dy*sp0 + gMul*Math.pow(clamp(p-0.08),2);
        const fade = clamp(1 - Math.pow(p, 1.8));
        ctx.save(); ctx.globalAlpha = env * fade;
        ctx.strokeStyle = i%2===0 ? sh.c1 : sh.c2; ctx.lineWidth = 3*u*(1 - p*0.4); ctx.lineCap = 'round';
        ctx.beginPath(); ctx.moveTo(gx, gy); ctx.lineTo(px, py); ctx.stroke();
        ctx.fillStyle = '#FFFFFF'; ctx.beginPath(); ctx.arc(px, py, 2.2*u, 0, Math.PI*2); ctx.fill();
        ctx.restore();
      }
    }
  }
  ctx.restore();
}

// 11. LỜI TỎ TÌNH NGỌT NGÀO — Envelope -> Diamond Ring -> Neon Rose Heart Arch in Safe Zone!
function renderConfession(ctx, W, H, t, sz) {
  const env = envelope(t), cx = sz.cx, cy = sz.cy, u = sz.u;
  ctx.save(); ctx.globalAlpha = env;
  if (t < 0.28) {
    const p = clamp(t / 0.18), fo = t > 0.20 ? 1 - (t - 0.20)/0.08 : 1, open = clamp((t - 0.10)/0.10);
    ctx.save(); ctx.globalAlpha = env * fo; ctx.translate(cx, lerp(sz.bottom - 40*u, cy, easeOutBack(p)));
    ctx.fillStyle = '#FFF5F8'; ctx.strokeStyle = '#FFD08A'; ctx.lineWidth = 3.5*u;
    ctx.beginPath(); ctx.roundRect(-96*u, -62*u, 192*u, 124*u, 14*u); ctx.fill(); ctx.stroke();
    ctx.fillStyle = '#FFE3EE'; ctx.beginPath(); ctx.moveTo(-96*u,-62*u); ctx.lineTo(0, lerp(14*u,-120*u,open)); ctx.lineTo(96*u,-62*u); ctx.closePath(); ctx.fill(); ctx.stroke();
    ctx.fillStyle = '#FF3377'; drawHeart(ctx, 0, lerp(10*u,-108*u,open), 18*u); ctx.fill();
    ctx.restore();
  }
  if (t >= 0.16) {
    const p = easeOutBack(clamp((t - 0.16) / 0.22)), pulse = 1 + 0.04 * Math.sin(t * 10);
    glow(ctx, cx, cy, 265*u*p, 'rgba(255,140,198,0.68)', 'rgba(255,60,136,0.20)', 1);
    ctx.save(); ctx.translate(cx, cy); ctx.scale(p*pulse, p*pulse);
    for (let ring = 0; ring < 2; ring++) {
      ctx.strokeStyle = ring === 0 ? '#FF5CA8' : '#FFE39C'; ctx.lineWidth = (ring===0?9:3.5)*u;
      ctx.shadowColor = ring === 0 ? '#FF3B94' : '#FFD978'; ctx.shadowBlur = 22;
      drawHeart(ctx, 0, 0, (ring===0 ? 170 : 148)*u); ctx.stroke();
    }
    for (let k = 0; k < 14; k++) {
      const a = (k/14)*Math.PI*2;
      const rx = (16*Math.pow(Math.sin(a),3))/16*170*u, ry = -(13*Math.cos(a)-5*Math.cos(2*a)-2*Math.cos(3*a)-Math.cos(4*a))/16*170*u;
      ctx.fillStyle = k%2===0 ? '#FF2A7A' : '#FF7EB6'; ctx.beginPath(); ctx.arc(rx, ry, 12*u, 0, Math.PI*2); ctx.fill();
    }
    ctx.save(); ctx.translate(0, 12*u); ctx.rotate(Math.sin(t*5.2)*0.20);
    ctx.strokeStyle = '#FFD36B'; ctx.lineWidth = 12*u; ctx.beginPath(); ctx.arc(0, 22*u, 48*u, 0, Math.PI*2); ctx.stroke();
    ctx.translate(0, -40*u); glow(ctx, 0, 0, 72*u, '#FFFFFF', 'rgba(155,235,255,0.48)', 1);
    ctx.fillStyle = '#D6F7FF'; ctx.strokeStyle = '#FFFFFF'; ctx.lineWidth = 2.4*u;
    ctx.beginPath(); ctx.moveTo(-32*u,-20*u); ctx.lineTo(32*u,-20*u); ctx.lineTo(48*u,0); ctx.lineTo(0,38*u); ctx.lineTo(-48*u,0); ctx.closePath(); ctx.fill(); ctx.stroke();
    ctx.fillStyle = '#FFFFFF'; drawStar4(ctx, -34*u, -24*u, 20*u, t*3);
    ctx.restore(); ctx.restore();
  }
  ctx.restore();
}

// 12. THIÊN ĐƯỜNG CỔ TÍCH — Crystal castle on cloud island + rainbow + butterflies in Safe Zone!
function renderFairyCastle(ctx, W, H, t, sz) {
  const env = envelope(t), e = easeOutBack(clamp(t / 0.22)), cx = sz.cx, cy = sz.cy + 14*uSafe(sz), u = sz.u;
  ctx.save(); ctx.globalAlpha = env;
  glow(ctx, cx, cy - 28*u, 290*u*e, 'rgba(218,178,255,0.68)', 'rgba(116,214,255,0.22)', 1);
  ctx.save(); ctx.translate(cx, cy + Math.sin(t*2.6)*8*u); ctx.scale(e, e);
  for (let i = 0; i < 4; i++) {
    ctx.strokeStyle = ['rgba(255,134,200,0.85)','rgba(255,222,130,0.85)','rgba(130,245,215,0.85)','rgba(155,165,255,0.85)'][i];
    ctx.lineWidth = 7*u; ctx.beginPath(); ctx.arc(0, 26*u, (205 - i*10)*u, Math.PI*1.06, Math.PI*1.94); ctx.stroke();
  }
  for (const [tx, ty, tw, th, bc, rc] of [[-110,-48,32,102,'#B8E8FF','#FF8AD4'],[-62,-92,38,146,'#E8DCFF','#A08CFF'],[0,-145,48,198,'#FFF6FF','#FFD56B'],[62,-92,38,146,'#E8DCFF','#A08CFF'],[110,-48,32,102,'#B8E8FF','#FF8AD4']]) {
    const bg = ctx.createLinearGradient((tx-tw/2)*u, ty*u, (tx+tw/2)*u, (ty+th)*u);
    bg.addColorStop(0,'#FFFFFF'); bg.addColorStop(0.5,bc); bg.addColorStop(1,'#7B68EE');
    ctx.fillStyle = bg; ctx.fillRect((tx-tw/2)*u, ty*u, tw*u, th*u);
    ctx.fillStyle = rc; ctx.beginPath(); ctx.moveTo((tx-tw*.68)*u,ty*u); ctx.lineTo(tx*u,(ty-tw*1.4)*u); ctx.lineTo((tx+tw*.68)*u,ty*u); ctx.closePath(); ctx.fill();
  }
  ctx.fillStyle = '#FFF2A6'; ctx.beginPath(); ctx.arc(0, 26*u, 24*u, Math.PI, 0); ctx.lineTo(24*u,56*u); ctx.lineTo(-24*u,56*u); ctx.closePath(); ctx.fill();
  for (const [px, py, r] of [[-144,64,50],[-86,74,64],[-22,78,70],[38,76,66],[100,72,58],[148,62,46]]) {
    glow(ctx, px*u, py*u, r*u, '#FFFFFF', 'rgba(232,226,255,0.92)', 1);
  }
  ctx.restore();
  // Orbiting fairy butterflies
  for (let i = 0; i < 14; i++) {
    const a = (i/14)*Math.PI*2 + t*2.0, col = i%3===0 ? '#7CEBFF' : (i%3===1 ? '#FF9CE6' : '#FFE484');
    const bx = cx + Math.cos(a)*210*u*e, by = cy - 28*u + Math.sin(a)*145*u*e;
    const fl = 0.35 + 0.65 * Math.abs(Math.sin(t*18 + i));
    ctx.fillStyle = col;
    ctx.beginPath(); ctx.ellipse(bx - 6*u*fl, by, 7*u*fl, 5*u, -0.3, 0, Math.PI*2); ctx.fill();
    ctx.beginPath(); ctx.ellipse(bx + 6*u*fl, by, 7*u*fl, 5*u, 0.3, 0, Math.PI*2); ctx.fill();
  }
  ctx.restore();
}
function uSafe(sz) { return sz.u; }

// 13. SIÊU XE THỂ THAO NEON — Cyber Hypercar drift peak centered in Safe Zone!
function renderSupercar(ctx, W, H, t, sz) {
  const env = envelope(t), cx = sz.cx, cy = sz.cy, u = sz.u;
  ctx.save(); ctx.globalAlpha = env;
  let px, py, rot, sc;
  if (t < 0.26) { const p = easeOutCubic(t/0.26); px = lerp(sz.left - 220*u, cx, p); py = lerp(cy + 140*u, cy, p); rot = lerp(-0.24,-0.08,p); sc = lerp(0.66, 0.96, p); }
  else if (t < 0.74) { const p = (t-0.26)/0.48; px = cx + Math.sin(p*Math.PI*2)*14*u; py = cy + Math.cos(p*Math.PI*4)*5*u; rot = -0.08 + Math.sin(p*Math.PI*2)*0.03; sc = 0.96 + 0.04*Math.sin(p*Math.PI); }
  else { const p = easeInOutCubic((t-0.74)/0.26); px = lerp(cx, sz.right + 280*u, p); py = lerp(cy, cy - 130*u, p); rot = lerp(-0.08,-0.24,p); sc = lerp(0.96, 1.12, p); }
  // Diagonal neon speed streaks
  for (let k = 0; k < 10; k++) {
    const p = (t * 2.6 + k * 0.1) % 1;
    const lx = lerp(sz.left, sz.right, p), ly = cy + ((k%5) - 2)*55*u - (lx - cx)*0.18;
    ctx.strokeStyle = k%2===0 ? 'rgba(64,238,255,0.88)' : 'rgba(255,66,184,0.85)'; ctx.lineWidth = 3*u;
    ctx.beginPath(); ctx.moveTo(lx, ly); ctx.lineTo(lx - 110*u, ly + 22*u); ctx.stroke();
  }
  ctx.save(); ctx.translate(px, py); ctx.rotate(rot); ctx.scale(sc, sc);
  glow(ctx, 0, 44*u, 195*u, 'rgba(34,232,255,0.72)', 'rgba(186,62,255,0.32)', 1);
  // Headlight beam & nitro flame
  const lg = ctx.createLinearGradient(170*u, 0, 340*u, 0); lg.addColorStop(0,'rgba(235,252,255,0.92)'); lg.addColorStop(1,'rgba(72,226,255,0)');
  ctx.fillStyle = lg; ctx.beginPath(); ctx.moveTo(170*u,-4*u); ctx.lineTo(340*u,-52*u); ctx.lineTo(340*u,40*u); ctx.lineTo(170*u,18*u); ctx.closePath(); ctx.fill();
  ctx.fillStyle = '#4CEEFF'; ctx.beginPath(); ctx.moveTo(-175*u,8*u); ctx.lineTo((-240 - Math.sin(t*60)*24)*u,18*u); ctx.lineTo(-175*u,30*u); ctx.closePath(); ctx.fill();
  // Cyber hypercar body
  const bg = ctx.createLinearGradient(-185*u,-66*u,185*u,40*u);
  bg.addColorStop(0,'#1C0D38'); bg.addColorStop(0.5,'#5928B8'); bg.addColorStop(1,'#26A8E8');
  ctx.fillStyle = bg; ctx.strokeStyle = '#6CF2FF'; ctx.lineWidth = 3.5*u;
  ctx.beginPath(); ctx.moveTo(-185*u,24*u); ctx.lineTo(-175*u,-14*u); ctx.lineTo(-115*u,-22*u); ctx.quadraticCurveTo(-48*u,-76*u,42*u,-66*u); ctx.lineTo(130*u,-18*u); ctx.quadraticCurveTo(188*u,-8*u,190*u,24*u); ctx.lineTo(172*u,36*u); ctx.lineTo(-172*u,36*u); ctx.closePath(); ctx.fill(); ctx.stroke();
  ctx.fillStyle = '#FF3FA4'; ctx.beginPath(); ctx.moveTo(-178*u,-14*u); ctx.lineTo(-200*u,-48*u); ctx.lineTo(-148*u,-44*u); ctx.lineTo(-150*u,-18*u); ctx.closePath(); ctx.fill();
  ctx.fillStyle = '#9EEBFF'; ctx.beginPath(); ctx.moveTo(-86*u,-20*u); ctx.quadraticCurveTo(-30*u,-58*u,38*u,-54*u); ctx.lineTo(94*u,-20*u); ctx.closePath(); ctx.fill();
  for (const wx of [-110, 112]) {
    ctx.save(); ctx.translate(wx*u, 34*u); ctx.fillStyle = '#0D0818'; ctx.strokeStyle = '#5CF2FF'; ctx.lineWidth = 4.5*u;
    ctx.beginPath(); ctx.arc(0,0,32*u,0,Math.PI*2); ctx.fill(); ctx.stroke();
    ctx.rotate(t*26); ctx.strokeStyle = '#FFD970'; ctx.lineWidth = 2.8*u;
    for (let sp=0; sp<5; sp++) { const a = sp*Math.PI*2/5; ctx.beginPath(); ctx.moveTo(0,0); ctx.lineTo(Math.cos(a)*22*u, Math.sin(a)*22*u); ctx.stroke(); }
    ctx.restore();
  }
  ctx.restore(); ctx.restore();
}

// 14. DẢI NGÂN HÀ VŨ TRỤ — Crystal Saturn + 3D dual rings + meteors in Safe Zone!
function renderCosmos(ctx, W, H, t, sz) {
  const env = envelope(t), e = easeOutBack(clamp(t / 0.20)), cx = sz.cx, cy = sz.cy, u = sz.u, tilt = -0.34;
  ctx.save(); ctx.globalAlpha = env;
  for (let arm = 0; arm < 3; arm++) {
    ctx.save(); ctx.translate(cx, cy); ctx.rotate(t*0.65 + arm*Math.PI*2/3); ctx.scale(e, e);
    for (let k = 0; k < 14; k++) {
      const f = k / 14, a = f*2.6, d = (45 + f*195)*u;
      glow(ctx, Math.cos(a)*d, Math.sin(a)*d*0.68, 62*u*(1-f*0.4), arm===0?'rgba(130,90,255,0.34)':(arm===1?'rgba(62,216,255,0.30)':'rgba(255,100,208,0.30)'), 'rgba(70,40,160,0.04)', 1);
    }
    ctx.restore();
  }
  function drawRing(front) {
    ctx.save(); ctx.translate(cx, cy); ctx.rotate(tilt); ctx.scale(e, e);
    for (const [rx, ry, w, col] of [[218,64,15,'rgba(128,236,255,0.84)'],[192,56,10,'rgba(255,160,234,0.88)'],[168,48,6,'rgba(255,235,160,0.92)']]) {
      ctx.strokeStyle = col; ctx.lineWidth = w*u;
      ctx.beginPath(); ctx.ellipse(0,0,rx*u,ry*u,0, front?0:Math.PI, front?Math.PI:Math.PI*2); ctx.stroke();
    }
    ctx.restore();
  }
  drawRing(false);
  ctx.save(); ctx.translate(cx, cy); ctx.scale(e, e);
  const pg = ctx.createRadialGradient(-36*u,-40*u,10*u,0,0,106*u);
  pg.addColorStop(0,'#E8FBFF'); pg.addColorStop(0.3,'#6BD8FF'); pg.addColorStop(0.65,'#6C4BFF'); pg.addColorStop(1,'#261059');
  ctx.fillStyle = pg; ctx.beginPath(); ctx.arc(0,0,98*u,0,Math.PI*2); ctx.fill();
  ctx.strokeStyle = 'rgba(210,248,255,0.88)'; ctx.lineWidth = 2.6*u; ctx.stroke();
  ctx.restore();
  drawRing(true);
  // Orbiting glowing moon & shooting meteors inside Safe Zone
  const ma = t * Math.PI * 2.4;
  glow(ctx, cx + Math.cos(ma)*235*u*e, cy + Math.sin(ma)*95*u*e, 30*u, '#FFFFFF', 'rgba(255,226,138,0.65)', 1);
  for (let i = 0; i < 8; i++) {
    const p = (t - (0.06 + i * 0.10)) / 0.22; if (p < 0 || p > 1) continue;
    const sx = sz.right - p * sz.sw * 0.85, sy = sz.top + ((i*19)%55)/100*sz.sh + p*140*u;
    ctx.strokeStyle = 'rgba(140,235,255,' + Math.sin(p*Math.PI).toFixed(3) + ')'; ctx.lineWidth = 3.5*u; ctx.lineCap = 'round';
    ctx.beginPath(); ctx.moveTo(sx, sy); ctx.lineTo(sx + 88*u, sy - 58*u); ctx.stroke();
  }
  ctx.restore();
}

// 15. DU THUYỀN HOÀNG GIA — Multi-deck golden yacht & neon waves strictly inside Safe Zone (y ≈ 44%..62%)!
function renderYacht(ctx, W, H, t, sz) {
  const env = envelope(t), cx = sz.cx, cy = sz.cy + 42*uSafe(sz), u = sz.u;
  ctx.save(); ctx.globalAlpha = env;
  let yx;
  if (t < 0.24) yx = lerp(sz.right + 220*u, cx, easeOutCubic(t/0.24));
  else if (t < 0.78) yx = cx - (t - 0.24)*28*u;
  else yx = lerp(cx - 15*u, sz.left - 240*u, easeInOutCubic((t-0.78)/0.22));
  const yy = cy + Math.sin(t * 4.5) * 8 * u;

  // Feathered glowing cyan wave ribbon sitting at bottom of Safe Zone (y ≈ 52%..64% — ABOVE chat!)
  const wg = ctx.createLinearGradient(0, cy + 28*u, 0, sz.bottom);
  wg.addColorStop(0, 'rgba(64,232,255,0.82)'); wg.addColorStop(0.55, 'rgba(28,158,238,0.52)'); wg.addColorStop(1, 'rgba(10,48,118,0)');
  ctx.fillStyle = wg; ctx.beginPath(); ctx.moveTo(sz.left, sz.bottom);
  for (let i = 0; i <= 24; i++) {
    const f = i / 24, x = lerp(sz.left, sz.right, f);
    ctx.lineTo(x, cy + 44*u + Math.sin(f * 8 + t * 4.5) * 12*u);
  }
  ctx.lineTo(sz.right, sz.bottom); ctx.closePath(); ctx.fill();

  // Golden-white multi-deck Royal Yacht
  ctx.save(); ctx.translate(yx, yy); ctx.rotate(Math.sin(t*4.5)*0.025);
  glow(ctx, 0, -16*u, 215*u, 'rgba(255,236,172,0.52)', 'rgba(68,220,255,0.20)', 1);
  ctx.fillStyle = '#FFF9EC'; ctx.strokeStyle = '#FFD166'; ctx.lineWidth = 2.6*u;
  ctx.beginPath(); ctx.moveTo(-54*u,-70*u); ctx.lineTo(80*u,-70*u); ctx.lineTo(110*u,-38*u); ctx.lineTo(-88*u,-38*u); ctx.closePath(); ctx.fill(); ctx.stroke();
  ctx.strokeStyle = '#FFE484'; ctx.lineWidth = 3.5*u; ctx.beginPath(); ctx.moveTo(18*u,-70*u); ctx.lineTo(38*u,-112*u); ctx.lineTo(54*u,-70*u); ctx.stroke();
  ctx.fillStyle = '#FFFFFF'; ctx.beginPath(); ctx.moveTo(-120*u,-38*u); ctx.lineTo(132*u,-38*u); ctx.lineTo(158*u,0); ctx.lineTo(-152*u,0); ctx.closePath(); ctx.fill(); ctx.stroke();
  ctx.fillStyle = '#6AEBFF'; ctx.beginPath(); ctx.roundRect(-104*u,-30*u,214*u,18*u,8*u); ctx.fill();
  ctx.fillStyle = '#E8F6FF'; ctx.beginPath(); ctx.moveTo(-210*u,-4*u); ctx.lineTo(186*u,-4*u); ctx.lineTo(172*u,52*u); ctx.lineTo(-146*u,52*u); ctx.quadraticCurveTo(-186*u,34*u,-210*u,-4*u); ctx.closePath(); ctx.fill(); ctx.stroke();
  ctx.strokeStyle = '#F5B841'; ctx.lineWidth = 4.2*u; ctx.beginPath(); ctx.moveTo(-188*u,15*u); ctx.lineTo(178*u,15*u); ctx.stroke();
  ctx.restore();
  for (let s = 0; s < 14; s++) {
    const r = rng(8500+s*23), p = (t*1.6 + r()) % 1;
    ctx.fillStyle = s%2===0 ? '#FFE68A' : '#8CF2FF'; ctx.globalAlpha = env * Math.sin(p*Math.PI);
    drawStar4(ctx, yx + (r()-0.5)*260*u, yy - 60*u - p*155*u, (9+(s%3)*3)*u, t*4+s);
  }
  ctx.restore();
}

// 16. RỒNG ÁNH SÁNG VŨ TRỤ — Luminous Golden-Jade Dragon coiling inside Safe Zone!
function renderLightDragon(ctx, W, H, t, sz) {
  const env = envelope(t), cx = sz.cx, cy = sz.cy, u = sz.u;
  ctx.save(); ctx.globalAlpha = env;
  const ps = easeOutBack(clamp(t / 0.20)) * (1 + 0.08 * Math.sin(t * 12));
  glow(ctx, cx, cy, 148*u*ps, '#FFFFFF', 'rgba(72,240,255,0.52)', 1);
  ctx.fillStyle = '#86F6FF'; ctx.beginPath(); ctx.arc(cx, cy, 34*u*ps, 0, Math.PI*2); ctx.fill();
  const rp = (t * 1.8) % 1;
  ctx.strokeStyle = 'rgba(255,224,125,' + ((1-rp)*0.72*env).toFixed(3) + ')'; ctx.lineWidth = 3.5*u;
  ctx.beginPath(); ctx.arc(cx, cy, (42 + rp*205)*u, 0, Math.PI*2); ctx.stroke();

  const segCount = 54, pts = [];
  for (let i = 0; i < segCount; i++) {
    const f = i / (segCount - 1), ph = t * 5.8 - f * 4.4;
    const rad = lerp(172, 208, Math.sin(f*Math.PI)) * u * (0.86 + 0.14*Math.sin(ph*0.5));
    pts.push({ x: cx + Math.cos(ph)*rad + Math.sin(ph*2)*28*u, y: cy + Math.sin(ph)*rad*1.02 + Math.cos(f*4 - t*3)*32*u, f });
  }
  for (let i = segCount - 1; i >= 1; i--) {
    const p = pts[i], prev = pts[i-1], ang = Math.atan2(prev.y-p.y, prev.x-p.x), r = lerp(28, 5, Math.pow(p.f,0.85))*u;
    ctx.save(); ctx.translate(p.x, p.y); ctx.rotate(ang);
    ctx.fillStyle = i%4===0 ? '#68F6FF' : '#FFD24C'; ctx.strokeStyle = 'rgba(255,250,210,0.9)'; ctx.lineWidth = 1.6*u;
    ctx.beginPath(); ctx.ellipse(0,0,r*1.18,r,0,0,Math.PI*2); ctx.fill(); ctx.stroke();
    if (i%2===0 && i < segCount-4) {
      ctx.fillStyle = i%4===0 ? '#62F4FF' : '#FF8A3D';
      ctx.beginPath(); ctx.moveTo(-r*0.4,-r*0.8); ctx.lineTo(-r*1.3,-r*1.7); ctx.lineTo(r*0.4,-r*0.85); ctx.closePath(); ctx.fill();
    }
    ctx.restore();
  }
  const head = pts[0], neck = pts[1];
  ctx.save(); ctx.translate(head.x, head.y); ctx.rotate(Math.atan2(head.y-neck.y, head.x-neck.x));
  glow(ctx, 8*u, 0, 92*u, 'rgba(255,244,175,0.85)', 'rgba(82,238,255,0.35)', 1);
  ctx.strokeStyle = '#9BF8FF'; ctx.lineWidth = 3*u;
  for (const d of [-1, 1]) { ctx.beginPath(); ctx.moveTo(22*u,d*12*u); ctx.bezierCurveTo(54*u,d*40*u,18*u,d*78*u,-26*u,d*(64+Math.sin(t*14)*12)*u); ctx.stroke(); }
  ctx.fillStyle = '#FFD048'; ctx.strokeStyle = '#FFFFFF'; ctx.lineWidth = 2.4*u;
  ctx.beginPath(); ctx.moveTo(-28*u,-22*u); ctx.lineTo(12*u,-20*u); ctx.lineTo(46*u,-8*u); ctx.lineTo(48*u,7*u); ctx.lineTo(14*u,20*u); ctx.lineTo(-28*u,22*u); ctx.closePath(); ctx.fill(); ctx.stroke();
  ctx.fillStyle = '#5CF8FF'; ctx.beginPath(); ctx.ellipse(7*u,-8*u,8*u,4.5*u,-0.2,0,Math.PI*2); ctx.fill();
  ctx.restore(); ctx.restore();
}

// =============================================================================
// v7.0.0 — THREE NEW ALPHA VECTOR GIFTS
//
// Same rules as everything above: pure Canvas2D paths and gradients (no bitmap
// sources, no DOM), transparent background, alpha exactly 0 on the first and last
// frame, and every hero element kept inside the Livestream Safe Zone so the
// effect never lands under the DJ bar, the chat column or the gift tray.
//
// The "3D" read comes from layered parallax (bokeh behind, hero mid, motes in
// front), multi-stop gradient volumes, rim light on silhouettes, soft shadowBlur
// bloom and a slow camera push — not from real 3D, which is what keeps each file
// a few hundred KB instead of tens of megabytes.
// =============================================================================

/** Deterministic particle table for the dancer's drifting gold dust. */
const rMotes = Array.from({ length: 46 }, (_, i) => {
  const r = rng(7100 + i * 37);
  return { x: r(), y: r(), s: 0.6 + r() * 1.9, sp: 0.25 + r() * 0.65, ph: r() * Math.PI * 2, warm: r() > 0.45 };
});

/**
 * Lotus floats for the moon scene.
 *
 * Spread across the *whole* lake with a jittered grid rather than random x,
 * because pure randomness clumps — the first render had six flowers stacked in a
 * vertical line down the middle, which read as a bug rather than as a lake.
 */
const rLotus = Array.from({ length: 9 }, (_, i) => {
  const r = rng(8300 + i * 53);
  const col = i % 3;
  const row = Math.floor(i / 3);
  return {
    // Three columns, three depth rows, each cell jittered inside its own band.
    x: 0.13 + col * 0.33 + (r() - 0.5) * 0.16,
    y: 0.60 + row * 0.13 + (r() - 0.5) * 0.06,
    s: 0.42 + r() * 0.5,
    ph: r() * Math.PI * 2,
  };
});

/** Petal burst for the bouquet. */
const rPetals = Array.from({ length: 34 }, (_, i) => {
  const r = rng(9100 + i * 41);
  return { a: r() * Math.PI * 2, r0: 0.1 + r() * 0.5, s: 0.5 + r() * 1.1, spin: 1.4 + r() * 3.2, ph: r() * 6.28, hue: r() };
});

/**
 * 17. VŨ KHÚC CỔ TRANG — a classical court dancer.
 *
 * Timeline in three beats (the owner asked for a real dance, not a rotating
 * figure): t<0.28 she turns and the sleeves lift; 0.28<t<0.62 she fans open and
 * the raised sleeve traces an arc; t>0.62 the sleeves sweep down and gold dust
 * settles. Continuous secondary motion rides on the hair, sash and skirt.
 *
 * The body is drawn as an articulated silhouette — head, neck, torso, two arms
 * with long sleeves, skirt, feet in a dance stance — each part positioned by its
 * own eased parameter so the pose genuinely changes over the piece.
 */
function renderCoTrangMua(ctx, W, H, t, sz) {
  const env = envelope(t), cx = sz.cx, cy = sz.cy, u = sz.u;
  // Camera push: a tiny scale-up over the whole clip sells depth cheaply.
  const push = 1 + 0.045 * easeInOutCubic(t);
  ctx.save();
  ctx.globalAlpha = env;
  ctx.translate(cx, cy + 20 * u);
  ctx.scale(push, push);
  ctx.translate(-cx, -(cy + 20 * u));

  // ---- Layer 1: far bokeh (two red lanterns + smoke) -----------------------
  const lanternSway = 6 * Math.sin(t * 2.1);
  for (const side of [-1, 1]) {
    const lx = cx + side * 250 * u + lanternSway * side;
    const ly = cy - 210 * u;
    glow(ctx, lx, ly, 150 * u, 'rgba(255,120,86,0.42)', 'rgba(180,24,60,0.10)', 0.85);
    ctx.save();
    ctx.fillStyle = '#B31434';
    ctx.strokeStyle = 'rgba(255,214,140,0.92)';
    ctx.lineWidth = 3 * u;
    ctx.beginPath();
    ctx.ellipse(lx, ly, 34 * u, 44 * u, 0, 0, Math.PI * 2);
    ctx.fill();
    ctx.stroke();
    // Ribs + gold caps give the lantern volume instead of a flat blob.
    for (let k = -2; k <= 2; k++) {
      ctx.beginPath();
      ctx.ellipse(lx, ly, 34 * u, 44 * u, 0, 0, Math.PI * 2);
      ctx.save();
      ctx.strokeStyle = 'rgba(255,196,110,0.30)';
      ctx.lineWidth = 1.4 * u;
      ctx.beginPath();
      ctx.ellipse(lx + k * 11 * u, ly, 8 * u, 44 * u, 0, 0, Math.PI * 2);
      ctx.stroke();
      ctx.restore();
    }
    ctx.fillStyle = '#D9A24C';
    ctx.fillRect(lx - 20 * u, ly - 48 * u, 40 * u, 7 * u);
    ctx.fillRect(lx - 20 * u, ly + 41 * u, 40 * u, 7 * u);
    ctx.strokeStyle = 'rgba(255,214,140,0.7)';
    ctx.lineWidth = 2 * u;
    ctx.beginPath();
    ctx.moveTo(lx, ly - 48 * u);
    ctx.lineTo(lx, ly - 92 * u);
    ctx.stroke();
    ctx.restore();
  }

  // Distant gold fireworks — small, dim, slow so they read as depth.
  for (let k = 0; k < 3; k++) {
    const prog = ((t * 1.15 + k * 0.31) % 1);
    const fx = cx + (k - 1) * 168 * u;
    const fy = sz.top + 30 * u + k * 22 * u;
    const a = Math.sin(prog * Math.PI) * 0.55;
    if (a <= 0.02) continue;
    glow(ctx, fx, fy, (26 + prog * 62) * u, 'rgba(255,232,150,0.55)', 'rgba(255,168,64,0.12)', a);
    ctx.save();
    ctx.globalAlpha = env * a;
    ctx.strokeStyle = '#FFE7A8';
    ctx.lineWidth = 1.6 * u;
    for (let s = 0; s < 10; s++) {
      const ang = (s / 10) * Math.PI * 2 + k;
      const r1 = (10 + prog * 46) * u;
      const r2 = r1 + (12 + prog * 26) * u;
      ctx.beginPath();
      ctx.moveTo(fx + Math.cos(ang) * r1, fy + Math.sin(ang) * r1);
      ctx.lineTo(fx + Math.cos(ang) * r2, fy + Math.sin(ang) * r2);
      ctx.stroke();
    }
    ctx.restore();
  }

  // ---- Layer 2: the dancer -------------------------------------------------
  // Beat parameters.
  const turn = easeInOutCubic(clamp(t / 0.30));          // weight shift / turn
  const fanOpen = easeOutBack(clamp((t - 0.24) / 0.34)); // fan snaps open
  const sleeveArc = Math.sin(clamp((t - 0.30) / 0.52) * Math.PI); // raised sleeve arc
  const settle = easeOutCubic(clamp((t - 0.68) / 0.32)); // arms come down
  const breath = 0.02 * Math.sin(t * 5.4);
  const bodyLean = Math.sin(t * 3.1) * 0.055 * (1 - settle * 0.5);

  // Ground shadow anchors her in space.
  ctx.save();
  const shG = ctx.createRadialGradient(cx, cy + 300 * u, 0, cx, cy + 300 * u, 150 * u);
  shG.addColorStop(0, 'rgba(20,4,10,0.52)');
  shG.addColorStop(1, 'rgba(20,4,10,0)');
  ctx.fillStyle = shG;
  ctx.beginPath();
  ctx.ellipse(cx, cy + 300 * u, 150 * u, 34 * u, 0, 0, Math.PI * 2);
  ctx.fill();
  ctx.restore();

  ctx.save();
  // Pivot around the feet: translate TO the pivot, rotate/scale, then translate
  // BACK by the same amount so every part below can keep using absolute
  // coordinates. (Translating to the pivot and only undoing the local offset
  // would shift the whole figure by (cx, cy) — the first render drew the dancer
  // down in the bottom-right corner for exactly that reason.)
  const pivotX = cx;
  const pivotY = cy + 290 * u;
  ctx.translate(pivotX, pivotY);
  ctx.rotate(bodyLean);
  ctx.scale(1 + breath, 1 + breath);
  ctx.translate(-pivotX, -pivotY);

  // --- skirt: a wide layered skirt whose hem trails the turn ---
  const hemSwing = Math.sin(t * 4.2) * 26 * u;
  const skirtG = ctx.createLinearGradient(0, cy + 20 * u, 0, cy + 292 * u);
  skirtG.addColorStop(0, '#8E1230');
  skirtG.addColorStop(0.45, '#C81D4E');
  skirtG.addColorStop(0.82, '#E4566E');
  skirtG.addColorStop(1, '#F2A0A6');
  ctx.fillStyle = skirtG;
  ctx.beginPath();
  ctx.moveTo(cx - 46 * u, cy + 34 * u);
  ctx.bezierCurveTo(
    cx - 118 * u, cy + 120 * u,
    cx - 152 * u, cy + 208 * u,
    cx - 138 * u + hemSwing, cy + 292 * u,
  );
  ctx.quadraticCurveTo(cx + hemSwing * 0.3, cy + 312 * u, cx + 138 * u + hemSwing, cy + 292 * u);
  ctx.bezierCurveTo(
    cx + 152 * u, cy + 208 * u,
    cx + 118 * u, cy + 120 * u,
    cx + 46 * u, cy + 34 * u,
  );
  ctx.closePath();
  ctx.fill();
  // Gold hem band.
  ctx.strokeStyle = '#E8C87A';
  ctx.lineWidth = 5 * u;
  ctx.beginPath();
  ctx.moveTo(cx - 138 * u + hemSwing, cy + 290 * u);
  ctx.quadraticCurveTo(cx + hemSwing * 0.3, cy + 310 * u, cx + 138 * u + hemSwing, cy + 290 * u);
  ctx.stroke();
  // Skirt folds — vertical gradients that catch the lantern light.
  ctx.save();
  ctx.globalAlpha = env * 0.5;
  for (let i = -3; i <= 3; i++) {
    ctx.strokeStyle = i % 2 === 0 ? 'rgba(255,214,170,0.55)' : 'rgba(90,6,26,0.55)';
    ctx.lineWidth = 2.4 * u;
    ctx.beginPath();
    ctx.moveTo(cx + i * 13 * u, cy + 60 * u);
    ctx.quadraticCurveTo(
      cx + i * 30 * u + hemSwing * 0.5, cy + 180 * u,
      cx + i * 42 * u + hemSwing, cy + 288 * u,
    );
    ctx.stroke();
  }
  ctx.restore();

  // --- torso: fitted silk bodice ---
  const torsoG = ctx.createLinearGradient(cx - 40 * u, cy - 40 * u, cx + 40 * u, cy + 60 * u);
  torsoG.addColorStop(0, '#E9B85E');
  torsoG.addColorStop(0.5, '#C8873A');
  torsoG.addColorStop(1, '#8A5218');
  ctx.fillStyle = torsoG;
  ctx.beginPath();
  ctx.moveTo(cx - 34 * u, cy - 46 * u);
  ctx.quadraticCurveTo(cx - 44 * u, cy + 6 * u, cx - 40 * u, cy + 40 * u);
  ctx.lineTo(cx + 40 * u, cy + 40 * u);
  ctx.quadraticCurveTo(cx + 44 * u, cy + 6 * u, cx + 34 * u, cy - 46 * u);
  ctx.closePath();
  ctx.fill();
  // Sash + jade pendant.
  ctx.fillStyle = '#5E1420';
  ctx.beginPath();
  ctx.moveTo(cx - 44 * u, cy + 22 * u);
  ctx.quadraticCurveTo(cx, cy + 34 * u, cx + 44 * u, cy + 22 * u);
  ctx.lineTo(cx + 42 * u, cy + 40 * u);
  ctx.quadraticCurveTo(cx, cy + 52 * u, cx - 42 * u, cy + 40 * u);
  ctx.closePath();
  ctx.fill();
  glow(ctx, cx, cy + 52 * u, 16 * u, 'rgba(150,255,208,0.9)', 'rgba(46,190,140,0.25)', 1);
  ctx.fillStyle = '#9BF5CB';
  ctx.beginPath();
  ctx.arc(cx, cy + 52 * u, 5 * u, 0, Math.PI * 2);
  ctx.fill();

  // --- head, hair, ornaments ---
  const headY = cy - 96 * u + Math.sin(t * 3.4) * 2.6 * u;
  const headTilt = Math.sin(t * 2.7) * 0.09;
  ctx.save();
  ctx.translate(cx, headY);
  ctx.rotate(headTilt);
  // Hair mass behind, with two long side locks that actually swing.
  ctx.fillStyle = '#1B0D14';
  ctx.beginPath();
  ctx.ellipse(0, -4 * u, 40 * u, 44 * u, 0, 0, Math.PI * 2);
  ctx.fill();
  for (const side of [-1, 1]) {
    const sw = Math.sin(t * 3.6 + side) * 16 * u;
    ctx.beginPath();
    ctx.moveTo(side * 30 * u, -10 * u);
    ctx.bezierCurveTo(
      side * (56 * u + sw), 40 * u,
      side * (40 * u + sw * 1.5), 96 * u,
      side * (52 * u + sw), 146 * u,
    );
    ctx.lineTo(side * 40 * u, 142 * u);
    ctx.bezierCurveTo(side * (26 * u + sw), 92 * u, side * 34 * u, 40 * u, side * 20 * u, -8 * u);
    ctx.closePath();
    ctx.fill();
  }
  // Face.
  ctx.fillStyle = '#F6D8C0';
  ctx.beginPath();
  ctx.ellipse(0, 0, 24 * u, 30 * u, 0, 0, Math.PI * 2);
  ctx.fill();
  // Hair over the crown.
  ctx.fillStyle = '#1B0D14';
  ctx.beginPath();
  ctx.ellipse(0, -14 * u, 26 * u, 21 * u, 0, Math.PI, Math.PI * 2);
  ctx.fill();
  // Closed eyes + red lips — minimal, but it reads as a face at 720p.
  ctx.strokeStyle = '#3A1A22';
  ctx.lineWidth = 1.8 * u;
  ctx.lineCap = 'round';
  for (const side of [-1, 1]) {
    ctx.beginPath();
    ctx.moveTo(side * 12 * u, 2 * u);
    ctx.quadraticCurveTo(side * 7 * u, 4.5 * u, side * 3 * u, 2 * u);
    ctx.stroke();
  }
  ctx.fillStyle = '#C4304E';
  ctx.beginPath();
  ctx.ellipse(0, 15 * u, 5 * u, 3 * u, 0, 0, Math.PI * 2);
  ctx.fill();
  // Gold hairpin + tassel.
  ctx.strokeStyle = '#F0CE86';
  ctx.lineWidth = 2.6 * u;
  ctx.beginPath();
  ctx.moveTo(-22 * u, -26 * u);
  ctx.lineTo(20 * u, -34 * u);
  ctx.stroke();
  glow(ctx, 22 * u, -32 * u, 18 * u, 'rgba(255,236,170,0.9)', 'rgba(214,164,72,0.2)', 1);
  ctx.fillStyle = '#FFE9AE';
  ctx.beginPath();
  ctx.arc(22 * u, -32 * u, 5 * u, 0, Math.PI * 2);
  ctx.fill();
  ctx.restore();

  // --- arms + the long silk sleeves -----------------------------------------
  // Left arm: raised, sleeve draws a slow arc (beat 2).
  const leftLift = -0.55 - sleeveArc * 0.55 + settle * 0.5;
  drawSleeveArm(ctx, cx - 30 * u, cy - 40 * u, leftLift, -1, u, t, sleeveArc, '#E7C97E', '#B98A34');
  // Right arm: holds the fan, sweeps across on beat 2.
  const rightLift = 0.40 + sleeveArc * 0.28 - settle * 0.35;
  drawSleeveArm(ctx, cx + 30 * u, cy - 40 * u, rightLift, 1, u, t, sleeveArc, '#E7C97E', '#B98A34');

  // The fan itself, opening with the beat.
  ctx.save();
  const fanAng = -0.35 + sleeveArc * 0.75 - settle * 0.35;
  ctx.translate(cx + 78 * u + sleeveArc * 34 * u, cy - 78 * u - sleeveArc * 40 * u);
  ctx.rotate(fanAng);
  const fanR = 64 * u;
  const spread = 0.30 + fanOpen * 0.86; // radians each side
  const fg = ctx.createRadialGradient(0, 0, 4 * u, 0, 0, fanR);
  fg.addColorStop(0, 'rgba(255,248,214,0.98)');
  fg.addColorStop(0.55, 'rgba(255,214,140,0.92)');
  fg.addColorStop(1, 'rgba(214,150,64,0.65)');
  ctx.fillStyle = fg;
  ctx.beginPath();
  ctx.moveTo(0, 0);
  ctx.arc(0, 0, fanR, -Math.PI / 2 - spread, -Math.PI / 2 + spread);
  ctx.closePath();
  ctx.fill();
  ctx.strokeStyle = 'rgba(120,72,20,0.75)';
  ctx.lineWidth = 1.5 * u;
  for (let i = -5; i <= 5; i++) {
    const a = -Math.PI / 2 + (i / 5) * spread;
    ctx.beginPath();
    ctx.moveTo(0, 0);
    ctx.lineTo(Math.cos(a) * fanR, Math.sin(a) * fanR);
    ctx.stroke();
  }
  ctx.strokeStyle = '#7A4A16';
  ctx.lineWidth = 3 * u;
  ctx.beginPath();
  ctx.arc(0, 0, fanR, -Math.PI / 2 - spread, -Math.PI / 2 + spread);
  ctx.stroke();
  glow(ctx, 0, 0, 26 * u, 'rgba(255,246,208,0.95)', 'rgba(255,196,96,0.3)', 1);
  ctx.restore();

  // Feet in a dance stance (small, mostly hidden by the skirt).
  ctx.fillStyle = '#F0D2B8';
  ctx.beginPath();
  ctx.ellipse(cx - 26 * u, cy + 296 * u, 20 * u, 8 * u, -0.18, 0, Math.PI * 2);
  ctx.fill();
  ctx.beginPath();
  ctx.ellipse(cx + 30 * u, cy + 298 * u, 20 * u, 8 * u, 0.14, 0, Math.PI * 2);
  ctx.fill();

  ctx.restore(); // dancer

  // ---- Layer 3: foreground gold dust (parallax in front of the hero) --------
  for (let i = 0; i < rMotes.length; i++) {
    const m = rMotes[i];
    const prog = (m.y + t * m.sp) % 1;
    const px = sz.left + ((m.x + Math.sin(t * 1.3 + m.ph) * 0.05 + 1) % 1) * sz.sw;
    const py = lerp(sz.bottom, sz.top, prog);
    const a = env * Math.sin(prog * Math.PI) * 0.9;
    if (a <= 0.02) continue;
    if (m.warm) {
      glow(ctx, px, py, m.s * 7 * u, 'rgba(255,244,196,0.95)', 'rgba(240,190,96,0.28)', a);
    } else {
      ctx.save();
      ctx.globalAlpha = a * 0.85;
      ctx.fillStyle = '#FFF6D8';
      drawStar4(ctx, px, py, m.s * 3.2 * u, t * 2.4 + m.ph);
      ctx.restore();
    }
  }

  ctx.restore();
}

/** One arm plus its long silk sleeve, drawn from the shoulder. */
function drawSleeveArm(ctx, sx, sy, angle, side, u, t, arc, c1, c2) {
  ctx.save();
  ctx.translate(sx, sy);
  ctx.rotate(angle * side);
  // Upper arm sleeve: a tapered ribbon.
  const len = 96 * u;
  const g = ctx.createLinearGradient(0, 0, len * side, len * 0.35);
  g.addColorStop(0, c1);
  g.addColorStop(1, c2);
  ctx.fillStyle = g;
  ctx.beginPath();
  ctx.moveTo(-13 * u, -10 * u);
  ctx.quadraticCurveTo(len * 0.55 * side, -22 * u, len * side, 6 * u);
  ctx.quadraticCurveTo(len * 0.55 * side, 30 * u, -13 * u, 12 * u);
  ctx.closePath();
  ctx.fill();
  // The long trailing sleeve, waving.
  const wave = Math.sin(t * 4.6 + side) * 26 * u;
  ctx.strokeStyle = 'rgba(255,232,182,0.92)';
  ctx.lineWidth = 13 * u;
  ctx.lineCap = 'round';
  ctx.beginPath();
  ctx.moveTo(len * side, 6 * u);
  ctx.bezierCurveTo(
    (len + 46) * side, 40 * u + wave,
    (len + 22) * side, 106 * u + wave,
    (len + 86) * side + wave * 0.6, 138 * u + arc * 30 * u,
  );
  ctx.stroke();
  ctx.strokeStyle = 'rgba(214,164,72,0.55)';
  ctx.lineWidth = 3 * u;
  ctx.stroke();
  ctx.restore();
}

/**
 * 18. SOI TRĂNG SÁNG — a girl on a stone bridge watching the moon rise.
 *
 * Depth stack, back to front: night sky wash → dozens of stars → the moon (with
 * real craters and a corona that brightens over the clip) → the lake with a
 * mirrored moon and sliding ripple bands → the lake shore and lotus → the bridge
 * and the seated silhouette → drifting mist → fireflies.
 */
function renderSoiTrang(ctx, W, H, t, sz) {
  const env = envelope(t), cx = sz.cx, cy = sz.cy, u = sz.u;
  // "Trăng sáng dần lên": the moon brightens across the piece.
  const moonGlow = 0.45 + 0.55 * easeInOutCubic(t);
  ctx.save();
  ctx.globalAlpha = env;

  // ---- night sky wash ------------------------------------------------------
  // A rect fill would leave a hard rectangle floating in the middle of the
  // screen — very visible on a real room, because the effect sits on top of live
  // video. So the wash is a radial bloom that reaches full opacity at the centre
  // and fades to nothing well before the canvas edge, which reads as haze rather
  // than as a panel.
  const skyCx = cx;
  const skyCy = sz.top + 190 * u;
  const skyG = ctx.createRadialGradient(skyCx, skyCy, 20 * u, skyCx, skyCy, 560 * u);
  skyG.addColorStop(0, 'rgba(24,36,74,0.92)');
  skyG.addColorStop(0.35, 'rgba(20,32,66,0.72)');
  skyG.addColorStop(0.66, 'rgba(14,24,52,0.34)');
  skyG.addColorStop(1, 'rgba(10,18,40,0)');
  ctx.fillStyle = skyG;
  ctx.beginPath();
  ctx.arc(skyCx, skyCy, 560 * u, 0, Math.PI * 2);
  ctx.fill();

  // ---- stars ---------------------------------------------------------------
  const starR = rng(8401);
  for (let i = 0; i < 74; i++) {
    const sx = sz.left + starR() * sz.sw;
    const sy = sz.top + starR() * sz.sh * 0.5;
    const tw = 0.35 + 0.65 * Math.abs(Math.sin(t * (1.6 + starR() * 2.4) + i));
    ctx.save();
    ctx.globalAlpha = env * tw * 0.9;
    ctx.fillStyle = i % 7 === 0 ? '#FFE9B0' : '#DCEBFF';
    drawStar4(ctx, sx, sy, (1.1 + starR() * 1.9) * u, t * 0.6 + i);
    ctx.restore();
  }

  // ---- the moon ------------------------------------------------------------
  const moonR = 132 * u;
  const moonX = cx + 26 * u;
  const moonY = sz.top + 132 * u;
  glow(ctx, moonX, moonY, moonR * 3.1, 'rgba(232,242,255,0.55)', 'rgba(120,164,255,0.10)', moonGlow);
  glow(ctx, moonX, moonY, moonR * 1.5, 'rgba(255,255,250,0.92)', 'rgba(200,222,255,0.28)', moonGlow);
  const moonG = ctx.createRadialGradient(
    moonX - moonR * 0.28, moonY - moonR * 0.32, moonR * 0.1,
    moonX, moonY, moonR,
  );
  moonG.addColorStop(0, '#FFFEFA');
  moonG.addColorStop(0.62, '#F2F4E8');
  moonG.addColorStop(0.92, '#D8DFD2');
  moonG.addColorStop(1, '#C2CCBE');
  ctx.fillStyle = moonG;
  ctx.beginPath();
  ctx.arc(moonX, moonY, moonR, 0, Math.PI * 2);
  ctx.fill();
  // Craters: soft, low-contrast, and clipped inside the disc.
  ctx.save();
  ctx.beginPath();
  ctx.arc(moonX, moonY, moonR, 0, Math.PI * 2);
  ctx.clip();
  const craterR = rng(8501);
  for (let i = 0; i < 13; i++) {
    const ca = craterR() * Math.PI * 2;
    const cr = Math.sqrt(craterR()) * moonR * 0.82;
    const crr = (7 + craterR() * 20) * u;
    ctx.fillStyle = 'rgba(178,190,178,' + (0.10 + craterR() * 0.16).toFixed(3) + ')';
    ctx.beginPath();
    ctx.ellipse(moonX + Math.cos(ca) * cr, moonY + Math.sin(ca) * cr, crr, crr * 0.92, ca, 0, Math.PI * 2);
    ctx.fill();
  }
  ctx.restore();

  // ---- lake + mirror moon --------------------------------------------------
  // This is an *alpha overlay onto live video*, not a full-screen scene, so the
  // lake must stay atmospheric: a heavy opaque disc would black out the stream
  // behind it. Max alpha is deliberately low (~0.4) and the gradient reaches zero
  // well inside the geometric circle, which is what removes the visible rim.
  const waterTop = moonY + moonR + 44 * u;
  const waterH = sz.bottom - waterTop;
  const waterCy = waterTop + waterH * 0.26;
  const waterRx = sz.sw * 0.88;
  const waterRy = waterH * 1.02;
  ctx.save();
  ctx.translate(cx, waterCy);
  ctx.scale(1, waterRy / waterRx);
  const waterG = ctx.createRadialGradient(0, 0, 0, 0, 0, waterRx);
  waterG.addColorStop(0, 'rgba(34,62,102,0.42)');
  waterG.addColorStop(0.30, 'rgba(26,50,88,0.34)');
  waterG.addColorStop(0.55, 'rgba(18,36,68,0.20)');
  waterG.addColorStop(0.78, 'rgba(12,24,48,0.07)');
  waterG.addColorStop(1, 'rgba(8,18,38,0)');
  ctx.fillStyle = waterG;
  ctx.beginPath();
  ctx.arc(0, 0, waterRx, 0, Math.PI * 2);
  ctx.fill();
  ctx.restore();

  // Mirrored moon: a vertical column of horizontal glints that slide sideways.
  ctx.save();
  ctx.beginPath();
  ctx.rect(sz.left, waterTop, sz.sw, sz.bottom - waterTop);
  ctx.clip();
  const colW = moonR * 1.5;
  for (let i = 0; i < 22; i++) {
    const f = i / 21;
    const gy = waterTop + f * (sz.bottom - waterTop) * 0.92;
    const halfW = colW * (1 - f * 0.55);
    const alpha = moonGlow * (0.5 - f * 0.42);
    if (alpha <= 0.01) continue;
    const slide = Math.sin(t * 3.4 + i * 0.9) * 16 * u * (0.4 + f);
    ctx.save();
    ctx.globalAlpha = env * Math.max(0, alpha);
    const gl = ctx.createLinearGradient(moonX - halfW, 0, moonX + halfW, 0);
    gl.addColorStop(0, 'rgba(226,240,255,0)');
    gl.addColorStop(0.5, 'rgba(246,252,255,0.92)');
    gl.addColorStop(1, 'rgba(226,240,255,0)');
    ctx.fillStyle = gl;
    ctx.beginPath();
    ctx.ellipse(moonX + slide, gy, halfW, (2.4 + f * 2.2) * u, 0, 0, Math.PI * 2);
    ctx.fill();
    ctx.restore();
  }
  // Ripple bands across the whole lake.
  for (let i = 0; i < 9; i++) {
    const ry = waterTop + ((t * 26 + i * 40) % (sz.bottom - waterTop));
    const a = 0.16 * Math.sin((ry - waterTop) / (sz.bottom - waterTop) * Math.PI);
    if (a <= 0.01) continue;
    ctx.save();
    ctx.globalAlpha = env * a;
    ctx.strokeStyle = '#B9D8FF';
    ctx.lineWidth = 1.5 * u;
    ctx.beginPath();
    for (let x = 0; x <= sz.sw; x += 12 * u) {
      const yy = ry + Math.sin(x * 0.02 + t * 4 + i) * 3.2 * u;
      if (x === 0) ctx.moveTo(sz.left + x, yy);
      else ctx.lineTo(sz.left + x, yy);
    }
    ctx.stroke();
    ctx.restore();
  }
  ctx.restore();

  // ---- lotus floats --------------------------------------------------------
  for (const lo of rLotus) {
    const lx = sz.left + lo.x * sz.sw;
    const ly = sz.top + lo.y * sz.sh;
    const bob = Math.sin(t * 2.2 + lo.ph) * 4 * u;
    ctx.save();
    ctx.translate(lx, ly + bob);
    ctx.scale(lo.s, lo.s);
    for (let p = 0; p < 6; p++) {
      const a = (p / 6) * Math.PI * 2 + t * 0.4;
      ctx.fillStyle = p % 2 === 0 ? 'rgba(255,206,224,0.92)' : 'rgba(255,238,246,0.92)';
      ctx.beginPath();
      ctx.ellipse(Math.cos(a) * 11 * u, Math.sin(a) * 6 * u, 11 * u, 6 * u, a, 0, Math.PI * 2);
      ctx.fill();
    }
    glow(ctx, 0, 0, 13 * u, 'rgba(255,240,150,0.9)', 'rgba(255,200,90,0.2)', 0.9);
    ctx.fillStyle = '#FFE59A';
    ctx.beginPath();
    ctx.arc(0, 0, 4 * u, 0, Math.PI * 2);
    ctx.fill();
    ctx.restore();
  }

  // ---- stone bridge + the seated girl --------------------------------------
  const bridgeY = waterTop + 34 * u;
  // Bridge deck.
  ctx.fillStyle = 'rgba(64,72,92,0.96)';
  ctx.beginPath();
  ctx.moveTo(cx - 210 * u, bridgeY + 26 * u);
  ctx.quadraticCurveTo(cx, bridgeY - 46 * u, cx + 210 * u, bridgeY + 26 * u);
  ctx.lineTo(cx + 210 * u, bridgeY + 54 * u);
  ctx.quadraticCurveTo(cx, bridgeY - 18 * u, cx - 210 * u, bridgeY + 54 * u);
  ctx.closePath();
  ctx.fill();
  // Bridge rim light from the moon.
  ctx.strokeStyle = 'rgba(198,222,255,0.72)';
  ctx.lineWidth = 3 * u;
  ctx.beginPath();
  ctx.moveTo(cx - 210 * u, bridgeY + 26 * u);
  ctx.quadraticCurveTo(cx, bridgeY - 46 * u, cx + 210 * u, bridgeY + 26 * u);
  ctx.stroke();
  // Balusters.
  for (let i = -4; i <= 4; i++) {
    const bx = cx + i * 44 * u;
    const by = bridgeY - 10 * u + Math.abs(i) * 5 * u;
    ctx.fillStyle = 'rgba(82,92,114,0.95)';
    ctx.fillRect(bx - 3.5 * u, by - 26 * u, 7 * u, 30 * u);
    ctx.fillStyle = 'rgba(176,204,242,0.55)';
    ctx.fillRect(bx - 3.5 * u, by - 26 * u, 2.2 * u, 30 * u);
  }

  // The girl: seated silhouette with a pale silk dress catching the moon.
  const seatX = cx - 40 * u;
  const seatY = bridgeY - 34 * u;
  ctx.save();
  ctx.translate(seatX, seatY);
  ctx.rotate(-0.06 + Math.sin(t * 1.7) * 0.015);
  // Dress: a seated cone of pale silk.
  const dressG = ctx.createLinearGradient(0, -20 * u, 0, 52 * u);
  dressG.addColorStop(0, 'rgba(246,250,255,0.98)');
  dressG.addColorStop(0.55, 'rgba(214,226,244,0.95)');
  dressG.addColorStop(1, 'rgba(150,172,204,0.85)');
  ctx.fillStyle = dressG;
  ctx.beginPath();
  ctx.moveTo(-9 * u, -18 * u);
  ctx.bezierCurveTo(-34 * u, 6 * u, -46 * u, 34 * u, -50 * u, 54 * u);
  ctx.quadraticCurveTo(0, 66 * u, 50 * u, 54 * u);
  ctx.bezierCurveTo(44 * u, 32 * u, 32 * u, 6 * u, 10 * u, -18 * u);
  ctx.closePath();
  ctx.fill();
  // Torso.
  ctx.fillStyle = 'rgba(238,244,252,0.98)';
  ctx.beginPath();
  ctx.moveTo(-11 * u, -46 * u);
  ctx.quadraticCurveTo(-15 * u, -24 * u, -9 * u, -14 * u);
  ctx.lineTo(10 * u, -14 * u);
  ctx.quadraticCurveTo(15 * u, -26 * u, 11 * u, -46 * u);
  ctx.closePath();
  ctx.fill();
  // Arms folded in the lap.
  ctx.strokeStyle = 'rgba(240,246,254,0.95)';
  ctx.lineWidth = 7 * u;
  ctx.lineCap = 'round';
  ctx.beginPath();
  ctx.moveTo(-10 * u, -36 * u);
  ctx.quadraticCurveTo(-22 * u, -6 * u, -4 * u, 6 * u);
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(11 * u, -36 * u);
  ctx.quadraticCurveTo(4 * u, -8 * u, 12 * u, 5 * u);
  ctx.stroke();
  // Head + hair.
  ctx.fillStyle = 'rgba(236,242,250,0.99)';
  ctx.beginPath();
  ctx.arc(0, -58 * u, 13 * u, 0, Math.PI * 2);
  ctx.fill();
  ctx.fillStyle = '#161E30';
  ctx.beginPath();
  ctx.arc(0, -60 * u, 14 * u, Math.PI * 0.92, Math.PI * 2.08);
  ctx.fill();
  // Long hair down the back, drifting.
  const hairSw = Math.sin(t * 2.4) * 6 * u;
  ctx.beginPath();
  ctx.moveTo(-13 * u, -58 * u);
  ctx.bezierCurveTo(-26 * u + hairSw, -30 * u, -22 * u + hairSw, 10 * u, -16 * u + hairSw, 26 * u);
  ctx.lineTo(-4 * u, 20 * u);
  ctx.bezierCurveTo(-10 * u, -8 * u, -8 * u, -38 * u, -6 * u, -58 * u);
  ctx.closePath();
  ctx.fill();
  // Moon rim light along the silhouette — the single detail that sells the 3D.
  ctx.strokeStyle = 'rgba(226,240,255,0.9)';
  ctx.lineWidth = 2.4 * u;
  ctx.beginPath();
  ctx.moveTo(10 * u, -50 * u);
  ctx.quadraticCurveTo(16 * u, -26 * u, 12 * u, -14 * u);
  ctx.stroke();
  ctx.beginPath();
  ctx.arc(0, -58 * u, 13 * u, -Math.PI * 0.35, Math.PI * 0.42);
  ctx.stroke();
  ctx.restore();

  // ---- drifting mist -------------------------------------------------------
  for (let k = 0; k < 4; k++) {
    const mx = sz.left + (((t * (14 + k * 9) + k * 180) % (sz.sw + 260)) - 130);
    const my = waterTop + 30 * u + k * 26 * u;
    const ma = 0.10 + 0.05 * Math.sin(t * 2 + k);
    ctx.save();
    ctx.globalAlpha = env * ma;
    glow(ctx, mx, my, (110 + k * 26) * u, 'rgba(198,222,255,0.75)', 'rgba(120,160,220,0.10)', 1);
    ctx.restore();
  }

  // ---- fireflies -----------------------------------------------------------
  const ffR = rng(8701);
  for (let i = 0; i < 20; i++) {
    const fx = sz.left + ((ffR() + Math.sin(t * 0.9 + i) * 0.06 + 1) % 1) * sz.sw;
    const fy = sz.top + (((ffR() + Math.sin(t * 1.4 + i * 2) * 0.05) % 1 + 1) % 1) * sz.sh;
    const fa = 0.35 + 0.65 * Math.abs(Math.sin(t * 3.1 + i * 1.7));
    glow(ctx, fx, fy, 11 * u, 'rgba(255,246,168,0.98)', 'rgba(220,255,150,0.18)', fa);
  }

  ctx.restore();
}

/**
 * 19. DÂNG HOA NGUYỆT QUẾ — a bouquet of white roses and pink carnations.
 *
 * The bouquet grows from the bottom: stems extend, buds open petal by petal, then
 * petals detach and spiral outward while sparkles ride on top. Each bloom is a
 * layered set of bezier petals with its own gradient, so it reads as a flower
 * rather than a coloured circle.
 */
function renderTangHoa(ctx, W, H, t, sz) {
  const env = envelope(t), cx = sz.cx, cy = sz.cy, u = sz.u;
  const grow = easeOutCubic(clamp(t / 0.34));
  const bloom = easeOutBack(clamp((t - 0.18) / 0.40));
  const burst = easeOutCubic(clamp((t - 0.42) / 0.58));
  ctx.save();
  ctx.globalAlpha = env;

  glow(ctx, cx, cy - 20 * u, 250 * u * grow, 'rgba(255,238,236,0.60)', 'rgba(255,168,196,0.14)', 1);
  glow(ctx, cx, cy - 60 * u, 150 * u * bloom, 'rgba(255,252,224,0.55)', 'rgba(255,214,140,0.16)', 1);

  // Wrapping paper cone behind the blooms: a soft cream trapezoid with a fold.
  ctx.save();
  ctx.translate(cx, cy + 40 * u);
  const wrapG = ctx.createLinearGradient(0, -10 * u, 0, 150 * u);
  wrapG.addColorStop(0, 'rgba(255,250,244,0.96)');
  wrapG.addColorStop(0.7, 'rgba(240,226,206,0.92)');
  wrapG.addColorStop(1, 'rgba(206,182,150,0.78)');
  ctx.fillStyle = wrapG;
  ctx.beginPath();
  ctx.moveTo(-64 * u, -6 * u);
  ctx.lineTo(64 * u, -6 * u);
  ctx.lineTo(26 * u, 148 * u);
  ctx.lineTo(-26 * u, 148 * u);
  ctx.closePath();
  ctx.fill();
  ctx.strokeStyle = 'rgba(214,186,144,0.75)';
  ctx.lineWidth = 2 * u;
  ctx.beginPath();
  ctx.moveTo(0, -4 * u);
  ctx.lineTo(0, 146 * u);
  ctx.stroke();
  ctx.restore();

  // Stems fan out from the wrap and extend with "grow".
  const stems = [-1.0, -0.62, -0.24, 0.2, 0.58, 0.98];
  for (let i = 0; i < stems.length; i++) {
    const spread = stems[i];
    const topX = cx + spread * 104 * u;
    const topY = cy - 44 * u - Math.abs(spread) * -18 * u;
    const reach = 0.35 + 0.65 * grow;
    ctx.strokeStyle = '#3E7D4A';
    ctx.lineWidth = (4.4 - Math.abs(spread) * 1.2) * u;
    ctx.lineCap = 'round';
    ctx.beginPath();
    ctx.moveTo(cx + spread * 14 * u, cy + 138 * u);
    ctx.quadraticCurveTo(
      cx + spread * 44 * u,
      lerp(cy + 138 * u, cy + 40 * u, reach),
      lerp(cx + spread * 14 * u, topX, reach),
      lerp(cy + 138 * u, topY, reach),
    );
    ctx.stroke();
    // Two leaves per stem.
    for (const leafSide of [-1, 1]) {
      const lf = 0.35 + 0.2 * leafSide + 0.1 * i;
      const lx = lerp(cx + spread * 20 * u, topX, lf);
      const ly = lerp(cy + 120 * u, topY, lf);
      ctx.fillStyle = leafSide < 0 ? '#4E9A5A' : '#6FB86A';
      ctx.beginPath();
      ctx.ellipse(
        lx + leafSide * 20 * u,
        ly,
        22 * u,
        9 * u,
        leafSide * 0.55 + spread * 0.3,
        0,
        Math.PI * 2,
      );
      ctx.fill();
    }
  }

  // The blooms themselves.
  const isRose = [true, false, true, false, true, false];
  for (let i = 0; i < stems.length; i++) {
    const spread = stems[i];
    const bx = cx + spread * 104 * u;
    const by = cy - 44 * u + Math.abs(spread) * 22 * u;
    const scale = (0.82 + (1 - Math.abs(spread)) * 0.34) * (0.55 + 0.45 * bloom);
    drawBloom(ctx, bx, by, 42 * u * scale, isRose[i], t, i, u);
  }

  // Ribbon bow at the wrap mouth.
  ctx.save();
  ctx.translate(cx, cy + 34 * u);
  const bowW = 46 * u * (0.7 + 0.3 * bloom);
  ctx.fillStyle = '#E8C87A';
  for (const side of [-1, 1]) {
    ctx.beginPath();
    ctx.moveTo(0, 0);
    ctx.bezierCurveTo(side * bowW * 0.8, -bowW * 0.55, side * bowW, bowW * 0.35, 0, bowW * 0.16);
    ctx.closePath();
    ctx.fill();
  }
  glow(ctx, 0, 0, 20 * u, 'rgba(255,246,206,0.95)', 'rgba(214,164,72,0.28)', 1);
  ctx.fillStyle = '#FFEFC0';
  ctx.beginPath();
  ctx.arc(0, 0, 7 * u, 0, Math.PI * 2);
  ctx.fill();
  // Dangling ribbon tails.
  ctx.strokeStyle = 'rgba(232,200,122,0.95)';
  ctx.lineWidth = 6 * u;
  ctx.lineCap = 'round';
  for (const side of [-1, 1]) {
    ctx.beginPath();
    ctx.moveTo(side * 5 * u, 4 * u);
    ctx.quadraticCurveTo(
      side * 16 * u + Math.sin(t * 3 + side) * 8 * u,
      bowW * 0.85,
      side * 10 * u + Math.sin(t * 3.4 + side) * 12 * u,
      bowW * 1.5,
    );
    ctx.stroke();
  }
  ctx.restore();

  // Flying petals: spiral outward once the blooms open.
  if (burst > 0.01) {
    for (const p of rPetals) {
      const prog = clamp(burst * (0.7 + p.s * 0.6));
      const ang = p.a + t * p.spin * 0.7;
      const dist = (30 + p.r0 * 200) * u * prog;
      const px = cx + Math.cos(ang) * dist;
      const py = cy - 30 * u + Math.sin(ang) * dist * 0.72 - prog * 46 * u + Math.sin(t * 4 + p.ph) * 12 * u;
      const a = Math.sin(prog * Math.PI) * 0.95;
      if (a <= 0.02) continue;
      ctx.save();
      ctx.globalAlpha = env * a;
      ctx.translate(px, py);
      ctx.rotate(ang + t * p.spin);
      // A petal is a two-cubic teardrop, tinted per-particle.
      const warm = p.hue > 0.5;
      ctx.fillStyle = warm ? '#FFE1EC' : '#FFF4E2';
      ctx.strokeStyle = warm ? 'rgba(214,120,152,0.55)' : 'rgba(214,186,140,0.5)';
      ctx.lineWidth = 1.4 * u;
      ctx.beginPath();
      ctx.moveTo(0, -8 * u * p.s);
      ctx.bezierCurveTo(9 * u * p.s, -5 * u * p.s, 8 * u * p.s, 5 * u * p.s, 0, 8 * u * p.s);
      ctx.bezierCurveTo(-8 * u * p.s, 5 * u * p.s, -9 * u * p.s, -5 * u * p.s, 0, -8 * u * p.s);
      ctx.closePath();
      ctx.fill();
      ctx.stroke();
      ctx.restore();
    }
  }

  // Sparkles on top of everything.
  const spR = rng(9301);
  for (let i = 0; i < 22; i++) {
    const sx = cx + (spR() - 0.5) * 280 * u;
    const sy = cy - 60 * u + (spR() - 0.5) * 220 * u;
    const tw = Math.abs(Math.sin(t * (2.4 + spR() * 2.2) + i * 1.3));
    const a = env * tw * bloom;
    if (a <= 0.03) continue;
    glow(ctx, sx, sy, (10 + spR() * 12) * u, 'rgba(255,252,220,0.98)', 'rgba(255,214,140,0.22)', a);
    ctx.save();
    ctx.globalAlpha = a;
    ctx.fillStyle = '#FFFBE4';
    drawStar4(ctx, sx, sy, (3 + spR() * 5) * u, t * 2 + i);
    ctx.restore();
  }

  // Two little hearts weaving through the bouquet.
  for (let h = 0; h < 2; h++) {
    const prog = ((t * 0.9 + h * 0.5) % 1);
    const hx = cx + Math.sin(prog * Math.PI * 2 + h * 2) * 92 * u;
    const hy = cy + 40 * u - prog * 210 * u;
    const a = Math.sin(prog * Math.PI) * 0.9;
    if (a <= 0.02) continue;
    ctx.save();
    ctx.globalAlpha = env * a;
    ctx.fillStyle = h === 0 ? '#FF7FA8' : '#FFC7DA';
    drawHeart(ctx, hx, hy, 17 * u);
    ctx.fill();
    ctx.restore();
  }

  ctx.restore();
}

/** One layered bloom. Roses are tight concentric petals; carnations are frilly. */
function drawBloom(ctx, bx, by, r, isRose, t, seed, u) {
  const open = 0.75 + 0.25 * Math.sin(t * 3 + seed);
  ctx.save();
  ctx.translate(bx, by);
  if (isRose) {
    // Outer petals, largest first, alternating light/dark for depth.
    const rings = [
      { n: 7, rad: 1.0, col: '#FFF6EF', stroke: '#E8C6C0' },
      { n: 6, rad: 0.68, col: '#FFEDE6', stroke: '#DCA8A4' },
      { n: 5, rad: 0.40, col: '#FFE0DA', stroke: '#CE8E8C' },
    ];
    for (const ring of rings) {
      for (let i = 0; i < ring.n; i++) {
        const a = (i / ring.n) * Math.PI * 2 + seed * 0.4 + t * 0.22;
        ctx.save();
        ctx.rotate(a);
        ctx.translate(0, -r * ring.rad * 0.42 * open);
        ctx.fillStyle = ring.col;
        ctx.strokeStyle = ring.stroke;
        ctx.lineWidth = 1.3 * u;
        ctx.beginPath();
        ctx.ellipse(0, 0, r * ring.rad * 0.52, r * ring.rad * 0.38, 0, 0, Math.PI * 2);
        ctx.fill();
        ctx.stroke();
        ctx.restore();
      }
    }
    // The core spiral.
    ctx.fillStyle = '#FFE9DC';
    ctx.beginPath();
    ctx.arc(0, 0, r * 0.20 * open, 0, Math.PI * 2);
    ctx.fill();
  } else {
    // Carnation: many small frilled lobes on a pink base.
    const baseG = ctx.createRadialGradient(0, 0, r * 0.1, 0, 0, r * 0.8);
    baseG.addColorStop(0, '#FFD7E4');
    baseG.addColorStop(1, '#F08CB0');
    ctx.fillStyle = baseG;
    ctx.beginPath();
    ctx.arc(0, 0, r * 0.62 * open, 0, Math.PI * 2);
    ctx.fill();
    for (let i = 0; i < 12; i++) {
      const a = (i / 12) * Math.PI * 2 + seed;
      ctx.save();
      ctx.rotate(a);
      ctx.translate(0, -r * 0.42 * open);
      ctx.fillStyle = i % 2 === 0 ? '#FFC2D6' : '#FFE3EC';
      ctx.beginPath();
      // A frilled lobe: a small scalloped triangle.
      ctx.moveTo(-r * 0.16, 0);
      ctx.quadraticCurveTo(-r * 0.10, -r * 0.26, 0, -r * 0.30);
      ctx.quadraticCurveTo(r * 0.10, -r * 0.26, r * 0.16, 0);
      ctx.closePath();
      ctx.fill();
      ctx.restore();
    }
  }
  ctx.restore();
}


// ============================================================================
// v8.0.0 — four more alpha vector gifts.
//
// Each follows the same contract as everything above: draw only inside the
// Livestream Safe Zone, fade in/out with envelope(t) so the final frame is
// fully transparent, and never paint an opaque background (the app composites
// this over live video).
// ============================================================================

// ---------------------------------------------------------------------------
// 1. PHÁO ĐĂNG — Sky Lanterns
//
// A river of paper lanterns rising. Each lantern is a warm rounded body with a
// darker top cap and a bright inner flame, drifting up on separate depth layers
// so the field reads volumetric rather than as a flat grid of stickers.
// ---------------------------------------------------------------------------


// ---------------------------------------------------------------------------
// 2. CẦU VỒNG SAO — Starlight Rainbow
//
// Seven arcs of light hanging in the sky with a slow travelling shimmer, each
// band drawn as a chain of soft dots so it sparkles instead of reading as a
// flat ribbon of paint.
// ---------------------------------------------------------------------------


// ---------------------------------------------------------------------------
// 3. ĐÊN LỒNG ĐÊM TRĂNG — Moonlit Lanterns
//
// A radial mandala of hanging lanterns around a full moon, swaying on their
// strings. The moon is drawn with a real limb-darkening gradient so it reads as
// a sphere rather than a flat disc.
// ---------------------------------------------------------------------------


// ---------------------------------------------------------------------------
// 4. HOA ANH ĐÀO BAY — Falling Sakura
//
// A gentle blizzard of cherry petals. Each petal is a small notched teardrop
// that flips edge-on as it falls, which is what sells the 3D tumble on a 2D
// canvas; the depth bands differ in size, alpha and fall speed.
// ---------------------------------------------------------------------------



// ---------------------------------------------------------------------------
// Shared: a lantern body used by phao_dang and den_long.
//
// scale is the half-width in pixels; hue picks the paper colour. Drawing it
// in one place means the two gifts stay visually consistent and a future tweak
// only has to happen once.
// ---------------------------------------------------------------------------
function drawPaperLantern(ctx, x, y, scale, hue, flicker, u) {
  const s = scale;
  // Halo — deliberately tight (1.55x). Anything wider and neighbouring lanterns
  // merge into a single glowing mass, which is exactly the bug this fixes.
  glow(ctx, x, y, s * 1.55, hue.halo, 'rgba(255,150,60,0.0)', 0.42 * flicker);

  // Body: a barrel that is widest just above the middle.
  const bodyG = ctx.createLinearGradient(x, y - s, x, y + s);
  bodyG.addColorStop(0, hue.top);
  bodyG.addColorStop(0.5, hue.mid);
  bodyG.addColorStop(1, hue.bottom);
  ctx.fillStyle = bodyG;
  ctx.beginPath();
  ctx.moveTo(x - s * 0.62, y - s * 0.80);
  ctx.bezierCurveTo(x - s * 1.02, y - s * 0.10, x - s * 0.90, y + s * 0.62, x - s * 0.36, y + s * 0.90);
  ctx.lineTo(x + s * 0.36, y + s * 0.90);
  ctx.bezierCurveTo(x + s * 0.90, y + s * 0.62, x + s * 1.02, y - s * 0.10, x + s * 0.62, y - s * 0.80);
  ctx.closePath();
  ctx.fill();

  // Vertical ribs give it the paper-lantern read.
  ctx.strokeStyle = hue.rib;
  ctx.lineWidth = 0.9 * u;
  for (let k = -2; k <= 2; k++) {
    const t01 = (k + 2) / 4;
    ctx.beginPath();
    ctx.moveTo(x + (t01 - 0.5) * s * 1.24, y - s * 0.76);
    ctx.quadraticCurveTo(
      x + (t01 - 0.5) * s * 1.60,
      y,
      x + (t01 - 0.5) * s * 1.10,
      y + s * 0.86,
    );
    ctx.stroke();
  }

  // Gold caps.
  ctx.fillStyle = hue.cap;
  ctx.beginPath();
  ctx.ellipse(x, y - s * 0.80, s * 0.40, s * 0.14, 0, 0, Math.PI * 2);
  ctx.fill();
  ctx.beginPath();
  ctx.ellipse(x, y + s * 0.90, s * 0.40, s * 0.13, 0, 0, Math.PI * 2);
  ctx.fill();

  // Inner flame.
  const fg = ctx.createRadialGradient(x, y + s * 0.10, 0, x, y + s * 0.10, s * 0.52);
  fg.addColorStop(0, 'rgba(255,255,226,' + (0.92 * flicker) + ')');
  fg.addColorStop(0.45, 'rgba(255,206,120,0.50)');
  fg.addColorStop(1, 'rgba(255,150,50,0)');
  ctx.fillStyle = fg;
  ctx.beginPath();
  ctx.ellipse(x, y + s * 0.10, s * 0.40, s * 0.52, 0, 0, Math.PI * 2);
  ctx.fill();
}

// ---------------------------------------------------------------------------
// 1. PHÁO ĐĂNG — Sky Lanterns
// ---------------------------------------------------------------------------


// ---------------------------------------------------------------------------
// 2. CẦU VỒNG SAO — Starlight Rainbow
// ---------------------------------------------------------------------------


// ---------------------------------------------------------------------------
// 3. ĐÊN LÒNG ĐÊM TRĂNG — Moonlit Lanterns
// ---------------------------------------------------------------------------


// ---------------------------------------------------------------------------
// 4. HOA ANH ĐÀO BAY — Falling Sakura
// ---------------------------------------------------------------------------



// ---------------------------------------------------------------------------
// A soft cloud puff: three overlapping low-alpha ellipses. A single filled shape
// with a gradient reads as a disc, which is what the previous attempt looked like.
// ---------------------------------------------------------------------------


// ---------------------------------------------------------------------------
// 1. PHÁO ĐĂNG — Sky Lanterns
// ---------------------------------------------------------------------------
function renderPhaoDang(ctx, W, H, t, sz) {
  const env = envelope(t), u = sz.u;
  const spanW = sz.right - sz.left;
  const spanH = sz.bottom - sz.top;
  ctx.save();
  ctx.globalAlpha = env;

  const warm = {
    top: 'rgba(255,212,140,0.98)',
    mid: 'rgba(252,158,74,0.96)',
    bottom: 'rgba(220,100,40,0.94)',
    rib: 'rgba(176,74,28,0.40)',
    cap: 'rgba(234,182,100,0.96)',
    halo: 'rgba(255,206,132,0.50)',
  };

  // Hero scale derived from the frame width so the field fills the safe zone at
  // any resolution.
  const hero = spanW * 0.052;

  const bands = [
    { n: 9, scale: 0.52, alpha: 0.48, speed: 0.40 },
    { n: 9, scale: 0.78, alpha: 0.74, speed: 0.62 },
    { n: 7, scale: 1.08, alpha: 1.00, speed: 0.88 },
  ];
  const r = rng(90210);

  for (let b = 0; b < bands.length; b++) {
    const band = bands[b];
    for (let i = 0; i < band.n; i++) {
      const seedX = r();
      const seedY = r();
      const sway = Math.sin(t * 5.0 + i * 1.7 + b * 2.1) * 15 * u;
      const travel = (seedY + t * band.speed) % 1.0;
      const x = sz.left + spanW * (0.08 + 0.84 * seedX) + sway;
      const y = sz.bottom - spanH * travel;
      if (y < sz.top - 30 * u || y > sz.bottom + 30 * u) continue;
      if (x < sz.left - 20 * u || x > sz.right + 20 * u) continue;

      const s = hero * band.scale;
      const flicker = 0.86 + 0.14 * Math.sin(t * 13 + i * 2.3 + b);

      ctx.save();
      ctx.globalAlpha = env * band.alpha;
      drawPaperLantern(ctx, x, y, s, warm, flicker, u);
      ctx.strokeStyle = 'rgba(206,92,36,0.72)';
      ctx.lineWidth = 1.1 * u * band.scale;
      ctx.beginPath();
      ctx.moveTo(x, y + s * 1.04);
      ctx.lineTo(x, y + s * 1.34);
      ctx.stroke();
      ctx.restore();
    }
  }

  // Embers, kept tiny so they never compete with the lanterns.
  const r2 = rng(4711);
  for (let i = 0; i < 26; i++) {
    const sx = r2(), sy = r2(), sp = 0.5 + r2() * 0.8;
    const travel = (sy + t * sp) % 1.0;
    const ex = sz.left + spanW * (0.06 + 0.88 * sx) + Math.sin(t * 4 + i) * 8 * u;
    const ey = sz.bottom - spanH * travel;
    const a = Math.sin(travel * Math.PI) * 0.75;
    ctx.save();
    ctx.globalAlpha = env * a;
    ctx.fillStyle = 'rgba(255,214,150,0.9)';
    ctx.beginPath();
    ctx.arc(ex, ey, 1.7 * u, 0, Math.PI * 2);
    ctx.fill();
    ctx.restore();
  }

  ctx.restore();
}

// ---------------------------------------------------------------------------
// 2. CẦU VỒNG SAO — Starlight Rainbow
// ---------------------------------------------------------------------------


// ---------------------------------------------------------------------------
// 3. ĐÊN LÒNG ĐÊM TRĂNG — Moonlit Lanterns
// ---------------------------------------------------------------------------
function renderDenLong(ctx, W, H, t, sz) {
  const env = envelope(t), u = sz.u;
  const spanW = sz.right - sz.left;
  const spanH = sz.bottom - sz.top;
  ctx.save();
  ctx.globalAlpha = env;

  const cx = sz.cx;
  const cy = sz.top + spanH * 0.38;
  const open = easeOutCubic(clamp(t / 0.55));

  // --- moon
  const mr = spanW * 0.082 * open;
  if (mr > 1) {
    const moonG = ctx.createRadialGradient(cx - mr * 0.30, cy - mr * 0.32, mr * 0.08, cx, cy, mr);
    moonG.addColorStop(0, 'rgba(255,255,248,0.99)');
    moonG.addColorStop(0.60, 'rgba(250,244,216,0.97)');
    moonG.addColorStop(1, 'rgba(206,198,170,0.94)');
    // A tight rim halo, not a big disc.
    ctx.save();
    ctx.globalAlpha = env * 0.55;
    glow(ctx, cx, cy, mr * 1.9, 'rgba(255,250,214,0.42)', 'rgba(210,220,255,0.0)', 0.8);
    ctx.restore();

    ctx.fillStyle = moonG;
    ctx.beginPath();
    ctx.arc(cx, cy, mr, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = 'rgba(196,188,162,0.30)';
    const cr = rng(777);
    for (let i = 0; i < 6; i++) {
      const a = cr() * Math.PI * 2, d = cr() * mr * 0.58;
      ctx.beginPath();
      ctx.arc(cx + Math.cos(a) * d, cy + Math.sin(a) * d, mr * (0.05 + cr() * 0.09), 0, Math.PI * 2);
      ctx.fill();
    }
  }

  // (No cloud layer: every procedural approximation left a visible ellipse edge,
  // and the lanterns plus the moon already fill the frame.)

  const red = {
    top: 'rgba(244,116,100,0.97)',
    mid: 'rgba(214,54,66,0.96)',
    bottom: 'rgba(158,26,42,0.94)',
    rib: 'rgba(255,214,150,0.34)',
    cap: 'rgba(242,206,122,0.96)',
    halo: 'rgba(255,178,120,0.46)',
  };

  const rings = [
    { n: 6, radius: 0.185, size: 0.026, phase: 0.0, alpha: 1.00, dir: 1 },
    { n: 10, radius: 0.290, size: 0.021, phase: 0.6, alpha: 0.84, dir: -1 },
    { n: 13, radius: 0.385, size: 0.016, phase: 1.2, alpha: 0.66, dir: 1 },
  ];

  for (let ringIndex = 0; ringIndex < rings.length; ringIndex++) {
    const ring = rings[ringIndex];
    const sway = Math.sin(t * 1.9 + ringIndex) * 6 * u;
    for (let i = 0; i < ring.n; i++) {
      const spin = t * 0.22 * ring.dir + ring.phase;
      const angle = (i / ring.n) * Math.PI * 2 + spin;
      const radius = spanW * ring.radius * open;
      const lx = cx + Math.cos(angle) * radius + sway;
      const ly = cy + Math.sin(angle) * radius * 0.80 + Math.cos(t * 1.5 + i) * 4 * u;
      if (lx < sz.left - 20 * u || lx > sz.right + 20 * u) continue;
      if (ly < sz.top - 10 * u || ly > sz.bottom + 10 * u) continue;

      const s = spanW * ring.size;
      const flick = 0.88 + 0.12 * Math.sin(t * 10 + i * 2.2);

      ctx.save();
      ctx.globalAlpha = env * ring.alpha;

      ctx.strokeStyle = 'rgba(216,182,122,0.26)';
      ctx.lineWidth = 0.8 * u;
      ctx.beginPath();
      ctx.moveTo(lx, sz.top);
      ctx.lineTo(lx, ly - s * 1.15);
      ctx.stroke();

      drawPaperLantern(ctx, lx, ly, s, red, flick, u);

      ctx.strokeStyle = 'rgba(242,206,122,0.86)';
      ctx.lineWidth = 1.2 * u;
      ctx.beginPath();
      ctx.moveTo(lx, ly + s * 1.04);
      ctx.lineTo(lx, ly + s * 1.44);
      ctx.stroke();

      ctx.restore();
    }
  }

  ctx.restore();
}

// ---------------------------------------------------------------------------
// 4. HOA ANH ĐÀO BAY — Falling Sakura
// ---------------------------------------------------------------------------
function renderSakura(ctx, W, H, t, sz) {
  const env = envelope(t), u = sz.u;
  const spanW = sz.right - sz.left;
  const spanH = sz.bottom - sz.top;
  ctx.save();
  ctx.globalAlpha = env;

  // A petal outline with the sakura notch cut into the PATH, so no compositing
  // tricks are needed.
  const petalPath = (s) => {
    ctx.beginPath();
    ctx.moveTo(0, -s);
    ctx.bezierCurveTo(s * 0.92, -s * 0.52, s * 0.80, s * 0.48, s * 0.10, s);
    ctx.lineTo(0, s * 0.70);
    ctx.lineTo(-s * 0.10, s);
    ctx.bezierCurveTo(-s * 0.80, s * 0.48, -s * 0.92, -s * 0.52, 0, -s);
    ctx.closePath();
  };

  const hero = spanW * 0.040;
  const bands = [
    { n: 16, scale: 0.54, alpha: 0.50, speed: 0.38 },
    { n: 14, scale: 0.80, alpha: 0.76, speed: 0.62 },
    { n: 10, scale: 1.14, alpha: 1.00, speed: 0.90 },
  ];
  const r = rng(20260401);

  for (let b = 0; b < bands.length; b++) {
    const band = bands[b];
    for (let i = 0; i < band.n; i++) {
      const seedX = r(), seedY = r(), seedSpin = r(), seedFlip = r();
      const fall = (seedY + t * band.speed) % 1.0;
      const drift = Math.sin(t * 1.6 + i * 1.4 + b) * 24 * u;
      const x = sz.left + spanW * (0.02 + 0.96 * seedX) + drift;
      const y = sz.bottom - (spanH + 60 * u) * fall;
      if (y < sz.top - 30 * u || y > sz.bottom + 30 * u) continue;

      const s = hero * band.scale;
      const flip = 0.28 + 0.72 * Math.abs(Math.cos(t * 2.4 + seedFlip * 6.3));
      const rot = seedSpin * Math.PI * 2 + t * (1.0 + seedSpin);

      ctx.save();
      ctx.globalAlpha = env * band.alpha;
      ctx.translate(x, y);
      ctx.rotate(rot);
      ctx.scale(flip, 1);

      const petalG = ctx.createLinearGradient(0, -s, 0, s);
      petalG.addColorStop(0, 'rgba(255,240,246,0.98)');
      petalG.addColorStop(0.55, 'rgba(255,190,214,0.96)');
      petalG.addColorStop(1, 'rgba(240,132,172,0.92)');
      ctx.fillStyle = petalG;
      petalPath(s);
      ctx.fill();

      ctx.strokeStyle = 'rgba(214,102,142,0.26)';
      ctx.lineWidth = 0.7 * u;
      ctx.beginPath();
      ctx.moveTo(0, -s * 0.60);
      ctx.lineTo(0, s * 0.62);
      ctx.stroke();

      ctx.restore();
    }
  }

  ctx.restore();
}




function drawCloudPuff(ctx, x, y, rx, ry, alpha) {
  ctx.save();
  // Lobe offsets are in units of (rx, ry) so the puff scales with the frame.
  const lobes = [
    [0.00, 0.00, 1.00, 1.00],
    [-0.66, 0.22, 0.62, 0.72],
    [0.60, 0.26, 0.58, 0.68],
    [0.06, -0.34, 0.70, 0.80],
  ];
  for (const lobe of lobes) {
    const lx = x + lobe[0] * rx;
    const ly = y + lobe[1] * ry;
    const sx = Math.max(rx * lobe[2], 1);
    const sy = Math.max(ry * lobe[3], 1);
    ctx.save();
    ctx.translate(lx, ly);
    // A unit circle in this space becomes an ellipse of (sx, sy). Because the
    // gradient is created AFTER the scale it stays circular in the scaled space,
    // i.e. elliptical on screen, with the ramp reaching zero exactly at the rim.
    // Creating the gradient before the scale would give a circular ramp clipped
    // by an elliptical path, which cuts the ramp off early and leaves a hard edge.
    ctx.scale(sx, sy);
    const g = ctx.createRadialGradient(0, 0, 0, 0, 0, 1);
    g.addColorStop(0, 'rgba(216,228,248,' + clamp(alpha) + ')');
    g.addColorStop(0.40, 'rgba(206,220,242,' + clamp(alpha) * 0.58 + ')');
    g.addColorStop(0.75, 'rgba(198,214,240,' + clamp(alpha) * 0.18 + ')');
    g.addColorStop(1, 'rgba(194,210,238,0)');
    ctx.fillStyle = g;
    ctx.beginPath();
    ctx.arc(0, 0, 1, 0, Math.PI * 2);
    ctx.fill();
    ctx.restore();
  }
  ctx.restore();
}

function renderCauVongSao(ctx, W, H, t, sz) {
  const env = envelope(t), u = sz.u;
  const spanW = sz.right - sz.left;
  const spanH = sz.bottom - sz.top;
  ctx.save();
  ctx.globalAlpha = env;

  const grow = easeOutCubic(clamp(t / 0.45));
  const shimmer = (t * 1.3) % 1.0;
  const cx = sz.cx;
  // The arc occupies the middle of the safe zone. An earlier version pinned it to
  // the top, which left the bottom 60 percent of a 9:16 frame empty and made the
  // gift look like a cropped sticker.
  const arcBaseY = sz.top + spanH * 0.60;
  const baseR = Math.min(spanW * 0.42, spanH * 0.52);

  const bands = [
    ['rgba(186,124,255,1)', 'rgba(140,90,230,1)'],
    ['rgba(108,138,255,1)', 'rgba(70,96,220,1)'],
    ['rgba(80,214,236,1)', 'rgba(40,168,196,1)'],
    ['rgba(104,230,150,1)', 'rgba(56,186,110,1)'],
    ['rgba(248,238,112,1)', 'rgba(214,196,52,1)'],
    ['rgba(255,178,88,1)', 'rgba(228,132,44,1)'],
    ['rgba(255,120,120,1)', 'rgba(226,72,72,1)'],
  ];

  const bandW = baseR * 0.072;

  for (let b = 0; b < bands.length; b++) {
    const radius = baseR * (1.0 - b * 0.070) * grow;
    if (radius < 2) continue;
    const pa = bands[b][0], pb = bands[b][1];

    // 1. A solid arc stroke underneath. This is what gives the ribbon real
    //    colour; the dots on top only add sparkle. Without it, the per-dot halos
    //    average out to a pale, washed-out band.
    ctx.save();
    ctx.globalAlpha = env * 0.72;
    ctx.strokeStyle = pa;
    ctx.lineWidth = bandW;
    ctx.lineCap = "round";
    ctx.beginPath();
    ctx.arc(cx, arcBaseY, radius, Math.PI * 1.055, Math.PI * 1.945);
    ctx.stroke();
    // Darker inner edge gives the ribbon thickness.
    ctx.globalAlpha = env * 0.40;
    ctx.strokeStyle = pb;
    ctx.lineWidth = bandW * 0.34;
    ctx.beginPath();
    ctx.arc(cx, arcBaseY, radius + bandW * 0.34, Math.PI * 1.06, Math.PI * 1.94);
    ctx.stroke();
    ctx.restore();

    // 2. Sparkle dots travelling along the ribbon.
    const dots = 46;
    for (let i = 0; i <= dots; i++) {
      const p = i / dots;
      if (p < 0.04 || p > 0.96) continue;
      const angle = Math.PI * (1.06 + 0.88 * p);
      const x = cx + Math.cos(angle) * radius;
      const y = arcBaseY + Math.sin(angle) * radius;
      const wave = ((p - shimmer + 1.0) % 1.0);
      const bright = 0.18 + 0.82 * Math.max(0, 1.0 - Math.abs(wave - 0.5) * 3.2);
      const taper = Math.min(1, Math.sin(p * Math.PI) * 1.6);
      const r = bandW * 0.55 * (0.45 + 0.75 * bright);
      ctx.save();
      ctx.globalAlpha = env * clamp(bright) * taper;
      ctx.fillStyle = "rgba(255,255,255,0.95)";
      ctx.beginPath();
      ctx.arc(x, y, r, 0, Math.PI * 2);
      ctx.fill();
      ctx.restore();
    }
  }

  // Stars under the arc, kept clear of the ribbon itself.
  const r = rng(31337);
  for (let i = 0; i < 24; i++) {
    const sx = sz.left + spanW * (0.05 + 0.90 * r());
    const sy = sz.top + spanH * (0.05 + 0.30 * r());
    const tw = 0.5 + 0.5 * Math.sin(t * 8 + i * 1.9);
    ctx.save();
    ctx.globalAlpha = env * tw * 0.9;
    drawStar4(ctx, sx, sy, 5.4 * u * (0.6 + tw * 0.7), t * 0.5 + i);
    ctx.fillStyle = "rgba(255,250,220,0.95)";
    ctx.fill();
    ctx.restore();
  }

  ctx.restore();
}

const RENDERERS = {
  hoahong: renderRose,
  timbay: renderHearts,
  bongbay_tinhyeu: renderBalloons,
  hopnhan_nho: renderRingBox,
  canhdong_gio: renderMeadow,
  mua_saobang: renderRain,
  hoiuc_muathu: renderMemory,
  capdoi_tinhyeu: renderCouple,
  chuyendoita: renderLoveStory,
  phaohoa_ruc_ro: renderFireworks,
  totinh_langman: renderConfession,
  thienduong_cotich: renderFairyCastle,
  sieuxe_neon: renderSupercar,
  vutru_nganha: renderCosmos,
  duthuyen_hoanggia: renderYacht,
  rong_anhsang: renderLightDragon,
  // v7.0.0 — three new alpha vector gifts.
  co_trang_mua: renderCoTrangMua,
  soi_trang: renderSoiTrang,
  tang_hoa: renderTangHoa,
  // v8.0.0 - four more alpha vector gifts.
  phao_dang: renderPhaoDang,
  cau_vong_sao: renderCauVongSao,
  den_long: renderDenLong,
  hoa_anh_dao: renderSakura,
};

async function runAll() {
  const src = document.getElementById('src');
  const sheet = document.getElementById('sheet');
  const shCtx = sheet.getContext('2d');

  for (let gIdx = 0; gIdx < GIFTS.length; gIdx++) {
    const gift = GIFTS[gIdx];
    const W = gift.w, H = gift.h;
    const isSquare = W === H;
    src.width = W; src.height = H;
    const sctx = src.getContext('2d', { willReadFrequently: true });
    const sz = safeZone(W, H, isSquare);
    const totalFrames = Math.round(gift.durationSec * FPS);
    const fn = RENDERERS[gift.code];

    await fetch('/start?code=' + gift.code + '&w=' + W + '&h=' + H + '&midW=' + gift.midW + '&midH=' + gift.midH + '&crfH=' + gift.crfH + '&crfM=' + gift.crfM, { method: 'POST' });

    const rgb24 = new Uint8Array(W * 2 * H * 3);
    for (let f = 0; f < totalFrames; f++) {
      const t = f / Math.max(1, totalFrames - 1);
      sctx.clearRect(0, 0, W, H);
      fn(sctx, W, H, t, sz);

      // Straight RGB left half [0..W) + exact Alpha mask right half [W..2W)
      const img = sctx.getImageData(0, 0, W, H).data;
      for (let y = 0; y < H; y++) {
        const srcRow = y * W * 4;
        const dstRowL = y * (W * 2) * 3;
        const dstRowR = dstRowL + W * 3;
        for (let x = 0; x < W; x++) {
          const si = srcRow + x * 4, a = img[si + 3];
          const li = dstRowL + x * 3, ri = dstRowR + x * 3;
          if (a > 0) {
            rgb24[li] = img[si]; rgb24[li+1] = img[si+1]; rgb24[li+2] = img[si+2];
            rgb24[ri] = a; rgb24[ri+1] = a; rgb24[ri+2] = a;
          } else {
            rgb24[li] = 0; rgb24[li+1] = 0; rgb24[li+2] = 0;
            rgb24[ri] = 0; rgb24[ri+1] = 0; rgb24[ri+2] = 0;
          }
        }
      }

      await fetch('/frame?code=' + gift.code + '&f=' + f, {
        method: 'POST',
        headers: { 'Content-Type': 'application/octet-stream' },
        body: rgb24,
      });

      // Capture Safe-Zone QA proof frame on 4×4 contact sheet!
      if (PREVIEW_ENABLED && f === Math.floor(totalFrames * 0.48)) {
        const col = gIdx % 4, row = Math.floor(gIdx / 4);
        const ox = col * 270, oy = row * 480;
        const bg = shCtx.createLinearGradient(ox, oy, ox, oy + 480);
        bg.addColorStop(0, '#1B1130'); bg.addColorStop(1, '#0B0714');
        shCtx.fillStyle = bg; shCtx.fillRect(ox, oy, 270, 480);

        // Draw TikTok/Bigo UI Exclusion Zones (Top 12% DJ bar, Bottom 34% Chat/Gift bar, Right 12% Hearts)
        shCtx.fillStyle = 'rgba(255,60,90,0.14)';
        shCtx.fillRect(ox, oy, 270, 480 * 0.12);                 // Top 12%
        shCtx.fillRect(ox, oy + 480 * 0.66, 270, 480 * 0.34);    // Bottom 34%
        shCtx.fillRect(ox + 270 * 0.88, oy + 480 * 0.12, 270 * 0.12, 480 * 0.54); // Right 12%

        // Composite the transparent gift (square small gifts placed cleanly inside Safe Zone center!)
        if (isSquare) {
          shCtx.drawImage(src, ox + 270 * 0.14, oy + 480 * 0.22, 270 * 0.64, 270 * 0.64);
        } else {
          shCtx.drawImage(src, ox, oy, 270, 480);
        }

        // Green dashed Safe Zone box (x: 4%..88%, y: 12%..66%)
        shCtx.save();
        shCtx.strokeStyle = 'rgba(74,255,158,0.65)';
        shCtx.lineWidth = 1.2;
        shCtx.setLineDash([4, 3]);
        shCtx.strokeRect(ox + 270 * 0.04, oy + 480 * 0.12, 270 * 0.84, 480 * 0.54);
        shCtx.restore();

        // Title bar
        shCtx.fillStyle = 'rgba(8,5,16,0.78)'; shCtx.fillRect(ox + 4, oy + 4, 262, 22);
        shCtx.fillStyle = gift.tier === 'small' ? '#7CEBFF' : (gift.tier === 'medium' ? '#FFD978' : '#FF8AD4');
        shCtx.font = 'bold 11px sans-serif';
        shCtx.fillText('[' + gift.tier.toUpperCase() + '] ' + gift.name, ox + 8, oy + 19);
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
  let activeSpec = null;
  const results = [];
  let resolveAll, rejectAll;
  const allDone = new Promise((res, rej) => { resolveAll = res; rejectAll = rej; });

  const server = http.createServer((req, res) => {
    const u = new URL(req.url, 'http://127.0.0.1');
    if (req.method === 'GET' && u.pathname === '/') {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      res.end(buildRendererHtml(Boolean(previewArg)));
      return;
    }

    if (req.method === 'POST' && u.pathname === '/start') {
      const code = u.searchParams.get('code');
      const w = Number(u.searchParams.get('w'));
      const h = Number(u.searchParams.get('h'));
      const midW = Number(u.searchParams.get('midW'));
      const midH = Number(u.searchParams.get('midH'));
      const crfH = Number(u.searchParams.get('crfH'));
      const crfM = Number(u.searchParams.get('crfM'));
      activeSpec = { code, w, h, midW, midH, crfH, crfM };
      const outHigh = path.join(MOBILE_VIDEO_DIR, `${code}_1080.mp4`);

      // Industry YYEVA FFmpeg pipeline: setsar=1, yuv420p, even dimensions, 24fps, faststart
      activeFfmpeg = spawn(
        'ffmpeg',
        [
          '-y', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', `${w * 2}x${h}`, '-r', String(FPS), '-i', 'pipe:0',
          '-vf', 'setsar=1',
          '-c:v', 'libx264', '-preset', 'medium', '-crf', String(crfH),
          '-pix_fmt', 'yuv420p', '-movflags', '+faststart', '-an',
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
      const { code, w, h, midW, midH, crfM } = activeSpec;
      const outHigh = path.join(MOBILE_VIDEO_DIR, `${code}_1080.mp4`);
      const outMid = path.join(MOBILE_VIDEO_DIR, `${code}_720.mp4`);
      activeFfmpeg.stdin.end();
      activeFfmpegDone
        .then(async () => {
          // Exact YYEVA FFmpeg mid-tier hstack with setsar=1, even dims, yuv420p, shortest=1
          await runFfmpeg([
            '-y', '-i', outHigh,
            '-filter_complex',
            `[0:v]crop=${w}:${h}:0:0,scale=${midW}:${midH}:flags=lanczos,setsar=1[rgb];` +
              `[0:v]crop=${w}:${h}:${w}:0,scale=${midW}:${midH}:flags=lanczos,setsar=1[alp];` +
              `[rgb][alp]hstack=inputs=2:shortest=1[out]`,
            '-map', '[out]', '-c:v', 'libx264', '-preset', 'medium', '-crf', String(crfM),
            '-pix_fmt', 'yuv420p', '-movflags', '+faststart', '-an', outMid,
          ]);
          copyFileSync(outHigh, path.join(SERVER_VIDEO_DIR, `${code}_1080.mp4`));
          copyFileSync(outMid, path.join(SERVER_VIDEO_DIR, `${code}_720.mp4`));
          const highBytes = statSync(outHigh).size;
          const midBytes = statSync(outMid).size;
          results.push({ code, highW: w * 2, highH: h, highBytes, midW: midW * 2, midH, midBytes, fps: FPS });
          console.log(
            `  [OK] ${code.padEnd(18)} ${String(w*2)+'x'+h} -> ${(highBytes/1024).toFixed(0).padStart(4)} KB | ` +
              `${String(midW*2)+'x'+midH} -> ${(midBytes/1024).toFixed(0).padStart(4)} KB @ ${FPS}fps`,
          );
          res.writeHead(200); res.end('ok');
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
        console.log(`  [QA] 4x4 Safe-Zone QA Contact Sheet saved -> ${previewArg}`);
        res.writeHead(200); res.end('ok');
      });
      return;
    }

    if (req.method === 'POST' && u.pathname === '/all-done') { res.writeHead(200); res.end('ok'); resolveAll(); return; }
    if (req.method === 'POST' && u.pathname === '/error') {
      const chunks = []; req.on('data', (c) => chunks.push(c));
      req.on('end', () => { res.writeHead(200); res.end('ok'); rejectAll(new Error(Buffer.concat(chunks).toString('utf8'))); });
      return;
    }
    res.writeHead(404); res.end();
  });

  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const { port } = server.address();
  console.log(`Rendering 16 YYEVA 24fps Safe-Zone Alpha-MP4 Gifts via Chrome...`);
  const chrome = spawn(
    chromePath,
    ['--headless=new', '--disable-gpu', '--no-sandbox', '--disable-background-timer-throttling', '--disable-renderer-backgrounding', `http://127.0.0.1:${port}/`],
    { stdio: ['ignore', 'ignore', 'pipe'] },
  );

  try {
    await allDone;
    console.log('\nExact 24fps YYEVA byte table for backend/src/db/seed.ts:');
    console.log(JSON.stringify(results, null, 2));
  } finally {
    chrome.kill();
    server.close();
  }
}

main().catch((e) => { console.error('RENDER FAILED:', e); process.exit(1); });
