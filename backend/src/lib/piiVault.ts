/**
 * Separated PII Envelope Encryption Vault (AES-256-GCM + HKDF-SHA256)
 *
 * Isolates high-sensitivity user & financial identity fields (KYC full name,
 * payout bank account holder & masked number, future identity documents) from
 * raw database dumps. The master `DATA_ENCRYPTION_KEY` lives exclusively in
 * the runtime secret store (Railway Variables), never inside PostgreSQL or git.
 *
 * Every ciphertext carries Additional Authenticated Data (AAD) bound to
 * `<purpose>|<ownerId>` so rows cannot be transplanted across user records even
 * by an attacker with direct SQL access.
 *
 * Backward-compatible: plaintext legacy rows written before vault activation
 * continue to read cleanly while all new writes are encrypted as `enc:v1:...`.
 */
import { createCipheriv, createDecipheriv, createHmac, hkdfSync, randomBytes } from 'node:crypto';
import { getConfig, type Config } from '../config.ts';

const PREFIX = 'enc:v1:';
const HKDF_SALT = Buffer.from('dnk-radio-pii-vault-v1', 'utf8');

export type PiiPurpose = 'pii:kyc' | 'pii:bank' | 'pii:phone';

function resolveMasterKey(cfg?: Pick<Config, 'dataEncryptionKey' | 'jwtRefreshSecret'>): Buffer {
  const effective = cfg ?? getConfig();
  const explicit = (effective.dataEncryptionKey ?? '').trim();
  if (explicit.length >= 32) {
    // Support either 64-char hex or arbitrary high-entropy string
    if (/^[0-9a-f]{64}$/i.test(explicit)) {
      return Buffer.from(explicit, 'hex');
    }
    return Buffer.from(explicit, 'utf8');
  }
  return Buffer.from(`${effective.jwtRefreshSecret}:pii-vault-domain-v1`, 'utf8');
}

function deriveDomainKey(purpose: PiiPurpose, cfg?: Pick<Config, 'dataEncryptionKey' | 'jwtRefreshSecret'>): Buffer {
  const master = resolveMasterKey(cfg);
  return Buffer.from(hkdfSync('sha256', master, HKDF_SALT, Buffer.from(purpose, 'utf8'), 32));
}

export function isEncryptedPii(value: string | null | undefined): boolean {
  return typeof value === 'string' && value.startsWith(PREFIX);
}

/**
 * Encrypts a sensitive string with AES-256-GCM + per-record random 96-bit IV
 * and AAD bound to `purpose|ownerId`.
 */
export function encryptPii(
  plaintext: string,
  purpose: PiiPurpose,
  ownerId: string,
  cfg?: Pick<Config, 'dataEncryptionKey' | 'jwtRefreshSecret'>,
): string {
  const clean = String(plaintext);
  if (clean.startsWith(PREFIX)) return clean;
  const key = deriveDomainKey(purpose, cfg);
  const iv = randomBytes(12);
  const aad = Buffer.from(`${purpose}|${ownerId}`, 'utf8');
  const cipher = createCipheriv('aes-256-gcm', key, iv);
  cipher.setAAD(aad);
  const ciphertext = Buffer.concat([cipher.update(clean, 'utf8'), cipher.final()]);
  const tag = cipher.getAuthTag();
  return `${PREFIX}${iv.toString('base64url')}:${tag.toString('base64url')}:${ciphertext.toString('base64url')}`;
}

/**
 * Transparently decrypts `enc:v1:...` ciphertexts while allowing legacy
 * plaintext rows to pass through without breaking historical records.
 */
export function decryptPii(
  stored: string | null | undefined,
  purpose: PiiPurpose,
  ownerId: string,
  cfg?: Pick<Config, 'dataEncryptionKey' | 'jwtRefreshSecret'>,
): string | null {
  if (stored === null || stored === undefined) return null;
  if (!stored.startsWith(PREFIX)) return stored;
  const parts = stored.slice(PREFIX.length).split(':');
  if (parts.length !== 3) return '[TAMPERED_PII]';
  try {
    const iv = Buffer.from(parts[0], 'base64url');
    const tag = Buffer.from(parts[1], 'base64url');
    const ciphertext = Buffer.from(parts[2], 'base64url');
    if (iv.length !== 12 || tag.length !== 16) return '[TAMPERED_PII]';
    const key = deriveDomainKey(purpose, cfg);
    const aad = Buffer.from(`${purpose}|${ownerId}`, 'utf8');
    const decipher = createDecipheriv('aes-256-gcm', key, iv);
    decipher.setAAD(aad);
    decipher.setAuthTag(tag);
    const plaintext = Buffer.concat([decipher.update(ciphertext), decipher.final()]);
    return plaintext.toString('utf8');
  } catch {
    return '[TAMPERED_PII]';
  }
}

/** Deterministic keyed blind index (HMAC-SHA256) for uniqueness checks without plaintext storage. */
export function blindIndexPii(
  normalizedValue: string,
  purpose: PiiPurpose,
  cfg?: Pick<Config, 'dataEncryptionKey' | 'jwtRefreshSecret'>,
): string {
  const key = deriveDomainKey(purpose, cfg);
  return createHmac('sha256', key).update(normalizedValue.trim().toLowerCase()).digest('hex');
}
