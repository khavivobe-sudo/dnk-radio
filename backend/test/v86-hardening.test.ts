import assert from 'node:assert/strict';
import test from 'node:test';
import { Logger } from '../src/lib/logger.ts';
import { assertPasswordStrength } from '../src/lib/password.ts';
import { resetAccountLockoutsForTest } from '../src/services/auth.ts';
import { getConfig } from '../src/config.ts';
import { maxUploadBytesFor } from '../src/services/media.ts';
import { startTestServer, uniqueEmail } from './helpers.ts';

test('7.8 Logger redacts authorization, token, secret, and nested headers.authorization', () => {
  const chunks: string[] = [];
  const origWrite = process.stdout.write.bind(process.stdout);
  process.stdout.write = ((chunk: unknown) => {
    chunks.push(String(chunk));
    return true;
  }) as typeof process.stdout.write;
  try {
    const log = new Logger('info');
    log.info('auth_probe', {
      authorization: 'Bearer secret-jwt',
      token: 'tok_123',
      headers: { authorization: 'Bearer hidden', host: 'app.dunukha.store' },
    });
  } finally {
    process.stdout.write = origWrite;
  }
  const printed = chunks.join('');
  assert.ok(!printed.includes('secret-jwt'), 'secret bearer must not appear in log');
  assert.ok(!printed.includes('tok_123'), 'token must be redacted');
  assert.ok(!printed.includes('Bearer hidden'), 'nested header authorization must be redacted');
  assert.ok(printed.includes('[REDACTED]'));
  assert.ok(printed.includes('app.dunukha.store'));
});

test('3.4 Password policy enforces >= 10 characters and rejects common leaked passwords', () => {
  assert.throws(() => assertPasswordStrength('Short123!'), /10/);
  assert.throws(() => assertPasswordStrength('password123'), /phổ biến/);
  assert.equal(assertPasswordStrength('DnkRadio@2026!'), 'DnkRadio@2026!');
});

test('3.3 Account lockout & 7.7 /.well-known/security.txt', async (t) => {
  resetAccountLockoutsForTest();
  const srv = await startTestServer({
    env: { ACCOUNT_LOCKOUT_THRESHOLD: '3' },
  });
  t.after(async () => {
    resetAccountLockoutsForTest();
    await srv.close();
  });

  // 7.7 security.txt
  const secTxt = await srv.fetchRaw('/.well-known/security.txt');
  assert.equal(secTxt.status, 200);
  const txtBody = await secTxt.text();
  assert.ok(txtBody.includes('Contact: mailto:dev@dunukha.store'));

  // 3.3 Register via password route, fail 3 times -> 4th correct attempt locked with 429
  const email = uniqueEmail('lockout');
  const reg = await srv.api('POST', '/api/v1/auth/register', {
    body: {
      email,
      password: 'StrongLockoutPass@2026',
      displayName: 'Lockout User',
      deviceId: 'dev-lock-001',
    },
  });
  assert.equal(reg.status, 200);

  for (let i = 0; i < 3; i++) {
    const bad = await srv.api('POST', '/api/v1/auth/login', {
      body: { identifier: email, password: 'WrongPassword@2026', deviceId: 'dev-lock-001' },
    });
    assert.equal(bad.status, 401);
  }

  const locked = await srv.api('POST', '/api/v1/auth/login', {
    body: { identifier: email, password: 'StrongLockoutPass@2026', deviceId: 'dev-lock-001' },
  });
  assert.equal(locked.status, 429);
});

test('5-minute post/DM audio uploads use 15MB ceiling while post images stay capped at 6MB', () => {
  const cfg = getConfig();
  assert.equal(maxUploadBytesFor(cfg, 'post', 'audio/mp4'), Math.max(cfg.maxUploadMb, cfg.maxMusicUploadMb) * 1024 * 1024);
  assert.equal(maxUploadBytesFor(cfg, 'dm', 'audio/webm'), Math.max(cfg.maxUploadMb, cfg.maxMusicUploadMb) * 1024 * 1024);
  assert.equal(maxUploadBytesFor(cfg, 'post', 'image/jpeg'), cfg.maxUploadMb * 1024 * 1024);
});
