/**
 * Input hardening for user-controlled text and URLs (stored-XSS defence).
 *
 * Text fields are stored as PLAIN TEXT: HTML tags and angle brackets are removed
 * before they ever reach the database, so no consumer (web admin, share preview,
 * email, WebView) can be handed live markup. Consumers must still render with
 * `textContent` / escaping as a second layer.
 */
import { badRequest } from './errors.ts';
import { rewriteLegacyMediaUrlString } from './legacyOriginRewrite.ts';

// Control chars, zero-width + bidi override characters (used for spoofing).
// eslint-disable-next-line no-control-regex
const INVISIBLE_RE = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F\u200B-\u200F\u202A-\u202E\u2060-\u2064\uFEFF]/g;
const TAG_RE = /<\/?[a-zA-Z!?][^>]*>?/g;

/** Normalise + strip markup. Keeps letters, emoji, punctuation; drops `<` `>`. */
export function sanitizeText(raw: string, opts: { multiline?: boolean } = {}): string {
  let s = String(raw).normalize('NFC').replace(INVISIBLE_RE, '');
  if (!opts.multiline) s = s.replace(/[\r\n\t]+/g, ' ');
  // Repeat so nested payloads like <<b>script> cannot reassemble after one pass.
  for (let i = 0; i < 4; i += 1) {
    const next = s.replace(TAG_RE, '');
    if (next === s) break;
    s = next;
  }
  s = s.replace(/[<>]/g, '');
  return s.replace(/[ ]{2,}/g, ' ').trim();
}

/** Same as sanitizeText but rejects input that collapses to nothing. */
export function requireText(raw: string, field: string, min: number, max: number): string {
  const clean = sanitizeText(raw);
  if (clean.length < min || clean.length > max) {
    throw badRequest(`${field} phải từ ${min}-${max} ký tự văn bản thuần`, {
      fields: { [field]: `Phải từ ${min}-${max} ký tự văn bản thuần` },
    });
  }
  return clean;
}

export interface UrlPolicy {
  /** e.g. https://dnk-api-production.up.railway.app */
  publicBaseUrl: string;
  r2PublicBaseUrl?: string;
  /** extra hostnames from AVATAR_HOST_ALLOWLIST (comma separated) */
  extraHosts?: string[];
  isProd: boolean;
}

/**
 * Only our own upload paths / CDN hosts over https may be used as image URLs.
 * Blocks javascript:, data:, vbscript:, protocol-relative and plain http (in prod).
 */
export function sanitizeImageUrl(raw: string | null, policy: UrlPolicy, field = 'url'): string | null {
  if (raw === null) return null;
  const rawTrimmed = String(raw).replace(INVISIBLE_RE, '').trim();
  if (rawTrimmed === '') return null;
  const value = rewriteLegacyMediaUrlString(rawTrimmed, policy.publicBaseUrl);
  const reject = () =>
    badRequest('Đường dẫn ảnh không hợp lệ', { fields: { [field]: 'Chỉ cho phép ảnh tải lên từ DNK Radio qua https' } });

  if (value.length > 500 || /[\s"'<>`\\]/.test(value)) throw reject();

  // Same-origin upload path.
  if (/^\/uploads\/[A-Za-z0-9._\-/]+$/.test(value) && !value.includes('..')) return value;

  let url: URL;
  try {
    url = new URL(value);
  } catch {
    throw reject();
  }
  const hosts = new Set<string>();
  for (const base of [policy.publicBaseUrl, policy.r2PublicBaseUrl ?? '']) {
    if (!base) continue;
    try {
      hosts.add(new URL(base).host.toLowerCase());
    } catch {
      /* ignore malformed config */
    }
  }
  for (const h of policy.extraHosts ?? []) if (h) hosts.add(h.toLowerCase());

  const httpsOk = url.protocol === 'https:';
  const devHttpOk = !policy.isProd && url.protocol === 'http:';
  if (!(httpsOk || devHttpOk)) throw reject();
  if (url.username || url.password) throw reject();
  if (!hosts.has(url.host.toLowerCase())) throw reject();
  return url.toString();
}

/** Usernames nobody may take (impersonation / staff look-alikes). */
const RESERVED = new Set([
  'admin', 'administrator', 'root', 'system', 'support', 'help', 'staff', 'moderator', 'mod',
  'owner', 'official', 'security', 'billing', 'dnk', 'dnkradio', 'dnk_radio', 'dnkadmin',
  'thuyduy', 'chubosua', 'superadmin', 'super_admin', 'null', 'undefined', 'api', 'www',
]);

/** Fold for comparison: NFKC, lowercase, drop separators and map look-alike digits. */
function foldHandle(s: string): string {
  return s
    .normalize('NFKC')
    .toLowerCase()
    .replace(/[_.\-\s]/g, '')
    .replace(/0/g, 'o')
    .replace(/[1!|]/g, 'i')
    .replace(/3/g, 'e')
    .replace(/4/g, 'a')
    .replace(/5/g, 's');
}

const RESERVED_FOLDED = new Set([...RESERVED].map(foldHandle));

export function isReservedUsername(username: string): boolean {
  const lower = username.normalize('NFKC').toLowerCase();
  return RESERVED.has(lower) || RESERVED_FOLDED.has(foldHandle(username));
}
