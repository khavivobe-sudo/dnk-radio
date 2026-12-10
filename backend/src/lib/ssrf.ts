/**
 * SSRF & Outbound/Media URL Defense Utility (Pillar 3 Hardening)
 *
 * Blocks loopback, RFC1918 private networks, link-local / cloud metadata IPs
 * (169.254.169.254, metadata.google.internal, fd00::/8, fe80::/10, ::1,
 * IPv4-mapped IPv6, decimal/hex/octal obfuscated IP literals), embedded
 * credentials, non-HTTPS schemes, and optional hostname allowlist mismatches.
 */
import { isIP } from 'node:net';
import { badRequest } from './errors.ts';

const BLOCKED_HOST_EXACT = new Set([
  'localhost',
  'localhost.localdomain',
  'ip6-localhost',
  'ip6-loopback',
  'metadata.google.internal',
  'metadata.goog',
  'metadata',
  'instance-data',
]);

const BLOCKED_HOST_SUFFIXES = ['.localhost', '.local', '.internal', '.home.arpa'];

function isPrivateIpv4Tuple(a: number, b: number, c: number, d: number): boolean {
  if ([a, b, c, d].some((n) => !Number.isInteger(n) || n < 0 || n > 255)) return true;
  if (a === 0) return true; // 0.0.0.0/8 (this-host)
  if (a === 10) return true; // 10.0.0.0/8 (RFC1918)
  if (a === 100 && b >= 64 && b <= 127) return true; // 100.64.0.0/10 (CGNAT)
  if (a === 127) return true; // 127.0.0.0/8 (loopback)
  if (a === 169 && b === 254) return true; // 169.254.0.0/16 (link-local & AWS/GCP/Azure metadata)
  if (a === 172 && b >= 16 && b <= 31) return true; // 172.16.0.0/12 (RFC1918)
  if (a === 192 && b === 0 && c === 0) return true; // 192.0.0.0/24
  if (a === 192 && b === 0 && c === 2) return true; // TEST-NET-1
  if (a === 192 && b === 168) return true; // 192.168.0.0/16 (RFC1918)
  if (a === 198 && (b === 18 || b === 19)) return true; // 198.18.0.0/15 (benchmark)
  if (a >= 224) return true; // Multicast / reserved / broadcast
  return false;
}

/**
 * Returns true if `rawHostname` is a loopback, private, link-local, metadata,
 * or obfuscated-numeric host that outbound fetches & external URLs MUST block.
 */
export function isPrivateOrLoopbackHost(rawHostname: string): boolean {
  const host = String(rawHostname ?? '')
    .trim()
    .toLowerCase()
    .replace(/^\[|\]$/g, '')
    .replace(/\.+$/, '');
  if (!host) return true;

  if (BLOCKED_HOST_EXACT.has(host)) return true;
  for (const suffix of BLOCKED_HOST_SUFFIXES) {
    if (host.endsWith(suffix)) return true;
  }

  // Obfuscated integer / hex / octal IPv4 forms (e.g. 2130706433, 0x7f000001, 0177.0.0.1)
  if (/^\d+$/.test(host) || /^0x[0-9a-f]+$/i.test(host)) return true;
  if (/^(?:0[0-7]+|0x[0-9a-f]+|\d+)(?:\.(?:0[0-7]+|0x[0-9a-f]+|\d+)){1,3}$/i.test(host)) {
    const parts = host.split('.');
    if (parts.length !== 4) return true; // shorthand 127.1 etc.
    const octets = parts.map((p) => {
      if (/^0x/i.test(p)) return Number.parseInt(p, 16);
      if (/^0\d+$/.test(p)) return Number.parseInt(p, 8);
      return Number.parseInt(p, 10);
    });
    return isPrivateIpv4Tuple(octets[0], octets[1], octets[2], octets[3]);
  }

  const ipVer = isIP(host);
  if (ipVer === 4) {
    const [a, b, c, d] = host.split('.').map(Number);
    return isPrivateIpv4Tuple(a, b, c, d);
  }
  if (ipVer === 6) {
    const normalized = host.split('%')[0]; // strip zone id
    if (normalized === '::' || normalized === '::1' || /^0{1,4}(?::0{1,4}){6}:0{0,3}[01]$/.test(normalized)) {
      return true;
    }
    // IPv4-mapped IPv6 (::ffff:127.0.0.1 or ::ffff:7f00:1)
    const v4Mapped = normalized.match(/^::ffff:(\d+\.\d+\.\d+\.\d+)$/i);
    if (v4Mapped) {
      const [a, b, c, d] = v4Mapped[1].split('.').map(Number);
      return isPrivateIpv4Tuple(a, b, c, d);
    }
    const v4MappedHex = normalized.match(/^::ffff:([0-9a-f]{1,4}):([0-9a-f]{1,4})$/i);
    if (v4MappedHex) {
      const hi = Number.parseInt(v4MappedHex[1], 16);
      const lo = Number.parseInt(v4MappedHex[2], 16);
      return isPrivateIpv4Tuple((hi >> 8) & 0xff, hi & 0xff, (lo >> 8) & 0xff, lo & 0xff);
    }
    // Unique local (fc00::/7), link-local (fe80::/10), multicast (ff00::/8)
    if (/^(?:fc|fd|fe[89ab]|ff)/i.test(normalized)) return true;
  }

  return false;
}

export interface OutboundUrlOptions {
  /** Allowed exact hostnames or `.suffix` entries (lowercase). */
  allowedHosts?: string[];
  /** Permit http:// in non-production environments (default false). */
  allowHttpInDev?: boolean;
  /** Permit loopback hosts strictly during NODE_ENV === 'test' unit tests (default false). */
  allowLoopbackInTest?: boolean;
  isProd?: boolean;
  label?: string;
}

/**
 * Validates a server-side outbound URL before passing it to `fetch()`.
 * Throws `400 BAD_REQUEST` on disallowed scheme, embedded credentials,
 * SSRF target (loopback / private / cloud metadata), or non-allowlisted host.
 */
export function assertSafeOutboundUrl(rawUrl: string, opts: OutboundUrlOptions = {}): URL {
  const value = String(rawUrl ?? '').trim();
  const label = opts.label ?? 'URL';
  if (!value || value.length > 2048 || /[\u0000-\u001f\s\\]/.test(value)) {
    throw badRequest(`${label} không hợp lệ`);
  }
  let parsed: URL;
  try {
    parsed = new URL(value);
  } catch {
    throw badRequest(`${label} không hợp lệ`);
  }
  const isProd = opts.isProd ?? process.env.NODE_ENV === 'production';
  const isTest = !isProd && process.env.NODE_ENV === 'test';
  const httpsOk = parsed.protocol === 'https:';
  const devHttpOk = Boolean(opts.allowHttpInDev) && !isProd && parsed.protocol === 'http:';
  if (!httpsOk && !devHttpOk) {
    throw badRequest(`${label} bắt buộc sử dụng giao thức HTTPS`);
  }
  if (parsed.username || parsed.password) {
    throw badRequest(`${label} không được chứa thông tin xác thực trong URL`);
  }

  const host = parsed.hostname.toLowerCase();
  const loopbackTestAllowed =
    Boolean(opts.allowLoopbackInTest) && isTest && (host === '127.0.0.1' || host === 'localhost' || host === '::1');
  if (!loopbackTestAllowed && isPrivateOrLoopbackHost(host)) {
    throw badRequest(`${label} trỏ tới địa chỉ nội bộ hoặc loopback bị chặn (SSRF protection)`);
  }

  if (opts.allowedHosts && opts.allowedHosts.length > 0 && !loopbackTestAllowed) {
    const matched = opts.allowedHosts.some((entry) => {
      const rule = entry.trim().toLowerCase();
      if (!rule) return false;
      if (rule.startsWith('.')) return host.endsWith(rule) && host.length > rule.length;
      return host === rule;
    });
    if (!matched) {
      throw badRequest(`${label} không thuộc danh sách tên miền được phép`);
    }
  }
  return parsed;
}

/**
 * Validates a user-supplied external or own-upload media URL (blocking javascript:,
 * data:, protocol-relative `//`, traversal `..`, backslashes, and internal SSRF hosts).
 */
export function isSafeMediaUrlString(
  rawUrl: string,
  opts: { allowRelativeUploads?: boolean; allowHttpInDev?: boolean; ownOrigin?: string } = {},
): boolean {
  const value = String(rawUrl ?? '').trim();
  if (value.length < 4 || value.length > 2048 || /[\u0000-\u001f\s"'<>`\\]/.test(value)) {
    return false;
  }
  if (opts.allowRelativeUploads !== false && value.startsWith('/uploads/')) {
    if (value.startsWith('//') || value.includes('..') || /%2e%2e|%5c|%00/i.test(value)) return false;
    return value.length > '/uploads/'.length;
  }
  if (value.startsWith('//')) return false;
  let parsed: URL;
  try {
    parsed = new URL(value);
  } catch {
    return false;
  }
  if (parsed.username || parsed.password) return false;
  if (parsed.pathname.includes('..') || /%2e%2e|%5c|%00/i.test(parsed.pathname)) return false;

  // Strictly allow our own server's `/uploads/...` URL on the configured PUBLIC_BASE_URL
  // (including loopback in local dev/test where `PUBLIC_BASE_URL` is `http://127.0.0.1:<port>`).
  if (opts.ownOrigin) {
    try {
      const own = new URL(opts.ownOrigin);
      const ownPrefix = `${own.pathname.replace(/\/+$/, '')}/uploads/`;
      if (
        parsed.origin === own.origin &&
        (parsed.protocol === 'https:' || parsed.protocol === 'http:') &&
        parsed.pathname.startsWith(ownPrefix) &&
        parsed.pathname.length > ownPrefix.length
      ) {
        return true;
      }
    } catch {
      // ignore malformed ownOrigin
    }
  }

  const isProd = process.env.NODE_ENV === 'production';
  const httpsOk = parsed.protocol === 'https:';
  const devHttpOk = Boolean(opts.allowHttpInDev) && !isProd && parsed.protocol === 'http:';
  if (!httpsOk && !devHttpOk) return false;
  if (isPrivateOrLoopbackHost(parsed.hostname)) return false;
  return true;
}
