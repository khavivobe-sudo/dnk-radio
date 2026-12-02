/**
 * Media uploads: multipart or JSON-base64, stored under /uploads/<yyyy>/<mm>/,
 * served read-only with immutable cache headers.
 */
import { mkdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import type { Config } from '../config.ts';
import { badRequest } from '../lib/errors.ts';
import { uuid } from '../lib/ids.ts';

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
 * `config.maxUploadMb`. Anything else keeps the tight image/voice limit.
 */
export const MUSIC_PURPOSES = new Set(['music']);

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
  const limitMb = isMusic ? config.maxMusicUploadMb : config.maxUploadMb;
  return Math.max(1, limitMb) * 1024 * 1024;
}

/** Human-facing ceiling for error messages ("15MB" / "6MB"). */
function limitLabelFor(config: Config, purpose: string | null | undefined, mime?: string | null): string {
  const explicit = typeof purpose === 'string' && purpose.length > 0 ? purpose : null;
  const isMusic = explicit ? MUSIC_PURPOSES.has(explicit) : isAudioMime(mime);
  return `${Math.max(1, isMusic ? config.maxMusicUploadMb : config.maxUploadMb)}MB`;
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

/**
 * Sniff an audio container from magic bytes, so a music upload that lies about
 * its mime type is still stored with the extension its bytes actually are.
 * Covers the containers the app can pick: mp3 (ID3 / frame sync), m4a/aac
 * (`ftyp`), ogg (`OggS`) and wav (`RIFF`…`WAVE`).
 */
export function sniffAudioMime(buffer: Buffer): string | null {
  if (buffer.length < 12) return null;
  const ascii = (start: number, end: number): string => buffer.toString('ascii', start, end);
  if (ascii(0, 3) === 'ID3') return 'audio/mpeg';
  if (buffer[0] === 0xff && (buffer[1] & 0xe0) === 0xe0) return 'audio/mpeg';
  if (ascii(4, 8) === 'ftyp') return 'audio/mp4';
  if (ascii(0, 4) === 'OggS') return 'audio/ogg';
  if (ascii(0, 4) === 'RIFF' && ascii(8, 12) === 'WAVE') return 'audio/wav';
  return null;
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
  /**
   * The validated upload purpose (see [validatePurpose]). Optional because the
   * `/media` route historically did not forward it; when omitted the ceiling is
   * chosen from the mime family (audio → music ceiling).
   */
  purpose?: string | null;
}

export function saveUpload(config: Config, input: SaveUploadInput): SavedUpload {
  const { buffer } = input;
  if (!buffer || buffer.length === 0) throw badRequest('Tệp rỗng');

  let mime = (input.mimeType ?? '').toLowerCase().trim();
  if (mime === 'image/jpg') mime = 'image/jpeg';
  // Trust the bytes over the declared type when the bytes are recognisable.
  const sniffed = sniffMime(buffer) ?? sniffAudioMime(buffer);
  if (sniffed) mime = sniffed;
  if (!mime || !ALLOWED_MIME[mime]) throw badRequest('Chỉ hỗ trợ ảnh jpeg/png/webp/gif hoặc âm thanh m4a/mp3/aac/ogg/webm/wav');

  // Purpose-specific ceiling (v3.5.0): music may be much larger than an image.
  const purpose = typeof input.purpose === 'string' && input.purpose.length > 0 ? input.purpose : null;
  if (purpose && isMusicPurpose(purpose) && !isAudioMime(mime)) {
    throw badRequest('purpose "music" chỉ nhận tệp âm thanh (mp3/m4a/aac/wav/ogg)');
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
  writeFileSync(path.join(dir, filename), buffer);
  return {
    url: `${config.publicBaseUrl}/uploads/${year}/${month}/${filename}`,
    width,
    height,
    size: buffer.length,
  };
}

/** Resolve a stored upload path safely (prevents traversal). */
export function resolveUploadPath(uploadDir: string, requestPath: string): string | null {
  const clean = path.normalize(requestPath).replace(/^([.][.][/\\])+/, '');
  const full = path.join(uploadDir, clean);
  const root = path.resolve(uploadDir);
  if (!path.resolve(full).startsWith(root + path.sep) && path.resolve(full) !== root) return null;
  return full;
}
