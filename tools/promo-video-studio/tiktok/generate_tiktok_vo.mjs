import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

const ROOT = 'C:/dnk/tools/promo-video-studio';
const SPEC_PATH = path.join(ROOT, 'tiktok', 'tiktok_spec.json');
const BEATS_DIR = path.join(ROOT, 'audio', 'tiktok_beats');
const TIMELINES_PATH = path.join(ROOT, 'tiktok', 'tiktok_timelines.json');
const TTS_BASE = 'http://127.0.0.1:3002';

const FORCE = process.argv.includes('--force');
const onlyArg = process.argv.find((a) => a.startsWith('--only='));
const ONLY_ID = onlyArg ? onlyArg.slice('--only='.length) : null;

function buildWavBuffer(pcmInt16Buffer, sampleRate = 48000, channels = 1) {
  const byteRate = sampleRate * channels * 2;
  const blockAlign = channels * 2;
  const hdr = Buffer.alloc(44);
  hdr.write('RIFF', 0, 'ascii');
  hdr.writeUInt32LE(36 + pcmInt16Buffer.length, 4);
  hdr.write('WAVE', 8, 'ascii');
  hdr.write('fmt ', 12, 'ascii');
  hdr.writeUInt32LE(16, 16);
  hdr.writeUInt16LE(1, 20);
  hdr.writeUInt16LE(channels, 22);
  hdr.writeUInt32LE(sampleRate, 24);
  hdr.writeUInt32LE(byteRate, 28);
  hdr.writeUInt16LE(blockAlign, 32);
  hdr.writeUInt16LE(16, 34);
  hdr.write('data', 36, 'ascii');
  hdr.writeUInt32LE(pcmInt16Buffer.length, 40);
  return Buffer.concat([hdr, pcmInt16Buffer]);
}

function readWavMeta(wavPath) {
  const buf = fs.readFileSync(wavPath);
  if (buf.length < 44 || buf.toString('ascii', 0, 4) !== 'RIFF' || buf.toString('ascii', 8, 12) !== 'WAVE') {
    throw new Error(`Invalid WAV: ${wavPath}`);
  }
  const channels = buf.readUInt16LE(22);
  const sampleRate = buf.readUInt32LE(24);
  const pcm = buf.subarray(44);
  const nSamples = Math.floor(pcm.length / 2);
  let sumSq = 0;
  for (let i = 0; i < nSamples; i++) {
    const s = pcm.readInt16LE(i * 2) / 32768;
    sumSq += s * s;
  }
  const rms = Math.sqrt(sumSq / Math.max(1, nSamples));
  const durationSec = nSamples / (sampleRate * channels);
  return { durationSec, sampleRate, channels, rms };
}

function trimEdgeSilence(pcmBuf, sampleRate = 48000) {
  const n = Math.floor(pcmBuf.length / 2);
  if (n < sampleRate * 0.4) return pcmBuf;
  const thresh = Math.round(32767 * 0.0032);
  const padSamples = Math.round(sampleRate * 0.03);
  let start = 0;
  let end = n - 1;
  while (start < n && Math.abs(pcmBuf.readInt16LE(start * 2)) < thresh) start++;
  while (end > start && Math.abs(pcmBuf.readInt16LE(end * 2)) < thresh) end--;
  if (start >= end) return pcmBuf;
  const s0 = Math.max(0, start - padSamples);
  const s1 = Math.min(n, end + padSamples);
  return pcmBuf.subarray(s0 * 2, s1 * 2);
}

async function main() {
  const spec = JSON.parse(fs.readFileSync(SPEC_PATH, 'utf8'));
  fs.mkdirSync(BEATS_DIR, { recursive: true });

  const healthRes = await fetch(`${TTS_BASE}/health`);
  if (!healthRes.ok) throw new Error(`TTS /health failed: ${healthRes.status}`);
  const health = await healthRes.json();
  if (!health.ready) throw new Error(`TTS engine not ready: ${JSON.stringify(health)}`);
  const hasVoice = Array.isArray(health.voices) && health.voices.some((v) => v.voice_id === spec.voiceId);
  if (!hasVoice) throw new Error(`Voice ${spec.voiceId} not found in TTS /health`);
  console.log(`[TikTok VO] Engine ready (${health.engine} ${health.precision} @ ${health.sample_rate}Hz), voice=${spec.voiceId}`);

  const metaSidecarPath = path.join(BEATS_DIR, 'beats_meta.json');
  const beatsMeta = fs.existsSync(metaSidecarPath) ? JSON.parse(fs.readFileSync(metaSidecarPath, 'utf8')) : {};

  const timelines = {
    voiceId: spec.voiceId,
    voiceName: spec.voiceName,
    fps: 30,
    videos: [],
  };

  for (const vid of spec.videos) {
    if (ONLY_ID && vid.id !== ONLY_ID) continue;
    console.log(`\n=== [${vid.id}] (${vid.beats.length} beats) ===`);

    let cursorSec = 0.14; // Immediate 3s hook!
    const timelineBeats = [];

    for (let i = 0; i < vid.beats.length; i++) {
      const beat = vid.beats[i];
      const key = `${vid.id}_${beat.id}`;
      const wavPath = path.join(BEATS_DIR, `${key}.wav`);
      const textHash = crypto.createHash('sha1').update(`${spec.voiceId}|${beat.emotion}|${beat.ttsText}`).digest('hex').slice(0, 12);

      let needSynth = FORCE || !fs.existsSync(wavPath) || beatsMeta[key]?.textHash !== textHash;
      if (!needSynth) {
        try {
          const m = readWavMeta(wavPath);
          if (m.durationSec < 1.8 || m.durationSec > 16.5 || m.rms < 0.008) {
            needSynth = true;
          }
        } catch {
          needSynth = true;
        }
      }

      if (needSynth) {
        let attempt = 0;
        let ok = false;
        while (attempt < 3 && !ok) {
          attempt++;
          const temp = attempt === 1 ? 0.78 : attempt === 2 ? 0.73 : 0.68;
          const controller = new AbortController();
          const timer = setTimeout(() => controller.abort(), 300000);
          try {
            console.log(`  [Synth] ${key} (emo=${beat.emotion}, temp=${temp}, attempt=${attempt})...`);
            const res = await fetch(`${TTS_BASE}/tts/studio`, {
              method: 'POST',
              headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify({
                text: beat.ttsText,
                voice_id: spec.voiceId,
                emotion: beat.emotion,
                temperature: temp,
                top_k: 30,
                top_p: 0.95,
                repetition_penalty: 1.18,
                rerank: 2,
                pause_ms: 110,
                clarity_boost: true,
              }),
              signal: controller.signal,
            });
            if (!res.ok) throw new Error(`HTTP ${res.status}: ${await res.text()}`);
            const sr = Number(res.headers.get('x-sample-rate')) || 48000;
            const sim = Number(res.headers.get('x-avg-similarity')) || 0;
            const rawPcm = Buffer.from(await res.arrayBuffer());
            const trimmedPcm = trimEdgeSilence(rawPcm, sr);
            const wavBuf = buildWavBuffer(trimmedPcm, sr, 1);
            fs.writeFileSync(wavPath, wavBuf);

            const m = readWavMeta(wavPath);
            if (m.durationSec >= 1.8 && m.durationSec <= 16.0 && sim >= 0.72 && m.rms >= 0.008) {
              beatsMeta[key] = {
                textHash,
                similarity: sim,
                sampleRate: sr,
                rms: Number(m.rms.toFixed(4)),
                durationSec: Number(m.durationSec.toFixed(3)),
              };
              fs.writeFileSync(metaSidecarPath, JSON.stringify(beatsMeta, null, 2));
              console.log(`    -> OK: dur=${m.durationSec.toFixed(2)}s, sim=${sim.toFixed(4)}, rms=${m.rms.toFixed(4)}`);
              ok = true;
            } else {
              console.warn(`    -> QA RETRY (${key}): dur=${m.durationSec.toFixed(2)}s, sim=${sim.toFixed(4)}, rms=${m.rms.toFixed(4)}`);
            }
          } catch (err) {
            console.warn(`    -> ERR RETRY (${key}, attempt=${attempt}): ${err.message}`);
          } finally {
            clearTimeout(timer);
          }
        }
        if (!ok) {
          throw new Error(`Beat ${key} failed QA after 3 attempts!`);
        }
      } else {
        const m = readWavMeta(wavPath);
        const sim = beatsMeta[key]?.similarity ?? 0.85;
        console.log(`  [Reuse] ${key}.wav (dur=${m.durationSec.toFixed(2)}s, sim=${Number(sim).toFixed(4)})`);
      }

      const finalMeta = readWavMeta(wavPath);
      const dur = Number(finalMeta.durationSec.toFixed(3));
      const startSec = Number(cursorSec.toFixed(3));
      const endSec = Number((startSec + dur).toFixed(3));
      timelineBeats.push({
        ...beat,
        key,
        wavPath,
        startSec,
        endSec,
        durationSec: dur,
        similarity: beatsMeta[key]?.similarity ?? 0.85,
      });
      cursorSec = endSec + (Number(beat.pauseAfterSec) || 0);
    }

    const totalDurationSec = Number((cursorSec + 1.6).toFixed(3));
    if (totalDurationSec > (spec.maxDurationSec || 58.0)) {
      throw new Error(`Video ${vid.id} duration ${totalDurationSec}s exceeds max ${spec.maxDurationSec || 58.0}s!`);
    }

    timelines.videos.push({
      id: vid.id,
      filename: vid.filename,
      style: vid.style,
      mood: vid.mood,
      bgmStyle: vid.bgmStyle,
      bpm: vid.bpm,
      title: vid.title,
      hookBanner: vid.hookBanner,
      hookSub: vid.hookSub,
      hookBadge: vid.hookBadge,
      heroArt: vid.heroArt,
      giftSprite: vid.giftSprite || null,
      ambientSprite: vid.ambientSprite || null,
      giftIcon: vid.giftIcon || null,
      giftAudio: vid.giftAudio || null,
      checklist: vid.checklist || null,
      ctaText: vid.ctaText,
      caption: vid.caption,
      hashtags: vid.hashtags,
      totalDurationSec,
      totalFrames: Math.ceil(totalDurationSec * 30),
      beats: timelineBeats,
    });

    console.log(`  [Video Ready] ${vid.id}: ${totalDurationSec.toFixed(2)}s (${Math.ceil(totalDurationSec * 30)} frames)`);
  }

  fs.writeFileSync(TIMELINES_PATH, JSON.stringify(timelines, null, 2));
  console.log(`\n[TikTok VO DONE] Wrote ${timelines.videos.length} timelines -> ${TIMELINES_PATH}`);
}

main().catch((err) => {
  console.error('[TikTok VO ERROR]', err);
  process.exit(1);
});
