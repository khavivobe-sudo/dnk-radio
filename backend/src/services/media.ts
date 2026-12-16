/**
 * Media uploads: multipart or JSON-base64, stored under /uploads/<yyyy>/<mm>/,
 * served read-only with immutable cache headers.
 */
import { mkdirSync, unlinkSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { getConfig, type Config } from '../config.ts';
import type { Db } from '../db/types.ts';
import { nowMs } from '../lib/clock.ts';
import { ApiError, badRequest, ErrorCodes } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';
import { rewriteLegacyMediaUrlString } from '../lib/legacyOriginRewrite.ts';
import { assertPersistentUploadQuota, recordUploadQuotaEvent } from './uploadQuota.ts';

export const ALLOWED_MIME: Record<string, string> = {
  'image/jpeg': 'jpg',
  'image/jpg': 'jpg',
  'image/png': 'png',
  'image/webp': 'webp',
  'image/gif': 'gif',
  // voice messages (DM / live chat) — stored & served exactly like images
  'audio/mp4': 'm4a',
  'audio/m4a': 'm4a',
  'audio/mpeg': 'mp3',
  'audio/mp3': 'mp3',
  'audio/aac': 'aac',
  'audio/ogg': 'ogg',
  'audio/webm': 'webm',
  'audio/wav': 'wav',
  'audio/x-wav': 'wav',
};

export const UPLOAD_PURPOSES = new Set([
  'avatar',
  'cover',
  'post',
  'story',
  'comment',
  'chat',
  'report',
  'room',
  'dm',
  'live',
  // v3.5.0 — DJ room background music (`file_picker` → base64 → here). It is an
  // audio purpose with its own, larger size ceiling (see `maxUploadBytesFor`).
  'music',
]);

/**
 * Purposes that are music uploads: the only ones that may exceed
 * `config.maxUploadMb`. Anything else keeps the tight image/voice limit,
 * except Ultra-HD `2:3` live/profile covers (`COVER_PURPOSES`, up to 12 MB).
 */
export const MUSIC_PURPOSES = new Set(['music']);
export const COVER_PURPOSES = new Set(['cover', 'room', 'live']);
const IMAGE_ONLY_PURPOSES = new Set(['avatar', 'cover', 'room', 'story', 'report']);

const DANGEROUS_UPLOAD_EXTENSIONS = new Set([
  'php', 'phtml', 'php3', 'php4', 'php5', 'php7', 'phar',
  'jsp', 'jspx', 'asp', 'aspx', 'ashx', 'asmx',
  'cgi', 'pl', 'py', 'rb', 'sh', 'bash', 'zsh', 'bat', 'cmd', 'ps1',
  'exe', 'dll', 'com', 'msi', 'scr', 'vbs', 'wsf',
  'js', 'mjs', 'cjs', 'ts', 'jsx', 'tsx',
  'html', 'htm', 'xhtml', 'shtml', 'svg', 'svgz', 'xml', 'xsl', 'xslt',
  'htaccess', 'htpasswd', 'ini', 'env',
]);

const DANGEROUS_DECLARED_MIMES = new Set([
  'text/html',
  'application/xhtml+xml',
  'image/svg+xml',
  'application/javascript',
  'text/javascript',
  'application/x-javascript',
  'application/x-php',
  'text/x-php',
  'application/x-httpd-php',
  'application/x-sh',
  'application/x-csh',
  'application/x-msdownload',
  'application/x-dosexec',
  'application/java-archive',
  'application/xml',
  'text/xml',
]);

/**
 * Rejects dangerous executable/script filenames including double-extensions
 * (e.g., `shell.php`, `exploit.jsp`, `xss.svg`, `shell.php.jpg`).
 */
export function assertSafeUploadFilename(filename: string | null | undefined): void {
  if (typeof filename !== 'string' || filename.trim().length === 0) return;
  const clean = filename.trim();
  if (clean.includes('\0') || clean.includes('..') || clean.includes('/') || clean.includes('\\') || clean.endsWith('.')) {
    throw new ApiError(415, ErrorCodes.VALIDATION_ERROR, 'Tên tệp tải lên không hợp lệ');
  }
  const lower = clean.toLowerCase();
  const segments = lower.split('.').map((s) => s.trim()).filter(Boolean);
  // Check every dot segment after the base stem (and full basename for `.htaccess`)
  if (lower === '.htaccess' || lower === '.htpasswd') {
    throw new ApiError(415, ErrorCodes.VALIDATION_ERROR, 'Loại tệp tải lên không được phép');
  }
  for (let i = 1; i < segments.length; i += 1) {
    if (DANGEROUS_UPLOAD_EXTENSIONS.has(segments[i]!)) {
      throw new ApiError(415, ErrorCodes.VALIDATION_ERROR, 'Định dạng tệp thực thi/script không được phép tải lên');
    }
  }
}

export interface SavedUpload {
  url: string;
  width: number;
  height: number;
  size: number;
}

/** True for the mime types a room-music file may use. */
export function isAudioMime(mime: string | null | undefined): boolean {
  const value = (mime ?? '').toLowerCase().trim();
  return value.startsWith('audio/');
}

/**
 * Size ceiling (in bytes) for one upload.
 *
 * Why the split: an avatar or a chat image has no business being 15 MB, while a
 * 5-minute mp3 picked from the DJ's phone legitimately is. The ceiling therefore
 * depends on the *purpose*, not on one global number:
 *
 *  * `music` (or any audio upload with no explicit purpose — the `/media` route
 *    does not forward it) → `config.maxMusicUploadMb`,
 *  * everything else → `config.maxUploadMb`.
 *
 * The inference for "audio with no purpose" exists because the HTTP layer calls
 * [saveUpload] without the purpose field; without it a music upload would be
 * rejected at the small image ceiling even though the client asked for `music`.
 * It cannot be abused beyond the request-body limit enforced in `app.ts`.
 */
export function maxUploadBytesFor(
  config: Config,
  purpose: string | null | undefined,
  mime?: string | null,
): number {
  const explicit = typeof purpose === 'string' && purpose.length > 0 ? purpose : null;
  const isMusic = explicit ? MUSIC_PURPOSES.has(explicit) : isAudioMime(mime);
  const isCover = explicit !== null && COVER_PURPOSES.has(explicit);
  const limitMb = isMusic
    ? config.maxMusicUploadMb
    : isCover
      ? Math.max(config.maxUploadMb, config.maxCoverUploadMb ?? 12)
      : config.maxUploadMb;
  return Math.max(1, limitMb) * 1024 * 1024;
}

/** Human-facing ceiling for error messages ("15MB" / "12MB" / "6MB"). */
function limitLabelFor(config: Config, purpose: string | null | undefined, mime?: string | null): string {
  const explicit = typeof purpose === 'string' && purpose.length > 0 ? purpose : null;
  const isMusic = explicit ? MUSIC_PURPOSES.has(explicit) : isAudioMime(mime);
  const isCover = explicit !== null && COVER_PURPOSES.has(explicit);
  const limitMb = isMusic
    ? config.maxMusicUploadMb
    : isCover
      ? Math.max(config.maxUploadMb, config.maxCoverUploadMb ?? 12)
      : config.maxUploadMb;
  return `${Math.max(1, limitMb)}MB`;
}

/** Sniff image mime type from magic bytes. */
export function sniffMime(buffer: Buffer): string | null {
  if (buffer.length < 12) return null;
  if (buffer[0] === 0x89 && buffer[1] === 0x50 && buffer[2] === 0x4e && buffer[3] === 0x47) return 'image/png';
  if (buffer[0] === 0xff && buffer[1] === 0xd8 && buffer[2] === 0xff) return 'image/jpeg';
  if (buffer.toString('ascii', 0, 3) === 'GIF') return 'image/gif';
  if (buffer.toString('ascii', 0, 4) === 'RIFF' && buffer.toString('ascii', 8, 12) === 'WEBP') return 'image/webp';
  return null;
}

const UNSUPPORTED_ISO_IMAGE_BRANDS = new Set([
  'heic',
  'heix',
  'hevc',
  'hevx',
  'heim',
  'heis',
  'mif1',
  'msf1',
  'avif',
  'avis',
  'miaf',
]);

/**
 * Detects ISO-BMFF image containers (iPhone HEIC / HEIF / AVIF) that share the
 * `ftyp` magic box with MP4/M4A audio. Returning these distinctly prevents them
 * from being misclassified as `audio/mp4` (which previously triggered HTTP 415
 * `webshell_upload` strikes or saved photos as `.m4a`).
 */
export function sniffUnsupportedImageBrand(buffer: Buffer): string | null {
  if (buffer.length < 12) return null;
  if (buffer.toString('ascii', 4, 8) !== 'ftyp') return null;
  const major = buffer.toString('ascii', 8, 12).toLowerCase();
  if (UNSUPPORTED_ISO_IMAGE_BRANDS.has(major)) return major;
  return null;
}

/**
 * Sniff an audio container from magic bytes, so a music upload that lies about
 * its mime type is still stored with the extension its bytes actually are.
 * Covers the containers the app can pick: mp3 (ID3 / frame sync), m4a/aac
 * (`ftyp`, excluding HEIC/AVIF image brands), ogg (`OggS`) and wav (`RIFF`…`WAVE`).
 */
export function sniffAudioMime(buffer: Buffer): string | null {
  if (buffer.length < 12) return null;
  const ascii = (start: number, end: number): string => buffer.toString('ascii', start, end);
  if (ascii(0, 3) === 'ID3') return 'audio/mpeg';
  // AAC ADTS frame sync (0xFFF0 / 0xFFF1 / 0xFFF8 / 0xFFF9)
  if (buffer[0] === 0xff && (buffer[1] & 0xf6) === 0xf0) return 'audio/aac';
  if (buffer[0] === 0xff && (buffer[1] & 0xe0) === 0xe0) return 'audio/mpeg';
  if (ascii(4, 8) === 'ftyp') {
    if (sniffUnsupportedImageBrand(buffer) !== null) return null;
    return 'audio/mp4';
  }
  if (ascii(0, 4) === 'OggS') return 'audio/ogg';
  if (ascii(0, 4) === 'RIFF' && ascii(8, 12) === 'WAVE') return 'audio/wav';
  // WebM / Matroska EBML header
  if (buffer[0] === 0x1a && buffer[1] === 0x45 && buffer[2] === 0xdf && buffer[3] === 0xa3) return 'audio/webm';
  return null;
}

/**
 * Rejects HTML/SVG/JS/PHP/JSP/Shell polyglots disguised inside image/audio headers or trailers.
 *
 * Uses structural tag matching for short delimiters (`<% ... %>`, `<?= ... ?>`) so
 * random 2-byte `0x3C 0x25` sequences inside compressed JPEG/PNG/WebP entropy never
 * trigger false positives on legitimate user photos.
 */
export function looksLikeDangerousPolyglot(buffer: Buffer): boolean {
  const head = buffer.subarray(0, Math.min(buffer.length, 32_768)).toString('latin1').toLowerCase();
  const tailStart = Math.max(0, buffer.length - 8192);
  const tail = tailStart > 0 ? buffer.subarray(tailStart).toString('latin1').toLowerCase() : '';
  const sample = tail ? `${head}\n${tail}` : head;
  if (
    sample.includes('<script') ||
    sample.includes('</script') ||
    sample.includes('<!doctype html') ||
    sample.includes('<html') ||
    sample.includes('<svg') ||
    sample.includes('<?php') ||
    sample.includes('javascript:') ||
    /\bon(?:error|load)\s*=\s*['"a-z0-9_(]/.test(sample) ||
    sample.startsWith('#!/')
  ) {
    return true;
  }
  // Structural PHP short-echo (`<?= ... ?>`) & JSP (`<%@ ... %>`, `<%= ... %>`, `<% ... %>`)
  // require printable ASCII payload + closing delimiter (or JSP directive keyword) so
  // binary compressed image entropy containing raw `0x3C 0x25` never false-positives.
  if (
    /<\?=\s*[\x20-\x7e\r\n\t]{1,240}\?>/.test(sample) ||
    /<%\s*@\s*(?:page|include|taglib)\b/.test(sample) ||
    /<%[@=!]\s*[\x20-\x7e\r\n\t]{1,240}%>/.test(sample) ||
    /<%\s+[\x20-\x7e\r\n\t]{3,240}%>/.test(sample) ||
    /<%[a-z_@$][\x20-\x7e\r\n\t]{2,240}%>/.test(sample)
  ) {
    return true;
  }
  // Scan interior of medium/large files (up to 12 MB) in overlapping chunks for explicit script/PHP/SVG tags
  if (buffer.length > 32_768 && buffer.length <= 12 * 1024 * 1024) {
    const CHUNK = 65_536;
    const OVERLAP = 64;
    for (let offset = 32_768 - OVERLAP; offset < tailStart; offset += CHUNK - OVERLAP) {
      const end = Math.min(buffer.length, offset + CHUNK);
      const chunk = buffer.subarray(offset, end).toString('latin1').toLowerCase();
      if (
        chunk.includes('<script') ||
        chunk.includes('</script') ||
        chunk.includes('<!doctype html') ||
        chunk.includes('<svg') ||
        chunk.includes('<?php')
      ) {
        return true;
      }
      if (end >= buffer.length) break;
    }
  }
  return false;
}

/** Extract image dimensions without any third-party decoder. */
export function imageSize(buffer: Buffer, mime: string): { width: number; height: number } {
  try {
    if (mime === 'image/png' && buffer.length >= 24) {
      return { width: buffer.readUInt32BE(16), height: buffer.readUInt32BE(20) };
    }
    if (mime === 'image/gif' && buffer.length >= 10) {
      return { width: buffer.readUInt16LE(6), height: buffer.readUInt16LE(8) };
    }
    if (mime === 'image/jpeg') {
      let pos = 2;
      while (pos + 9 < buffer.length) {
        if (buffer[pos] !== 0xff) {
          pos += 1;
          continue;
        }
        const marker = buffer[pos + 1];
        if (marker >= 0xc0 && marker <= 0xcf && marker !== 0xc4 && marker !== 0xc8 && marker !== 0xcc) {
          return { width: buffer.readUInt16BE(pos + 7), height: buffer.readUInt16BE(pos + 5) };
        }
        if (marker === 0xd8 || marker === 0x01) {
          pos += 2;
          continue;
        }
        const length = buffer.readUInt16BE(pos + 2);
        if (length < 2) break;
        pos += 2 + length;
      }
      return { width: 0, height: 0 };
    }
    if (mime === 'image/webp' && buffer.length >= 30) {
      const chunk = buffer.toString('ascii', 12, 16);
      if (chunk === 'VP8 ') {
        return {
          width: buffer.readUInt16LE(26) & 0x3fff,
          height: buffer.readUInt16LE(28) & 0x3fff,
        };
      }
      if (chunk === 'VP8X') {
        const w = 1 + (buffer[24] | (buffer[25] << 8) | (buffer[26] << 16));
        const h = 1 + (buffer[27] | (buffer[28] << 8) | (buffer[29] << 16));
        return { width: w, height: h };
      }
      if (chunk === 'VP8L') {
        const bits = buffer.readUInt32LE(21);
        return { width: (bits & 0x3fff) + 1, height: ((bits >> 14) & 0x3fff) + 1 };
      }
    }
    return { width: 0, height: 0 };
  } catch {
    return { width: 0, height: 0 };
  }
}

function extensionFor(mime: string): string {
  const ext = ALLOWED_MIME[mime];
  if (!ext) throw badRequest('Chỉ hỗ trợ ảnh jpeg/png/webp/gif hoặc âm thanh m4a/mp3/aac/ogg/webm/wav');
  return ext;
}

export function decodeBase64(dataBase64: string, declaredMime?: string | null): { buffer: Buffer; mime: string } {
  if (typeof dataBase64 !== 'string' || dataBase64.length === 0) throw badRequest('Thiếu dataBase64');
  let mime = (declaredMime ?? '').toLowerCase().trim();
  let raw = dataBase64.trim();
  const dataUrlMatch = /^data:([^;,]+);base64,(.*)$/s.exec(raw);
  if (dataUrlMatch) {
    mime = mime || dataUrlMatch[1].toLowerCase();
    raw = dataUrlMatch[2];
  }
  let buffer: Buffer;
  try {
    buffer = Buffer.from(raw, 'base64');
  } catch {
    throw badRequest('dataBase64 không hợp lệ');
  }
  if (buffer.length === 0) throw badRequest('dataBase64 rỗng');
  if (!mime) {
    const sniffed = sniffMime(buffer);
    if (!sniffed) throw badRequest('Không nhận diện được định dạng ảnh');
    mime = sniffed;
  }
  if (mime === 'image/jpg') mime = 'image/jpeg';
  return { buffer, mime };
}

export function validatePurpose(purpose: unknown): string {
  const value = typeof purpose === 'string' && purpose.length > 0 ? purpose : 'post';
  if (!UPLOAD_PURPOSES.has(value)) throw badRequest(`purpose phải là một trong: ${[...UPLOAD_PURPOSES].join(', ')}`);
  return value;
}

/** True when [purpose] is a room-music upload (bigger ceiling, audio only). */
export function isMusicPurpose(purpose: string | null | undefined): boolean {
  return typeof purpose === 'string' && MUSIC_PURPOSES.has(purpose);
}

export interface SaveUploadInput {
  buffer: Buffer;
  mimeType?: string | null;
  /** Original client filename (checked for forbidden shell/script extensions). */
  filename?: string | null;
  /**
   * The validated upload purpose (see [validatePurpose]). Optional because the
   * `/media` route historically did not forward it; when omitted the ceiling is
   * chosen from the mime family (audio → music ceiling).
   */
  purpose?: string | null;
}

interface WrittenUpload {
  saved: SavedUpload;
  filePath: string;
  relativePath: string;
  mime: string;
  purpose: string;
}

function writeUploadFile(config: Config, input: SaveUploadInput): WrittenUpload {
  const { buffer } = input;
  if (!buffer || buffer.length === 0) throw badRequest('Tệp rỗng');

  // 1. Filename extension & declared MIME firewall (blocks .php/.jsp/.svg/.html shells immediately with 415).
  assertSafeUploadFilename(input.filename);
  const declaredMime = typeof input.mimeType === 'string' ? input.mimeType.split(';')[0].trim().toLowerCase() : '';
  if (declaredMime && DANGEROUS_DECLARED_MIMES.has(declaredMime)) {
    throw new ApiError(415, ErrorCodes.VALIDATION_ERROR, 'Định dạng tệp không được hỗ trợ vì lý do bảo mật');
  }

  // 2. Strict magic-byte enforcement: NEVER trust client-declared Content-Type / mimeType.
  // Rejects arbitrary PHP/JSP/HTML/SVG/JS/ZIP/EXE uploads masquerading as images or audio.
  // Give a clean 400 (not 415 security strike) for iPhone HEIC/AVIF photos if a client skipped local transcoding.
  const unsupportedIsoImage = sniffUnsupportedImageBrand(buffer);
  if (unsupportedIsoImage !== null) {
    throw badRequest(
      `Ảnh định dạng ${unsupportedIsoImage.toUpperCase()} chưa được hỗ trợ trực tiếp — vui lòng chọn lại để ứng dụng tự chuyển sang JPEG/PNG.`,
    );
  }
  const sniffed = sniffMime(buffer) ?? sniffAudioMime(buffer);
  if (!sniffed || !ALLOWED_MIME[sniffed]) {
    throw badRequest('Nội dung tệp không khớp chữ ký ảnh (jpeg/png/webp/gif) hoặc âm thanh (m4a/mp3/aac/ogg/webm/wav) hợp lệ');
  }
  if (looksLikeDangerousPolyglot(buffer)) {
    throw badRequest('Tệp chứa mã script/PHP/JSP/HTML/SVG không được phép');
  }
  const mime = sniffed;

  // 3. Purpose-specific MIME & size ceiling (`music` up to 15 MB, Ultra-HD 2:3 `cover`/`room`/`live` up to 12 MB).
  const purpose = typeof input.purpose === 'string' && input.purpose.length > 0 ? input.purpose : null;
  if (purpose && isMusicPurpose(purpose) && !isAudioMime(mime)) {
    throw badRequest('purpose "music" chỉ nhận tệp âm thanh (mp3/m4a/aac/wav/ogg)');
  }
  if (purpose && IMAGE_ONLY_PURPOSES.has(purpose) && !mime.startsWith('image/')) {
    throw new ApiError(415, ErrorCodes.VALIDATION_ERROR, `purpose "${purpose}" chỉ chấp nhận tệp hình ảnh hợp lệ`);
  }
  const maxBytes = maxUploadBytesFor(config, purpose, mime);
  if (buffer.length > maxBytes) {
    throw badRequest(`Tệp vượt quá ${limitLabelFor(config, purpose, mime)}`);
  }

  const ext = extensionFor(mime);
  const { width, height } = imageSize(buffer, mime);

  const now = new Date();
  const year = String(now.getUTCFullYear());
  const month = String(now.getUTCMonth() + 1).padStart(2, '0');
  const dir = path.join(config.uploadDir, year, month);
  mkdirSync(dir, { recursive: true });
  const filename = `${uuid()}.${ext}`;
  const filePath = path.join(dir, filename);
  writeFileSync(filePath, buffer);
  const relativePath = `/uploads/${year}/${month}/${filename}`;
  return {
    saved: {
      url: `${config.publicBaseUrl}${relativePath}`,
      width,
      height,
      size: buffer.length,
    },
    filePath,
    relativePath,
    mime,
    purpose: purpose ?? (isAudioMime(mime) ? 'music' : 'post'),
  };
}

export function saveUpload(config: Config, input: SaveUploadInput): SavedUpload {
  return writeUploadFile(config, input).saved;
}

function hasPathTraversal(pathname: string): boolean {
  let decoded = pathname;
  try {
    decoded = decodeURIComponent(pathname);
  } catch {
    return true;
  }
  return decoded.includes('\\') || /(^|\/)\.\.(\/|$)/.test(decoded) || /[\u0000-\u001f\s]/.test(decoded);
}

/**
 * v7.2 — Upload-only media validation.
 *
 * Accepts only media hosted on our own upload origin (`/uploads/...`,
 * `${config.publicBaseUrl}/uploads/...`) or the configured Cloudflare R2
 * public bucket (`${config.r2PublicBaseUrl}/...`). Rejects arbitrary third-party
 * URLs so stories and posts cannot smuggle unmoderated external hosts or SSRF
 * beacons.
 */
export function assertOwnMediaUrl(
  rawUrl: unknown,
  cfg?: Pick<Config, 'publicBaseUrl' | 'r2PublicBaseUrl'>,
): string {
  const url = typeof rawUrl === 'string' ? rawUrl.trim() : '';
  if (url.length < 1 || url.length > 2048 || /[\u0000-\u001f\s]/.test(url)) {
    throw badRequest('URL media không hợp lệ');
  }
  const effective = cfg ?? getConfig();
  const canonicalUrl = rewriteLegacyMediaUrlString(url, effective.publicBaseUrl);

  // 1. Relative own upload path: `/uploads/...`
  if (canonicalUrl.startsWith('/uploads/')) {
    const rest = canonicalUrl.slice('/uploads/'.length);
    if (rest.length === 0 || rest.startsWith('/') || hasPathTraversal(canonicalUrl)) {
      throw badRequest('URL media không hợp lệ');
    }
    return canonicalUrl;
  }

  // 2. Absolute URL on our own PUBLIC_BASE_URL (`/uploads/...`) or R2_PUBLIC_BASE_URL.
  let parsed: URL;
  try {
    parsed = new URL(canonicalUrl);
  } catch {
    throw badRequest('Chỉ chấp nhận media được tải lên hệ thống DNK Radio');
  }
  if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
    throw badRequest('Chỉ chấp nhận media được tải lên hệ thống DNK Radio');
  }
  if (hasPathTraversal(parsed.pathname)) {
    throw badRequest('URL media không hợp lệ');
  }

  const publicBase = effective.publicBaseUrl.replace(/\/+$/, '');
  if (publicBase) {
    try {
      const baseParsed = new URL(publicBase);
      const basePrefix = `${baseParsed.pathname.replace(/\/+$/, '')}/uploads/`;
      if (
        parsed.origin === baseParsed.origin &&
        parsed.pathname.startsWith(basePrefix) &&
        parsed.pathname.length > basePrefix.length
      ) {
        return canonicalUrl;
      }
    } catch {
      // ignore malformed publicBaseUrl
    }
  }

  const r2Base = (effective.r2PublicBaseUrl ?? '').replace(/\/+$/, '');
  if (r2Base) {
    try {
      const r2Parsed = new URL(r2Base);
      const r2Prefix = `${r2Parsed.pathname.replace(/\/+$/, '')}/`;
      if (
        parsed.origin === r2Parsed.origin &&
        parsed.pathname.startsWith(r2Prefix) &&
        parsed.pathname.length > r2Prefix.length
      ) {
        return canonicalUrl;
      }
    } catch {
      // ignore malformed r2PublicBaseUrl
    }
  }

  throw badRequest('Chỉ chấp nhận media được tải lên hệ thống DNK Radio');
}

const UNSAFE_IMAGE_LABELS = new Set([
  'nudity',
  'nsfw',
  'pornography',
  'explicit',
  'gore',
  'violence',
  'weapon',
]);

export interface ImageModerationResult {
  aiModel: string;
  nsfwScore: number;
  toxicityScore: number;
  verdict: 'allow' | 'block';
  decree147Clause: string | null;
}

export interface TestModerationOverrides {
  verdict?: string | null;
  nsfwScore?: number | null;
}

async function runImageModeration(
  config: Config,
  buffer: Buffer,
  testOverrides?: TestModerationOverrides,
): Promise<ImageModerationResult> {
  // Test-only rejection hook (strictly disabled outside NODE_ENV === 'test').
  if (config.env === 'test' && !config.isProd && testOverrides) {
    const score =
      typeof testOverrides.nsfwScore === 'number' && Number.isFinite(testOverrides.nsfwScore)
        ? Math.max(0, Math.min(1, testOverrides.nsfwScore))
        : null;
    if (testOverrides.verdict === 'block' || (score !== null && score >= 0.72)) {
      return {
        aiModel: 'test-moderation-hook',
        nsfwScore: score ?? 0.95,
        toxicityScore: 0,
        verdict: 'block',
        decree147Clause: 'Decree147-Art8-ImageSafety',
      };
    }
  }

  if (config.moderationProvider === 'cloudflare') {
    const accountId = process.env.CF_ACCOUNT_ID?.trim() ?? '';
    const apiToken = process.env.CF_API_TOKEN?.trim() ?? '';
    const model = process.env.CF_MODERATION_MODEL?.trim() || '@cf/microsoft/resnet-50';
    const validAccount = /^[a-f0-9]{16,64}$/i.test(accountId);
    const validModel = /^@cf\/[a-z0-9/_-]+$/i.test(model) && !model.includes('..');
    if (validAccount && apiToken && validModel) {
      try {
        const res = await fetch(
          `https://api.cloudflare.com/client/v4/accounts/${encodeURIComponent(accountId)}/ai/run/${model}`,
          {
            method: 'POST',
            headers: {
              authorization: `Bearer ${apiToken}`,
              'content-type': 'application/json',
            },
            body: JSON.stringify({ image: Array.from(buffer) }),
            signal: AbortSignal.timeout(8_000),
          },
        );
        if (res.ok) {
          const payload = (await res.json()) as {
            result?: Array<{ label?: string; score?: number }>;
          };
          const items = Array.isArray(payload?.result) ? payload.result : [];
          let maxUnsafe = 0;
          for (const item of items) {
            const label = String(item.label ?? '').toLowerCase();
            const score = Number(item.score ?? 0);
            if (!Number.isFinite(score)) continue;
            for (const unsafe of UNSAFE_IMAGE_LABELS) {
              if (label.includes(unsafe) && score > maxUnsafe) {
                maxUnsafe = score;
              }
            }
          }
          const nsfwScore = Number(maxUnsafe.toFixed(4));
          if (nsfwScore >= 0.72) {
            return {
              aiModel: model,
              nsfwScore,
              toxicityScore: 0,
              verdict: 'block',
              decree147Clause: 'Decree147-Art8-ImageSafety',
            };
          }
          return {
            aiModel: model,
            nsfwScore,
            toxicityScore: 0,
            verdict: 'allow',
            decree147Clause: null,
          };
        }
      } catch {
        // Upstream network hiccup: degrade to allow while logging the fallback model.
      }
      return {
        aiModel: `${model}:fallback`,
        nsfwScore: 0,
        toxicityScore: 0,
        verdict: 'allow',
        decree147Clause: null,
      };
    }
  }

  return {
    aiModel: 'none',
    nsfwScore: 0,
    toxicityScore: 0,
    verdict: 'allow',
    decree147Clause: null,
  };
}

export interface SaveAndModerateUploadInput extends SaveUploadInput {
  authorId: string;
  testOverrides?: TestModerationOverrides;
}

/**
 * v7.2 + v8.5 — Enforce persistent 24h per-user upload quota (`upload_quota_events`),
 * save upload to disk, moderate every image upload (Decree 147),
 * write a durable `moderation_logs` record, and remove + 422 on rejection.
 */
export async function saveAndModerateUpload(
  db: Db,
  config: Config,
  input: SaveAndModerateUploadInput,
): Promise<SavedUpload> {
  const incomingBytes = input.buffer?.length ?? 0;
  await assertPersistentUploadQuota(db, config, input.authorId, incomingBytes);
  const written = writeUploadFile(config, input);
  if (written.mime.startsWith('image/')) {
    const decision = await runImageModeration(config, input.buffer, input.testOverrides);
    const now = nowMs();
    const logId = uuid();
    await db.run(
      `INSERT INTO moderation_logs (
        id, content_type, content_id, author_id, room_id, ai_model,
        nsfw_score, toxicity_score, verdict, decree147_clause, action_taken_ms, created_at
      ) VALUES (?, ?, ?, ?, NULL, ?, ?, ?, ?, ?, ?, ?)`,
      [
        logId,
        `image_${written.purpose}`,
        written.relativePath,
        input.authorId,
        decision.aiModel,
        decision.nsfwScore,
        decision.toxicityScore,
        decision.verdict,
        decision.decree147Clause,
        now,
        now,
      ],
    );

    if (decision.verdict === 'block') {
      try {
        unlinkSync(written.filePath);
      } catch {
        // File may already be removed; still reject the upload.
      }
      throw new ApiError(
        422,
        ErrorCodes.VALIDATION_ERROR,
        'Hình ảnh bị chặn do vi phạm tiêu chuẩn cộng đồng theo Nghị định 147/2024/NĐ-CP.',
        {
          moderation: {
            logId,
            verdict: 'block',
            nsfwScore: decision.nsfwScore,
            decree147Clause: decision.decree147Clause,
          },
        },
      );
    }
  }

  // Persist small/medium approved media into `media_blobs` so avatars/covers/
  // post photos survive stateless container redeploys without letting huge
  // multi-megabyte audio uploads bloat or DoS the primary PostgreSQL database.
  if (config.maxDbMediaBlobBytes > 0 && input.buffer.length <= config.maxDbMediaBlobBytes) {
    await db.run(
      `INSERT INTO media_blobs (relative_path, mime_type, size_bytes, data_b64, created_at)
       VALUES (?, ?, ?, ?, ?)
       ON CONFLICT (relative_path) DO UPDATE SET
         mime_type = EXCLUDED.mime_type,
         size_bytes = EXCLUDED.size_bytes,
         data_b64 = EXCLUDED.data_b64`,
      [
        written.relativePath,
        written.mime,
        input.buffer.length,
        input.buffer.toString('base64'),
        nowMs(),
      ],
    );
  }

  await recordUploadQuotaEvent(db, input.authorId, input.buffer.length, written.purpose);
  return written.saved;
}

/**
 * Self-healing fallback reader for `/uploads/*`: if a container redeploy wiped
 * the local upload directory, fetches the approved blob from `media_blobs` and
 * re-populates the local disk file so future reads are served straight from disk.
 */
export async function hydrateUploadFromDb(
  db: Db,
  config: Config,
  subPath: string,
): Promise<{ mimeType: string; buffer: Buffer } | null> {
  const cleanSub = subPath.replace(/^\/+/, '');
  if (!cleanSub || hasPathTraversal(`/${cleanSub}`)) return null;
  const relativePath = `/uploads/${cleanSub}`;
  const row = await db.one<{ mime_type: string; data_b64: string }>(
    'SELECT mime_type, data_b64 FROM media_blobs WHERE relative_path = ?',
    [relativePath],
  );
  if (!row || !row.data_b64) return null;
  const buffer = Buffer.from(row.data_b64, 'base64');
  const fullPath = resolveUploadPath(config.uploadDir, cleanSub);
  if (fullPath) {
    try {
      mkdirSync(path.dirname(fullPath), { recursive: true });
      writeFileSync(fullPath, buffer);
    } catch {
      // Read-only fs or race — still serve the buffer directly from memory.
    }
  }
  return { mimeType: row.mime_type, buffer };
}

/** Resolve a stored upload path safely (strictly prevents traversal, dotfiles, backslashes & null bytes). */
export function resolveUploadPath(uploadDir: string, requestPath: string): string | null {
  if (typeof requestPath !== 'string' || requestPath.length === 0 || hasPathTraversal(requestPath)) {
    return null;
  }
  const stripped = requestPath.replace(/^\/+/, '');
  if (!stripped || path.isAbsolute(stripped) || /^[a-zA-Z]:/.test(stripped) || /(?:^|\/)\./.test(stripped)) {
    return null;
  }
  const root = path.resolve(uploadDir);
  const full = path.resolve(root, stripped);
  const rel = path.relative(root, full);
  if (!rel || rel.startsWith('..') || path.isAbsolute(rel)) return null;
  return full;
}
