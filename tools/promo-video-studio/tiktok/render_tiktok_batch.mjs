import { execFileSync, spawn } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { createRequire } from 'node:module';

const require = createRequire('C:/dnk/backend/package.json');
const WebSocket = require('ws');
const { WebSocketServer } = WebSocket;

const ROOT = 'C:/dnk/tools/promo-video-studio';
const TIMELINES_PATH = path.join(ROOT, 'tiktok', 'tiktok_timelines.json');
const OUT_DIR = 'C:/dnk/releases/tiktok-pack';
const QA_DIR = path.join(ROOT, 'qa', 'tiktok');
const CHROME_PATH = 'C:/Program Files/Google/Chrome/Application/chrome.exe';

const onlyArg = process.argv.find((a) => a.startsWith('--only='));
const ONLY_IDS = onlyArg ? onlyArg.slice('--only='.length).split(',').filter(Boolean) : null;
const portArg = process.argv.find((a) => a.startsWith('--port='));
const PORT_OVERRIDE = portArg ? Number(portArg.slice('--port='.length)) : null;
const shardArg = process.argv.find((a) => a.startsWith('--shard='));
const SHARD = shardArg ? shardArg.slice('--shard='.length).split('/').map(Number) : null; // [idx, total]
const MANIFEST_ONLY = process.argv.includes('--manifest-only');

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.ttf': 'font/ttf',
  '.wav': 'audio/wav',
};

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function waitForHttp(url, timeoutMs = 15000) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    try {
      const r = await fetch(url);
      if (r.ok) return;
    } catch {}
    await sleep(200);
  }
  throw new Error(`Timed out waiting for ${url}`);
}

async function createCdpClient(wsUrl) {
  const ws = new WebSocket(wsUrl);
  await new Promise((res, rej) => {
    ws.once('open', res);
    ws.once('error', rej);
  });
  let seq = 0;
  const pending = new Map();
  ws.on('message', (raw) => {
    const m = JSON.parse(raw.toString());
    if (m.id && pending.has(m.id)) {
      const { resolve, reject } = pending.get(m.id);
      pending.delete(m.id);
      if (m.error) reject(new Error(`${m.error.code}: ${m.error.message}`));
      else resolve(m.result);
    }
  });
  return {
    send(method, params = {}) {
      const id = ++seq;
      ws.send(JSON.stringify({ id, method, params }));
      return new Promise((resolve, reject) => pending.set(id, { resolve, reject }));
    },
    close() {
      try { ws.close(); } catch {}
    },
  };
}

function startStudioServer() {
  let activeSink = null;

  const server = http.createServer(async (req, res) => {
    try {
      const url = new URL(req.url, 'http://127.0.0.1');
      let filePath = null;
      if (url.pathname.startsWith('/three/')) {
        const rel = url.pathname.slice('/three/'.length);
        filePath = path.join(ROOT, 'node_modules', 'three', 'build', rel);
      } else {
        const cleanRel = url.pathname.replace(/^\/+/, '');
        filePath = path.join(ROOT, cleanRel);
      }
      if (!filePath || !fs.existsSync(filePath) || fs.statSync(filePath).isDirectory()) {
        res.writeHead(404);
        res.end('Not found');
        return;
      }
      const ext = path.extname(filePath).toLowerCase();
      res.writeHead(200, { 'Content-Type': MIME_TYPES[ext] || 'application/octet-stream' });
      fs.createReadStream(filePath).pipe(res);
    } catch (err) {
      res.writeHead(500);
      res.end(err.message);
    }
  });

  const wss = new WebSocketServer({ server, path: '/ws-frames', maxPayload: 16 * 1024 * 1024 });
  let wsDoneSignal = null;

  wss.on('connection', (ws) => {
    const queue = [];
    let pumping = false;
    let clientFinished = false;

    const pump = async () => {
      if (pumping) return;
      pumping = true;
      try {
        while (queue.length > 0) {
          const buf = queue.shift();
          if (activeSink) await activeSink(buf);
        }
        if (clientFinished) {
          ws.send('ACK');
          if (wsDoneSignal) wsDoneSignal();
        }
      } finally {
        pumping = false;
      }
    };

    ws.on('message', (data, isBinary) => {
      if (!isBinary && data.toString() === 'DONE') {
        clientFinished = true;
        pump();
        return;
      }
      queue.push(Buffer.from(data));
      pump();
    });
  });

  return new Promise((resolve) => {
    server.listen(0, '127.0.0.1', () => {
      const port = server.address().port;
      resolve({
        baseUrl: `http://127.0.0.1:${port}`,
        wsUrl: `ws://127.0.0.1:${port}/ws-frames`,
        setFrameSink: (fn) => { activeSink = fn; },
        waitForWsDone: () => new Promise((r) => { wsDoneSignal = r; }),
        close: () => { try { wss.close(); } catch {} server.close(); },
      });
    });
  });
}

async function launchBrowser(baseUrl, cdpPort) {
  const width = 1080;
  const height = 1920;
  const attempts = [
    { name: 'ANGLE D3D11 GPU', flags: ['--use-gl=angle', '--use-angle=d3d11', '--ignore-gpu-blocklist'] },
    { name: 'ANGLE SwiftShader WebGL', flags: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'] },
  ];

  for (const att of attempts) {
    const profileDir = fs.mkdtempSync(path.join(os.tmpdir(), 'dnk-tt-'));
    const chrome = spawn(CHROME_PATH, [
      '--headless=new',
      '--no-sandbox',
      '--disable-dev-shm-usage',
      '--window-size=1280,1920',
      `--remote-debugging-port=${cdpPort}`,
      `--user-data-dir=${profileDir}`,
      ...att.flags,
      'about:blank',
    ], { stdio: 'ignore' });

    try {
      await waitForHttp(`http://127.0.0.1:${cdpPort}/json/version`, 15000);
      const targets = await (await fetch(`http://127.0.0.1:${cdpPort}/json`)).json();
      const page = targets.find((t) => t.type === 'page');
      if (!page) throw new Error('No page target');
      const cdp = await createCdpClient(page.webSocketDebuggerUrl);
      await cdp.send('Page.enable');
      await cdp.send('Runtime.enable');
      await cdp.send('Emulation.setDeviceMetricsOverride', {
        width,
        height,
        deviceScaleFactor: 1,
        mobile: false,
      });
      await cdp.send('Page.navigate', { url: `${baseUrl}/tiktok/tiktok_renderer.html` });
      for (let w = 0; w < 50; w++) {
        const chk = await cdp.send('Runtime.evaluate', { expression: 'typeof window.bootstrapTikTok', returnByValue: true });
        if (chk?.result?.value === 'function') break;
        await sleep(250);
      }
      const boot = await cdp.send('Runtime.evaluate', {
        expression: 'window.bootstrapTikTok()',
        awaitPromise: true,
        returnByValue: true,
      });
      if (boot.exceptionDetails) {
        throw new Error(boot.exceptionDetails.exception?.description || boot.exceptionDetails.text);
      }
      console.log(`[TikTok Render] WebGL via ${att.name}:`, boot.result.value);
      return { chrome, cdp, profileDir };
    } catch (err) {
      console.warn(`[TikTok Render] ${att.name} failed (${err.message}), trying fallback...`);
      try { chrome.kill('SIGKILL'); } catch {}
      try { fs.rmSync(profileDir, { recursive: true, force: true }); } catch {}
    }
  }
  throw new Error('All WebGL backends failed!');
}

function ffprobeVerify(mp4Path) {
  const out = execFileSync('ffprobe', [
    '-v', 'error',
    '-show_entries', 'format=duration,size:stream=codec_type,codec_name,width,height,r_frame_rate',
    '-of', 'json',
    mp4Path,
  ], { encoding: 'utf8' });
  const data = JSON.parse(out);
  const v = data.streams.find((s) => s.codec_type === 'video');
  const a = data.streams.find((s) => s.codec_type === 'audio');
  const durationSec = Number(data.format.duration);
  const sizeBytes = Number(data.format.size);
  if (!v || !a) throw new Error(`Missing stream in ${mp4Path}`);
  if (v.width !== 1080 || v.height !== 1920) throw new Error(`Wrong dimensions ${v.width}x${v.height}`);
  if (durationSec > 60.0 || durationSec < 15.0) throw new Error(`Invalid duration ${durationSec}s`);
  return { durationSec: Number(durationSec.toFixed(2)), sizeMB: Number((sizeBytes / (1024 * 1024)).toFixed(2)), width: v.width, height: v.height };
}

async function main() {
  const timelines = JSON.parse(fs.readFileSync(TIMELINES_PATH, 'utf8'));
  fs.mkdirSync(OUT_DIR, { recursive: true });
  fs.mkdirSync(QA_DIR, { recursive: true });

  if (MANIFEST_ONLY) {
    const manifestEntries = [];
    for (const vid of timelines.videos) {
      const outMp4 = path.join(OUT_DIR, vid.filename);
      if (!fs.existsSync(outMp4)) throw new Error(`Missing rendered MP4: ${outMp4}`);
      const probe = ffprobeVerify(outMp4);
      const hashtagStr = vid.hashtags.join(' ');
      manifestEntries.push({
        id: vid.id,
        filename: vid.filename,
        filePath: outMp4.replace(/\//g, '\\'),
        style: vid.style,
        durationSec: probe.durationSec,
        width: probe.width,
        height: probe.height,
        sizeMB: probe.sizeMB,
        title: vid.title,
        hookBanner: vid.hookBanner,
        caption: vid.caption,
        hashtags: vid.hashtags,
        hashtagString: hashtagStr,
        fullDescription: `${vid.caption}\n\n${hashtagStr}`,
      });
    }
    const manifestPath = path.join(OUT_DIR, 'tiktok_upload_manifest.json');
    fs.writeFileSync(manifestPath, JSON.stringify({
      project: 'Dunukha Radio (DNK Radio v8.5)',
      voice: timelines.voiceName,
      urls: { landing: 'https://dunukha.store', webApp: 'https://app.dunukha.store' },
      count: manifestEntries.length,
      videos: manifestEntries,
    }, null, 2), 'utf8');

    const mdLines = [
      '# DNK Radio — Bộ 8 Video TikTok Sẵn Sàng Đăng (Giọng Dý Cute)',
      '',
      '> Tất cả video chuẩn dọc `1080×1920`, `30 FPS`, H.264 High + AAC 48kHz, EBU R128 `-14 LUFS`, thời lượng **< 60 giây**, mở đầu bằng **Kỹ thuật 3 giây đầu**, phụ đề nằm trọn trong **Vùng An Toàn TikTok**.',
      '',
      `- **Web App:** https://app.dunukha.store`,
      `- **Trang chủ & Android APK:** https://dunukha.store`,
      `- **File JSON cho auto-upload:** \`C:\\dnk\\releases\\tiktok-pack\\tiktok_upload_manifest.json\``,
      '',
    ];
    manifestEntries.forEach((m, idx) => {
      mdLines.push(`## ${idx + 1}. \`${m.filename}\` (${m.durationSec}s · ${m.sizeMB} MB · Style: \`${m.style}\`)`);
      mdLines.push(`- **File:** \`${m.filePath}\``);
      mdLines.push(`- **Hook 3s đầu:** ${m.hookBanner}`);
      mdLines.push('```text');
      mdLines.push(m.fullDescription);
      mdLines.push('```');
      mdLines.push('');
    });
    fs.writeFileSync(path.join(OUT_DIR, 'TIKTOK_UPLOAD_GUIDE.md'), mdLines.join('\n'), 'utf8');
    console.log(`[MANIFEST VERIFIED] ${manifestEntries.length} videos -> ${manifestPath}`);
    return;
  }

  const cdpPort = PORT_OVERRIDE || (SHARD ? 19345 + SHARD[0] : 19345);
  const srv = await startStudioServer();
  const { chrome, cdp, profileDir } = await launchBrowser(srv.baseUrl, cdpPort);

  const manifestEntries = [];
  try {
    for (let idx = 0; idx < timelines.videos.length; idx++) {
      const vid = timelines.videos[idx];
      if (ONLY_IDS && !ONLY_IDS.includes(vid.id)) continue;
      if (SHARD && (idx % SHARD[1]) !== SHARD[0]) continue;

      const loadRes = await cdp.send('Runtime.evaluate', {
        expression: `window.loadTikTokVideo('${vid.id}')`,
        awaitPromise: true,
        returnByValue: true,
      });
      if (loadRes.exceptionDetails) {
        throw new Error(`loadTikTokVideo(${vid.id}) failed: ${loadRes.exceptionDetails.exception?.description || loadRes.exceptionDetails.text}`);
      }

      // Capture 3 QA PNGs (hook, mid, cta)
      const qaFrames = [
        ['hook', Math.round(0.8 * 30)],
        ['mid', Math.round(vid.totalFrames * 0.52)],
        ['cta', Math.max(0, vid.totalFrames - 36)],
      ];
      for (const [label, fIdx] of qaFrames) {
        await cdp.send('Runtime.evaluate', { expression: `window.renderTikTokFrame(${fIdx})`, returnByValue: true });
        const shot = await cdp.send('Page.captureScreenshot', { format: 'png' });
        fs.writeFileSync(path.join(QA_DIR, `${vid.id}_${label}.png`), Buffer.from(shot.data, 'base64'));
      }

      const outMp4 = path.join(OUT_DIR, vid.filename);
      const audioPath = path.join(ROOT, 'audio', 'tiktok_masters', `${vid.id}_48k.wav`);

      const ffmpeg = spawn('ffmpeg', [
        '-hide_banner',
        '-y',
        '-f', 'image2pipe',
        '-vcodec', 'mjpeg',
        '-framerate', '30',
        '-i', 'pipe:0',
        '-i', audioPath,
        '-map', '0:v:0',
        '-map', '1:a:0',
        '-c:v', 'libx264',
        '-preset', 'medium',
        '-profile:v', 'high',
        '-level', '4.1',
        '-crf', '17',
        '-pix_fmt', 'yuv420p',
        '-c:a', 'aac',
        '-b:a', '320k',
        '-ar', '48000',
        '-ac', '2',
        '-shortest',
        '-movflags', '+faststart',
        outMp4,
      ], { stdio: ['pipe', 'ignore', 'pipe'] });

      let ffmpegErr = '';
      ffmpeg.stderr.on('data', (d) => { ffmpegErr += d.toString().slice(-800); });
      const ffmpegDone = new Promise((res, rej) => {
        ffmpeg.once('close', (code) => (code === 0 ? res() : rej(new Error(`FFmpeg exited ${code}: ${ffmpegErr}`))));
      });

      srv.setFrameSink(async (buf) => {
        if (!ffmpeg.stdin.write(buf)) {
          await new Promise((r) => ffmpeg.stdin.once('drain', r));
        }
      });

      const t0 = Date.now();
      const wsDonePromise = srv.waitForWsDone();
      console.log(`[Render] ${vid.filename} (${vid.totalFrames} frames, ${vid.totalDurationSec}s, style=${vid.style})...`);
      const ev = await cdp.send('Runtime.evaluate', {
        expression: `window.streamTikTokVideo('${srv.wsUrl}', ${vid.totalFrames})`,
        awaitPromise: true,
      });
      if (ev.exceptionDetails) {
        throw new Error(`streamTikTokVideo(${vid.id}) failed: ${ev.exceptionDetails.exception?.description || ev.exceptionDetails.text}`);
      }
      await wsDonePromise;
      ffmpeg.stdin.end();
      await ffmpegDone;

      const probe = ffprobeVerify(outMp4);
      const sec = ((Date.now() - t0) / 1000).toFixed(1);
      console.log(`  [PASS] ${vid.filename} -> ${probe.durationSec}s, ${probe.width}x${probe.height}, ${probe.sizeMB}MB (rendered in ${sec}s)`);

      const hashtagStr = vid.hashtags.join(' ');
      manifestEntries.push({
        id: vid.id,
        filename: vid.filename,
        filePath: outMp4.replace(/\//g, '\\'),
        style: vid.style,
        durationSec: probe.durationSec,
        width: probe.width,
        height: probe.height,
        sizeMB: probe.sizeMB,
        title: vid.title,
        hookBanner: vid.hookBanner,
        caption: vid.caption,
        hashtags: vid.hashtags,
        hashtagString: hashtagStr,
        fullDescription: `${vid.caption}\n\n${hashtagStr}`,
      });
    }

    if (!ONLY_IDS && !SHARD) {
      const manifestPath = path.join(OUT_DIR, 'tiktok_upload_manifest.json');
      fs.writeFileSync(manifestPath, JSON.stringify({
        project: 'Dunukha Radio (DNK Radio v8.5)',
        voice: timelines.voiceName,
        urls: { landing: 'https://dunukha.store', webApp: 'https://app.dunukha.store' },
        count: manifestEntries.length,
        videos: manifestEntries,
      }, null, 2), 'utf8');

      const mdLines = [
        '# DNK Radio — Bộ 8 Video TikTok Sẵn Sàng Đăng (Giọng Dý Cute)',
        '',
        '> Tất cả video chuẩn dọc `1080×1920`, `30 FPS`, H.264 High + AAC 48kHz, EBU R128 `-14 LUFS`, thời lượng **< 60 giây**, mở đầu bằng **Kỹ thuật 3 giây đầu**, phụ đề nằm trọn trong **Vùng An Toàn TikTok**.',
        '',
        `- **Web App:** https://app.dunukha.store`,
        `- **Trang chủ & Android APK:** https://dunukha.store`,
        `- **File JSON cho auto-upload:** \`C:\\dnk\\releases\\tiktok-pack\\tiktok_upload_manifest.json\``,
        '',
      ];
      manifestEntries.forEach((m, idx) => {
        mdLines.push(`## ${idx + 1}. \`${m.filename}\` (${m.durationSec}s · ${m.sizeMB} MB · Style: \`${m.style}\`)`);
        mdLines.push(`- **File:** \`${m.filePath}\``);
        mdLines.push(`- **Hook 3s đầu:** ${m.hookBanner}`);
        mdLines.push('```text');
        mdLines.push(m.fullDescription);
        mdLines.push('```');
        mdLines.push('');
      });
      fs.writeFileSync(path.join(OUT_DIR, 'TIKTOK_UPLOAD_GUIDE.md'), mdLines.join('\n'), 'utf8');
      console.log(`\n[BATCH COMPLETE] ${manifestEntries.length} videos verified -> ${manifestPath}`);
    }
  } finally {
    srv.setFrameSink(null);
    cdp.close();
    try { chrome.kill('SIGKILL'); } catch {}
    try { fs.rmSync(profileDir, { recursive: true, force: true }); } catch {}
    srv.close();
  }
}

main().catch((err) => {
  console.error('[TikTok Render ERROR]', err);
  process.exit(1);
});
