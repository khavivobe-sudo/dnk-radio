import assert from 'node:assert/strict';
import test from 'node:test';
import { loadConfig } from '../src/config.ts';
import { requestStarCashout } from '../src/services/v6SuperApp.ts';
import { startTestServer, uniqueEmail } from './helpers.ts';

test('Decree 147 defaults to OFF unless DECREE147_ENFORCE=true and new user with no phone can create room/post and held cashout', async (t) => {
  const defaultProdCfg = loadConfig({
    NODE_ENV: 'production',
    PUBLIC_BASE_URL: 'https://api.dnkradio.app',
    JWT_ACCESS_SECRET: 'prod-access-secret-0123456789abcdef0123456789abcdef',
    JWT_REFRESH_SECRET: 'prod-refresh-secret-0123456789abcdef0123456789abcdef',
    ENABLE_DEV_LOGIN: 'false',
    ADMIN_THUYDUY_PASSWORD: 'ProdPassword123!',
    ADMIN_CHUBOSUA_PASSWORD: 'ProdPassword456!',
    JWT_ADMIN_PORTAL_SECRET: 'prod-admin-portal-jwt-secret-0123456789abcdef',
    ADMIN_PORTAL_TOTP_SECRET: 'KRSXG5CTMVRXEZLUKN2XAZLSKNSWG4TFOQ',
    SMS_PROVIDER: 'twilio',
    TWILIO_ACCOUNT_SID: 'AC123',
    TWILIO_AUTH_TOKEN: 'tok123',
    TWILIO_FROM_NUMBER: '+15551234567',
  });
  assert.equal(defaultProdCfg.decree147Enforce, false);
  assert.equal(defaultProdCfg.requireEmailVerify, false);

  const srv = await startTestServer();
  t.after(() => srv.close());

  const cfgRes = await srv.api<{ features?: { decree147?: boolean; requireEmailVerify?: boolean } }>('GET', '/api/v1/config');
  assert.equal(cfgRes.status, 200);
  assert.equal(cfgRes.body.features?.decree147, false);
  assert.equal(cfgRes.body.features?.requireEmailVerify, false);

  const user = await srv.devLogin(uniqueEmail('nophone'));
  const roomRes = await srv.api<{ id: string }>('POST', '/api/v1/rooms', {
    token: user.accessToken,
    body: { title: 'No Phone Room', genre: 'chill' },
  });
  assert.equal(roomRes.status, 200);

  const postRes = await srv.api('POST', '/api/v1/posts', {
    token: user.accessToken,
    body: { content: 'Bài đăng không cần OTP SĐT khi tạm tắt NĐ147' },
  });
  assert.equal(postRes.status, 200);

  // Cashout without KYC works when decree147Enforce=false, and first/large cashout enters 'held' status
  await srv.runtime.db.run('UPDATE users SET stars = 25000 WHERE id = ?', [user.user.id]);
  const userRow = await srv.runtime.db.one<any>('SELECT * FROM users WHERE id = ?', [user.user.id]);
  const co = await requestStarCashout(
    srv.runtime.db,
    userRow,
    {
      starsToCashout: 20_000,
      bankCode: 'VCB',
      bankAccountNumber: '0123456789',
      accountHolderName: 'NGUYEN VAN TEST',
      idempotencyKey: 'no_kyc_hold_01',
    },
    srv.runtime.config,
  );
  assert.equal(co.status, 'held');
});
