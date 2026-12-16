/**
 * Security response headers for production.
 *
 * ## Why this is hand-written instead of `helmet`
 *
 * `helmet` is the usual answer, and it is a fine library — but it pulls a
 * dependency chain for what is, on inspection, about forty lines of header
 * assignment. This project deploys to a 512 MB container and every dependency is
 * surface area in a security review, so the headers are set explicitly here where
 * each one can be justified in a comment.
 *
 * ## What each header actually buys
 *
 * The threat model is a JSON API plus a Flutter web build served from the same
 * origin, reached by phones on Vietnamese mobile networks, some of them rooted or
 * behind a captive portal that rewrites traffic.
 *
 * @param isProd  In development some headers are relaxed so the Flutter debug
 *                tooling (hot reload over ws://, DevTools eval) keeps working.
 *                Relaxing them in production would be a real vulnerability.
 */
import type { NextFunction, Request, Response } from 'express';

export interface SecurityHeaderOptions {
  isProd: boolean;
  /** Allowed origins for CORS, or `'*'` for any. */
  corsOrigin: string;
}

const LOOPBACK = /^https?:\/\/(localhost|127\.0\.0\.1|\[::1\])(:\d+)?/i;

export function createSecurityHeaders(options: SecurityHeaderOptions) {
  const { isProd } = options;

  // Content-Security-Policy is the one header where getting it wrong breaks the
  // app rather than merely weakening it, so the policy is built from what the
  // Flutter web build actually needs:
  //
  //  * `'unsafe-inline'` for styles — Flutter injects a <style> block at boot.
  //  * `'unsafe-eval'` ONLY in development: the Dart dev compiler evaluates code
  //    strings for hot reload. The release build does not, so production drops it.
  //  * `data:` and `blob:` for images/media: Flutter's canvas renderer and the
  //    gift video player both create blob URLs.
  //  * `connect-src` must include ws:/wss: because Socket.IO upgrades to a
  //    WebSocket on the same origin.
  // CanvasKit: Flutter's web renderer is a WASM module with a JS loader. The
  // release build fetches it from `https://www.gstatic.com/flutter-canvaskit/<hash>/`
  // unless the app pins a local copy. A strict `script-src 'self'` blocks that
  // import and the app dies on the splash screen with
  // `Failed to fetch dynamically imported module` — a blank-looking hang that
  // reports nothing useful in the UI.
  //
  // Two narrow allowances rather than loosening the whole policy:
  //   * `script-src`  — the loader is an ES module import.
  //   * `connect-src` — the .wasm binary is fetched separately.
  // `wasm-unsafe-eval` is what permits compiling the module at all; without it
  // WebAssembly instantiation is refused regardless of where the bytes came from.
  //
  // The bundle also ships canvaskit under /canvaskit/ (same origin), so both paths
  // work. Keep the gstatic allowance: it is the documented default and removing it
  // would break the app again the moment the local copy is not copied.
  const csp = [
    "default-src 'self'",
    //  * `https://static.cloudflareinsights.com` — Cloudflare Web Analytics beacon
    //    injected at the edge on HTML responses for app.dunukha.store.
    `script-src 'self' 'wasm-unsafe-eval' https://www.gstatic.com https://challenges.cloudflare.com https://static.cloudflareinsights.com${isProd ? '' : " 'unsafe-eval'"}`,
    "style-src 'self' 'unsafe-inline'",
    "img-src 'self' data: blob: https:",
    "media-src 'self' data: blob: https:",
    // fonts.gstatic.com: Flutter's CanvasKit renderer loads the Roboto fallback
    // face from there for text it cannot measure with a bundled font. Blocking it
    // does not fail the boot, but every glyph falls back and Vietnamese diacritics
    // render as boxes — a correctness bug that looks like a font bug.
    "font-src 'self' data: https://fonts.gstatic.com",
    // connect-src must include:
    //  * `blob:` and `data:` — Flutter Web's `XFile.readAsBytes()` reads user-picked
    //    files (avatar, post, story, 24h moment, live image comment, DM image/audio)
    //    via `XMLHttpRequest` / `fetch()` on local `blob:` URLs from `image_picker_for_web`.
    //    Both schemes are strictly local in-memory browser objects and cannot exfiltrate
    //    data over the network; `script-src` remains strictly free of `blob:`/`data:`.
    //  * `https://fonts.gstatic.com` — Flutter's CanvasKit renderer loads the Roboto
    //    fallback with `fetch()` (to measure text before rendering), not CSS @font-face.
    //  * `https://challenges.cloudflare.com` — strictly pinned for Cloudflare Turnstile.
    //  * `https://cloudflareinsights.com` — strictly pinned for Cloudflare Web Analytics RUM.
    "connect-src 'self' blob: data: ws: wss: https://*.livekit.cloud https://www.gstatic.com https://fonts.gstatic.com https://challenges.cloudflare.com https://cloudflareinsights.com",
    "frame-src https://challenges.cloudflare.com",
    // Web Workers: CanvasKit spawns one for the offscreen render path. Without
    // worker-src/blob: it fails only on browsers that take that path, which is
    // exactly the kind of platform-specific hang that never reproduces locally.
    "worker-src 'self' blob:",
    // No object/embed: the app never uses Flash/Java applets and an attacker who
    // can inject one should not be able to load it.
    "object-src 'none'",
    // Block <base href> injection, which would let injected markup redirect every
    // relative URL on the page.
    "base-uri 'self'",
    // Forms may only post back to us; a form injected into the page cannot
    // exfiltrate a token to an attacker's origin.
    "form-action 'self'",
    // Refuse to be framed at all — clickjacking an audio app means tricking a
    // user into tapping "gift" or "end live" on an invisible overlay.
    "frame-ancestors 'none'",
  ].join('; ');

  return function securityHeaders(req: Request, res: Response, next: NextFunction): void {
    // ---- clickjacking
    res.setHeader('X-Frame-Options', 'DENY');

    // ---- MIME sniffing
    // Without this, a browser may execute a text/plain upload as script if it
    // sniffs HTML. Uploads go through a type allow-list, but defence in depth.
    res.setHeader('X-Content-Type-Options', 'nosniff');

    // ---- referrer leakage
    // The app puts room ids and post ids in paths. Sending the full path to a
    // third-party origin on an outbound link leaks private room membership, so
    // cross-origin sends only the origin.
    res.setHeader('Referrer-Policy', 'strict-origin-when-cross-origin');

    // ---- powerful browser features
    // Microphone is needed by the live room; everything else is denied. A
    // compromised script should not be able to enumerate the camera or location.
    res.setHeader(
      'Permissions-Policy',
      'camera=(), geolocation=(), microphone=(self), payment=(), usb=(), magnetometer=(), gyroscope=()',
    );

    // ---- CSP
    res.setHeader('Content-Security-Policy', csp);

    // ---- HSTS
    // Only meaningful over HTTPS, and actively harmful over plain HTTP on a LAN
    // (it would pin the browser to HTTPS for localhost for months). Set only when
    // the request actually arrived over TLS.
    if (isProd && (req.secure || req.headers['x-forwarded-proto'] === 'https')) {
      res.setHeader('Strict-Transport-Security', 'max-age=31536000; includeSubDomains');
    }

    // ---- cross-origin isolation headers
    // These two stop a cross-origin page from framing/reading our resources and
    // are what makes SharedArrayBuffer (used by some WASM paths) safe to enable.
    res.setHeader('Cross-Origin-Opener-Policy', 'same-origin');
    res.setHeader('Cross-Origin-Resource-Policy', 'same-site');

    // ---- strip the framework banner
    res.removeHeader('X-Powered-By');

    next();
  };
}