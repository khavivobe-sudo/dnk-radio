import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

import { buildHashChainedAuditEntry } from '../../edge-backend/src/middleware/zeroTrustAdmin.ts';
import { computeRowEconomics, SIGNATURE_3D_GIFTS, verifyAuditHashChain } from '../src/portal-app.js';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const PORTAL_ROOT = path.resolve(HERE, '..');

test('Admin Portal: strict security headers (CSP, HSTS, X-Frame-Options DENY, no-store) are configured', () => {
  const headersText = readFileSync(path.join(PORTAL_ROOT, '_headers'), 'utf8');
  assert.match(headersText, /X-Frame-Options:\s*DENY/);
  assert.match(headersText, /Cache-Control:\s*no-store/);
  assert.match(headersText, /Content-Security-Policy:/);
  assert.match(headersText, /Strict-Transport-Security:/);
});

test('Admin Portal: 15% Small Business Program economics & 5 signature PAG/VAP gifts match specification', () => {
  const econ100k = computeRowEconomics(100_000, 700);
  assert.equal(econ100k.djPayout, 35_000);
  assert.equal(econ100k.net30, 35_000);
  assert.equal(econ100k.net15, 50_000);
  assert.equal(econ100k.pct15, '58.8');
  assert.equal(SIGNATURE_3D_GIFTS.length, 5);
});

test('Admin Portal: client-side SHA-256 hash chain verifier detects tampering immediately', async () => {
  const e1 = await buildHashChainedAuditEntry({
    prevHash: 'GENESIS_HASH',
    adminId: 'staff_admin_thuyduy',
    adminUsername: 'thuyduy',
    action: 'approve_cashout',
    targetType: 'cashout',
    targetId: 'co_1',
    reason: 'KYC 18+ verified',
    ipAddress: '127.0.0.1',
    nowMs: 1000,
  });
  const e2 = await buildHashChainedAuditEntry({
    prevHash: e1.entryHash,
    adminId: 'staff_admin_chubosua',
    adminUsername: 'chubosua',
    action: 'ban_user',
    targetType: 'user',
    targetId: 'u_spam',
    reason: 'Spam link lừa đảo',
    ipAddress: '127.0.0.1',
    nowMs: 2000,
  });

  const validCheck = await verifyAuditHashChain([e1, e2]);
  assert.equal(validCheck.valid, true);
  assert.equal(validCheck.checked, 2);

  // Tamper with reason in e1 -> SHA-256 chain check MUST fail
  const tampered = [{ ...e1, reason: 'Modified reason' }, e2];
  const tamperedCheck = await verifyAuditHashChain(tampered);
  assert.equal(tamperedCheck.valid, false);
  assert.equal(tamperedCheck.brokenAtId, e1.id);
});
