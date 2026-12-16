/**
 * DNK Radio Operation Fortress — Cloudflare Edge Shield Worker (`https://app.dunukha.store/*`)
 *
 * 5-Layer APT Edge Protection sitting in front of Railway origin:
 *   1. Edge Exploit / Scanner / Source-Map / Traversal Sinkhole (0 origin hits)
 *   2. Edge Anti-Hotlink & Bandwidth-Leech Firewall (403 HOTLINK_BLOCKED, 0 origin hits)
 *   3. WebSocket (`/rt`) Transparent Reverse Proxy (Socket.IO realtime preserved)
 *   4. Zero-Egress Edge Cache (`caches.default`) for static/split chunks & media (~90% Railway egress savings)
 *   5. Hardened Origin Proxy with `X-DNK-Edge-Origin-Proof`, zero origin fingerprinting, and APT security headers
 */

export interface EdgeShieldEnv {
  ORIGIN_BASE_URL?: string;
  ASSET_CACHE_EPOCH?: string;
  EDGE_ORIGIN_SECRET?: string;
}

export interface EdgeExecutionContext {
  waitUntil(promise: Promise<unknown>): void;
}

interface EdgeCache {
  match(request: Request | string): Promise<Response | undefined>;
  put(request: Request | string, response: Response): Promise<void>;
}

const DEFAULT_ORIGIN_BASE_URL = 'https://dnk-api-production.up.railway.app';
const DEFAULT_CACHE_EPOCH = 'v881-b97-fortress';
const SHIELD_HEADER_VALUE = 'cloudflare-fortress-v85';
const MAX_UPLOAD_BODY_BYTES = 22 * 1024 * 1024; // 22 MB safety ceiling (covers 15 MB music + multipart framing)
const MAX_ADMIN_PORTAL_BODY_BYTES = 128 * 1024; // 128 KB strict cap for Zero-Trust Admin Control Plane API

const ALLOWED_METHODS = new Set(['GET', 'HEAD', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS']);
const ADMIN_PORTAL_ALLOWED_HOSTS = new Set(['admin.dunukha.store']);
const EDGE_SCANNER_UA_RE =
  /\b(sqlmap|nikto|nmap|masscan|nuclei|wpscan|dirbuster|gobuster|ffuf|acunetix|netsparker|zgrab|nessus|openvas|havij|hydra)\b/i;

export const TRUSTED_DNK_HOSTS = new Set([
  'app.dunukha.store',
  'api.dunukha.store',
  'dunukha.store',
  'www.dunukha.store',
  'admin.dunukha.store',
]);

const LOCAL_HOSTS = new Set(['localhost', '127.0.0.1', '[::1]']);

/**
 * Multi-pass URI decode (max 3 passes) + repeated-slash collapse.
 * Returns null if the pathname contains malformed percent-encoding.
 */
export function canonicalizePathname(rawPathname: string): string | null {
  let decoded = rawPathname;
  for (let pass = 0; pass < 3; pass += 1) {
    let next: string;
    try {
      next = decodeURIComponent(decoded);
    } catch {
      return null;
    }
    if (next === decoded) break;
    decoded = next;
  }
  return decoded.replace(/\/{2,}/g, '/');
}

/**
 * Scanner, webshell, backup, dotfile, source-map, and path-traversal sinkhole.
 * Returns null if clean, or `{ status, code }` to drop at Cloudflare Edge with ZERO origin egress.
 */
export function inspectSinkholeProbe(rawPathname: string): { status: 403 | 404; code: string } | null {
  const lowerRaw = rawPathname.toLowerCase();

  // Path traversal, null byte, backslash, or single/double encoded traversal probes
  if (
    lowerRaw.includes('..') ||
    lowerRaw.includes('\\') ||
    lowerRaw.includes('\0') ||
    /%(?:2e|5c|00|252e|255c|2500)/i.test(rawPathname) ||
    /%2f.*%2e/i.test(rawPathname)
  ) {
    return { status: 403, code: 'EDGE_TRAVERSAL_BLOCKED' };
  }

  let decoded = rawPathname;
  for (let pass = 0; pass < 3; pass += 1) {
    let next: string;
    try {
      next = decodeURIComponent(decoded);
    } catch {
      return { status: 403, code: 'EDGE_MALFORMED_PATH' };
    }
    if (next === decoded) break;
    decoded = next;
    if (decoded.includes('..') || decoded.includes('\\') || decoded.includes('\0')) {
      return { status: 403, code: 'EDGE_TRAVERSAL_BLOCKED' };
    }
  }
  const collapsed = decoded.replace(/\/{2,}/g, '/');
  const lower = collapsed.toLowerCase();
  const trimmedTrailing = lower.length > 1 ? lower.replace(/\/+$/, '') : lower;

  if (decoded.includes('..') || decoded.includes('\\') || decoded.includes('\0')) {
    return { status: 403, code: 'EDGE_TRAVERSAL_BLOCKED' };
  }

  // Source maps & hidden admin/config/build artifacts -> 404
  if (
    trimmedTrailing.endsWith('.map') ||
    lower.startsWith('/admin-portal/') ||
    trimmedTrailing === '/admin-portal' ||
    /^\/(?:\.git|\.env|\.svn|\.hg|\.aws|\.docker|\.npmrc|\.htaccess|\.htpasswd|\.ds_store)(?:\/|$|\.)/i.test(lower) ||
    /(?:^|\/)(?:package(?:-lock)?\.json|tsconfig\.json|composer\.json|dockerfile|makefile|_headers|_redirects|wrangler\.(?:toml|jsonc?)|cloudflare\.config\.[a-z]+)$/i.test(
      trimmedTrailing,
    )
  ) {
    return { status: 404, code: 'NOT_FOUND' };
  }

  // Allow strictly safe well-known verification files, block all other hidden dotfiles
  if (/\/\.(?!well-known\/(?:assetlinks\.json|apple-app-site-association)$)/i.test(lower)) {
    return { status: 404, code: 'NOT_FOUND' };
  }

  // Common CMS / webshell / scanner / OS sensitive files / database-dump / actuator probes -> 403
  if (
    /^\/(?:etc\/(?:passwd|shadow|hosts)|proc\/|sys\/|var\/log\/|windows\/|win\.ini|boot\.ini|wp-login|wp-admin|wp-content|wp-includes|xmlrpc\.php|phpmyadmin|pma|cgi-bin|actuator|server-status|vendor\/phpunit|boaform|hnap1)(?:\/|$|\.)/i.test(
      lower,
    ) ||
    /\.(?:php|phtml|phar|jsp|jspx|asp|aspx|ashx|cgi|pl|py|rb|sh|bash|sql|sqlite|db|bak|orig|old|swp|swo|log|ini|yml|yaml|toml|pem|key|crt|jks|keystore)$/i.test(
      trimmedTrailing,
    )
  ) {
    return { status: 403, code: 'EDGE_SINKHOLE_BLOCKED' };
  }

  return null;
}

/**
 * Paths protected against cross-site hotlinking and bandwidth leeching.
 */
export function isHotlinkProtectedPath(pathname: string): boolean {
  const canonical = canonicalizePathname(pathname) ?? pathname;
  const lower = canonical.toLowerCase();
  if (
    lower.startsWith('/uploads/') ||
    lower.startsWith('/assets/') ||
    lower.startsWith('/gift-assets/') ||
    lower.startsWith('/canvaskit/') ||
    lower.startsWith('/icons/') ||
    lower === '/main.dart.js' ||
    lower === '/flutter.js' ||
    lower === '/flutter_bootstrap.js'
  ) {
    return true;
  }
  return /^\/main\.dart\.js_\d+\.part\.js$/i.test(lower) || /\.part\.js$/i.test(lower);
}

export function isTrustedHost(hostname: string, requestHost: string): boolean {
  const host = hostname.toLowerCase();
  if (TRUSTED_DNK_HOSTS.has(host)) return true;
  if (host === requestHost.toLowerCase()) return true;
  if (LOCAL_HOSTS.has(requestHost.toLowerCase()) && LOCAL_HOSTS.has(host)) return true;
  return false;
}

/**
 * Strictly parses an `Origin` or `Referer` header and verifies scheme (`https:`),
 * absence of userinfo/unexpected ports, and trusted DNK hostname.
 * Permits `http:` ONLY on loopback localhost when `requestHost` is also loopback.
 */
export function evaluateTrustedOriginHeader(
  rawHeader: string | null,
  requestHost: string,
): { state: 'absent' } | { state: 'untrusted' } | { state: 'trusted'; origin: string } {
  if (!rawHeader) return { state: 'absent' };
  const trimmed = rawHeader.trim();
  if (!trimmed) return { state: 'absent' };
  if (trimmed.toLowerCase() === 'null') return { state: 'untrusted' };
  let parsed: URL;
  try {
    parsed = new URL(trimmed);
  } catch {
    return { state: 'untrusted' };
  }
  if (parsed.username !== '' || parsed.password !== '') {
    return { state: 'untrusted' };
  }
  const host = parsed.hostname.toLowerCase();
  const reqHostLower = requestHost.toLowerCase();
  const isLocalDev = LOCAL_HOSTS.has(reqHostLower) && LOCAL_HOSTS.has(host);

  if (parsed.protocol === 'https:') {
    if (!isLocalDev && parsed.port !== '') return { state: 'untrusted' };
    if (isTrustedHost(host, reqHostLower)) {
      return { state: 'trusted', origin: parsed.origin };
    }
    return { state: 'untrusted' };
  }

  if (parsed.protocol === 'http:' && isLocalDev) {
    return { state: 'trusted', origin: parsed.origin };
  }

  return { state: 'untrusted' };
}

/**
 * Edge Anti-Hotlink firewall.
 * - Blocks cross-site embeds (`Referer`, `Origin`, or `Sec-Fetch-Site: cross-site`) on protected static/media paths.
 * - Rejects insecure cleartext `http://` or non-standard-port Referer/Origin on production hosts.
 * - Cleanly allows same-origin HTTPS, trusted DNK HTTPS domains, and native mobile clients (no browser Referer/Sec-Fetch-Site).
 */
export function isHotlinkBlocked(request: Request, pathname: string, requestHost: string): boolean {
  const canonicalPath = canonicalizePathname(pathname);
  if (canonicalPath === null) return true;
  if (!isHotlinkProtectedPath(canonicalPath)) return false;

  const refererEval = evaluateTrustedOriginHeader(request.headers.get('referer'), requestHost);
  if (refererEval.state === 'untrusted') {
    return true;
  }

  const originEval = evaluateTrustedOriginHeader(request.headers.get('origin'), requestHost);
  if (originEval.state === 'untrusted') {
    return true;
  }

  const secFetchSite = (request.headers.get('sec-fetch-site') ?? '').trim().toLowerCase();
  const secFetchMode = (request.headers.get('sec-fetch-mode') ?? '').trim().toLowerCase();
  if (secFetchSite === 'cross-site' && secFetchMode !== 'navigate') {
    return true;
  }
  if (secFetchSite === 'cross-site' && refererEval.state === 'absent' && originEval.state === 'absent') {
    // Browser explicitly declared cross-site fetch with stripped referrer -> block raw static/media leech
    return true;
  }

  return false;
}

const UNHASHED_WEB_NO_CACHE_PATHS = new Set([
  '/',
  '/index.html',
  '/download.html',
  '/version.json',
  '/manifest.json',
  '/boot-config.js',
  '/splash-hide.js',
  '/web-platform.js',
  '/flutter.js',
  '/flutter_bootstrap.js',
  '/flutter_service_worker.js',
  '/main.dart.js',
]);

function isUnhashedWebNoCachePath(canonicalLower: string): boolean {
  return (
    UNHASHED_WEB_NO_CACHE_PATHS.has(canonicalLower) ||
    /^\/main\.dart\.js_\d+\.part\.js$/i.test(canonicalLower) ||
    /\.part\.js$/i.test(canonicalLower)
  );
}

/**
 * Determines whether a GET/HEAD request is eligible for Cloudflare Edge `caches.default` storage
 * and what Cache-Control TTL policy applies.
 */
export function classifyEdgeCachePolicy(
  request: Request,
  pathname: string,
):
  | { cacheable: false; overrideCacheControl?: string }
  | { cacheable: true; cacheControl: string; edgeCacheControl: string; versionedKey: boolean } {
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    return { cacheable: false };
  }

  const canonical = canonicalizePathname(pathname);
  if (canonical === null) return { cacheable: false };
  const lower = canonical.toLowerCase();

  // Never edge-cache unhashed Flutter Web JS bundles, deferred `.part.js` chunks, HTML shells,
  // or manifests: a 24h edge HIT on `/main.dart.js` or `*.part.js` after a deploy causes chunk
  // hash mismatches (`DeferredLoadException`) and traps browsers on stale builds.
  if (isUnhashedWebNoCachePath(lower)) {
    return { cacheable: false, overrideCacheControl: 'no-cache' };
  }

  if (request.headers.has('authorization') || request.headers.has('cookie') || request.headers.has('range')) {
    return { cacheable: false };
  }
  if ((request.headers.get('upgrade') ?? '').toLowerCase() === 'websocket') {
    return { cacheable: false };
  }
  try {
    const parsed = new URL(request.url);
    if (
      parsed.searchParams.has('sig') ||
      parsed.searchParams.has('exp') ||
      parsed.searchParams.has('uid')
    ) {
      // Signed media URLs MUST always reach origin for constant-time HMAC & expiry verification.
      return { cacheable: false };
    }
  } catch {
    return { cacheable: false };
  }

  // Never cache API, Socket.IO, health, or metrics endpoints
  if (
    lower.startsWith('/api/') ||
    lower === '/api' ||
    lower.startsWith('/rt') ||
    lower.startsWith('/health') ||
    lower.startsWith('/metrics')
  ) {
    return { cacheable: false };
  }

  // Immutable uploaded UUID media -> long-lived edge + browser cache (no epoch bust needed)
  if (lower.startsWith('/uploads/')) {
    return {
      cacheable: true,
      cacheControl: 'public, max-age=31536000, s-maxage=31536000, immutable',
      edgeCacheControl: 'public, max-age=31536000, s-maxage=31536000, immutable',
      versionedKey: false,
    };
  }

  // CanvasKit, app assets, icons & gift media -> 1h browser cache + 24h epoch-versioned Edge cache
  if (
    lower.startsWith('/canvaskit/') ||
    lower.startsWith('/assets/') ||
    lower.startsWith('/icons/') ||
    lower.startsWith('/gift-assets/') ||
    lower === '/favicon.png' ||
    lower === '/favicon.ico'
  ) {
    return {
      cacheable: true,
      cacheControl: 'public, max-age=3600, s-maxage=86400, stale-while-revalidate=300',
      edgeCacheControl: 'public, max-age=86400, s-maxage=86400',
      versionedKey: true,
    };
  }

  return { cacheable: false };
}

function buildCanonicalCacheKey(
  url: URL,
  canonicalPathname: string,
  epoch: string,
  versionedKey: boolean,
): Request {
  const keyUrl = new URL(url.origin);
  keyUrl.pathname = canonicalPathname;
  const v = url.searchParams.get('v');
  if (v && /^[a-zA-Z0-9._-]{1,40}$/.test(v)) {
    keyUrl.searchParams.set('v', v);
  }
  if (versionedKey) {
    keyUrl.searchParams.set('__dnk_epoch', epoch);
  }
  return new Request(keyUrl.toString(), { method: 'GET' });
}

function augmentCloudflareInsightsCsp(csp: string): string {
  return csp
    .split(';')
    .map((part) => {
      const trimmed = part.trim();
      if (!trimmed) return '';
      if (/^script-src\s+/i.test(trimmed) && !trimmed.includes("'none'")) {
        return trimmed.includes('https://static.cloudflareinsights.com')
          ? trimmed
          : `${trimmed} https://static.cloudflareinsights.com`;
      }
      if (/^connect-src\s+/i.test(trimmed) && !trimmed.includes("'none'")) {
        return trimmed.includes('https://cloudflareinsights.com')
          ? trimmed
          : `${trimmed} https://cloudflareinsights.com`;
      }
      return trimmed;
    })
    .filter(Boolean)
    .join('; ');
}

export function applyFortressHeaders(
  sourceHeaders: Headers,
  opts: {
    clientOrigin: string | null;
    requestHost: string;
    cacheStatus?: 'HIT' | 'MISS' | 'BYPASS';
    overrideCacheControl?: string;
  },
): Headers {
  const headers = new Headers(sourceHeaders);

  // Strip origin fingerprinting headers (including Railway Hikari edge headers)
  headers.delete('server');
  headers.delete('x-powered-by');
  headers.delete('x-railway-edge');
  headers.delete('x-railway-request-id');
  headers.delete('x-hikari-trace');
  const stripKeys: string[] = [];
  headers.forEach((_value, key) => {
    const lowerKey = key.toLowerCase();
    if (lowerKey.startsWith('x-railway-') || lowerKey.startsWith('x-hikari-')) {
      stripKeys.push(key);
    }
  });
  for (const key of stripKeys) {
    headers.delete(key);
  }

  // Never allow wildcard, insecure http://, or untrusted CORS through the Fortress Edge.
  // Never invent Access-Control-Allow-Origin on upstream MISS/BYPASS responses (origin CORS
  // is authoritative, especially for strict `/api/v1/admin-portal/*` isolation).
  const upstreamAcao = headers.get('access-control-allow-origin')?.trim() ?? '';
  const clientOriginEval = evaluateTrustedOriginHeader(opts.clientOrigin, opts.requestHost);

  if (upstreamAcao === '*') {
    headers.delete('access-control-allow-origin');
  } else if (opts.cacheStatus === 'HIT') {
    if (clientOriginEval.state === 'trusted') {
      headers.set('Access-Control-Allow-Origin', clientOriginEval.origin);
      const existingVary = headers.get('vary');
      if (!existingVary) {
        headers.set('Vary', 'Origin');
      } else if (!existingVary.toLowerCase().includes('origin')) {
        headers.set('Vary', `${existingVary}, Origin`);
      }
    } else {
      headers.delete('access-control-allow-origin');
    }
  } else if (upstreamAcao) {
    const upstreamAcaoEval = evaluateTrustedOriginHeader(upstreamAcao, opts.requestHost);
    if (
      upstreamAcaoEval.state !== 'trusted' ||
      clientOriginEval.state !== 'trusted' ||
      upstreamAcaoEval.origin !== clientOriginEval.origin
    ) {
      headers.delete('access-control-allow-origin');
    }
  } else {
    headers.delete('access-control-allow-origin');
  }

  // APT-grade response hardening headers
  headers.set('Strict-Transport-Security', 'max-age=63072000; includeSubDomains; preload');
  headers.set('Cross-Origin-Resource-Policy', 'same-site');
  headers.set('Cross-Origin-Opener-Policy', 'same-origin-allow-popups');
  headers.set('X-Content-Type-Options', 'nosniff');
  headers.set('X-Frame-Options', 'DENY');
  headers.set('Referrer-Policy', 'strict-origin-when-cross-origin');
  headers.set(
    'Permissions-Policy',
    'camera=(), microphone=(self), geolocation=(), payment=(), usb=(), interest-cohort=()',
  );
  headers.set('X-Permitted-Cross-Domain-Policies', 'none');
  headers.set('X-DNK-Shield', SHIELD_HEADER_VALUE);

  const existingCsp = headers.get('content-security-policy');
  if (existingCsp) {
    headers.set('Content-Security-Policy', augmentCloudflareInsightsCsp(existingCsp));
  }

  if (opts.overrideCacheControl) {
    headers.set('Cache-Control', opts.overrideCacheControl);
  }
  if (opts.cacheStatus) {
    headers.set('X-DNK-Edge-Cache', opts.cacheStatus);
    if (opts.cacheStatus === 'HIT' && !headers.has('cf-cache-status')) {
      headers.set('CF-Cache-Status', 'HIT');
    }
  }

  return headers;
}

function jsonErrorResponse(
  status: number,
  code: string,
  message: string,
  extraHeaders?: Record<string, string>,
): Response {
  const baseHeaders = new Headers({
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'Content-Security-Policy': "default-src 'none'; frame-ancestors 'none'",
    ...(extraHeaders ?? {}),
  });
  const headers = applyFortressHeaders(baseHeaders, {
    clientOrigin: null,
    requestHost: 'app.dunukha.store',
    cacheStatus: 'BYPASS',
  });
  return new Response(JSON.stringify({ error: { code, message } }), { status, headers });
}

function buildOriginHeaders(
  request: Request,
  url: URL,
  env: EdgeShieldEnv,
): Headers {
  const headers = new Headers(request.headers);

  // Strip spoofable internal & forwarding headers before setting trusted edge values
  headers.delete('x-dnk-edge-origin-proof');
  headers.delete('x-dnk-edge-forwarded');
  headers.delete('x-dnk-client-ip');
  headers.delete('x-dnk-client-country');
  headers.delete('x-dnk-cf-ray');
  headers.delete('x-forwarded-for');
  headers.delete('x-real-ip');
  headers.delete('host');

  const cfIp =
    request.headers.get('cf-connecting-ip')?.trim() ||
    request.headers.get('true-client-ip')?.trim();
  if (cfIp) {
    // Custom `X-DNK-Client-IP` survives Cloudflare Workers -> Railway outbound fetch
    // untouched (unlike reserved `CF-*` headers or Railway-appended `X-Forwarded-For`),
    // and is cryptographically authenticated on origin via `X-DNK-Edge-Origin-Proof`.
    headers.set('X-DNK-Client-IP', cfIp);
    headers.set('CF-Connecting-IP', cfIp);
    headers.set('X-Forwarded-For', cfIp);
  }
  const cfCountry = request.headers.get('cf-ipcountry')?.trim();
  if (cfCountry && /^[A-Za-z]{2}$/.test(cfCountry)) {
    headers.set('X-DNK-Client-Country', cfCountry.toUpperCase());
  }
  const cfRay = request.headers.get('cf-ray')?.trim();
  if (cfRay && /^[a-zA-Z0-9-]{4,48}$/.test(cfRay)) {
    headers.set('X-DNK-CF-Ray', cfRay);
  }
  headers.set('X-Forwarded-Host', url.host);
  headers.set('X-Forwarded-Proto', 'https');
  headers.set('X-DNK-Edge-Forwarded', '1');

  if (env.EDGE_ORIGIN_SECRET && env.EDGE_ORIGIN_SECRET.trim().length > 0) {
    headers.set('X-DNK-Edge-Origin-Proof', env.EDGE_ORIGIN_SECRET.trim());
  }

  return headers;
}

function getDefaultCache(): EdgeCache | null {
  const storage = (globalThis as { caches?: { default?: EdgeCache } }).caches;
  return storage?.default ?? null;
}

async function readBoundedBodyBytes(
  body: ReadableStream<Uint8Array> | null,
  maxBytes: number,
): Promise<{ exceeded: true } | { exceeded: false; buffer: Uint8Array<ArrayBuffer> }> {
  if (!body) {
    return { exceeded: false, buffer: new Uint8Array(new ArrayBuffer(0)) };
  }
  const reader = body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (!value || value.byteLength === 0) continue;
      total += value.byteLength;
      if (total > maxBytes) {
        await reader.cancel().catch(() => undefined);
        return { exceeded: true };
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  const merged = new Uint8Array(new ArrayBuffer(total));
  let offset = 0;
  for (const c of chunks) {
    merged.set(c, offset);
    offset += c.byteLength;
  }
  return { exceeded: false, buffer: merged };
}

export async function handleEdgeShieldRequest(
  request: Request,
  env: EdgeShieldEnv,
  ctx?: EdgeExecutionContext,
  deps?: {
    fetchImpl?: typeof fetch;
    cache?: EdgeCache | null;
  },
): Promise<Response> {
  const fetchImpl = deps?.fetchImpl ?? fetch;
  const cache = deps && 'cache' in deps ? deps.cache ?? null : getDefaultCache();

  try {
    if (!ALLOWED_METHODS.has(request.method)) {
      return jsonErrorResponse(405, 'METHOD_NOT_ALLOWED', 'Method not allowed', {
        Allow: 'GET, HEAD, POST, PUT, PATCH, DELETE, OPTIONS',
      });
    }

    // Layer 0A: Block HTTP method/path override header smuggling at Edge (0 origin hits)
    if (
      request.headers.has('x-http-method-override') ||
      request.headers.has('x-method-override') ||
      request.headers.has('x-original-url') ||
      request.headers.has('x-rewrite-url')
    ) {
      return jsonErrorResponse(400, 'HEADER_SMUGGLING_BLOCKED', 'Method or URL override headers are forbidden');
    }

    // Layer 0B: Block automated vulnerability scanner User-Agents at Edge (0 origin hits)
    const ua = request.headers.get('user-agent') ?? '';
    if (EDGE_SCANNER_UA_RE.test(ua)) {
      return jsonErrorResponse(403, 'EDGE_SCANNER_BLOCKED', 'Request blocked by DNK Edge Shield');
    }

    const contentLengthRaw = request.headers.get('content-length');
    const hasTransferEncoding = request.headers.has('transfer-encoding');
    if (contentLengthRaw !== null) {
      const trimmedCl = contentLengthRaw.trim();
      if (!/^\d+$/.test(trimmedCl)) {
        return jsonErrorResponse(400, 'INVALID_CONTENT_LENGTH', 'Invalid Content-Length header');
      }
      const contentLength = Number(trimmedCl);
      if (!Number.isSafeInteger(contentLength) || contentLength > MAX_UPLOAD_BODY_BYTES) {
        return jsonErrorResponse(413, 'PAYLOAD_TOO_LARGE', 'Request payload exceeds Edge Shield limit');
      }
    }

    const url = new URL(request.url);
    const requestHost = url.hostname.toLowerCase();

    // Layer 1: Scanner / exploit / traversal / source-map sinkhole (0 origin hits)
    const rawPathPart = request.url.replace(/^[a-z]+:\/\/[^/?#]+/i, '').split(/[?#]/)[0] ?? url.pathname;
    const sinkhole = inspectSinkholeProbe(rawPathPart) ?? inspectSinkholeProbe(url.pathname);
    if (sinkhole !== null) {
      return jsonErrorResponse(
        sinkhole.status,
        sinkhole.code,
        sinkhole.status === 404 ? 'Not Found' : 'Request blocked by DNK Edge Shield',
      );
    }

    // Hard SSRF & secret-exfiltration guard: reject protocol-relative `//host/...` paths
    // before URL construction so `X-DNK-Edge-Origin-Proof` can NEVER be sent to a third-party host.
    if (rawPathPart.startsWith('//') || url.pathname.startsWith('//')) {
      return jsonErrorResponse(400, 'INVALID_PATH', 'Invalid request path');
    }

    const canonicalPath = canonicalizePathname(url.pathname);
    if (canonicalPath === null) {
      return jsonErrorResponse(403, 'EDGE_MALFORMED_PATH', 'Request blocked by DNK Edge Shield');
    }

    // Layer 1B: Dedicated Zero-Trust Admin Control Plane Edge Gate (`/api/v1/admin-portal/*`)
    // Blocks untrusted browser Origins/Referers, cross-site CSRF probes, and oversized admin JSON bodies
    // (including chunked bodies without Content-Length) at Edge with ZERO origin hits.
    const canonicalLower = canonicalPath.toLowerCase();
    const isAdminControlPlanePath =
      canonicalLower === '/api/v1/admin-portal' || canonicalLower.startsWith('/api/v1/admin-portal/');

    // RFC 9112 §6.3 HTTP Request Smuggling guard: NEVER allow both Content-Length and Transfer-Encoding
    if (contentLengthRaw !== null && hasTransferEncoding) {
      return jsonErrorResponse(
        400,
        'HEADER_SMUGGLING_BLOCKED',
        'Simultaneous Content-Length and Transfer-Encoding headers are forbidden',
        isAdminControlPlanePath
          ? {
              'X-Robots-Tag': 'noindex, nofollow, noarchive',
              'X-DNK-Admin-Gate': 'blocked',
            }
          : undefined,
      );
    }

    let bufferedAdminBody: Uint8Array<ArrayBuffer> | undefined;
    if (isAdminControlPlanePath) {
      if (contentLengthRaw !== null) {
        const adminLen = Number(contentLengthRaw.trim());
        if (Number.isSafeInteger(adminLen) && adminLen > MAX_ADMIN_PORTAL_BODY_BYTES) {
          return jsonErrorResponse(413, 'PAYLOAD_TOO_LARGE', 'Admin Control Plane payload exceeds 128 KB ceiling', {
            'X-Robots-Tag': 'noindex, nofollow, noarchive',
            'X-DNK-Admin-Gate': 'blocked',
          });
        }
      }
      const rawOrigin = request.headers.get('origin')?.trim() ?? '';
      const rawReferer = request.headers.get('referer')?.trim() ?? '';
      const secFetchSite = (request.headers.get('sec-fetch-site') ?? '').trim().toLowerCase();
      const isAllowedAdminOrigin = (originVal: string): boolean => {
        if (!originVal || originVal.toLowerCase() === 'null') return false;
        let parsedOrigin: URL;
        try {
          parsedOrigin = new URL(originVal);
        } catch {
          return false;
        }
        if (parsedOrigin.username !== '' || parsedOrigin.password !== '') return false;
        const h = parsedOrigin.hostname.toLowerCase();
        if (parsedOrigin.protocol === 'https:' && parsedOrigin.port === '' && ADMIN_PORTAL_ALLOWED_HOSTS.has(h)) {
          return true;
        }
        if (LOCAL_HOSTS.has(requestHost) && LOCAL_HOSTS.has(h) && (parsedOrigin.protocol === 'http:' || parsedOrigin.protocol === 'https:')) {
          return true;
        }
        return false;
      };
      if (rawOrigin && !isAllowedAdminOrigin(rawOrigin)) {
        return jsonErrorResponse(403, 'FORBIDDEN_ORIGIN', 'Untrusted Admin Control Plane Origin blocked at Edge', {
          'X-Robots-Tag': 'noindex, nofollow, noarchive',
          'X-DNK-Admin-Gate': 'blocked',
        });
      }
      if (rawReferer && !isAllowedAdminOrigin(rawReferer)) {
        return jsonErrorResponse(403, 'FORBIDDEN_ORIGIN', 'Untrusted Admin Control Plane Referer blocked at Edge', {
          'X-Robots-Tag': 'noindex, nofollow, noarchive',
          'X-DNK-Admin-Gate': 'blocked',
        });
      }
      // admin.dunukha.store -> app.dunukha.store is ALWAYS same-site; cross-site is never valid
      if (secFetchSite === 'cross-site') {
        return jsonErrorResponse(403, 'FORBIDDEN_ORIGIN', 'Cross-site Admin Control Plane request blocked at Edge', {
          'X-Robots-Tag': 'noindex, nofollow, noarchive',
          'X-DNK-Admin-Gate': 'blocked',
        });
      }
      if (request.method === 'GET' || request.method === 'HEAD' || request.method === 'OPTIONS') {
        const nonZeroCl = contentLengthRaw !== null && Number(contentLengthRaw.trim()) > 0;
        if (hasTransferEncoding || nonZeroCl || request.body !== null) {
          return jsonErrorResponse(
            400,
            'HEADER_SMUGGLING_BLOCKED',
            'Request body or Transfer-Encoding is forbidden on GET/HEAD/OPTIONS Admin Control Plane requests',
            {
              'X-Robots-Tag': 'noindex, nofollow, noarchive',
              'X-DNK-Admin-Gate': 'blocked',
            },
          );
        }
      } else {
        const readRes = await readBoundedBodyBytes(request.body, MAX_ADMIN_PORTAL_BODY_BYTES);
        if (readRes.exceeded) {
          return jsonErrorResponse(413, 'PAYLOAD_TOO_LARGE', 'Admin Control Plane payload exceeds 128 KB ceiling', {
            'X-Robots-Tag': 'noindex, nofollow, noarchive',
            'X-DNK-Admin-Gate': 'blocked',
          });
        }
        if (contentLengthRaw !== null) {
          const declaredLen = Number(contentLengthRaw.trim());
          if (declaredLen !== readRes.buffer.byteLength) {
            return jsonErrorResponse(
              400,
              'CONTENT_LENGTH_MISMATCH',
              'Content-Length does not match actual Admin Control Plane payload size',
              {
                'X-Robots-Tag': 'noindex, nofollow, noarchive',
                'X-DNK-Admin-Gate': 'blocked',
              },
            );
          }
        }
        bufferedAdminBody = readRes.buffer;
      }
    }

    // Layer 2: Edge Anti-Hotlink & Bandwidth-Leech Firewall (0 origin hits, evaluated on canonical decoded path)
    if (isHotlinkBlocked(request, canonicalPath, requestHost)) {
      return jsonErrorResponse(403, 'HOTLINK_BLOCKED', 'Cross-site hotlinking is forbidden', {
        'X-DNK-Hotlink': 'blocked',
      });
    }

    const originBaseUrl = new URL((env.ORIGIN_BASE_URL || DEFAULT_ORIGIN_BASE_URL).replace(/\/+$/, ''));
    // Normalize static/hotlink-protected paths so percent-encoded variants (e.g. `/%6dain.dart.js`)
    // share the exact canonical path & cache key while preserving encoded API route params.
    const forwardPathname = isHotlinkProtectedPath(canonicalPath)
      ? canonicalPath
      : url.pathname.replace(/^\/+/, '/');
    const upstreamUrl = new URL(originBaseUrl.origin);
    upstreamUrl.pathname = forwardPathname;
    upstreamUrl.search = url.search;
    if (upstreamUrl.origin !== originBaseUrl.origin) {
      return jsonErrorResponse(400, 'INVALID_PATH', 'Invalid request path');
    }

    const originHeaders = buildOriginHeaders(request, url, env);
    const hasBody = request.method !== 'GET' && request.method !== 'HEAD' && request.method !== 'OPTIONS';
    if (!hasBody) {
      originHeaders.delete('transfer-encoding');
      originHeaders.delete('content-length');
    } else if (bufferedAdminBody !== undefined) {
      originHeaders.delete('transfer-encoding');
      originHeaders.set('Content-Length', String(bufferedAdminBody.byteLength));
    }

    // Layer 3: WebSocket (`/rt`) transparent pass-through (never touch caches.default or wrap 101!)
    if ((request.headers.get('upgrade') ?? '').toLowerCase() === 'websocket') {
      if (canonicalPath !== '/rt' && !canonicalPath.startsWith('/rt/')) {
        return jsonErrorResponse(400, 'INVALID_WEBSOCKET_PATH', 'WebSocket upgrades are only permitted on /rt');
      }
      const wsOriginEval = evaluateTrustedOriginHeader(request.headers.get('origin'), requestHost);
      if (wsOriginEval.state === 'untrusted') {
        return jsonErrorResponse(403, 'FORBIDDEN_ORIGIN', 'Untrusted WebSocket origin');
      }
      const wsRes = await fetchImpl(
        new Request(upstreamUrl.toString(), {
          method: request.method,
          headers: originHeaders,
          redirect: 'manual',
        }),
      );
      if (wsRes.status === 101) {
        return wsRes;
      }
      const wsHeaders = applyFortressHeaders(wsRes.headers, {
        clientOrigin: request.headers.get('origin'),
        requestHost,
        cacheStatus: 'BYPASS',
      });
      return new Response(wsRes.body, {
        status: wsRes.status,
        statusText: wsRes.statusText,
        headers: wsHeaders,
      });
    }

    // Layer 4: Zero-Egress Edge Cache (`caches.default`) for immutable & versioned static assets
    const cachePolicy = classifyEdgeCachePolicy(request, canonicalPath);
    const cacheEpoch = (env.ASSET_CACHE_EPOCH || DEFAULT_CACHE_EPOCH).trim() || DEFAULT_CACHE_EPOCH;
    const cacheKey = cachePolicy.cacheable
      ? buildCanonicalCacheKey(url, canonicalPath, cacheEpoch, cachePolicy.versionedKey)
      : null;

    if (cachePolicy.cacheable && cache !== null && cacheKey !== null) {
      const cached = await cache.match(cacheKey);
      if (cached) {
        const hitHeaders = applyFortressHeaders(cached.headers, {
          clientOrigin: request.headers.get('origin'),
          requestHost,
          cacheStatus: 'HIT',
          overrideCacheControl: cachePolicy.cacheControl,
        });
        const inm = request.headers.get('if-none-match');
        const cachedEtag = cached.headers.get('etag');
        if (request.method === 'GET' && inm && cachedEtag && inm.trim() === cachedEtag.trim()) {
          return new Response(null, {
            status: 304,
            headers: hitHeaders,
          });
        }
        return new Response(request.method === 'HEAD' ? null : cached.body, {
          status: cached.status,
          statusText: cached.statusText,
          headers: hitHeaders,
        });
      }
    }

    // Layer 5: Stream proxy to Railway origin (never buffer large responses into memory)
    const upstreamBody = hasBody ? (bufferedAdminBody !== undefined ? bufferedAdminBody : request.body) : undefined;
    const upstreamReq = new Request(upstreamUrl.toString(), {
      method: request.method,
      headers: originHeaders,
      body: upstreamBody,
      ...(upstreamBody != null && bufferedAdminBody === undefined ? { duplex: 'half' } : {}),
      redirect: 'manual',
    } as RequestInit);

    const upstreamRes = await fetchImpl(upstreamReq);
    const upstreamCc = (upstreamRes.headers.get('cache-control') ?? '').toLowerCase();
    const hasSetCookie = upstreamRes.headers.has('set-cookie');
    const shouldStoreInEdgeCache =
      cachePolicy.cacheable &&
      cache !== null &&
      cacheKey !== null &&
      request.method === 'GET' &&
      upstreamRes.status === 200 &&
      !hasSetCookie &&
      !upstreamCc.includes('no-store') &&
      !upstreamCc.includes('private');

    const bypassOverrideCacheControl =
      !cachePolicy.cacheable &&
      cachePolicy.overrideCacheControl &&
      (upstreamRes.status === 200 || upstreamRes.status === 304) &&
      !upstreamCc.includes('no-store') &&
      !upstreamCc.includes('private')
        ? cachePolicy.overrideCacheControl
        : undefined;

    const responseHeaders = applyFortressHeaders(upstreamRes.headers, {
      clientOrigin: request.headers.get('origin'),
      requestHost,
      cacheStatus: cachePolicy.cacheable ? 'MISS' : 'BYPASS',
      overrideCacheControl: shouldStoreInEdgeCache
        ? cachePolicy.cacheControl
        : isAdminControlPlanePath
          ? 'no-store, no-cache, must-revalidate, max-age=0'
          : bypassOverrideCacheControl,
    });
    if (isAdminControlPlanePath) {
      responseHeaders.set('X-Robots-Tag', 'noindex, nofollow, noarchive');
      responseHeaders.set('X-DNK-Admin-Gate', 'verified');
    }

    if (shouldStoreInEdgeCache && cache !== null && cacheKey !== null) {
      const [clientStream, cacheStream] = upstreamRes.body ? upstreamRes.body.tee() : [null, null];
      // Strip per-caller CORS header before storing in shared edge cache to prevent cross-origin cache poisoning,
      // and store with edgeCacheControl so Cloudflare Edge keeps full 24h HIT TTL while browsers revalidate cleanly.
      const cacheHeaders = new Headers(responseHeaders);
      cacheHeaders.delete('access-control-allow-origin');
      cacheHeaders.set('Cache-Control', cachePolicy.edgeCacheControl);
      const cacheResponse = new Response(cacheStream, {
        status: upstreamRes.status,
        statusText: upstreamRes.statusText,
        headers: cacheHeaders,
      });
      const putPromise = cache.put(cacheKey, cacheResponse);
      if (ctx) {
        ctx.waitUntil(putPromise);
      } else {
        await putPromise;
      }
      return new Response(clientStream, {
        status: upstreamRes.status,
        statusText: upstreamRes.statusText,
        headers: responseHeaders,
      });
    }

    return new Response(request.method === 'HEAD' ? null : upstreamRes.body, {
      status: upstreamRes.status,
      statusText: upstreamRes.statusText,
      headers: responseHeaders,
    });
  } catch (err) {
    const errName = err instanceof Error ? err.name : 'UnknownError';
    console.error(JSON.stringify({ level: 'error', msg: 'edge_shield_upstream_error', errName }));
    return jsonErrorResponse(502, 'BAD_GATEWAY', 'Upstream service temporarily unavailable');
  }
}

export default {
  async fetch(request: Request, env: EdgeShieldEnv, ctx: EdgeExecutionContext): Promise<Response> {
    return handleEdgeShieldRequest(request, env, ctx);
  },
};
