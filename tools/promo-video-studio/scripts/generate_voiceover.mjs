import fs from 'node:fs';
import path from 'node:path';

const ROOT = 'C:/dnk/tools/promo-video-studio';
const MANIFEST_PATH = path.join(ROOT, 'script_manifest.json');
const BEATS_DIR = path.join(ROOT, 'audio', 'beats');
const TIMELINE_PATH = path.join(ROOT, 'timeline.json');
const SRT_PATH = 'C:/dnk/releases/promo-video/DNK-Radio-Showcase.srt';
const TTS_BASE = 'http://127.0.0.1:3002';
const FORCE = process.argv.includes('--force');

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
  if (n < sampleRate * 0.5) return pcmBuf;
  const thresh = Math.round(32767 * 0.0028); // ~ -51 dBFS
  const padSamples = Math.round(sampleRate * 0.045);
  let start = 0;
  let end = n - 1;
  while (start < n && Math.abs(pcmBuf.readInt16LE(start * 2)) < thresh) start++;
  while (end > start && Math.abs(pcmBuf.readInt16LE(end * 2)) < thresh) end--;
  if (start >= end) return pcmBuf;
  const s0 = Math.max(0, start - padSamples);
  const s1 = Math.min(n, end + padSamples);
  return pcmBuf.subarray(s0 * 2, s1 * 2);
}

function formatSrtTime(sec) {
  const msTotal = Math.max(0, Math.round(sec * 1000));
  const hh = Math.floor(msTotal / 3600000);
  const mm = Math.floor((msTotal % 3600000) / 60000);
  const ss = Math.floor((msTotal % 60000) / 1000);
  const ms = msTotal % 1000;
  return `${String(hh).padStart(2, '0')}:${String(mm).padStart(2, '0')}:${String(ss).padStart(2, '0')},${String(ms).padStart(3, '0')}`;
}

async function main() {
  const manifest = JSON.parse(fs.readFileSync(MANIFEST_PATH, 'utf8'));
  fs.mkdirSync(BEATS_DIR, { recursive: true });
  fs.mkdirSync(path.dirname(SRT_PATH), { recursive: true });

  const healthRes = await fetch(`${TTS_BASE}/health`);
  if (!healthRes.ok) throw new Error(`TTS /health failed: ${healthRes.status}`);
  const health = await healthRes.json();
  if (!health.ready) throw new Error(`TTS engine not ready: ${JSON.stringify(health)}`);
  const hasVoice = Array.isArray(health.voices) && health.voices.some((v) => v.voice_id === manifest.voiceId);
  if (!hasVoice) throw new Error(`Voice ${manifest.voiceId} not found in TTS /health`);
  console.log(`[VO] Engine ready (${health.engine} ${health.precision} @ ${health.sample_rate}Hz), target voice=${manifest.voiceId}`);

  const metaSidecarPath = path.join(BEATS_DIR, 'beats_meta.json');
  const beatsMeta = fs.existsSync(metaSidecarPath) ? JSON.parse(fs.readFileSync(metaSidecarPath, 'utf8')) : {};

  const beatResults = [];
  for (let i = 0; i < manifest.beats.length; i++) {
    const beat = manifest.beats[i];
    const wavPath = path.join(BEATS_DIR, `${beat.id}.wav`);

    let needSynth = FORCE || !fs.existsSync(wavPath);
    if (!needSynth) {
      try {
        const m = readWavMeta(wavPath);
        if (m.durationSec < 3.0 || m.durationSec > 24.0 || m.rms < 0.008) {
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
        const temp = attempt === 1 ? 0.78 : 0.72;
        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), 180000);
        try {
          console.log(`[VO] Synthesizing ${i + 1}/${manifest.beats.length} (${beat.id}, emo=${beat.emotion}, temp=${temp}, attempt=${attempt})...`);
          const res = await fetch(`${TTS_BASE}/tts/studio`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
              text: beat.ttsText,
              voice_id: manifest.voiceId,
              emotion: beat.emotion,
              temperature: temp,
              top_k: 30,
              top_p: 0.95,
              repetition_penalty: 1.18,
              rerank: 2,
              pause_ms: 210,
              clarity_boost: true,
            }),
            signal: controller.signal,
          });
          if (!res.ok) {
            throw new Error(`HTTP ${res.status}: ${await res.text()}`);
          }
          const sr = Number(res.headers.get('x-sample-rate')) || 48000;
          const sim = Number(res.headers.get('x-avg-similarity')) || 0;
          const rawPcm = Buffer.from(await res.arrayBuffer());
          const trimmedPcm = trimEdgeSilence(rawPcm, sr);
          const wavBuf = buildWavBuffer(trimmedPcm, sr, 1);
          fs.writeFileSync(wavPath, wavBuf);

          const m = readWavMeta(wavPath);
          if (m.durationSec >= 3.0 && m.durationSec <= 22.0 && sim >= 0.74 && m.rms >= 0.008) {
            beatsMeta[beat.id] = { similarity: sim, sampleRate: sr, rms: Number(m.rms.toFixed(4)), durationSec: Number(m.durationSec.toFixed(3)) };
            fs.writeFileSync(metaSidecarPath, JSON.stringify(beatsMeta, null, 2));
            console.log(`     -> OK: dur=${m.durationSec.toFixed(2)}s, sim=${sim.toFixed(4)}, rms=${m.rms.toFixed(4)}`);
            ok = true;
          } else {
            console.warn(`     -> QA RETRY (${beat.id}): dur=${m.durationSec.toFixed(2)}s, sim=${sim.toFixed(4)}, rms=${m.rms.toFixed(4)}`);
          }
        } finally {
          clearTimeout(timer);
        }
      }
      if (!ok) {
        throw new Error(`Beat ${beat.id} failed QA after 3 attempts!`);
      }
    } else {
      const m = readWavMeta(wavPath);
      const sim = beatsMeta[beat.id]?.similarity ?? 0.85;
      console.log(`[VO] Reusing ${beat.id}.wav (dur=${m.durationSec.toFixed(2)}s, sim=${Number(sim).toFixed(4)})`);
    }

    const finalMeta = readWavMeta(wavPath);
    beatResults.push({
      ...beat,
      wavPath,
      durationSec: Number(finalMeta.durationSec.toFixed(3)),
      similarity: beatsMeta[beat.id]?.similarity ?? 0.85,
      rms: Number(finalMeta.rms.toFixed(4)),
    });
  }

  // Assemble exact master timeline
  let cursorSec = Number(manifest.introHoldSec) || 3.2;
  const timelineBeats = [];
  const chapterWindows = new Map();

  for (let i = 0; i < beatResults.length; i++) {
    const b = beatResults[i];
    const startSec = Number(cursorSec.toFixed(3));
    const endSec = Number((startSec + b.durationSec).toFixed(3));
    timelineBeats.push({
      id: b.id,
      chapterId: b.chapterId,
      emotion: b.emotion,
      startSec,
      endSec,
      durationSec: b.durationSec,
      pauseAfterSec: b.pauseAfterSec,
      similarity: b.similarity,
      subtitleLines: b.subtitleLines,
      ttsText: b.ttsText,
      wavPath: b.wavPath,
    });

    if (!chapterWindows.has(b.chapterId)) {
      chapterWindows.set(b.chapterId, { firstBeatStart: startSec, lastBeatEnd: endSec });
    } else {
      chapterWindows.get(b.chapterId).lastBeatEnd = endSec;
    }

    cursorSec = endSec + (Number(b.pauseAfterSec) || 0);
  }

  const totalDurationSec = Number((cursorSec + (Number(manifest.outroHoldSec) || 4.8)).toFixed(3));
  if (totalDurationSec < 180 || totalDurationSec > 300) {
    throw new Error(`Total duration ${totalDurationSec}s is outside 3-5 minute window [180, 300]!`);
  }

  // Chapter boundaries split cleanly at midpoints between chapter transitions
  const timelineChapters = [];
  for (let idx = 0; idx < manifest.chapters.length; idx++) {
    const ch = manifest.chapters[idx];
    const win = chapterWindows.get(ch.id);
    const prevWin = idx > 0 ? chapterWindows.get(manifest.chapters[idx - 1].id) : null;
    const nextWin = idx < manifest.chapters.length - 1 ? chapterWindows.get(manifest.chapters[idx + 1].id) : null;
    const startSec = idx === 0 ? 0.0 : Number(((prevWin.lastBeatEnd + win.firstBeatStart) / 2).toFixed(3));
    const endSec = idx === manifest.chapters.length - 1 ? totalDurationSec : Number(((win.lastBeatEnd + nextWin.firstBeatStart) / 2).toFixed(3));
    timelineChapters.push({
      ...ch,
      startSec,
      endSec,
      durationSec: Number((endSec - startSec).toFixed(3)),
    });
  }

  const timeline = {
    voiceId: manifest.voiceId,
    voiceName: manifest.voiceName,
    fps: 30,
    totalDurationSec,
    totalFrames: Math.ceil(totalDurationSec * 30),
    chapters: timelineChapters,
    beats: timelineBeats,
  };
  fs.writeFileSync(TIMELINE_PATH, JSON.stringify(timeline, null, 2));

  // Generate tight SRT
  const srtBlocks = [];
  let srtIdx = 1;
  for (const b of timelineBeats) {
    const lineText = b.subtitleLines.join('\n');
    srtBlocks.push(`${srtIdx++}\n${formatSrtTime(b.startSec)} --> ${formatSrtTime(b.endSec)}\n${lineText}\n`);
  }
  fs.writeFileSync(SRT_PATH, srtBlocks.join('\n'), 'utf8');

  const avgSim = timelineBeats.reduce((acc, b) => acc + b.similarity, 0) / timelineBeats.length;
  console.log(`\n[VO DONE] Beats=${timelineBeats.length}, Total=${totalDurationSec.toFixed(2)}s (${Math.floor(totalDurationSec / 60)}m${Math.round(totalDurationSec % 60)}s), Frames=${timeline.totalFrames}, AvgSim=${avgSim.toFixed(4)}`);
  console.log(`Timeline -> ${TIMELINE_PATH}`);
  console.log(`SRT      -> ${SRT_PATH}`);
}

main().catch((err) => {
  console.error('[VO ERROR]', err);
  process.exit(1);
});
