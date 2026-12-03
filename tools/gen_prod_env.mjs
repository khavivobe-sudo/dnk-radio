#!/usr/bin/env node
/**
 * Generate the production environment block for Railway.
 *
 * ## Why this exists
 *
 * The single most common way a project like this gets compromised is a strong
 * server deployed with the *example* secrets: a JWT signing key that is printed in
 * the documentation, and an admin password that is in every copy of the repo.
 * Anyone who reads the source can forge an admin token.
 *
 * This script generates cryptographically random values and prints a block you
 * paste into Railway's variable editor. Nothing is written to disk — copying a
 * generated secret into a file is how it ends up committed by accident.
 *
 * ## Usage
 *
 *   node tools/gen_prod_env.mjs
 *   node tools/gen_prod_env.mjs --url=https://myapp.up.railway.app
 */
import { randomBytes } from 'node:crypto';

const url = process.argv.find((a) => a.startsWith('--url='))?.slice(6) ?? '';

/** 32 random bytes as hex: 64 characters, ~256 bits of entropy. */
const secret = () => randomBytes(32).toString('hex');

/**
 * Password that satisfies the 12-character minimum while staying typable on a
 * phone keyboard: mixed case and digits, no ambiguous glyphs (O/0, l/1) because a
 * support call about "I can't log in" is a real cost.
 */
function password() {
  const upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
  const lower = 'abcdefghijkmnopqrstuvwxyz';
  const digits = '23456789';
  const sym = '!@#$%^&*-_=+';
  const pick = (s) => s[randomBytes(1)[0] % s.length];
  let out = pick(upper) + pick(lower) + pick(digits) + pick(sym);
  const all = upper + lower + digits + sym;
  while (out.length < 20) out += pick(all);
  // Shuffle so the guaranteed classes are not always in the first four positions.
  return out
    .split('')
    .sort(() => randomBytes(1)[0] - 128)
    .join('');
}

const accessSecret = secret();
const refreshSecret = secret();
const adminThuyDuy = password();
const adminChuBoSua = password();

const lines = [
  '# ==========================================================================',
  '# DNK Radio — production environment',
  '# Generated ' + new Date().toISOString(),
  '#',
  '# PASTE THIS INTO: Railway -> service -> Variables -> Raw Editor',
  '#',
  '# These are real secrets. Do not commit this output, do not paste it into a',
  '# chat, and rotate any value you think may have leaked.',
  '# ==========================================================================',
  '',
  'NODE_ENV=production',
  'PORT=8080',
  'HOST=0.0.0.0',
  '',
  '# ---- database (Railway injects the real value)',
  'DB_DRIVER=postgres',
  'DATABASE_URL=${{Postgres.DATABASE_URL}}',
  '',
  '# ---- signing keys (rotating these signs every session out)',
  'JWT_ACCESS_SECRET=' + accessSecret,
  'JWT_REFRESH_SECRET=' + refreshSecret,
  '',
  '# ---- admin portal: JWTs for the separate Cloudflare-Access-gated portal,',
  '# and the TOTP seed that protects superadmin-only screens. Both are required',
  '# in production — the server refuses to boot without them.',
  'JWT_ADMIN_PORTAL_SECRET=' + secret(),
  'ADMIN_PORTAL_TOTP_SECRET=' + secret(),
  '',
  '# ---- superadmin accounts, seeded at first boot',
  '# Save these in a password manager NOW; they are not shown again.',
  'ADMIN_THUYDUY_PASSWORD=' + adminThuyDuy,
  'ADMIN_CHUBOSUA_PASSWORD=' + adminChuBoSua,
  '',
  '# ---- hard-off in production (the server refuses to boot if dev-login is on)',
  'ENABLE_DEV_LOGIN=false',
  'OTP_DEV_MODE=false',
  '',
  '# ---- CORS: set to your exact origin after the domain exists',
  'CORS_ORIGIN=' + (url || 'https://CHANGE-ME.up.railway.app'),
  '',
  '# ---- static assets baked into the image',
  'SERVE_WEB=true',
  'SERVE_WEB_DIR=/app/web',
  'GIFT_ASSETS_DIR=/app/gift-assets',
  '',
  '# ---- real rate limits (the dev values are for local testing only)',
  'RATE_LIMIT_RPM=120',
  'RATE_LIMIT_AUTH_RPM=10',
  'RATE_LIMIT_LOGIN_RPM=30',
  'RATE_LIMIT_WRITE_RPM=60',
  'RATE_LIMIT_CHAT_RPM=120',
  'RATE_LIMIT_OTP_RPM=5',
  '',
  '# ---- Google OAuth (leave empty to use email/password only)',
  'GOOGLE_CLIENT_ID=',
  'GOOGLE_SERVER_CLIENT_ID=',
  '',
];

console.log(lines.join('\n'));

console.log('');
console.log('='.repeat(74));
console.log('  ADMIN CREDENTIALS — save these now, they are not shown again');
console.log('='.repeat(74));
console.log(`  thuyduy  /  ${adminThuyDuy}`);
console.log(`  chubosua /  ${adminChuBoSua}`);
console.log('='.repeat(74));
console.log('');
if (!url) {
  console.log('Next: create the Railway domain, then re-run with');
  console.log('  --url=https://<your-app>.up.railway.app');
  console.log('so CORS_ORIGIN is correct on the first deploy.');
}