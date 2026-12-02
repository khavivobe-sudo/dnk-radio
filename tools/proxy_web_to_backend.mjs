// Serve the Flutter web build and forward /api + /rt to a real backend, so the
// browser sees ONE origin.
//
//   node tools/proxy_web_to_backend.mjs <webDir> <backendOrigin> [port]
//
// Why this exists: the production deployment currently answers
// `Access-Control-Allow-Origin: <its own URL>` to every caller, which Chrome
// rejects as `PreflightAllowOriginMismatch`. Until it is redeployed *and*
// `CORS_ORIGIN` is corrected, no browser-served build can talk to it directly.
// Putting the page and the API on the same origin removes CORS from the picture
// entirely — the browser no longer needs a CORS header because there is no
// cross-origin request — so the app can be exercised against real production
// data before the backend is fixed.
//
// This is a diagnostic and a testing aid, not a deployment. It is plain Node
// with no dependencies, and it never terminates TLS: point it at an `https://`
// backend and it will speak HTTPS upstream.

import { createServer } from 'node:http';
import { createReadStream, existsSync, statSync } from 'node:fs';
import { extname, join, normalize, resolve } from 'node:path';
import { request as httpsRequest } from 'node:https';
import { request as httpRequest } from 'node:http';

const [webDirArg, backendArg, portArg] = process.argv.slice(2);
if (!webDirArg || !backendArg) {
  console.error('usage: node tools/proxy_web_to_backend.mjs <webDir> <backendOrigin> [port]');
  process.exit(2);
}

const webDir = resolve(webDirArg);
const backend = new URL(backendArg);
const port = Number(portArg ?? 5599);

if (!existsSync(join(webDir, 'index.html'))) {
  console.error(`no index.html in ${webDir} — point this at a flutter build web output`);
  process.exit(2);
}

const upstream = backend.protocol === 'https:' ? httpsRequest : httpRequest;
const upstreamPort = backend.port || (backend.protocol === 'https:' ? 443 : 80);

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.wasm': 'application/wasm',
  '.css': 'text/css; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.mp3': 'audio/mpeg',
  '.m4a': 'audio/mp4',
  '.wav': 'audio/wav',
  '.mp4': 'video/mp4',
  '.map': 'application/json; charset=utf-8',
};

// Paths the backend owns. Everything else is a static file (or the SPA shell).
const isBackendPath = (p) =>
  p.startsWith('/api/') ||
  p.startsWith('/uploads/') ||
  p.startsWith('/gift-assets/') ||
  p.startsWith('/rt') ||
  p.startsWith('/socket.io/');

function proxy(req, res) {
  const headers = { ...req.headers, host: backend.host };
  // The upstream is a different origin; dropping these avoids confusing it and
  // keeps the request identical to a same-origin one.
  delete headers.origin;
  delete headers.referer;

  const options = {
    host: backend.hostname,
    port: upstreamPort,
    path: req.url,
    method: req.method,
    headers,
  };

  const proxied = upstream(options, (up) => {
    res.writeHead(up.statusCode ?? 502, up.headers);
    up.pipe(res);
  });

  proxied.on('error', (err) => {
    if (!res.headersSent) {
      res.writeHead(502, { 'content-type': 'application/json' });
      res.end(JSON.stringify({ error: { code: 'BAD_GATEWAY', message: String(err.message) } }));
    } else {
      res.end();
    }
  });

  req.pipe(proxied);
}

const server = createServer((req, res) => {
  const url = new URL(req.url ?? '/', 'http://localhost');
  const pathname = decodeURIComponent(url.pathname);

  if (isBackendPath(pathname)) return proxy(req, res);

  // Static file, or the SPA shell for an unknown route (hash routing means the
  // real path is almost always `/`).
  const candidate = normalize(join(webDir, pathname));
  if (!candidate.startsWith(webDir)) {
    res.writeHead(403).end('forbidden');
    return;
  }
  let file = candidate;
  if (existsSync(candidate) && statSync(candidate).isDirectory()) file = join(candidate, 'index.html');
  else if (!existsSync(candidate) || !statSync(candidate).isFile()) file = join(webDir, 'index.html');

  const type = MIME[extname(file).toLowerCase()] ?? 'application/octet-stream';
  const cache = file.endsWith('index.html') || file.endsWith('flutter_bootstrap.js')
    ? 'no-cache'
    : 'public, max-age=3600';
  res.writeHead(200, { 'content-type': type, 'cache-control': cache });
  createReadStream(file).pipe(res);
});

// WebSocket upgrade for the realtime channel (/rt) and Socket.IO polling.
server.on('upgrade', (req, socket, head) => {
  const options = {
    host: backend.hostname,
    port: upstreamPort,
    path: req.url,
    method: req.method,
    headers: { ...req.headers, host: backend.host },
  };
  const proxied = upstream(options, (up) => up.pipe(socket));
  proxied.on('upgrade', (upRes, upSocket, upHead) => {
    socket.write(
      `HTTP/1.1 101 ${upRes.statusMessage ?? 'Switching Protocols'}\r\n` +
      Object.entries(upRes.headers).map(([k, v]) => `${k}: ${v}`).join('\r\n') +
      '\r\n\r\n',
    );
    if (upHead?.length) socket.write(upHead);
    upSocket.pipe(socket);
    socket.pipe(upSocket);
  });
  proxied.on('error', () => socket.destroy());
  if (head?.length) proxied.write(head);
  proxied.end();
});

server.listen(port, '127.0.0.1', () => {
  console.log(`serving ${webDir}`);
  console.log(`proxying /api /uploads /gift-assets /rt -> ${backend.origin}`);
  console.log(`open http://127.0.0.1:${port}/`);
});
