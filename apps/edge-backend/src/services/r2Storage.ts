/**
 * Cloudflare R2 Zero-Egress Object Storage & AWS SigV4 Presigned Upload Service
 *
 * Enforces strict per-purpose upload constraints:
 *  - `room_image_comment`: WebP only (`image/webp`), target 80–120 KB (hard cap 200 KB)
 *  - `moment_24h`: Stored under `moments-24h/` prefix (governed by R2 1-day Object Lifecycle TTL)
 *  - `community_image`: WebP/JPEG up to 1.5 MB
 *  - `voice_post`: Opus/AAC/M4A short audio post up to 2 MB
 *  - `gift_vap_asset`: Pre-rendered VAP MP4 / PAG binary up to 6 MB
 */
import type { EdgeEnv } from '../types.ts';

export type R2UploadPurpose =
  | 'room_image_comment'
  | 'moment_24h'
  | 'community_image'
  | 'voice_post'
  | 'gift_vap_asset';

export interface PresignUploadRequest {
  userId: string;
  purpose: R2UploadPurpose;
  contentType: string;
  byteLength: number;
  ext?: string;
}

export interface PresignedUploadResult {
  uploadUrl: string;
  publicUrl: string;
  objectKey: string;
  expiresInSec: number;
  maxBytes: number;
}

const PURPOSE_RULES: Record<
  R2UploadPurpose,
  { prefix: string; maxBytes: number; allowedMimes: string[] }
> = {
  room_image_comment: {
    prefix: 'room-comments-webp',
    maxBytes: 200 * 1024, // Target 80–120 KB WebP; hard cap 200 KB
    allowedMimes: ['image/webp'],
  },
  moment_24h: {
    prefix: 'moments-24h', // R2 Bucket Lifecycle Rule deletes objects under moments-24h/ after 1 day
    maxBytes: 350 * 1024,
    allowedMimes: ['image/webp', 'audio/mp4', 'audio/webm', 'audio/ogg'],
  },
  community_image: {
    prefix: 'community',
    maxBytes: 1_536 * 1024,
    allowedMimes: ['image/webp', 'image/jpeg', 'image/png'],
  },
  voice_post: {
    prefix: 'voice-posts',
    maxBytes: 2 * 1024 * 1024,
    allowedMimes: ['audio/mp4', 'audio/aac', 'audio/webm', 'audio/ogg', 'audio/mpeg'],
  },
  gift_vap_asset: {
    prefix: 'gifts-vap',
    maxBytes: 6 * 1024 * 1024,
    allowedMimes: ['video/mp4', 'application/octet-stream'],
  },
};

function toHex(buf: ArrayBuffer): string {
  return Array.from(new Uint8Array(buf))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

async function sha256Hex(input: string): Promise<string> {
  const data = new TextEncoder().encode(input);
  const digest = await crypto.subtle.digest('SHA-256', data);
  return toHex(digest);
}

async function hmacSha256(key: ArrayBuffer | Uint8Array, msg: string): Promise<ArrayBuffer> {
  const cryptoKey = await crypto.subtle.importKey(
    'raw',
    key,
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  return crypto.subtle.sign('HMAC', cryptoKey, new TextEncoder().encode(msg));
}

function formatAmzDate(d: Date): { amzDate: string; dateStamp: string } {
  const iso = d.toISOString().replace(/[:-]|\.\d{3}/g, '');
  return {
    amzDate: iso,
    dateStamp: iso.slice(0, 8),
  };
}

export async function createR2PresignedPutUrl(
  env: Pick<
    EdgeEnv,
    'R2_ACCOUNT_ID' | 'R2_ACCESS_KEY_ID' | 'R2_SECRET_ACCESS_KEY' | 'R2_BUCKET_NAME' | 'R2_PUBLIC_CDN_URL'
  >,
  req: PresignUploadRequest,
  now = new Date(),
): Promise<PresignedUploadResult> {
  const rule = PURPOSE_RULES[req.purpose];
  if (!rule) throw new Error('UNSUPPORTED_UPLOAD_PURPOSE');

  if (!rule.allowedMimes.includes(req.contentType.toLowerCase())) {
    throw new Error(`INVALID_CONTENT_TYPE_FOR_${req.purpose.toUpperCase()}`);
  }
  if (!Number.isInteger(req.byteLength) || req.byteLength <= 0 || req.byteLength > rule.maxBytes) {
    throw new Error(`FILE_SIZE_OUT_OF_RANGE_MAX_${rule.maxBytes}`);
  }

  const safeExt = (req.ext ?? (req.contentType === 'image/webp' ? 'webp' : 'bin'))
    .replace(/[^a-z0-9]/gi, '')
    .toLowerCase()
    .slice(0, 6) || 'bin';

  const safeUserId = String(req.userId ?? '')
    .replace(/[^a-zA-Z0-9_-]/g, '')
    .slice(0, 64) || 'anon';
  const nonce = crypto.randomUUID().replace(/-/g, '');
  const { amzDate, dateStamp } = formatAmzDate(now);
  const objectKey = `${rule.prefix}/${dateStamp}/${safeUserId}/${nonce}.${safeExt}`;

  const host = `${env.R2_ACCOUNT_ID}.r2.cloudflarestorage.com`;
  const canonicalUri = `/${env.R2_BUCKET_NAME}/${objectKey}`;
  const expiresInSec = 300;
  const credentialScope = `${dateStamp}/auto/s3/aws4_request`;
  const credential = `${env.R2_ACCESS_KEY_ID}/${credentialScope}`;

  const queryParams = new URLSearchParams({
    'X-Amz-Algorithm': 'AWS4-HMAC-SHA256',
    'X-Amz-Credential': credential,
    'X-Amz-Date': amzDate,
    'X-Amz-Expires': String(expiresInSec),
    'X-Amz-SignedHeaders': 'content-length;content-type;host',
  });
  queryParams.sort();

  const canonicalHeaders =
    `content-length:${req.byteLength}\n` +
    `content-type:${req.contentType.toLowerCase()}\n` +
    `host:${host}\n`;

  const canonicalRequest = [
    'PUT',
    canonicalUri,
    queryParams.toString(),
    canonicalHeaders,
    'content-length;content-type;host',
    'UNSIGNED-PAYLOAD',
  ].join('\n');

  const stringToSign = [
    'AWS4-HMAC-SHA256',
    amzDate,
    credentialScope,
    await sha256Hex(canonicalRequest),
  ].join('\n');

  const kDate = await hmacSha256(new TextEncoder().encode(`AWS4${env.R2_SECRET_ACCESS_KEY}`), dateStamp);
  const kRegion = await hmacSha256(kDate, 'auto');
  const kService = await hmacSha256(kRegion, 's3');
  const kSigning = await hmacSha256(kService, 'aws4_request');
  const signature = toHex(await hmacSha256(kSigning, stringToSign));

  queryParams.set('X-Amz-Signature', signature);

  const uploadUrl = `https://${host}${canonicalUri}?${queryParams.toString()}`;
  const publicUrl = `${env.R2_PUBLIC_CDN_URL.replace(/\/+$/, '')}/${objectKey}`;

  return {
    uploadUrl,
    publicUrl,
    objectKey,
    expiresInSec,
    maxBytes: rule.maxBytes,
  };
}
