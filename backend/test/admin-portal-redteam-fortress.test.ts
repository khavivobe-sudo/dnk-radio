/**
 * Red-Team vs Blue-Team Adversarial Security Regression Suite
 * DNK Radio Zero-Trust Admin Control Plane v9.0 (Headquarters Fortress)
 *
 * Strictly defensive local automated tests proving every Red-Team attack vector
 * against the admin nerve center is blocked and audited:
 *  1. Stolen Admin JWT replay from another IP -> 401 SESSION_CONTEXT_MISMATCH + auto-revoke JTI + APT strike + audit
 *  2. Stolen Admin JWT replay from another User-Agent -> 401 SESSION_CONTEXT_MISMATCH + auto-revoke JTI
 *  3. Distributed multi-IP botnet brute-force (3 IPs x 4 fails = 12 fails) -> 429 ADMIN_ACCOUNT_UNDER_ATTACK (+ recovery IP exemption)
 *  4. Persistent RFC 6238 §5.2 TOTP replay across restart (clearing in-memory Map still rejected via DB last_totp_step)
 *  5. Per-admin isolated TOTP secrets (ADMIN_THUYDUY_TOTP_SECRET vs ADMIN_CHUBOSUA_TOTP_SECRET)
 *  6. Garbage/non-IP injection into /ip-bans and /unquarantine + attempt to ban recovery allowlist IP -> 400
 *  7. HTTP method/path smuggling headers (X-HTTP-Method-Override / X-Original-URL / X-Rewrite-URL) -> 400 + APT strike
 *  8. Sliding JWT rotation (/auth/refresh revokes old JTI immediately & binds new JTI to IP+UA)
 *  9. Step-Up 6-digit TOTP enforcement on Emergency DEFCON Lockdown & Panic Revoke-All-Sessions
 * 10. DEFCON Lockdown enforcement: freezes positive diamond grants (portal + legacy), freezes cashout approvals, freezes legacy /api/v1/admin/* writes
 * 11. Legacy /api/v1/admin/* write mirroring into immutable SHA-256 admin_audit_logs + >300 audit windowing continuity
 * 12. Force-logout member revokes refresh tokens + SOC Command Center exposes zero secrets & live 12-vector Red-Team matrix
 */
import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { verifyAuditHashChain } from '../../apps/admin-portal/src/portal-app.js';
import {
  ADMIN_SESSION_MAX_AGE_SEC,
  computeContextHash,
  ipBindingKey,
  isTotpStepReplayBlocked,
  resetPortalInMemoryTotpCacheForTest,
  verifyAdminPortalJwt,
} from '../src/routes/adminPortal.ts';
import { extractVerifiedCfRay } from '../src/middleware/edgeOriginGuard.ts';
import {
  appendHashChainedAdminAudit,
  getSecurityCommandCenter,
  runRedTeamSelfDrill,
} from '../src/services/adminPortalService.ts';
import { checkIpQuarantine, recordSecurityStrike, resetIntrusionGuardState } from '../src/services/intrusionGuard.ts';
import { generateNodeTotp } from '../src/services/v6SuperApp.ts';
import { expectOk, startTestServer, uniqueEmail, type TestServer } from './helpers.ts';

const TOTP_THUYDUY = 'JBSWY3DPEHPK3PXP';
const TOTP_CHUBOSUA = 'KRSXG5CTMVRXEZLU';
const PW_THUYDUY = 'ThuyDuy-RedTeam-v9-Strong!';
const PW_CHUBOSUA = 'ChuBoSua-RedTeam-v9-Strong!';
const RECOVERY_IP = '198.51.100.250';
const EDGE_SECRET = 'redteam-edge-origin-secret-0123456789abcdef';

let server: TestServer;

before(async () => {
  process.env.ADMIN_RECOVERY_ALLOWLIST_IPS = RECOVERY_IP;
  server = await startTestServer({
    env: {
      TRUST_PROXY: 'true',
      ADMIN_THUYDUY_PASSWORD: PW_THUYDUY,
      ADMIN_CHUBOSUA_PASSWORD: PW_CHUBOSUA,
      ADMIN_PORTAL_TOTP_SECRET: TOTP_THUYDUY,
      ADMIN_THUYDUY_TOTP_SECRET: TOTP_THUYDUY,
      ADMIN_CHUBOSUA_TOTP_SECRET: TOTP_CHUBOSUA,
      JWT_ADMIN_PORTAL_SECRET: 'redteam-v9-admin-portal-jwt-secret-0123456789abcdef',
      EDGE_ORIGIN_SECRET: EDGE_SECRET,
      DATA_ENCRYPTION_KEY: '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
      DECREE147_ENFORCE: 'false',
    },
  });
});

after(async () => {
  delete process.env.ADMIN_RECOVERY_ALLOWLIST_IPS;
  delete process.env.ENFORCE_TOTP_REPLAY;
  resetIntrusionGuardState();
  await server.close();
});

function edgeHeaders(ip: string, extra: Record<string, string> = {}): Record<string, string> {
  return {
    'x-dnk-edge-origin-proof': EDGE_SECRET,
    'x-dnk-client-ip': ip,
    'x-dnk-cf-ray': '8f1234abcd56-SIN',
    'user-agent': 'DNK-Admin-Browser/9.0',
    ...extra,
  };
}

async function loginAs(
  ip: string,
  opts: { username?: 'thuyduy' | 'chubosua'; password?: string; totpCode?: string; ua?: string } = {},
) {
  const username = opts.username ?? 'thuyduy';
  const password = opts.password ?? (username === 'thuyduy' ? PW_THUYDUY : PW_CHUBOSUA);
  const secret = username === 'thuyduy' ? TOTP_THUYDUY : TOTP_CHUBOSUA;
  return server.api<{ accessToken: string; expiresIn: number; expiresAt: number; sessionJti: string }>('POST', '/api/v1/admin-portal/auth/login', {
    headers: edgeHeaders(ip, opts.ua ? { 'user-agent': opts.ua } : {}),
    body: {
      username,
      password,
      totpCode: opts.totpCode ?? generateNodeTotp(secret),
    },
  });
}

test('RT-1 & RT-2: Stolen Admin JWT replayed from another IP or User-Agent is blocked, auto-revoked permanently & audited', async () => {
  resetIntrusionGuardState();
  const founderIp = '198.51.100.11';
  const thiefIp = '203.0.113.200';

  const login1 = expectOk(await loginAs(founderIp), 'founder login 1');
  // Legit call from exact bound IP + UA succeeds
  const okOverview = expectOk(
    await server.api('GET', '/api/v1/admin-portal/overview', {
      token: login1.accessToken,
      headers: edgeHeaders(founderIp),
    }),
    'legit overview',
  );
  assert.ok(okOverview.activeAdminSessionsCount >= 1);

  // Red-Team Attack 1: Replay stolen JWT from thiefIp -> 401 SESSION_CONTEXT_MISMATCH
  const replayOtherIp = await server.api<{ error: { code: string } }>('GET', '/api/v1/admin-portal/overview', {
    token: login1.accessToken,
    headers: edgeHeaders(thiefIp),
  });
  assert.equal(replayOtherIp.status, 401);
  assert.equal(replayOtherIp.body.error.code, 'SESSION_CONTEXT_MISMATCH');

  // Auto-revocation proof: even original founderIp is NOW rejected because compromised JTI was permanently revoked!
  const afterHijack = await server.api('GET', '/api/v1/admin-portal/overview', {
    token: login1.accessToken,
    headers: edgeHeaders(founderIp),
  });
  assert.equal(afterHijack.status, 401, 'Compromised JTI must stay revoked permanently after hijack attempt');

  // Red-Team Attack 2: Same IP, different User-Agent (headless script stealing token) -> 401 SESSION_CONTEXT_MISMATCH + auto-revoke
  const login2 = expectOk(await loginAs(founderIp), 'founder login 2');
  const replayOtherUa = await server.api<{ error: { code: string } }>('GET', '/api/v1/admin-portal/overview', {
    token: login2.accessToken,
    headers: edgeHeaders(founderIp, { 'user-agent': 'python-requests/2.32.0' }),
  });
  assert.equal(replayOtherUa.status, 401);
  assert.equal(replayOtherUa.body.error.code, 'SESSION_CONTEXT_MISMATCH');

  const afterUaHijack = await server.api('GET', '/api/v1/admin-portal/overview', {
    token: login2.accessToken,
    headers: edgeHeaders(founderIp),
  });
  assert.equal(afterUaHijack.status, 401);
});

test('RT-3: Distributed multi-IP botnet brute-force (3 IPs x 4 fails = 12) triggers 429 ADMIN_ACCOUNT_UNDER_ATTACK while Recovery IP remains exempt', async () => {
  resetIntrusionGuardState();
  const botIps = ['203.0.113.10', '203.0.113.11', '203.0.113.12'];

  // Each bot IP sends 4 bad tries (below the 5-fail single-IP permanent ban!) -> total 12 failures across 3 IPs
  for (const botIp of botIps) {
    for (let i = 0; i < 4; i++) {
      const r = await loginAs(botIp, { username: 'chubosua', password: `wrong-bot-pw-${i}` });
      assert.equal(r.status, 401, `bot ${botIp} attempt ${i + 1} should be 401`);
    }
  }

  // Fresh 4th bot IP tries chubosua -> immediately blocked 429 ADMIN_ACCOUNT_UNDER_ATTACK!
  const fourthBot = await loginAs('203.0.113.13', { username: 'chubosua' });
  assert.equal(fourthBot.status, 429);
  assert.equal((fourthBot.body as { error?: { code?: string } })?.error?.code, 'ADMIN_ACCOUNT_UNDER_ATTACK');

  // Founder on ADMIN_RECOVERY_ALLOWLIST_IPS can STILL authenticate cleanly using chubosua's isolated TOTP secret!
  const wrongTotpCrossAdmin = await loginAs(RECOVERY_IP, {
    username: 'chubosua',
    totpCode: generateNodeTotp(TOTP_THUYDUY),
  });
  assert.equal(wrongTotpCrossAdmin.status, 401, 'thuyduy TOTP secret must NOT authenticate chubosua when separated');

  const recoveryOk = expectOk(await loginAs(RECOVERY_IP, { username: 'chubosua' }), 'recovery IP login');
  assert.ok(recoveryOk.accessToken);

  // Clean synthetic bot failure rows so subsequent tests in this file can log in as chubosua cleanly
  await server.runtime.db.run("DELETE FROM admin_login_failures WHERE username = 'chubosua'");
});

test('RT-4: Persistent RFC 6238 §5.2 TOTP replay is blocked even after clearing in-memory cache (DB last_totp_step survives restart)', async () => {
  resetIntrusionGuardState();
  resetPortalInMemoryTotpCacheForTest();
  await server.runtime.db.run("UPDATE staff_admins SET last_totp_step = NULL WHERE username = 'thuyduy'");
  process.env.ENFORCE_TOTP_REPLAY = 'true';
  try {
    const adminIp = '198.51.100.33';
    const currentCode = generateNodeTotp(TOTP_THUYDUY);
    const first = expectOk(await loginAs(adminIp, { username: 'thuyduy', totpCode: currentCode }), 'first TOTP use');
    assert.ok(first.accessToken);

    // Simulate container restart by wiping in-memory usedTotpSteps Map
    resetPortalInMemoryTotpCacheForTest();

    // Replaying the exact same 6-digit TOTP code MUST STILL FAIL via DB staff_admins.last_totp_step!
    const replay = await loginAs(adminIp, { username: 'thuyduy', totpCode: currentCode });
    assert.equal(replay.status, 401, 'Replayed TOTP code must be rejected via persistent DB last_totp_step');
  } finally {
    delete process.env.ENFORCE_TOTP_REPLAY;
    resetPortalInMemoryTotpCacheForTest();
    await server.runtime.db.run("UPDATE staff_admins SET last_totp_step = NULL WHERE username = 'thuyduy'");
  }
});

test('RT-5 & RT-6: Invalid/garbage IP injection, banning Recovery IP, and HTTP method/URL smuggling headers are blocked', async () => {
  resetIntrusionGuardState();
  const adminIp = '198.51.100.44';
  const session = expectOk(await loginAs(adminIp), 'admin login');

  // Garbage IP payloads into /ip-bans and /unquarantine -> 400
  for (const badIp of ['not-an-ip', '127.0.0.1/24', '<script>alert(1)</script>', '999.999.999.999']) {
    const r1 = await server.api('POST', '/api/v1/admin-portal/ip-bans', {
      token: session.accessToken,
      headers: edgeHeaders(adminIp),
      body: { ip: badIp, reason: 'Red-team invalid IP test' },
    });
    assert.equal(r1.status, 400, `Expected 400 for invalid ban IP: ${badIp}`);

    const r2 = await server.api('POST', '/api/v1/admin-portal/security-fortress/unquarantine', {
      token: session.accessToken,
      headers: edgeHeaders(adminIp),
      body: { ip: badIp, reason: 'Red-team invalid unquarantine IP test' },
    });
    assert.equal(r2.status, 400, `Expected 400 for invalid unquarantine IP: ${badIp}`);
  }

  // Attempting to ban Recovery Allowlist IP -> 400
  const banRecovery = await server.api('POST', '/api/v1/admin-portal/ip-bans', {
    token: session.accessToken,
    headers: edgeHeaders(adminIp),
    body: { ip: RECOVERY_IP, reason: 'Attempt to lock out recovery IP' },
  });
  assert.equal(banRecovery.status, 400);

  // HTTP verb / URL override header smuggling -> 400 HEADER_SMUGGLING_BLOCKED
  for (const [hdrName, hdrVal] of [
    ['x-http-method-override', 'DELETE'],
    ['x-method-override', 'POST'],
    ['x-original-url', '/api/v1/admin-portal/overview'],
    ['x-rewrite-url', '/api/v1/admin-portal/audit-logs'],
  ]) {
    const smuggled = await server.api<{ error: { code: string } }>('GET', '/api/v1/admin-portal/overview', {
      token: session.accessToken,
      headers: edgeHeaders('198.51.100.45', { [hdrName]: hdrVal }),
    });
    assert.equal(smuggled.status, 400, `Expected 400 for smuggling header ${hdrName}`);
    assert.equal(smuggled.body.error.code, 'HEADER_SMUGGLING_BLOCKED');
  }
});

test('RT-7, RT-8 & RT-9: Sliding JWT rotation, Step-Up TOTP Panic Revoke-All & DEFCON Emergency Lockdown enforcement', async () => {
  resetIntrusionGuardState();
  const ipA = '198.51.100.51';
  const ipB = '198.51.100.52';

  const sessA1 = expectOk(await loginAs(ipA, { username: 'thuyduy' }), 'session A1');
  const sessB = expectOk(await loginAs(ipB, { username: 'chubosua' }), 'session B');

  // Sliding refresh rotates token & immediately revokes old JTI
  const sessA2 = expectOk(
    await server.api<{ accessToken: string; sessionJti: string }>('POST', '/api/v1/admin-portal/auth/refresh', {
      token: sessA1.accessToken,
      headers: edgeHeaders(ipA),
      body: {},
    }),
    'rotate session A',
  );
  assert.notEqual(sessA2.sessionJti, sessA1.sessionJti);

  const oldTokenRejected = await server.api('GET', '/api/v1/admin-portal/overview', {
    token: sessA1.accessToken,
    headers: edgeHeaders(ipA),
  });
  assert.equal(oldTokenRejected.status, 401, 'Rotated-out JTI must be revoked immediately');

  // Step-Up TOTP MUST reject wrong 6-digit code on Panic Revoke-All
  const badPanic = await server.api<{ error: { code: string } }>('POST', '/api/v1/admin-portal/security/sessions/revoke-all', {
    token: sessA2.accessToken,
    headers: edgeHeaders(ipA),
    body: { totpCode: '000000', reason: 'Wrong step-up test', includeSelf: false },
  });
  assert.equal(badPanic.status, 403);
  assert.equal(badPanic.body.error.code, 'STEP_UP_MFA_FAILED');

  // Valid Step-Up TOTP Panic Revoke-All kills sibling sessB while preserving sessA2
  const okPanic = expectOk(
    await server.api<{ ok: boolean; revokedCount: number }>('POST', '/api/v1/admin-portal/security/sessions/revoke-all', {
      token: sessA2.accessToken,
      headers: edgeHeaders(ipA),
      body: { totpCode: generateNodeTotp(TOTP_THUYDUY), reason: 'Red-team panic test', includeSelf: false },
    }),
    'panic revoke all',
  );
  assert.ok(okPanic.revokedCount >= 1);

  const sessBRevoked = await server.api('GET', '/api/v1/admin-portal/overview', {
    token: sessB.accessToken,
    headers: edgeHeaders(ipB),
  });
  assert.equal(sessBRevoked.status, 401, 'Sibling admin session must be revoked immediately by Panic Kill-Switch');

  // Direct-to-origin without Edge Proof MUST fail closed (403 ORIGIN_DIRECT_ACCESS_DENIED)
  const bypassRes = await server.api<{ error: { code: string } }>('POST', '/api/v1/auth/dev-login', {
    body: { email: uniqueEmail('bypass.probe'), displayName: 'Bypass Probe' },
  });
  assert.equal(bypassRes.status, 403);
  assert.equal(bypassRes.body.error.code, 'ORIGIN_DIRECT_ACCESS_DENIED');

  // Enable DEFCON Emergency Lockdown with Step-Up TOTP (create target user cleanly via Edge headers)
  const targetUser = expectOk(
    await server.api<{ user: { id: string }; accessToken: string; refreshToken: string }>('POST', '/api/v1/auth/dev-login', {
      headers: edgeHeaders(ipA),
      body: { email: uniqueEmail('defcon.target'), displayName: 'DEFCON Target', deviceId: 'dev-defcon-target' },
    }),
    'create defcon target user',
  );
  const badLockdown = await server.api('POST', '/api/v1/admin-portal/security/lockdown', {
    token: sessA2.accessToken,
    headers: edgeHeaders(ipA),
    body: {
      totpCode: '111111',
      freezeDiamondGrants: true,
      freezeCashouts: true,
      freezeLegacyAdminWrites: true,
      reason: 'Wrong TOTP lockdown test',
    },
  });
  assert.equal(badLockdown.status, 403);
  // Reset in-memory strike counter so we test DEFCON behavior without ipA hitting quarantine from the two intentional bad TOTP tests above
  resetIntrusionGuardState();

  expectOk(
    await server.api('POST', '/api/v1/admin-portal/security/lockdown', {
      token: sessA2.accessToken,
      headers: edgeHeaders(ipA),
      body: {
        totpCode: generateNodeTotp(TOTP_THUYDUY),
        freezeDiamondGrants: true,
        freezeCashouts: true,
        freezeLegacyAdminWrites: true,
        reason: 'Red-team incident freeze simulation',
      },
    }),
    'arm DEFCON lockdown',
  );

  // Positive diamond grant from Admin Portal MUST be blocked with 503 EMERGENCY_LOCKDOWN_ACTIVE
  const frozenGrant = await server.api<{ error: { code: string } }>(
    'POST',
    `/api/v1/admin-portal/members/${targetUser.user.id}/diamonds`,
    {
      token: sessA2.accessToken,
      headers: edgeHeaders(ipA),
      body: { amount: 100, reason: 'Should be blocked during DEFCON' },
    },
  );
  assert.equal(frozenGrant.status, 503);
  assert.equal(frozenGrant.body.error.code, 'EMERGENCY_LOCKDOWN_ACTIVE');

  // Legacy /api/v1/admin/* write from superadmin mobile JWT MUST be blocked with 503 EMERGENCY_LOCKDOWN_ACTIVE
  const legacyLogin = expectOk(
    await server.api<{ accessToken: string }>('POST', '/api/v1/auth/login', {
      headers: edgeHeaders(ipA),
      body: { identifier: 'thuyduy', password: PW_THUYDUY, deviceId: 'dev-redteam-legacy' },
    }),
    'legacy admin login',
  );
  const frozenLegacyWrite = await server.api<{ error: { code: string } }>(
    'POST',
    `/api/v1/admin/users/${targetUser.user.id}/diamonds`,
    {
      token: legacyLogin.accessToken,
      headers: edgeHeaders(ipA),
      body: { amount: 50, note: 'Should be blocked by DEFCON' },
    },
  );
  assert.equal(frozenLegacyWrite.status, 503);
  assert.equal(frozenLegacyWrite.body.error.code, 'EMERGENCY_LOCKDOWN_ACTIVE');

  // Lift DEFCON Lockdown -> grants & legacy mirroring resume cleanly
  expectOk(
    await server.api('POST', '/api/v1/admin-portal/security/lockdown', {
      token: sessA2.accessToken,
      headers: edgeHeaders(ipA),
      body: {
        totpCode: generateNodeTotp(TOTP_THUYDUY),
        freezeDiamondGrants: false,
        freezeCashouts: false,
        freezeLegacyAdminWrites: false,
        reason: 'Incident resolved, lifting DEFCON',
      },
    }),
    'lift DEFCON lockdown',
  );

  // Legacy /api/v1/admin/users/:id/diamonds now succeeds AND mirrors into immutable SHA-256 admin_audit_logs!
  expectOk(
    await server.api('POST', `/api/v1/admin/users/${targetUser.user.id}/diamonds`, {
      token: legacyLogin.accessToken,
      headers: edgeHeaders(ipA),
      body: { amount: 75, note: 'Post-DEFCON mirrored grant' },
    }),
    'legacy grant after DEFCON lifted',
  );

  // Force-logout target user -> revokes refresh tokens & logs audit
  const fl = expectOk(
    await server.api<{ ok: boolean; revokedTokens: number }>(
      'POST',
      `/api/v1/admin-portal/members/${targetUser.user.id}/force-logout`,
      {
        token: sessA2.accessToken,
        headers: edgeHeaders(ipA),
        body: { reason: 'Red-team force logout verification' },
      },
    ),
    'force logout member',
  );
  assert.equal(fl.ok, true);
  assert.ok(fl.revokedTokens >= 1);

  const targetRefreshBlocked = await server.api('POST', '/api/v1/auth/refresh', {
    headers: edgeHeaders(ipA),
    body: { refreshToken: targetUser.refreshToken },
  });
  assert.equal(targetRefreshBlocked.status, 401, 'Force-logged-out user refresh token must be revoked');
});

test('RT-10 & RT-11: SOC Command Center exposes zero secrets, live 12-vector Red-Team matrix, cf_ray capture & latest-window audit chain continuity', async () => {
  resetIntrusionGuardState();
  const adminIp = '198.51.100.61';
  const session = expectOk(await loginAs(adminIp, { username: 'thuyduy' }), 'soc login');

  // SOC Command Center
  const soc = expectOk(
    await server.api<{
      posture: { score: number; totalChecks: number; auditChainOk: boolean; ledgerBalanced: boolean };
      defenseMatrix: Array<{ id: string; status: string }>;
      activeSessions: Array<{ jti: string; isCurrent: boolean; cfRay: string | null }>;
      staffAdmins: Array<Record<string, unknown>>;
    }>('GET', '/api/v1/admin-portal/security/command-center', {
      token: session.accessToken,
      headers: edgeHeaders(adminIp),
    }),
    'soc command center',
  );

  assert.ok(soc.posture.score >= 70 && soc.posture.score <= 100);
  assert.equal(soc.posture.totalChecks, 13);
  assert.equal(soc.defenseMatrix.length, 13);
  const hostIso = soc.defenseMatrix.find((item) => item.id === 'rt-host-isolation');
  assert.ok(hostIso, 'defenseMatrix must include 13th vector rt-host-isolation');
  assert.equal(hostIso.status, 'alert', 'SERVE_ADMIN_PORTAL=true default must surface alert on rt-host-isolation');

  const isolatedSoc = (await getSecurityCommandCenter(
    server.runtime.db,
    { ...server.runtime.config, serveAdminPortal: false },
    session.sessionJti,
  )) as { defenseMatrix: Array<{ id: string; status: string }> };
  const hostIsoArmed = isolatedSoc.defenseMatrix.find((item) => item.id === 'rt-host-isolation');
  assert.equal(hostIsoArmed?.status, 'armed', 'SERVE_ADMIN_PORTAL=false must arm rt-host-isolation');

  assert.equal(soc.posture.auditChainOk, true);
  assert.equal(soc.posture.ledgerBalanced, true);
  assert.ok(soc.activeSessions.some((s) => s.jti === session.sessionJti && s.isCurrent && s.cfRay === '8f1234abcd56-SIN'));

  // Zero-secret leakage check across entire serialized SOC JSON payload
  const socJson = JSON.stringify(soc);
  assert.ok(!socJson.includes(TOTP_THUYDUY), 'TOTP secret must NEVER appear in SOC response');
  assert.ok(!socJson.includes(TOTP_CHUBOSUA), 'TOTP secret must NEVER appear in SOC response');
  assert.ok(!socJson.includes('password_hash'), 'password_hash must NEVER appear in SOC response');
  assert.ok(!socJson.includes('totp_secret'), 'totp_secret must NEVER appear in SOC response');
  assert.ok(!socJson.includes(EDGE_SECRET), 'EDGE_ORIGIN_SECRET must NEVER appear in SOC response');

  // Verify audit-logs windowing: append 15 entries and request ?limit=10 -> must return the LATEST 10 contiguous rows,
  // preserving Web Crypto SHA-256 verification AND capturing cfRay!
  for (let i = 0; i < 15; i++) {
    await appendHashChainedAdminAudit(server.runtime.db, {
      adminId: 'staff_admin_thuyduy',
      adminUsername: 'thuyduy',
      action: 'redteam_window_probe',
      targetType: 'probe',
      targetId: `p_${i}`,
      reason: `Window continuity test entry #${i}`,
      ipAddress: adminIp,
      cfRay: '8f1234abcd56-SIN',
    });
  }

  const windowed = expectOk(
    await server.api<{
      totalCount: number;
      windowStartSeqNo: number;
      items: Array<{ targetId: string; cfRay: string | null }>;
    }>('GET', '/api/v1/admin-portal/audit-logs?limit=10', {
      token: session.accessToken,
      headers: edgeHeaders(adminIp),
    }),
    'windowed audit logs',
  );
  assert.equal(windowed.items.length, 10);
  assert.ok(windowed.totalCount >= 16);
  assert.equal(windowed.windowStartSeqNo, windowed.totalCount - 10 + 1);
  assert.equal(windowed.items[9].targetId, 'p_14', 'Latest audit entry must be at tail of returned window (never hidden behind row #300)');
  assert.equal(windowed.items[9].cfRay, '8f1234abcd56-SIN');

  // Client-side Web Crypto verification on the latest contiguous window MUST pass 100%
  const clientChain = await verifyAuditHashChain(windowed.items);
  assert.equal(clientChain.valid, true, `Windowed client chain broken at ${clientChain.brokenAtId}`);

  // Server-side full-table SHA-256 verification from GENESIS_AUDIT_HASH MUST pass 100%
  const serverChain = expectOk(
    await server.api<{ ok: boolean; checkedCount: number; tailHash: string | null }>(
      'GET',
      '/api/v1/admin-portal/audit-logs/verify',
      {
        token: session.accessToken,
        headers: edgeHeaders(adminIp),
      },
    ),
    'full server chain verify',
  );
  assert.equal(serverChain.ok, true);
  assert.equal(serverChain.checkedCount, windowed.totalCount);
  assert.equal(serverChain.tailHash?.length, 64);
});

test('RT-12: IPv6 /64 prefix binding, concurrent hijack strike deduplication (no false self-quarantine), and Recovery IP quarantine immunity', async () => {
  resetIntrusionGuardState();

  // IPv6 RFC 4941 privacy rotation within same /64 keeps session alive; different /64 is rejected & revoked
  assert.equal(ipBindingKey('2001:db8:abcd:0012::10'), ipBindingKey('2001:db8:abcd:12:99ff::cafe'));
  assert.notEqual(ipBindingKey('2001:db8:abcd:0012::10'), ipBindingKey('2001:db8:abcd:0099::10'));

  const v6Login = expectOk(await loginAs('2001:db8:abcd:12::10', { username: 'thuyduy' }), 'ipv6 login');
  const v6RotatedOk = expectOk(
    await server.api('GET', '/api/v1/admin-portal/overview', {
      token: v6Login.accessToken,
      headers: edgeHeaders('2001:db8:abcd:12:abcd:ef01:2345:6789'),
    }),
    'ipv6 same /64 ok',
  );
  assert.ok(v6RotatedOk);

  const v6OtherSubnet = await server.api<{ error: { code: string } }>('GET', '/api/v1/admin-portal/overview', {
    token: v6Login.accessToken,
    headers: edgeHeaders('2001:db8:abcd:99::1'),
  });
  assert.equal(v6OtherSubnet.status, 401);
  assert.equal(v6OtherSubnet.body.error.code, 'SESSION_CONTEXT_MISMATCH');

  // Concurrent burst (4 parallel requests from a new IP after Wi-Fi -> 4G roam) must NOT amplify into 24-pt self-quarantine
  resetIntrusionGuardState();
  const wifiIp = '198.51.100.71';
  const mobile4gIp = '198.51.100.72';
  const wifiSess = expectOk(await loginAs(wifiIp, { username: 'thuyduy' }), 'wifi login');
  const beforeHijackCount = await server.runtime.db.one<{ c: number }>(
    "SELECT COUNT(*) AS c FROM admin_audit_logs WHERE action = 'admin_session_hijack_blocked' AND ip_address = ?",
    [mobile4gIp],
  );
  const burst = await Promise.all(
    Array.from({ length: 4 }, () =>
      server.api<{ error: { code: string } }>('GET', '/api/v1/admin-portal/overview', {
        token: wifiSess.accessToken,
        headers: edgeHeaders(mobile4gIp),
      }),
    ),
  );
  for (const r of burst) {
    assert.equal(r.status, 401);
  }
  const afterHijackCount = await server.runtime.db.one<{ c: number }>(
    "SELECT COUNT(*) AS c FROM admin_audit_logs WHERE action = 'admin_session_hijack_blocked' AND ip_address = ?",
    [mobile4gIp],
  );
  assert.equal(
    Number(afterHijackCount?.c ?? 0) - Number(beforeHijackCount?.c ?? 0),
    1,
    'Concurrent roamed requests on the same JTI must record exactly 1 hijack audit entry and 1 strike',
  );
  assert.equal(checkIpQuarantine(mobile4gIp).quarantined, false, 'Single network roam (+6 pts < 8) must NOT self-quarantine the founder');
  // Founder can immediately re-authenticate cleanly from the new 4G IP
  expectOk(await loginAs(mobile4gIp, { username: 'thuyduy' }), 're-login on new 4G IP');

  // Recovery Allowlist IP must NEVER be quarantined even after heavy APT strikes
  for (let i = 0; i < 5; i++) {
    recordSecurityStrike(RECOVERY_IP, 'step_up_mfa_fail', '/api/v1/admin-portal/security/lockdown', { threshold: 8 });
  }
  assert.equal(checkIpQuarantine(RECOVERY_IP).quarantined, false, 'ADMIN_RECOVERY_ALLOWLIST_IPS must remain immune to quarantine');
  expectOk(await loginAs(RECOVERY_IP, { username: 'thuyduy' }), 'recovery IP login after strikes');
});

test('RT-13 & RT-14: Atomic TOTP replay guard on Login & Step-Up, 8h max session lifetime, 128KB cap & DEFCON on /rooms/:id/admin-stop + /auth/admin/change-password', async () => {
  resetIntrusionGuardState();
  resetPortalInMemoryTotpCacheForTest();
  await server.runtime.db.run("UPDATE staff_admins SET last_totp_step = NULL WHERE username = 'thuyduy'");

  const ip = '198.51.100.81';
  process.env.ENFORCE_TOTP_REPLAY = 'true';
  try {
    const codeNow = generateNodeTotp(TOTP_THUYDUY);
    // 5 concurrent logins with the EXACT same TOTP code -> AT MOST 1 succeeds (atomic conditional UPDATE)
    const raceResults = await Promise.all(
      Array.from({ length: 5 }, () => loginAs(ip, { username: 'thuyduy', totpCode: codeNow })),
    );
    const successes = raceResults.filter((r) => r.status === 200);
    assert.equal(successes.length, 1, `Expected exactly 1 winner in concurrent TOTP login race, got ${successes.length}`);
    const winner = successes[0].body as { accessToken: string; maxSessionExpiresAt: number };
    assert.ok(winner.maxSessionExpiresAt > Date.now() + (ADMIN_SESSION_MAX_AGE_SEC - 60) * 1000);

    // Replaying the EXACT same login TOTP code on Step-Up DEFCON MUST be blocked with 403 STEP_UP_TOTP_REPLAYED!
    const stepUpReplay = await server.api<{ error: { code: string } }>('POST', '/api/v1/admin-portal/security/lockdown', {
      token: winner.accessToken,
      headers: edgeHeaders(ip),
      body: {
        totpCode: codeNow,
        freezeDiamondGrants: true,
        freezeCashouts: false,
        freezeLegacyAdminWrites: true,
        reason: 'Replayed login TOTP on step-up',
      },
    });
    assert.equal(stepUpReplay.status, 403);
    assert.equal(stepUpReplay.body.error.code, 'STEP_UP_TOTP_REPLAYED');

    // Verify failed Step-Up was recorded in immutable SHA-256 admin_audit_logs
    const replayAudit = await server.runtime.db.one<{ action: string }>(
      "SELECT action FROM admin_audit_logs WHERE action = 'step_up_mfa_replay_blocked' ORDER BY created_at DESC LIMIT 1",
    );
    assert.equal(replayAudit?.action, 'step_up_mfa_replay_blocked');
  } finally {
    delete process.env.ENFORCE_TOTP_REPLAY;
    resetPortalInMemoryTotpCacheForTest();
    await server.runtime.db.run("UPDATE staff_admins SET last_totp_step = NULL WHERE username = 'thuyduy'");
  }

  // Verify 128 KB JSON ceiling on /api/v1/admin-portal/* at Express layer
  resetIntrusionGuardState();
  const sess = expectOk(await loginAs('198.51.100.82', { username: 'thuyduy' }), 'fresh admin login');
  const hugeRes = await server.api('POST', '/api/v1/admin-portal/broadcasts/global', {
    token: sess.accessToken,
    headers: edgeHeaders('198.51.100.82'),
    body: { message: 'x'.repeat(140 * 1024) },
  });
  assert.equal(hugeRes.status, 413, 'Admin portal Express JSON parser must enforce 128 KB cap');

  // Verify DEFCON freezeLegacyAdminWrites ALSO blocks POST /api/v1/rooms/:id/admin-stop & POST /api/v1/auth/admin/change-password
  expectOk(
    await server.api('POST', '/api/v1/admin-portal/security/lockdown', {
      token: sess.accessToken,
      headers: edgeHeaders('198.51.100.82'),
      body: {
        totpCode: generateNodeTotp(TOTP_THUYDUY),
        freezeDiamondGrants: false,
        freezeCashouts: false,
        freezeLegacyAdminWrites: true,
        reason: 'Verify adjacent legacy admin endpoints blocked by DEFCON',
      },
    }),
    'arm legacy freeze',
  );
  const legacyLogin = expectOk(
    await server.api<{ accessToken: string }>('POST', '/api/v1/auth/login', {
      headers: edgeHeaders('198.51.100.82'),
      body: { identifier: 'thuyduy', password: PW_THUYDUY, deviceId: 'dev-rt14-legacy' },
    }),
    'legacy admin login',
  );
  const roomStopFrozen = await server.api<{ error: { code: string } }>('POST', '/api/v1/rooms/nonexistent-room/admin-stop', {
    token: legacyLogin.accessToken,
    headers: edgeHeaders('198.51.100.82'),
    body: { reason: 'Should be blocked by DEFCON' },
  });
  assert.equal(roomStopFrozen.status, 503);
  assert.equal(roomStopFrozen.body.error.code, 'EMERGENCY_LOCKDOWN_ACTIVE');

  const pwChangeFrozen = await server.api<{ error: { code: string } }>('POST', '/api/v1/auth/admin/change-password', {
    token: legacyLogin.accessToken,
    headers: edgeHeaders('198.51.100.82'),
    body: { currentPassword: PW_THUYDUY, newPassword: 'Another-Strong-Password-99!' },
  });
  assert.equal(pwChangeFrozen.status, 503);
  assert.equal(pwChangeFrozen.body.error.code, 'EMERGENCY_LOCKDOWN_ACTIVE');

  const broadcastFrozen = await server.api<{ error: { code: string } }>('POST', '/api/v1/live/global-broadcast', {
    token: legacyLogin.accessToken,
    headers: edgeHeaders('198.51.100.82'),
    body: { message: 'Should be blocked by DEFCON freezeLegacyAdminWrites' },
  });
  assert.equal(broadcastFrozen.status, 503);
  assert.equal(broadcastFrozen.body.error.code, 'EMERGENCY_LOCKDOWN_ACTIVE');

  // Lift DEFCON cleanly
  expectOk(
    await server.api('POST', '/api/v1/admin-portal/security/lockdown', {
      token: sess.accessToken,
      headers: edgeHeaders('198.51.100.82'),
      body: {
        totpCode: generateNodeTotp(TOTP_THUYDUY),
        freezeDiamondGrants: false,
        freezeCashouts: false,
        freezeLegacyAdminWrites: false,
        reason: 'Lift DEFCON after RT-14',
      },
    }),
    'lift DEFCON',
  );
});

test('RT-15 & RT-16: On-demand Live Red-Team Self-Probe (/security/redteam-drill) + cfRay audit propagation on legacy /rooms/:id/admin-stop & /auth/admin/change-password', async () => {
  resetIntrusionGuardState();
  const ip = '198.51.100.91';
  const drillRay = '9a8877665544-SGN';
  const session = expectOk(await loginAs(ip, { username: 'thuyduy' }), 'rt15 login');

  // 1. Unauthenticated call to /security/redteam-drill MUST be rejected (401)
  const unauthDrill = await server.api('POST', '/api/v1/admin-portal/security/redteam-drill', {
    headers: edgeHeaders(ip),
    body: {},
  });
  assert.equal(unauthDrill.status, 401);

  // 2. Authenticated MFA admin runs live 8-probe Red-Team Self-Drill
  const drill = expectOk(
    await server.api<{
      ranAt: number;
      passedCount: number;
      totalCount: number;
      overallOk: boolean;
      probes: Array<{
        id: string;
        vector: string;
        defense: string;
        verdict: 'blocked' | 'warn';
        detail: string;
        latencyMs: number;
      }>;
      auditHash: string;
    }>('POST', '/api/v1/admin-portal/security/redteam-drill', {
      token: session.accessToken,
      headers: edgeHeaders(ip, { 'x-dnk-cf-ray': drillRay }),
      body: {},
    }),
    'live redteam self-drill',
  );

  assert.equal(drill.totalCount, 8);
  assert.equal(drill.probes.length, 8);
  assert.ok(typeof drill.ranAt === 'number' && drill.ranAt > 0);
  assert.match(drill.auditHash, /^[0-9a-f]{64}$/);
  // Probes 1..7 must all be 'blocked'; probe 8 is 'warn' when SERVE_ADMIN_PORTAL=true (default in test)
  for (const probeId of [
    'probe-jwt-forgery',
    'probe-jwt-context-binding',
    'probe-totp-replay-guard',
    'probe-json-proto-guard',
    'probe-pii-vault-gcm',
    'probe-ledger-invariant',
    'probe-audit-chain',
  ]) {
    const p = drill.probes.find((item) => item.id === probeId);
    assert.ok(p, `missing probe ${probeId}`);
    assert.equal(p.verdict, 'blocked', `expected ${probeId} to be blocked, got ${p.verdict}: ${p.detail}`);
    assert.ok(typeof p.latencyMs === 'number' && p.latencyMs >= 0);
  }
  const p8 = drill.probes.find((item) => item.id === 'probe-host-edge-firewall');
  assert.ok(p8, 'missing probe-host-edge-firewall');
  assert.equal(p8.verdict, 'warn', 'probe 8 must warn when SERVE_ADMIN_PORTAL=true');
  assert.equal(drill.passedCount, 7);
  assert.equal(drill.overallOk, false);

  // Zero-secret leakage check across serialized drill response
  const drillJson = JSON.stringify(drill);
  assert.ok(!drillJson.includes(TOTP_THUYDUY));
  assert.ok(!drillJson.includes(TOTP_CHUBOSUA));
  assert.ok(!drillJson.includes(EDGE_SECRET));
  assert.ok(!drillJson.includes(server.runtime.config.adminPortalJwtSecret));
  assert.ok(!drillJson.includes(server.runtime.config.dataEncryptionKey));

  // Verify immutable audit row was appended with cf_ray and valid SHA-256 chain
  const drillAudit = await server.runtime.db.one<{ action: string; entry_hash: string; cf_ray: string | null }>(
    "SELECT action, entry_hash, cf_ray FROM admin_audit_logs WHERE action = 'redteam_self_drill' ORDER BY created_at DESC LIMIT 1",
  );
  assert.equal(drillAudit?.action, 'redteam_self_drill');
  assert.equal(drillAudit?.entry_hash, drill.auditHash);
  assert.equal(drillAudit?.cf_ray, drillRay);

  // Verify real isTotpStepReplayBlocked helper & fail-closed extractVerifiedCfRay behavior
  assert.equal(isTotpStepReplayBlocked(100, 100), true);
  assert.equal(isTotpStepReplayBlocked(99, 100), true);
  assert.equal(isTotpStepReplayBlocked(101, 100), false);
  assert.equal(isTotpStepReplayBlocked(100, null), false);
  assert.equal(
    extractVerifiedCfRay({ 'cf-ray': 'spoofed-ray-123', 'x-dnk-edge-origin-proof': 'wrong-secret' }, EDGE_SECRET),
    null,
    'extractVerifiedCfRay must fail closed and ignore spoofed cf-ray when EDGE_ORIGIN_SECRET proof is invalid',
  );
  assert.equal(
    extractVerifiedCfRay({ 'x-dnk-cf-ray': drillRay, 'x-dnk-edge-origin-proof': EDGE_SECRET }, EDGE_SECRET),
    drillRay,
  );

  // Verify serveAdminPortal=false flips probe 8 to 'blocked' & overallOk becomes true (8/8)
  const drillIsolated = await runRedTeamSelfDrill(
    server.runtime.db,
    { ...server.runtime.config, serveAdminPortal: false },
    { sub: 'staff_admin_thuyduy', username: 'thuyduy' },
    {
      verifyPortalJwt: verifyAdminPortalJwt,
      computeContextHash,
      ipBindingKey,
      isTotpStepReplayBlocked,
    },
    ip,
    drillRay,
  );
  assert.equal(drillIsolated.passedCount, 8);
  assert.equal(drillIsolated.totalCount, 8);
  assert.equal(drillIsolated.overallOk, true);
  assert.equal(drillIsolated.probes.find((p) => p.id === 'probe-host-edge-firewall')?.verdict, 'blocked');
  assert.match(drillIsolated.auditHash, /^[0-9a-f]{64}$/);

  // 3. Verify authenticated cfRay propagation on POST /api/v1/rooms/:id/admin-stop & POST /api/v1/auth/admin/change-password
  const legacyRayRoom = '9b1122334455-SIN';
  const legacyRayPw = '9c6677889900-SIN';
  const legacyLogin = expectOk(
    await server.api<{ accessToken: string }>('POST', '/api/v1/auth/login', {
      headers: edgeHeaders(ip),
      body: { identifier: 'thuyduy', password: PW_THUYDUY, deviceId: 'dev-rt16-cf-ray' },
    }),
    'legacy admin login for cfRay audit test',
  );
  const roomCreated = expectOk(
    await server.api<{ id?: string; room?: { id: string } }>('POST', '/api/v1/rooms', {
      token: legacyLogin.accessToken,
      headers: edgeHeaders(ip),
      body: { title: 'RedTeam CF-Ray Audit Room' },
    }),
    'create room for admin-stop cfRay test',
  );
  const roomId = roomCreated.id ?? roomCreated.room?.id;
  assert.ok(roomId, 'created room must return an id');
  expectOk(
    await server.api('POST', `/api/v1/rooms/${roomId}/admin-stop`, {
      token: legacyLogin.accessToken,
      headers: edgeHeaders(ip, { 'x-dnk-cf-ray': legacyRayRoom }),
      body: { reason: 'CF-Ray audit propagation check' },
    }),
    'legacy admin-stop room',
  );
  const stopAudit = await server.runtime.db.one<{ cf_ray: string | null }>(
    "SELECT cf_ray FROM admin_audit_logs WHERE action = 'legacy_admin_force_stop_room' AND target_id = ? ORDER BY created_at DESC LIMIT 1",
    [roomId],
  );
  assert.equal(stopAudit?.cf_ray, legacyRayRoom, 'POST /rooms/:id/admin-stop must propagate authenticated cfRay');

  const legacyRayBroadcast = '9d4455667788-SIN';
  expectOk(
    await server.api('POST', '/api/v1/live/global-broadcast', {
      token: legacyLogin.accessToken,
      headers: edgeHeaders(ip, { 'x-dnk-cf-ray': legacyRayBroadcast }),
      body: { message: 'CF-Ray audit propagation check on global broadcast' },
    }),
    'legacy global broadcast with cfRay',
  );
  const broadcastAudit = await server.runtime.db.one<{ cf_ray: string | null }>(
    "SELECT cf_ray FROM admin_audit_logs WHERE action = 'global_live_broadcast' ORDER BY created_at DESC LIMIT 1",
  );
  assert.equal(broadcastAudit?.cf_ray, legacyRayBroadcast, 'POST /live/global-broadcast must propagate authenticated cfRay');

  const tempPw = 'ThuyDuy-RedTeam-v9-Rotated!';
  expectOk(
    await server.api('POST', '/api/v1/auth/admin/change-password', {
      token: legacyLogin.accessToken,
      headers: edgeHeaders(ip, { 'x-dnk-cf-ray': legacyRayPw }),
      body: { currentPassword: PW_THUYDUY, newPassword: tempPw },
    }),
    'legacy admin change-password',
  );
  const pwAudit = await server.runtime.db.one<{ cf_ray: string | null }>(
    "SELECT cf_ray FROM admin_audit_logs WHERE action = 'legacy_admin_change_password' ORDER BY created_at DESC LIMIT 1",
  );
  assert.equal(pwAudit?.cf_ray, legacyRayPw, 'POST /auth/admin/change-password must propagate authenticated cfRay');

  // Full SHA-256 chain verification remains 100% intact across all appended drill & legacy audit entries
  const chainVerify = expectOk(
    await server.api<{ ok: boolean }>('GET', '/api/v1/admin-portal/audit-logs/verify', {
      token: session.accessToken,
      headers: edgeHeaders(ip),
    }),
    'post-drill full chain verify',
  );
  assert.equal(chainVerify.ok, true);
});
