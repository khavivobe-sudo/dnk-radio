#!/usr/bin/env node
/**
 * Serve the app publicly from this machine via a Cloudflare quick tunnel.
 *
 * ## Why this exists
 *
 * Getting a Node + Socket.IO backend onto the public internet normally means a
 * hosting account, a card on file, and a deploy pipeline. For "show me the app on
 * my phone right now" that is far too much ceremony. A Cloudflare quick tunnel
 * needs none of it: it opens an outbound connection from this machine, and
 * Cloudflare returns an HTTPS URL that proxies to localhost.
 *
 * What it does NOT give you: a stable URL (it changes every start), or uptime
 * (this machine has to stay on). See docs/DEPLOY_PUBLIC.md for the permanent
 * options.
 *
 * ## Usage
 *
 *   node tools/serve_public.mjs            # start backend + tunnel
 *   node tools/serve_public.mjs --no-build # skip the web build
 *   node tools/serve_public.mjs --port=3000
 */
import { spawn, spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const MOBILE = path.join(ROOT, 'apps', 'mobile');
const BACKEND = path.join(ROOT, 'backend');
const WEB_DIR = path.join(MOBILE, 'build', 'web');

const args = new Map(
  process.argv
    .slice(2)
    .map((a) => /^--([a-z-]+)(?:=(.*))?$/.exec(a))
    .filter(Boolean)
    .map((m) => [m[1], m[2] ?? 'true']),
);

const port = Number(args.get('port') ?? 3000);
const skipBuild = args.has('no-build');
const cloudflared =
  args.get('cloudflared') ??
  (existsSync('C:\\Users\\dunuk\\cloudflared.exe')
    ? 'C:\\Users\\dunuk\\cloudflared.exe'
    : 'cloudflared');

function log(msg) {
  console.log(`[serve_public] ${msg}`);
}

// ---------------------------------------------------------------- 1. web build
if (!skipBuild && !existsSync(path.join(WEB_DIR, 'index.html'))) {
  log('web build missing — building (takes ~5 min)…');
  const r = spawnSync(
    'C:\\Users\\dunuk\\DNK\\sdk\\flutter\\bin\\flutter.bat',
    ['build', 'web', '--release', '--dart-define=BASE_API_URL=same-origin', '--dart-define=WS_URL=same-origin'],
    { cwd: MOBILE, stdio: 'inherit', shell: true },
  );
  if (r.status !== 0) {
    console.error('flutter build web failed');
    process.exit(1);
  }
}

// ---------------------------------------------------------------- 2. .env
const envFile = path.join(BACKEND, '.env');
if (!existsSync(envFile)) {
  log('.env missing — writing a local development one');
  const content = [
    'NODE_ENV=development',
    `PORT=${port}`,
    'HOST=127.0.0.1',
    `PUBLIC_BASE_URL=http://127.0.0.1:${port}`,
    'DB_DRIVER=sqlite',
    `SQLITE_PATH=${path.join(BACKEND, 'data', 'dev.db').replace(/\\/g, '/')}`,
    'JWT_ACCESS_SECRET=dev-access-secret-0123456789abcdef0123456789abcdef',
    'JWT_REFRESH_SECRET=dev-refresh-secret-0123456789abcdef0123456789abcdef',
    'ADMIN_THUYDUY_PASSWORD=Dnk@ThuyDuy2026',
    'ADMIN_CHUBOSUA_PASSWORD=Dnk@ChuBoSua2026',
    'ENABLE_DEV_LOGIN=true',
    'OTP_DEV_MODE=true',
    'CORS_ORIGIN=*',
    'LOG_LEVEL=info',
    'SERVE_WEB=true',
    `GIFT_ASSETS_DIR=${path.join(ROOT, 'gift-assets').replace(/\\/g, '/')}`,
    'RATE_LIMIT_RPM=100000',
    '',
  ].join('\n');
  writeFileSync(envFile, content, 'utf8');
}
mkdirSync(path.join(BACKEND, 'data'), { recursive: true });

// ---------------------------------------------------------------- 3. backend
log(`starting backend on 127.0.0.1:${port}`);
const backend = spawn(process.execPath, ['src/main.ts'], {
  cwd: BACKEND,
  stdio: 'inherit',
  env: { ...process.env, PORT: String(port), NODE_OPTIONS: '--max-old-space-size=2048' },
});

const ready = await new Promise((resolve) => {
  const deadline = Date.now() + 60_000;
  const tick = async () => {
    try {
      const res = await fetch(`http://127.0.0.1:${port}/api/v1/health`);
      if (res.ok) return resolve(true);
    } catch {
      /* not yet */
    }
    if (Date.now() > deadline) return resolve(false);
    setTimeout(tick, 700);
  };
  tick();
});

if (!ready) {
  console.error('backend did not become healthy within 60 s');
  backend.kill();
  process.exit(1);
}
log('backend healthy');

// ---------------------------------------------------------------- 4. tunnel
log('opening Cloudflare tunnel…');
const tunnel = spawn(cloudflared, ['tunnel', '--url', `http://127.0.0.1:${port}`, '--no-autoupdate'], {
  stdio: ['ignore', 'pipe', 'pipe'],
});

let publicUrl = null;
const scan = (buf) => {
  const text = buf.toString();
  const m = /https:\/\/[a-z0-9-]+\.trycloudflare\.com/.exec(text);
  if (m && !publicUrl) {
    publicUrl = m[0];
    console.log('');
    console.log('='.repeat(64));
    console.log(`  PUBLIC URL: ${publicUrl}`);
    console.log('='.repeat(64));
    console.log('');
    console.log('  Mở trên điện thoại hoặc chia sẻ link này.');
    console.log('  URL sẽ đổi nếu bạn khởi động lại. Ctrl+C để dừng.');
    console.log('');
    writeFileSync(path.join(ROOT, 'PUBLIC_URL.txt'), `${publicUrl}\n`, 'utf8');
  }
};

tunnel.stdout.on('data', scan);
tunnel.stderr.on('data', scan);

// ---------------------------------------------------------------- 5. shutdown
const shutdown = () => {
  log('shutting down…');
  try { tunnel.kill(); } catch { /* ignore */ }
  try { backend.kill(); } catch { /* ignore */ }
  process.exit(0);
};
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);

// Keep the process alive.
setInterval(() => {}, 1 << 30);