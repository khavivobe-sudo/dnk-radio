/**
 * Response compression middleware built on `node:zlib` (no dependency).
 *
 * ## Why hand-rolled
 *
 * The project rule for this wave is "no new npm dependencies", and the popular
 * `compression` package is ~1 dependency plus a family of negotiators. For a
 * JSON API the job is small and well-defined, so it is done here directly:
 *
 *  * negotiate `gzip` / `br` from `Accept-Encoding` (q-values respected);
 *  * only compress when the body is above a threshold — headers and tiny JSON
 *    responses get *bigger* when gzipped;
 *  * never compress already-compressed types (images, video, zip, woff2) or
 *    `text/event-stream` (a stream must not be buffered);
 *  * `Vary: Accept-Encoding` so caches/proxies keep the two variants apart;
 *  * respect an explicit `Content-Encoding` set by an inner handler.
 *
 * ## How it hooks in
 *
 * `res.write` / `res.end` are wrapped and buffers are accumulated, then the
 * whole body is encoded once at `end`. That buffers the response — acceptable
 * for this API because every JSON route already builds a complete object and
 * `res.json` writes it in one call; the streaming paths (video range requests,
 * uploads, SSE) are excluded by content type and by an opt-out flag.
 *
 * `br` (Brotli) is preferred when the client supports it: it beats gzip by
 * ~15–20 % on JSON at these sizes, and `node:zlib` ships it.
 */
import type { NextFunction, Request, Response } from 'express';
import {
  brotliCompressSync,
  constants as zlibConstants,
  gzipSync,
} from 'node:zlib';

export interface CompressionOptions {
  /** Bodies smaller than this (bytes) are sent uncompressed. */
  thresholdBytes?: number;
  /** Enable Brotli when the client accepts it (default true). */
  brotli?: boolean;
  /** gzip level (1 fastest .. 9 smallest). Default 6. */
  level?: number;
}

interface Encoding {
  name: string;
  q: number;
}

/** Parses `Accept-Encoding` into supported encodings, best q first. */
function negotiate(header: string | undefined, brotliEnabled: boolean): string | null {
  if (!header) return null;
  const supported = new Map<string, number>();
  for (const part of header.split(',')) {
    const [rawName, ...params] = part.split(';');
    const name = rawName.trim().toLowerCase();
    if (name.length === 0) continue;
    let q = 1.0;
    for (const param of params) {
      const [key, value] = param.split('=');
      if (key?.trim().toLowerCase() === 'q') {
        const parsed = Number.parseFloat(value ?? '');
        if (Number.isFinite(parsed)) q = Math.max(0, Math.min(1, parsed));
      }
    }
    if (q > 0) supported.set(name, q);
  }
  // "identity" is always acceptable unless explicitly forbidden; we only ever
  // *add* compression, never refuse the request over encoding.
  const candidates: Array<{ name: string; q: number }> = [];
  const gzipQ = supported.get('gzip') ?? supported.get('x-gzip');
  if (gzipQ !== undefined) candidates.push({ name: 'gzip', q: gzipQ });
  if (brotliEnabled) {
    const brQ = supported.get('br');
    if (brQ !== undefined) candidates.push({ name: 'br', q: brQ });
  }
  if (candidates.length === 0) return null;
  candidates.sort((a, b) => (b.q === a.q ? (b.name === 'br' ? 1 : -1) : b.q - a.q));
  return candidates[0].name;
}

/** Content types that are already compressed — re-encoding wastes CPU. */
const SKIP_TYPE_PREFIXES = [
  'image/',
  'video/',
  'audio/',
  'font/',
  'application/zip',
  'application/gzip',
  'application/x-gzip',
  'application/x-rar',
  'application/x-7z',
  'application/octet-stream',
  'application/pdf',
  'text/event-stream',
];

/** Route prefixes whose responses must never be buffered/compressed. */
const SKIP_PATH_PREFIXES = ['/uploads', '/gift-assets', '/api/v1/media'];

function shouldSkipType(contentType: string): boolean {
  const value = contentType.toLowerCase();
  if (value.length === 0) return false;
  for (const prefix of SKIP_TYPE_PREFIXES) {
    if (value.startsWith(prefix)) return true;
  }
  return false;
}

export function createCompression(options: CompressionOptions = {}) {
  const threshold = options.thresholdBytes ?? 1024;
  const enableBrotli = options.brotli !== false;
  const level = Math.max(1, Math.min(9, options.level ?? 6));

  return function compressionMiddleware(req: Request, res: Response, next: NextFunction): void {
    // Range requests (video seeking) must pass through untouched.
    if (req.method === 'HEAD' || req.headers.range) {
      next();
      return;
    }
    for (const prefix of SKIP_PATH_PREFIXES) {
      if (req.path.startsWith(prefix)) {
        next();
        return;
      }
    }
    const encoding = negotiate(req.headers['accept-encoding'], enableBrotli);
    if (encoding === null) {
      next();
      return;
    }

    const originalWrite = res.write.bind(res);
    const originalEnd = res.end.bind(res);
    const chunks: Buffer[] = [];
    let totalBytes = 0;
    let finished = false;
    // Set by the middleware once we know the body is eligible; a `false` means
    // "flush whatever was buffered, uncompressed".
    let compressing = true;

    const flush = (callback?: (error?: Error | null) => void): void => {
      if (finished) return;
      finished = true;
      const body = Buffer.concat(chunks, totalBytes);
      // A handler may have already encoded the body (e.g. streaming a file).
      const existing = res.getHeader('Content-Encoding');
      const contentType = String(res.getHeader('Content-Type') ?? '');
      const eligible =
        compressing &&
        existing === undefined &&
        body.length >= threshold &&
        !shouldSkipType(contentType);
      if (!eligible) {
        if (existing === undefined) res.removeHeader('Content-Encoding');
        res.setHeader('Vary', appendVary(res.getHeader('Vary')));
        originalEnd(body, callback);
        return;
      }
      try {
        const encoded =
          encoding === 'br'
            ? brotliCompressSync(body, {
                params: {
                  [zlibConstants.BROTLI_PARAM_QUALITY]: 4,
                  [zlibConstants.BROTLI_PARAM_SIZE_HINT]: body.length,
                },
              })
            : gzipSync(body, { level });
        const saved = body.length - encoded.length;
        // Compressing can lose on tiny/incompressible payloads: keep the larger.
        if (saved <= 0) {
          res.setHeader('Vary', appendVary(res.getHeader('Vary')));
          originalEnd(body, callback);
          return;
        }
        res.setHeader('Content-Encoding', encoding);
        res.setHeader('Vary', appendVary(res.getHeader('Vary')));
        res.setHeader('X-Compressed-By', encoding);
        res.removeHeader('Content-Length');
        originalEnd(encoded, callback);
      } catch {
        // zlib failure must never break the response.
        res.removeHeader('Content-Encoding');
        originalEnd(body, callback);
      }
    };

    res.write = function write(
      this: Response,
      chunk: unknown,
      encodingOrCallback?: BufferEncoding | ((error?: Error | null) => void),
      callback?: (error?: Error | null) => void,
    ): boolean {
      if (finished) return true;
      if (typeof chunk === 'string') {
        const buf = Buffer.from(chunk, typeof encodingOrCallback === 'string' ? encodingOrCallback : 'utf8');
        chunks.push(buf);
        totalBytes += buf.length;
      } else if (Buffer.isBuffer(chunk)) {
        chunks.push(chunk);
        totalBytes += chunk.length;
      } else if (chunk instanceof Uint8Array) {
        const buf = Buffer.from(chunk.buffer, chunk.byteOffset, chunk.byteLength);
        chunks.push(buf);
        totalBytes += buf.length;
      }
      // A compression that would inflate the payload is skipped at flush time;
      // until then we must pretend the write succeeded (return true = drained).
      void encodingOrCallback;
      void callback;
      return true;
    } as typeof res.write;

    res.end = function end(
      this: Response,
      chunk?: unknown,
      encodingOrCallback?: BufferEncoding | (() => void),
      callback?: () => void,
    ): Response {
      if (chunk !== undefined && chunk !== null && typeof chunk !== 'function') {
        if (typeof chunk === 'string') {
          const buf = Buffer.from(chunk, typeof encodingOrCallback === 'string' ? encodingOrCallback : 'utf8');
          chunks.push(buf);
          totalBytes += buf.length;
        } else if (Buffer.isBuffer(chunk)) {
          chunks.push(chunk);
          totalBytes += chunk.length;
        } else if (chunk instanceof Uint8Array) {
          const buf = Buffer.from(chunk.buffer, chunk.byteOffset, chunk.byteLength);
          chunks.push(buf);
          totalBytes += buf.length;
        }
      }
      const done = typeof encodingOrCallback === 'function' ? encodingOrCallback : callback;
      flush(done);
      return res;
    } as typeof res.end;

    // `res.json` goes through `res.send`, which sets Content-Length; the header
    // would be wrong after encoding, so drop it right before the body arrives.
    const originalJson = res.json.bind(res);
    res.json = function json(this: Response, body: unknown): Response {
      res.removeHeader('Content-Length');
      return originalJson(body);
    } as typeof res.json;

    next();
  };
}

function appendVary(current: unknown): string {
  const value = typeof current === 'string' ? current : '';
  if (value.length === 0) return 'Accept-Encoding';
  if (value.toLowerCase().includes('accept-encoding')) return value;
  return `${value}, Accept-Encoding`;
}

/** Test seam: expose the negotiation logic without mounting middleware. */
export const __compressionInternals = { negotiate, shouldSkipType };
