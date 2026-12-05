import assert from 'node:assert/strict';
import test from 'node:test';
import { isReservedUsername, sanitizeImageUrl, sanitizeText } from '../src/lib/sanitize.ts';
import { LoginThrottle } from '../src/lib/loginThrottle.ts';

const policy = { publicBaseUrl: 'https://dnk-api-production.up.railway.app', isProd: true };

test('sanitizeText strips markup but keeps plain text and emoji', () => {
  assert.equal(sanitizeText('<img src=x onerror=alert(1)>'), '');
  assert.equal(sanitizeText('<b>pwn</b>'), 'pwn');
  assert.equal(sanitizeText('<<b>script>alert(2)</script>'), 'alert(2)');
  assert.equal(sanitizeText('xin chào 🌸 <script>x</script>'), 'xin chào 🌸 x');
  assert.ok(!/[<>]/.test(sanitizeText('a < b > c')));
});

test('sanitizeImageUrl blocks dangerous schemes and foreign hosts', () => {
  for (const bad of ['javascript:alert(1)', 'data:text/html,<script>', 'http://dnk-api-production.up.railway.app/a.png',
    'https://evil.com/a.png', '//evil.com/a.png', 'https://dnk-api-production.up.railway.app@evil.com/a.png', '/uploads/../etc/passwd']) {
    assert.throws(() => sanitizeImageUrl(bad, policy), undefined, bad);
  }
  assert.equal(sanitizeImageUrl('/uploads/a/b.webp', policy), '/uploads/a/b.webp');
  assert.equal(
    sanitizeImageUrl('https://dnk-api-production.up.railway.app/uploads/x.png', policy),
    'https://dnk-api-production.up.railway.app/uploads/x.png',
  );
  assert.equal(sanitizeImageUrl(null, policy), null);
});

test('reserved usernames incl. look-alikes', () => {
  for (const n of ['admin', 'Admin', 'adm1n', 'a_d_m_i_n', 'dnkradio', 'support', 'ｒｏｏｔ', 'thuyduy']) {
    assert.ok(isReservedUsername(n), n);
  }
  assert.ok(!isReservedUsername('lan_anh_99'));
});

test('login throttle: 5/min, lock after 10 fails', () => {
  const t = new LoginThrottle(5, 10);
  for (let i = 0; i < 5; i += 1) assert.ok(t.check('1.1.1.1', 'bob').allowed);
  assert.equal(t.check('1.1.1.1', 'bob').allowed, false);
  const t2 = new LoginThrottle(100, 10);
  for (let i = 0; i < 10; i += 1) t2.fail('2.2.2.2', 'eve');
  const v = t2.check('2.2.2.2', 'eve');
  assert.equal(v.allowed, false);
  assert.equal(v.reason, 'locked');
  assert.ok(v.retryAfterSec > 800);
});
