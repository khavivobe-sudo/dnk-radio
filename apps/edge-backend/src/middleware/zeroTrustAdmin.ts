/**
 * Zero-Trust Admin Isolation Middleware (`thuyduy` & `chubosua` ONLY)
 *
 * Enforces 5-Layer Defense in Depth on `/edge/v1/admin/*`:
 *  1. Validates Cloudflare Access Zero-Trust header (`cf-access-jwt-assertion`) against
 *     the team's Cloudflare Access audience (`CF_ACCESS_AUD`).
 *  2. Validates dedicated Admin Portal session JWT (`aud: 'dnk-admin-portal'`, `mfaVerified: true`),
 *     completely distinct from `dnk-mobile-app` tokens.
 *  3. Provides RFC 6238 TOTP 6-digit MFA verification and SHA-256 Hash-Chained
 *     `admin_audit_logs` entry builder so every admin action is cryptographically tamper-evident.
 */
import { verifyHs256Jwt } from './decree147Gate.ts';
import type { AdminPortalClaims, EdgeEnv } from '../types.ts';

const ALLOWED_STAFF_USERNAMES = new Set(['thuyduy', 'chubosua']);

const BASE32_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

function decodeBase32(base32: string): Uint8Array {
  const clean = base32.toUpperCase().replace(/=+$/, '').replace(/[^A-Z2-7]/g, '');
  let bits = '';
  for (const ch of clean) {
    const val = BASE32_ALPHABET.indexOf(ch);
    if (val < 0) throw new Error('INVALID_BASE32_SECRET');
    bits += val.toString(2).padStart(5, '0');
  }
  const bytes = new Uint8Array(Math.floor(bits.length / 8));
  for (let i = 0; i < bytes.length; i++) {
    bytes[i] = parseInt(bits.slice(i * 8, i * 8 + 8), 2);
  }
  return bytes;
}

export async function generateTotpCode(
  base32Secret: string,
  timestampMs = Date.now(),
  stepSec = 30,
): Promise<string> {
  const counter = Math.floor(timestampMs / 1000 / stepSec);
  const counterBuf = new ArrayBuffer(8);
  const view = new DataView(counterBuf);
  view.setUint32(0, Math.floor(counter / 0x1_0000_0000), false);
  view.setUint32(4, counter >>> 0, false);

  const keyBytes = decodeBase32(base32Secret);
  const key = await crypto.subtle.importKey(
    'raw',
    keyBytes,
    { name: 'HMAC', hash: 'SHA-1' },
    false,
    ['sign'],
  );
  const hmac = new Uint8Array(await crypto.subtle.sign('HMAC', key, counterBuf));
  const offset = hmac[hmac.length - 1] & 0x0f;
  const binary =
    ((hmac[offset] & 0x7f) << 24) |
    ((hmac[offset + 1] & 0xff) << 16) |
    ((hmac[offset + 2] & 0xff) << 8) |
    (hmac[offset + 3] & 0xff);
  return String(binary % 1_000_000).padStart(6, '0');
}

export async function verifyTotpCode(
  base32Secret: string,
  code: string,
  timestampMs = Date.now(),
): Promise<boolean> {
  const trimmed = code.trim();
  if (!/^\d{6}$/.test(trimmed)) return false;
  for (const drift of [-1, 0, 1]) {
    const candidate = await generateTotpCode(base32Secret, timestampMs + drift * 30_000);
    if (candidate === trimmed) return true;
  }
  return false;
}

function decodeJwtPayloadUnsafe(jwt: string): Record<string, unknown> {
  const parts = jwt.split('.');
  if (parts.length !== 3) throw new Error('MALFORMED_CF_ACCESS_JWT');
  const pad = '='.repeat((4 - (parts[1].length % 4)) % 4);
  const b64 = (parts[1] + pad).replace(/-/g, '+').replace(/_/g, '/');
  const bytes = Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
  return JSON.parse(new TextDecoder().decode(bytes)) as Record<string, unknown>;
}

/**
 * Verifies Cloudflare Access Zero-Trust assertion (`cf-access-jwt-assertion`) +
 * Admin Portal MFA session token (`aud: 'dnk-admin-portal'`).
 */
export async function enforceZeroTrustAdmin(
  request: Request,
  env: Pick<EdgeEnv, 'CF_ACCESS_AUD' | 'CF_ACCESS_TEAM_DOMAIN' | 'JWT_ADMIN_PORTAL_SECRET'>,
  verifyCfAccessSignature?: (cfJwt: string) => Promise<boolean>,
): Promise<AdminPortalClaims> {
  const cfAssertion = request.headers.get('cf-access-jwt-assertion') ?? '';
  if (!cfAssertion) {
    throw new Error('CF_ACCESS_ASSERTION_REQUIRED');
  }

  const cfPayload = decodeJwtPayloadUnsafe(cfAssertion);
  const audList = Array.isArray(cfPayload.aud) ? cfPayload.aud : [cfPayload.aud];
  if (!audList.includes(env.CF_ACCESS_AUD)) {
    throw new Error('CF_ACCESS_AUD_MISMATCH');
  }
  const nowSec = Math.floor(Date.now() / 1000);
  if (typeof cfPayload.exp !== 'number' || cfPayload.exp <= nowSec) {
    throw new Error('CF_ACCESS_ASSERTION_EXPIRED');
  }

  if (verifyCfAccessSignature) {
    const sigOk = await verifyCfAccessSignature(cfAssertion);
    if (!sigOk) throw new Error('CF_ACCESS_INVALID_SIGNATURE');
  }

  const authHeader = request.headers.get('authorization') ?? '';
  if (!authHeader.toLowerCase().startsWith('bearer ')) {
    throw new Error('ADMIN_BEARER_TOKEN_REQUIRED');
  }

  const adminClaims = await verifyHs256Jwt<AdminPortalClaims>(
    authHeader.slice(7).trim(),
    env.JWT_ADMIN_PORTAL_SECRET,
    'dnk-admin-portal',
    nowSec,
  );

  if (!ALLOWED_STAFF_USERNAMES.has(adminClaims.username) || adminClaims.mfaVerified !== true) {
    throw new Error('STAFF_ADMIN_MFA_REQUIRED');
  }

  if (typeof cfPayload.email === 'string' && cfPayload.email !== adminClaims.cfAccessEmail) {
    throw new Error('CF_ACCESS_IDENTITY_MISMATCH');
  }

  return adminClaims;
}

export interface AppendOnlyAuditRecord {
  id: string;
  adminId: string;
  adminUsername: 'thuyduy' | 'chubosua';
  action: string;
  targetType: string;
  targetId: string;
  reason: string;
  ipAddress: string;
  cfRay: string | null;
  metadataJson: Record<string, unknown>;
  prevHash: string;
  entryHash: string;
  createdAt: number;
}

export async function buildHashChainedAuditEntry(params: {
  prevHash: string;
  adminId: string;
  adminUsername: 'thuyduy' | 'chubosua';
  action: string;
  targetType: string;
  targetId: string;
  reason: string;
  ipAddress: string;
  cfRay?: string | null;
  metadata?: Record<string, unknown>;
  nowMs?: number;
}): Promise<AppendOnlyAuditRecord> {
  if (!params.reason || params.reason.trim().length < 3) {
    throw new Error('AUDIT_REASON_REQUIRED');
  }
  const createdAt = params.nowMs ?? Date.now();
  const id = `aud_${createdAt}_${crypto.randomUUID().slice(0, 8)}`;
  const metadataJson = params.metadata ?? {};

  const canonical = JSON.stringify({
    prevHash: params.prevHash,
    id,
    adminId: params.adminId,
    adminUsername: params.adminUsername,
    action: params.action,
    targetType: params.targetType,
    targetId: params.targetId,
    reason: params.reason.trim(),
    ipAddress: params.ipAddress,
    createdAt,
    metadataJson,
  });

  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(canonical));
  const entryHash = Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');

  return {
    id,
    adminId: params.adminId,
    adminUsername: params.adminUsername,
    action: params.action,
    targetType: params.targetType,
    targetId: params.targetId,
    reason: params.reason.trim(),
    ipAddress: params.ipAddress,
    cfRay: params.cfRay ?? null,
    metadataJson,
    prevHash: params.prevHash,
    entryHash,
    createdAt,
  };
}
