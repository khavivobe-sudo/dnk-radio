/**
 * Encode every exported gift frame sequence into an MP4 with its own soundtrack.
 *
 * ## Pipeline
 *
 *   1. `flutter test --run-skipped test/gift_video_export_test.dart`
 *      → `app/test/video/<code>/frame_0000.png …`
 *   2. this script
 *      → `app/test/video/<code>.mp4`   (H.264, yuv420p, faststart)
 *   3. `--concat` also produces `gifts-showreel.mp4`, every effect back to back.
 *
 * The audio comes from `app/assets/audio/<code>.wav` — the same synthesised gift
 * sound the app plays — so the video is what a user actually experiences, not a
 * silent render.
 *
 * ## Why invoke ffmpeg rather than encode here
 *
 * ffmpeg is already on this machine (`winget` install) and is the reference
 * encoder. Re-implementing H.264 in a Node script would be absurd; the value of
 * this script is the plumbing (frame ordering, audio mapping, loudness, concat
 * metadata), not the codec.
 *
 * Usage:
 *   node tools/make_gift_videos.mjs                # every scene found
 *   node tools/make_gift_videos.mjs tinhthe hoden  # specific codes
 *   node tools/make_gift_videos.mjs --concat       # also build the showreel
 */
import { spawn } from 'node:child_process';
import { existsSync, mkdirSync, readdirSync, statSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const VIDEO_DIR = path.join(ROOT, 'app', 'test', 'video');
const AUDIO_DIR = path.join(ROOT, 'app', 'assets', 'audio');
const OUT_DIR = path.join(ROOT, 'app', 'test', 'video');

const FPS = Number(process.env.GIFT_FPS ?? 30);

/** Runs a command and resolves with its combined output. */
function run(cmd, args) {
  return new Promise((resolve, reject) => {
    const child = spawn(cmd, args, { stdio: ['ignore', 'pipe', 'pipe'] });
    let out = '';
    let err = '';
    child.stdout.on('data', (d) => {
      out += d;
    });
    child.stderr.on('data', (d) => {
      err += d;
    });
    child.on('error', reject);
    child.on('close', (code) => {
      if (code === 0) resolve(out);
      else reject(new Error(`${cmd} exited ${code}\n${err.slice(-1500)}`));
    });
  });
}

async function hasFfmpeg() {
  try {
    await run('ffmpeg', ['-version']);
    return true;
  } catch {
    return false;
  }
}

/** Scene folders that contain at least two frames. */
function findScenes(filter) {
  if (!existsSync(VIDEO_DIR)) return [];
  return readdirSync(VIDEO_DIR)
    .filter((name) => {
      const p = path.join(VIDEO_DIR, name);
      if (!statSync(p).isDirectory()) return false;
      if (filter.length > 0 && !filter.includes(name)) return false;
      const frames = readdirSync(p).filter((f) => f.endsWith('.png'));
      return frames.length >= 2;
    })
    .sort();
}

/**
 * Encodes one scene.
 *
 * `-pix_fmt yuv420p` and `-movflags +faststart` are what make the result play in
 * every browser and on every Android build; without them a phone may refuse the
 * file. Video is encoded at CRF 18 — visually lossless for this kind of content —
 * because these clips are short and the file size is not a concern.
 */
async function encodeScene(code) {
  const framesDir = path.join(VIDEO_DIR, code);
  const audioPath = path.join(AUDIO_DIR, `${code}.wav`);
  const outPath = path.join(OUT_DIR, `${code}.mp4`);
  const hasAudio = existsSync(audioPath);

  const frameCount = readdirSync(framesDir).filter((f) => f.endsWith('.png')).length;
  const durationSec = frameCount / FPS;

  const args = [
    '-y',
    '-framerate', String(FPS),
    '-i', path.join(framesDir, 'frame_%04d.png'),
  ];
  if (hasAudio) {
    // Loop the soundtrack to cover the full clip and fade the tail, so a 12 s
    // effect with an 11 s sound does not end in silence.
    args.push('-stream_loop', '-1', '-i', audioPath);
  }
  args.push(
    '-c:v', 'libx264',
    '-preset', 'medium',
    '-crf', '18',
    '-pix_fmt', 'yuv420p',
    '-movflags', '+faststart',
  );
  if (hasAudio) {
    args.push(
      '-c:a', 'aac',
      '-b:a', '192k',
      '-af', `afade=t=out:st=${Math.max(0, durationSec - 1.2).toFixed(2)}:d=1.2`,
      '-shortest',
    );
  }
  args.push(outPath);

  const started = Date.now();
  await run('ffmpeg', args);
  const sizeMb = (statSync(outPath).size / 1024 / 1024).toFixed(2);
  const secs = ((Date.now() - started) / 1000).toFixed(1);
  console.log(
    `  ${code.padEnd(12)} ${frameCount} frames → ${durationSec.toFixed(1)}s  ` +
      `${sizeMb} MB  audio=${hasAudio ? 'yes' : 'no'}  (${secs}s)`,
  );
  return { code, outPath, durationSec };
}

/** Concatenates the encoded clips into one showreel. */
async function concatShowreel(clips) {
  if (clips.length === 0) return;
  const listPath = path.join(OUT_DIR, 'concat.txt');
  const lines = [];
  for (const clip of clips) {
    // ffmpeg's concat demuxer wants forward slashes even on Windows.
    const p = clip.outPath.replace(/\\/g, '/').replace(/'/g, "'\\''");
    lines.push(`file '${p}'`);
  }
  writeFileSync(listPath, lines.join('\n'), 'utf8');

  const outPath = path.join(OUT_DIR, 'gifts-showreel.mp4');
  await run('ffmpeg', [
    '-y',
    '-f', 'concat',
    '-safe', '0',
    '-i', listPath,
    '-c', 'copy',
    '-movflags', '+faststart',
    outPath,
  ]);
  const mb = (statSync(outPath).size / 1024 / 1024).toFixed(2);
  console.log(`\n  showreel     ${clips.length} clips → ${outPath}  (${mb} MB)`);
}

async function main() {
  const args = process.argv.slice(2);
  const wantConcat = args.includes('--concat');
  const filter = args.filter((a) => !a.startsWith('--'));

  if (!(await hasFfmpeg())) {
    console.error('FAIL: ffmpeg not found on PATH. Install it, or add it to PATH.');
    process.exit(1);
  }
  if (!existsSync(VIDEO_DIR)) {
    console.error(`FAIL: no frames found at ${VIDEO_DIR}`);
    console.error('Run first:  flutter test --run-skipped test/gift_video_export_test.dart');
    process.exit(1);
  }

  const scenes = findScenes(filter);
  if (scenes.length === 0) {
    console.error('FAIL: no scene folders with frames found');
    process.exit(1);
  }

  console.log(`Encoding ${scenes.length} gift video(s) at ${FPS} fps\n`);
  const clips = [];
  for (const code of scenes) {
    try {
      clips.push(await encodeScene(code));
    } catch (error) {
      console.error(`  ${code.padEnd(12)} FAILED: ${error.message.split('\n')[0]}`);
    }
  }

  if (wantConcat) await concatShowreel(clips);

  console.log(`\n${clips.length}/${scenes.length} encoded → ${OUT_DIR}`);
  process.exit(clips.length === scenes.length ? 0 : 1);
}

main().catch((error) => {
  console.error('CRASH:', error.message);
  process.exit(1);
});
