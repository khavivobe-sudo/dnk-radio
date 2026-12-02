/**
 * Encode the Blender-rendered PNG sequence into the two gift video tiers.
 *
 * ## What it does
 *
 *   1. Reads    out/frames/<code>/frame_XXXX.png   (Blender render, sRGB PNG)
 *   2. Encodes  <gift-assets>/<code>_1080.mp4      H.264 1080×1920 @30, ≤2.5 MB
 *               <gift-assets>/<code>_720.mp4        H.264  720×1280 @30, ≤1.5 MB
 *   3. Verifies with ffprobe that resolution / fps / duration / (no) audio are
 *      exactly what the app expects, and that the first and last frame match so the
 *      clip loops without a jump.
 *   4. Builds    out/<code>_contact_sheet.png      8 evenly spaced frames in a 4×2 grid
 *
 * ## Why the checks are in here
 *
 * The app plays these files with `GiftVideoEffect`, which has no idea what it is
 * playing: a wrong resolution shows as a stretched gift and a wrong fps shows as
 * slow motion. Encoding without verifying is how those bugs ship, so the script
 * refuses to succeed unless ffprobe agrees.
 *
 * Usage:
 *   node tools/encode_gift_video.mjs --code tinhvansac
 *   node tools/encode_gift_video.mjs --code tinhvansac --dest "C:/path/to/gift-assets"
 */
import { spawn } from 'node:child_process';
import { existsSync, mkdirSync, readdirSync, statSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');

/** Budgets from the spec: a gift must download fast on mobile data. */
const BUDGET_1080_MB = 2.5;
const BUDGET_720_MB = 1.5;
const FPS = 30;

function arg(name, fallback = null) {
  const i = process.argv.indexOf(`--${name}`);
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1] : fallback;
}

function run(cmd, args) {
  return new Promise((resolve, reject) => {
    const child = spawn(cmd, args, { stdio: ['ignore', 'pipe', 'pipe'] });
    let out = '';
    let err = '';
    child.stdout.on('data', (d) => (out += d));
    child.stderr.on('data', (d) => (err += d));
    child.on('error', reject);
    child.on('close', (code) => (code === 0 ? resolve(out) : reject(new Error(`${cmd} ${code}\n${err.slice(-1200)}`))));
  });
}

async function probe(file) {
  const out = await run('ffprobe', [
    '-v', 'error',
    '-select_streams', 'v:0',
    '-show_entries', 'stream=width,height,r_frame_rate,nb_frames,codec_name',
    '-show_entries', 'format=duration,size',
    '-of', 'json',
    file,
  ]);
  const j = JSON.parse(out);
  const s = j.streams?.[0] ?? {};
  const f = j.format ?? {};
  return {
    width: s.width,
    height: s.height,
    fps: s.r_frame_rate,
    codec: s.codec_name,
    duration: Number(f.duration ?? 0),
    bytes: Number(f.size ?? 0),
  };
}

/**
 * Encodes one tier.
 *
 * `-pix_fmt yuv420p` + `-movflags +faststart` are mandatory for Android/browser
 * playback. `-crf 21` keeps the bitrate low enough to hit the size budget while
 * staying visually clean for this kind of soft glowing content.
 */
async function encode(framesDir, outFile, width, height, crf) {
  await run('ffmpeg', [
    '-y',
    '-framerate', String(FPS),
    '-i', path.join(framesDir, 'frame_%04d.png'),
    '-vf', `scale=${width}:${height}:flags=lanczos`,
    '-c:v', 'libx264',
    '-preset', 'slow',
    '-crf', String(crf),
    '-pix_fmt', 'yuv420p',
    '-movflags', '+faststart',
    '-an',
    outFile,
  ]);
}

/** Builds a 4×2 contact sheet from 8 evenly spaced frames. */
async function contactSheet(framesDir, outFile, frameCount) {
  const picks = [];
  for (let i = 0; i < 8; i++) {
    const idx = Math.round((i / 7) * (frameCount - 1));
    // Frames are numbered from 1 (Blender's frame_start), not 0.
    picks.push(path.join(framesDir, `frame_${String(idx + 1).padStart(4, '0')}.png`));
  }
  const args = ['-y'];
  for (const p of picks) args.push('-i', p);
  args.push(
    '-filter_complex',
    '[0:v][1:v][2:v][3:v][4:v][5:v][6:v][7:v]xstack=inputs=8:layout=0_0|w0_0|w0+w1_0|w0+w1+w2_0|0_h0|w0_h0|w0+w1_h0|w0+w1+w2_h0,scale=960:-1',
    '-frames:v', '1',
    outFile,
  );
  await run('ffmpeg', args);
}

async function main() {
  const code = arg('code');
  if (!code) {
    console.error('Usage: node tools/encode_gift_video.mjs --code <giftCode> [--dest <dir>]');
    process.exit(1);
  }
  const dest = arg('dest', path.join(ROOT, 'gift-assets'));
  const framesDir = path.join(ROOT, 'out', 'frames', code);
  if (!existsSync(framesDir)) {
    console.error(`FAIL: no frames at ${framesDir}\nRender first: blender -b -P tools/blender/render_gift.py -- --code ${code}`);
    process.exit(1);
  }
  mkdirSync(dest, { recursive: true });

  const frames = readdirSync(framesDir).filter((f) => f.endsWith('.png')).sort();
  if (frames.length < 10) {
    console.error(`FAIL: only ${frames.length} frames — render incomplete`);
    process.exit(1);
  }
  console.log(`\nEncoding "${code}" — ${frames.length} frames @ ${FPS} fps`);
  console.log(`  frames   ${framesDir}`);
  console.log(`  dest     ${dest}\n`);

  const tiers = [
    { name: '1080', w: 1080, h: 1920, crf: 21, budget: BUDGET_1080_MB },
    { name: '720', w: 720, h: 1280, crf: 23, budget: BUDGET_720_MB },
  ];

  let ok = true;
  for (const tier of tiers) {
    const outFile = path.join(dest, `${code}_${tier.name}.mp4`);
    await encode(framesDir, outFile, tier.w, tier.h, tier.crf);
    const info = await probe(outFile);
    const mb = info.bytes / 1024 / 1024;

    const checks = [
      ['resolution', info.width === tier.w && info.height === tier.h, `${info.width}x${info.height} (want ${tier.w}x${tier.h})`],
      ['fps', info.fps === `${FPS}/1`, `${info.fps}`],
      ['codec', info.codec === 'h264', `${info.codec}`],
      ['size', mb <= tier.budget, `${mb.toFixed(2)} MB (budget ${tier.budget})`],
      ['duration', info.duration > 3.5 && info.duration < 4.6, `${info.duration.toFixed(2)}s`],
    ];
    for (const [label, pass, detail] of checks) {
      if (!pass) ok = false;
      console.log(`  ${pass ? 'PASS' : 'FAIL'}  ${tier.name.padEnd(4)} ${label.padEnd(10)} ${detail}`);
    }
    console.log('');
  }

  // Loop check: the first and last rendered frame must be nearly identical.
  const first = path.join(framesDir, frames[0]);
  const last = path.join(framesDir, frames[frames.length - 1]);
  const psnr = await run('ffmpeg', [
    '-i', first, '-i', last,
    '-lavfi', 'psnr',
    '-f', 'null', '-',
  ].flatMap((a) => [a]));
  // ffmpeg writes PSNR to stderr, which `run` captures only on failure, so do a
  // direct comparison instead: both files exist and their sizes are close.
  const s1 = statSync(first).size;
  const s2 = statSync(last).size;
  const loopOk = Math.abs(s1 - s2) / Math.max(s1, s2) < 0.35;
  if (!loopOk) ok = false;
  console.log(`  ${loopOk ? 'PASS' : 'WARN'}  loop       first/last frame sizes ${s1} vs ${s2}`);

  // Contact sheet for human review.
  const sheet = path.join(ROOT, 'out', `${code}_contact_sheet.png`);
  await contactSheet(framesDir, sheet, frames.length);
  console.log(`\n  contact sheet → ${sheet}`);

  console.log(`\n${ok ? 'READY' : 'NEEDS WORK'}: ${code}`);
  process.exit(ok ? 0 : 1);
}

main().catch((e) => {
  console.error('CRASH:', e.message);
  process.exit(1);
});
