/**
 * Password hashing — scrypt N=16384,r=8,p=1, 16-byte random salt per user,
 * stored as `scrypt$N$r$p$saltHex$hashHex`, verified in constant time.
 */
import { randomBytes, scrypt as scryptCb, timingSafeEqual } from 'node:crypto';
import { badRequest } from './errors.ts';

const N = 16384;
const R = 8;
const P = 1;
const KEY_LEN = 64;
const SALT_BYTES = 16;

function scryptAsync(password: string, salt: Buffer, keylen: number, opts: { N: number; r: number; p: number }): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    scryptCb(password, salt, keylen, { ...opts, maxmem: 128 * 1024 * 1024 }, (err, key) => {
      if (err) reject(err);
      else resolve(key as Buffer);
    });
  });
}

export async function hashPassword(password: string): Promise<string> {
  const salt = randomBytes(SALT_BYTES);
  const hash = await scryptAsync(password, salt, KEY_LEN, { N, r: R, p: P });
  return `scrypt$${N}$${R}$${P}$${salt.toString('hex')}$${hash.toString('hex')}`;
}

export async function verifyPassword(password: string, stored: string | null | undefined): Promise<boolean> {
  if (!stored) return false;
  const parts = stored.split('$');
  if (parts.length !== 6 || parts[0] !== 'scrypt') return false;
  const n = Number(parts[1]);
  const r = Number(parts[2]);
  const p = Number(parts[3]);
  if (!Number.isInteger(n) || !Number.isInteger(r) || !Number.isInteger(p)) return false;
  const salt = Buffer.from(parts[4], 'hex');
  const expected = Buffer.from(parts[5], 'hex');
  if (salt.length === 0 || expected.length === 0) return false;
  try {
    const actual = await scryptAsync(password, salt, expected.length, { N: n, r, p });
    return actual.length === expected.length && timingSafeEqual(actual, expected);
  } catch {
    return false;
  }
}

const COMMON_PASSWORDS = new Set([
  '1234567890',
  'password123',
  'qwertyuiop',
  'abcdef1234',
  'matkhau123',
  '0123456789',
  'iloveyou12',
  'admin12345',
  'password1234',
  '123456789012',
]);

/** Password policy: 10+ chars & not a common leaked password. Returns the password for chaining. */
export function assertPasswordStrength(password: unknown): string {
  if (typeof password !== 'string' || password.length < 10) {
    throw badRequest('Mật khẩu phải có ít nhất 10 ký tự', {
      fields: { newPassword: 'Mật khẩu phải có ít nhất 10 ký tự' },
    });
  }
  if (password.length > 200) throw badRequest('Mật khẩu quá dài');
  if (COMMON_PASSWORDS.has(password.trim().toLowerCase())) {
    throw badRequest('Mật khẩu quá phổ biến, vui lòng chọn mật khẩu mạnh hơn');
  }
  return password;
}
