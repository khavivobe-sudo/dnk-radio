import { spawn } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { createRequire } from 'node:module';

const require = createRequire('C:/dnk/backend/package.json');
const WebSocket = require('ws');
const { WebSocketServer } = WebSocket;

const ROOT = 'C:/dnk/tools/promo-video-studio';
const OUT_DIR = 'C:/dnk/releases/promo-video';
const QA_DIR = path.join(ROOT, 'qa');
const CHROME_PATH = 'C:/Program Files/Google/Chrome/Application/chrome.exe';

const args = new Set(process.argv.slice(2));
const PREFLIGHT = args.has('--preflight');
const COVERS_ONLY = args.has('--covers-only');
const MODE_16X9 = args.has('--mode=16x9') || args.has('--all');
const MODE_9X16 = args.has('--mode=9x16') || args.has('--all');

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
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
  let activeSink = null; // { writeBuffer(buf) }
  let savedPngSink = null;

  const server = http.createServer(async (req, res) => {
    try {
      const url = new URL(req.url, 'http://127.0.0.1');
      if (req.method === 'POST' && url.pathname === '/frame') {
        const chunks = [];
        for await (const c of req) chunks.push(c);
        const buf = Buffer.concat(chunks);
        if (activeSink) {
          await activeSink(buf);
        }
        res.writeHead(200);
        res.end('ok');
        return;
      }
      if (req.method === 'POST' && url.pathname === '/save-png') {
        const name = path.basename(url.searchParams.get('name') || 'cover.png');
        const dest = path.join(OUT_DIR, name);
        const chunks = [];
        for await (const c of req) chunks.push(c);
        fs.writeFileSync(dest, Buffer.concat(chunks));
        if (savedPngSink) savedPngSink(dest);
        res.writeHead(200);
        res.end(dest);
        return;
      }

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
  let receivedCount = 0;

  wss.on('connection', (ws) => {
    receivedCount = 0;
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
          receivedCount++;
          if (receivedCount % 300 === 0) {
            console.log(`[Render WS] Streamed ${receivedCount} frames...`);
          }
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
        port,
        baseUrl: `http://127.0.0.1:${port}`,
        wsUrl: `ws://127.0.0.1:${port}/ws-frames`,
        setFrameSink: (fn) => { activeSink = fn; },
        setPngSink: (fn) => { savedPngSink = fn; },
        waitForWsDone: () => new Promise((r) => { wsDoneSignal = r; }),
        close: () => { try { wss.close(); } catch {} server.close(); },
      });
    });
  });
}

async function launchBrowserWithWebGL(baseUrl, cdpPort, width, height) {
  const attempts = [
    { name: 'ANGLE D3D11 GPU', flags: ['--use-gl=angle', '--use-angle=d3d11', '--ignore-gpu-blocklist'] },
    { name: 'ANGLE SwiftShader WebGL', flags: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'] },
  ];

  for (const att of attempts) {
    const profileDir = fs.mkdtempSync(path.join(os.tmpdir(), 'dnk-render-'));
    const chrome = spawn(CHROME_PATH, [
      '--headless=new',
      '--no-sandbox',
      '--disable-dev-shm-usage',
      `--window-size=${Math.max(width, 1280)},${Math.max(height, 720)}`,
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
      await cdp.send('Page.navigate', { url: `${baseUrl}/render/renderer.html` });
      await sleep(1200);
      const initRes = await cdp.send('Runtime.evaluate', {
        expression: `window.initDnkScene({ width: ${width}, height: ${height} })`,
        awaitPromise: true,
        returnByValue: true,
      });
      if (initRes.exceptionDetails) {
        throw new Error(initRes.exceptionDetails.exception?.description || initRes.exceptionDetails.text);
      }
      console.log(`[Render] WebGL initialized via ${att.name}:`, initRes.result.value);
      return { chrome, cdp, profileDir, info: initRes.result.value };
    } catch (err) {
      console.warn(`[Render] ${att.name} failed (${err.message}), trying fallback...`);
      try { chrome.kill('SIGKILL'); } catch {}
      try { fs.rmSync(profileDir, { recursive: true, force: true }); } catch {}
    }
  }
  throw new Error('All WebGL backends failed in headless Chrome!');
}

async function runPreflight(srv) {
  fs.mkdirSync(QA_DIR, { recursive: true });
  const cdpPort = 19331;
  const width = 1920;
  const height = 1080;
  const { chrome, cdp, profileDir, info } = await launchBrowserWithWebGL(srv.baseUrl, cdpPort, width, height);

  try {
    const timeline = JSON.parse(fs.readFileSync(path.join(ROOT, 'timeline.json'), 'utf8'));
    const sampleIndices = [];
    for (let i = 0; i < 60; i++) {
      sampleIndices.push(Math.min(timeline.totalFrames - 1, Math.floor((i / 60) * timeline.totalFrames)));
    }
    let dummyBytes = 0;
    srv.setFrameSink(async (buf) => { dummyBytes += buf.length; });

    const t0 = Date.now();
    for (const f of sampleIndices) {
      const ev = await cdp.send('Runtime.evaluate', {
        expression: `(async () => { window.renderFrame(${f}); await window.encodeAndPostFrame('/frame'); return true; })()`,
        awaitPromise: true,
        returnByValue: true,
      });
      if (ev.exceptionDetails) {
        throw new Error(`Render error at frame ${f}: ${ev.exceptionDetails.exception?.description || ev.exceptionDetails.text}`);
      }
    }
    const elapsedMs = Date.now() - t0;
    const msPerFrame = elapsedMs / sampleIndices.length;

    // Save 4 visual inspection PNGs across Ch 1, 5, 8, 10
    for (const chIdx of [0, 4, 7, 9]) {
      const ch = timeline.chapters[chIdx];
      const f = Math.round((ch.startSec + Math.min(3.5, ch.durationSec * 0.4)) * 30);
      await cdp.send('Runtime.evaluate', {
        expression: `window.renderFrame(${f})`,
        returnByValue: true,
      });
      const shot = await cdp.send('Page.captureScreenshot', { format: 'png' });
      fs.writeFileSync(path.join(QA_DIR, `preflight_${ch.id}.png`), Buffer.from(shot.data, 'base64'));
    }

    const estFullMin = ((msPerFrame * info.totalFrames) / 60000).toFixed(1);
    console.log(`[PREFLIGHT PASS] WebGL="${info.webglRenderer}", 60 frames in ${(elapsedMs / 1000).toFixed(2)}s (${msPerFrame.toFixed(1)} ms/frame), avgJpeg=${Math.round(dummyBytes / 60 / 1024)}KB, estFullRender=${estFullMin} min`);
  } finally {
    cdp.close();
    try { chrome.kill('SIGKILL'); } catch {}
    try { fs.rmSync(profileDir, { recursive: true, force: true }); } catch {}
  }
}

async function renderFormat(srv, { width, height, outName, coverName, coverW, coverH, cdpPort }) {
  fs.mkdirSync(OUT_DIR, { recursive: true });
  const outMp4 = path.join(OUT_DIR, outName);
  const audioPath = path.join(ROOT, 'audio', 'master_mix_48k.wav');
  const { chrome, cdp, profileDir, info } = await launchBrowserWithWebGL(srv.baseUrl, cdpPort, width, height);

  let ffmpeg = null;
  try {
    ffmpeg = spawn('ffmpeg', [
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
      ffmpeg.once('close', (code) => {
        if (code === 0) res();
        else rej(new Error(`FFmpeg exited ${code}: ${ffmpegErr}`));
      });
    });

    srv.setFrameSink(async (buf) => {
      if (!ffmpeg.stdin.write(buf)) {
        await new Promise((resolve) => ffmpeg.stdin.once('drain', resolve));
      }
    });

    const total = info.totalFrames;
    const t0 = Date.now();
    const wsDonePromise = srv.waitForWsDone();
    console.log(`[Render ${outName}] Streaming ${total} frames (${width}x${height}) directly to FFmpeg via WebSocket...`);
    const ev = await cdp.send('Runtime.evaluate', {
      expression: `window.streamAllFrames('${srv.wsUrl}', 0, ${total})`,
      awaitPromise: true,
    });
    if (ev.exceptionDetails) {
      throw new Error(`Stream render failed: ${ev.exceptionDetails.exception?.description || ev.exceptionDetails.text}`);
    }
    await wsDonePromise;
    const elapsedSec = ((Date.now() - t0) / 1000).toFixed(1);
    console.log(`[Render ${outName}] Piped ${total} frames in ${elapsedSec}s (${((Date.now() - t0) / total).toFixed(1)} ms/f), finalizing MP4...`);

    ffmpeg.stdin.end();
    await ffmpegDone;
    console.log(`[Render DONE] ${outMp4} (${(fs.statSync(outMp4).size / (1024 * 1024)).toFixed(2)} MB)`);

    // Render static cover thumbnail using exact cover resolution
    if (coverName) {
      await cdp.send('Emulation.setDeviceMetricsOverride', {
        width: coverW,
        height: coverH,
        deviceScaleFactor: 1,
        mobile: false,
      });
      await cdp.send('Runtime.evaluate', {
        expression: `(async () => {
          await window.initDnkScene({ width: ${coverW}, height: ${coverH} });
          window.renderStaticCover('${coverName}');
          const blob = await new Promise((r) => window.__dnkEngine.outCanvas.toBlob(r, 'image/png'));
          await fetch('/save-png?name=${coverName}', { method: 'POST', body: blob });
        })()`,
        awaitPromise: true,
      });
      console.log(`[Cover DONE] ${path.join(OUT_DIR, coverName)}`);
    }
  } finally {
    srv.setFrameSink(null);
    cdp.close();
    try { chrome.kill('SIGKILL'); } catch {}
    try { fs.rmSync(profileDir, { recursive: true, force: true }); } catch {}
  }
}

async function runCoversOnly(srv) {
  fs.mkdirSync(OUT_DIR, { recursive: true });
  fs.mkdirSync(QA_DIR, { recursive: true });
  const timeline = JSON.parse(fs.readFileSync(path.join(ROOT, 'timeline.json'), 'utf8'));

  // 1) Render 1280x720 YouTube cover cleanly
  {
    const { chrome, cdp, profileDir } = await launchBrowserWithWebGL(srv.baseUrl, 19334, 1280, 720);
    try {
      await cdp.send('Runtime.evaluate', {
        expression: `(async () => {
          window.renderStaticCover('thumbnail-16x9-youtube.png');
          const blob = await new Promise((r) => window.__dnkEngine.outCanvas.toBlob(r, 'image/png'));
          await fetch('/save-png?name=thumbnail-16x9-youtube.png', { method: 'POST', body: blob });
        })()`,
        awaitPromise: true,
      });
      console.log(`[Cover DONE] ${path.join(OUT_DIR, 'thumbnail-16x9-youtube.png')}`);
    } finally {
      cdp.close();
      try { chrome.kill('SIGKILL'); } catch {}
      try { fs.rmSync(profileDir, { recursive: true, force: true }); } catch {}
    }
  }

  // 2) Render 1080x1920 TikTok cover + 2 portrait preview frames (ch02, ch05)
  {
    const { chrome, cdp, profileDir } = await launchBrowserWithWebGL(srv.baseUrl, 19335, 1080, 1920);
    try {
      await cdp.send('Runtime.evaluate', {
        expression: `(async () => {
          window.renderStaticCover('cover-9x16-tiktok.png');
          const blob = await new Promise((r) => window.__dnkEngine.outCanvas.toBlob(r, 'image/png'));
          await fetch('/save-png?name=cover-9x16-tiktok.png', { method: 'POST', body: blob });
        })()`,
        awaitPromise: true,
      });
      console.log(`[Cover DONE] ${path.join(OUT_DIR, 'cover-9x16-tiktok.png')}`);

      for (const chIdx of [1, 4]) {
        const ch = timeline.chapters[chIdx];
        const f = Math.round((ch.startSec + Math.min(4.0, ch.durationSec * 0.45)) * 30);
        await cdp.send('Runtime.evaluate', { expression: `window.renderFrame(${f})`, returnByValue: true });
        const shot = await cdp.send('Page.captureScreenshot', { format: 'png' });
        fs.writeFileSync(path.join(QA_DIR, `preview_9x16_${ch.id}.png`), Buffer.from(shot.data, 'base64'));
      }
      console.log('[Preview 9:16 DONE] Saved qa/preview_9x16_ch02.png & qa/preview_9x16_ch05.png');
    } finally {
      cdp.close();
      try { chrome.kill('SIGKILL'); } catch {}
      try { fs.rmSync(profileDir, { recursive: true, force: true }); } catch {}
    }
  }
}

async function main() {
  const srv = await startStudioServer();
  try {
    if (PREFLIGHT) {
      await runPreflight(srv);
      return;
    }
    if (COVERS_ONLY) {
      await runCoversOnly(srv);
      return;
    }
    if (MODE_16X9) {
      await renderFormat(srv, {
        width: 1920,
        height: 1080,
        outName: 'DNK-Radio-Showcase-16x9-YouTube-Facebook.mp4',
        coverName: 'thumbnail-16x9-youtube.png',
        coverW: 1280,
        coverH: 720,
        cdpPort: 19332,
      });
    }
    if (MODE_9X16) {
      await renderFormat(srv, {
        width: 1080,
        height: 1920,
        outName: 'DNK-Radio-Showcase-9x16-TikTok-Reels-Shorts.mp4',
        coverName: 'cover-9x16-tiktok.png',
        coverW: 1080,
        coverH: 1920,
        cdpPort: 19333,
      });
    }
  } finally {
    srv.close();
  }
}

main().catch((err) => {
  console.error('[RENDER ERROR]', err);
  process.exit(1);
});
