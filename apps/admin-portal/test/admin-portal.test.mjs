import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

import { buildHashChainedAuditEntry } from '../../edge-backend/src/middleware/zeroTrustAdmin.ts';
import {
  ADMIN_MAX_24H_DIAMOND_GRANT_TOTAL,
  ADMIN_MAX_SINGLE_DIAMOND_GRANT,
  buildKycReviewPayload,
  buildLiveHoursCsv,
  combineAuditVerificationVerdicts,
  computeRowEconomics,
  describeAuditChainFailureReason,
  formatDurationHms,
  formatDurationHoursMin,
  formatKycStatusMeta,
  IAP_UNIT_ECONOMICS_TABLE,
  sanitizeSafeUrl,
  SIGNATURE_3D_GIFTS,
  validateDiamondGrantAmount,
  verifyAuditHashChain,
} from '../src/portal-app.js';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const PORTAL_ROOT = path.resolve(HERE, '..');

test('Admin Portal: strict security headers (CSP, HSTS, X-Frame-Options DENY, no-store, noindex) are configured', () => {
  const headersText = readFileSync(path.join(PORTAL_ROOT, '_headers'), 'utf8');
  assert.match(headersText, /X-Frame-Options:\s*DENY/);
  assert.match(headersText, /X-Robots-Tag:\s*noindex,\s*nofollow/);
  assert.match(headersText, /Cache-Control:\s*no-store/);
  assert.match(headersText, /Content-Security-Policy:/);
  assert.match(headersText, /script-src 'self'/);
  assert.match(headersText, /style-src 'self'/);
  assert.match(headersText, /object-src 'none'/);
  assert.match(headersText, /Strict-Transport-Security:/);
});

test('Admin Portal: zero innerHTML/outerHTML/unsafe sinks and strict CSP compliance in JS and HTML', () => {
  const jsSource = readFileSync(path.join(PORTAL_ROOT, 'src', 'portal-app.js'), 'utf8');
  const htmlSource = readFileSync(path.join(PORTAL_ROOT, 'index.html'), 'utf8');

  // Automated anti-XSS & in-memory token regression checks
  assert.doesNotMatch(jsSource, /\b(innerHTML|outerHTML|insertAdjacentHTML)\b/);
  assert.doesNotMatch(jsSource, /\bdocument\.write\s*\(/);
  assert.doesNotMatch(jsSource, /\beval\s*\(|\bnew\s+Function\s*\(/);
  assert.doesNotMatch(jsSource, /\b(localStorage|sessionStorage)\b/);
  assert.doesNotMatch(jsSource, /\b(window\.)?(alert|prompt|confirm)\s*\(/);
  assert.doesNotMatch(jsSource, /\.setAttribute\(\s*['"]style['"]/);

  // Strict CSP HTML checks: no inline scripts, no inline event handlers, no inline styles
  const scriptTags = htmlSource.match(/<script\b[^>]*>[\s\S]*?<\/script>/gi) || [];
  assert.equal(scriptTags.length, 1, 'Expected exactly one external module script tag');
  assert.match(scriptTags[0], /src="\.\/src\/portal-app\.js"/);
  assert.doesNotMatch(htmlSource, /\son[a-z]+\s*=/i);
  assert.doesNotMatch(htmlSource, /\sstyle\s*=/i);

  // Required UI elements: IP-ban warning, Railway default API base, all 9 tab panes, new security endpoints, and DOM IDs
  assert.match(htmlSource, /5 lần trong 5 phút/);
  assert.match(htmlSource, /CHẶN VĨNH VIỄN/);
  assert.match(htmlSource, /https:\/\/dnk-api-production\.up\.railway\.app/);
  assert.match(jsSource, /\/api\/v1\/admin-portal\/members\/\$\{encodeURIComponent\([^)]+\)\}\/kyc\/review/);
  assert.match(jsSource, /\/api\/v1\/admin-portal\/audit-logs\/verify/);
  assert.match(jsSource, /\/api\/v1\/admin-portal\/auth\/logout/);
  for (const tabId of [
    'tab-overview',
    'tab-live-hours',
    'tab-members',
    'tab-inbox',
    'tab-cashouts',
    'tab-finance',
    'tab-firewall',
    'tab-economics',
    'tab-audit',
  ]) {
    assert.ok(htmlSource.includes(`id="${tabId}"`), `Missing tab pane #${tabId}`);
  }

  const referencedIds = [...new Set([...jsSource.matchAll(/getElementById\(['"]([^'"]+)['"]\)/g)].map((m) => m[1]))];
  assert.ok(referencedIds.length >= 40, 'Expected full console DOM bindings');
  const missingIds = referencedIds.filter((id) => !htmlSource.includes(`id="${id}"`));
  assert.deepEqual(missingIds, [], `portal-app.js references missing HTML IDs: ${missingIds.join(', ')}`);
});

test('Admin Portal: 15% Small Business Program economics & 5 signature PAG/VAP gifts match specification', () => {
  const econ100k = computeRowEconomics(100_000, 700);
  assert.equal(econ100k.djPayout, 35_000);
  assert.equal(econ100k.net30, 35_000);
  assert.equal(econ100k.net15, 50_000);
  assert.equal(econ100k.pct15, '58.8');
  assert.equal(SIGNATURE_3D_GIFTS.length, 5);
  assert.equal(IAP_UNIT_ECONOMICS_TABLE.length, 4);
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

test('Admin Portal: duration formatters produce exact HH:MM:SS and Vietnamese Xh Yp output', () => {
  assert.equal(formatDurationHms(0), '00:00:00');
  assert.equal(formatDurationHms(-42), '00:00:00');
  assert.equal(formatDurationHms(Number.NaN), '00:00:00');
  assert.equal(formatDurationHms(59), '00:00:59');
  assert.equal(formatDurationHms(65), '00:01:05');
  assert.equal(formatDurationHms(3661), '01:01:01');
  assert.equal(formatDurationHms(90_000), '25:00:00');

  assert.equal(formatDurationHoursMin(0), '0p');
  assert.equal(formatDurationHoursMin(-10), '0p');
  assert.equal(formatDurationHoursMin(45), '<1p');
  assert.equal(formatDurationHoursMin(60), '1p');
  assert.equal(formatDurationHoursMin(2700), '45p');
  assert.equal(formatDurationHoursMin(3600), '1h 00p');
  assert.equal(formatDurationHoursMin(7500), '2h 05p');
});

test('Admin Portal: sanitizeSafeUrl strictly permits only https:// and relative /uploads/ URLs', () => {
  assert.equal(sanitizeSafeUrl('https://cdn.dnkradio.app/proof/img.webp'), 'https://cdn.dnkradio.app/proof/img.webp');
  assert.equal(sanitizeSafeUrl('/uploads/reports/shot1.png'), '/uploads/reports/shot1.png');
  assert.equal(sanitizeSafeUrl('javascript:alert(1)'), null);
  assert.equal(sanitizeSafeUrl('data:text/html,<script>alert(1)</script>'), null);
  assert.equal(sanitizeSafeUrl('http://insecure.example.com/img.png'), null);
  assert.equal(sanitizeSafeUrl('//evil.example.com/uploads/x.png'), null);
  assert.equal(sanitizeSafeUrl(''), null);
  assert.equal(sanitizeSafeUrl(null), null);
});

test('Admin Portal: buildLiveHoursCsv emits UTF-8 BOM, Vietnamese payroll data, and neutralizes CSV formula injection', () => {
  const csv = buildLiveHoursCsv({
    fromDate: '2026-12-01',
    toDate: '2026-12-06',
    todayDate: '2026-12-06',
    hosts: [
      {
        username: 'dj_linh',
        displayName: '=CMD|\' /C calc\'!A0',
        phoneE164: '+84901234567',
        isPrHost: true,
        tierLabel: '@SUM(A1:A9)',
        isLiveNow: true,
        sessionsCount: 3,
        todayLiveSeconds: 7500,
        rangeLiveSeconds: 18000,
        targetHoursDaily: 2,
        targetMetToday: true,
        peakListeners: 145,
        totalGiftDiamonds: 1200,
        hourlyRateVnd: 150000,
        estimatedPayVnd: 750000,
        prNotes: '-2+3, "ca tối"',
      },
      {
        username: 'host_b',
        displayName: 'Host "Bình", Đêm',
        phoneE164: null,
        isPrHost: false,
        tierLabel: '',
        isLiveNow: false,
        sessionsCount: 1,
        todayLiveSeconds: 0,
        rangeLiveSeconds: 1800,
        targetHoursDaily: 0,
        targetMetToday: false,
        peakListeners: 12,
        totalGiftDiamonds: 0,
        hourlyRateVnd: 0,
        estimatedPayVnd: 0,
        prNotes: '\t=HYPERLINK("http://evil")',
      },
    ],
  });

  // Must start with UTF-8 BOM for Microsoft Excel
  assert.equal(csv.charCodeAt(0), 0xfeff);

  const lines = csv.slice(1).split('\r\n');
  assert.equal(lines.length, 3);
  assert.match(lines[0], /Kỳ báo cáo,Username,Tên hiển thị/);

  // Formula-injection neutralization assertions
  assert.ok(lines[1].includes("'=CMD|' /C calc'!A0"), 'Must prefix leading = with single quote');
  assert.ok(lines[1].includes("'+84901234567"), 'Must prefix leading + phone safely');
  assert.ok(lines[1].includes("'@SUM(A1:A9)"), 'Must prefix leading @ with single quote');
  assert.ok(lines[1].includes('"\'-2+3, ""ca tối"""'), 'Must neutralize leading - and RFC4180 quote commas/quotes');
  assert.ok(lines[1].includes('2h 05p'));
  assert.ok(lines[1].includes('5h 00p'));
  assert.ok(lines[1].includes('Đạt KPI'));
  assert.ok(lines[1].includes('750000'));

  // RFC 4180 escaping & leading tab neutralization
  assert.ok(lines[2].includes('"Host ""Bình"", Đêm"'));
  assert.ok(lines[2].includes("'\t=HYPERLINK(\"\"http://evil\"\")"));
});

test('Admin Portal: Financial Circuit Breaker limits (500,000 single / 2,000,000 per 24h) are enforced', () => {
  assert.equal(ADMIN_MAX_SINGLE_DIAMOND_GRANT, 500_000);
  assert.equal(ADMIN_MAX_24H_DIAMOND_GRANT_TOTAL, 2_000_000);

  assert.deepEqual(validateDiamondGrantAmount(500_000), { ok: true, amount: 500_000 });
  assert.deepEqual(validateDiamondGrantAmount(-1_000_000), { ok: true, amount: -1_000_000 });
  assert.deepEqual(validateDiamondGrantAmount(100), { ok: true, amount: 100 });

  const overCap = validateDiamondGrantAmount(500_001);
  assert.equal(overCap.ok, false);
  assert.match(overCap.error, /500\.000/);
  assert.match(overCap.error, /2\.000\.000/);

  assert.equal(validateDiamondGrantAmount(0).ok, false);
  assert.equal(validateDiamondGrantAmount(12.5).ok, false);
  assert.equal(validateDiamondGrantAmount(-1_000_001).ok, false);
});

test('Admin Portal: Staff KYC 18+ review payload builder maps approve/reject cleanly to backend schema', () => {
  assert.deepEqual(buildKycReviewPayload('approve', '  CCCD chính chủ đủ 18 tuổi  '), {
    ok: true,
    payload: { decision: 'verified', reason: 'CCCD chính chủ đủ 18 tuổi' },
  });
  assert.deepEqual(buildKycReviewPayload('verified', 'Hồ sơ hợp lệ'), {
    ok: true,
    payload: { decision: 'verified', reason: 'Hồ sơ hợp lệ' },
  });
  assert.deepEqual(buildKycReviewPayload('reject', 'Ảnh CCCD bị mờ'), {
    ok: true,
    payload: { decision: 'rejected', reason: 'Ảnh CCCD bị mờ' },
  });
  assert.deepEqual(buildKycReviewPayload('rejected', 'Chưa đủ 18 tuổi'), {
    ok: true,
    payload: { decision: 'rejected', reason: 'Chưa đủ 18 tuổi' },
  });

  assert.equal(buildKycReviewPayload('approve', 'ok').ok, false);
  assert.equal(buildKycReviewPayload('approve', 'x'.repeat(501)).ok, false);
  assert.equal(buildKycReviewPayload('pending', 'Lý do hợp lệ').ok, false);

  assert.equal(formatKycStatusMeta('pending').variant, 'amber');
  assert.equal(formatKycStatusMeta('verified').variant, 'emerald');
  assert.equal(formatKycStatusMeta('rejected').variant, 'crimson');
  assert.equal(formatKycStatusMeta('unverified').variant, 'muted');
});

test('Admin Portal: dual-layer server + client SHA-256 audit verification combines verdicts accurately', () => {
  const bothOk = combineAuditVerificationVerdicts(
    { ok: true, checkedCount: 412, brokenAtId: null, reason: null },
    { valid: true, checked: 300, brokenAtId: null },
  );
  assert.equal(bothOk.state, 'ok');
  assert.equal(bothOk.bannerClass, 'verdict-banner verdict-ok');
  assert.equal(bothOk.server.state, 'ok');
  assert.equal(bothOk.client.state, 'ok');
  assert.match(bothOk.summaryText, /412/);
  assert.match(bothOk.summaryText, /300/);

  const serverBroken = combineAuditVerificationVerdicts(
    { ok: false, checkedCount: 412, brokenAtId: 'audit_99', reason: 'entry_hash_mismatch' },
    { valid: true, checked: 300, brokenAtId: null },
  );
  assert.equal(serverBroken.state, 'fail');
  assert.equal(serverBroken.bannerClass, 'verdict-banner verdict-fail');
  assert.equal(serverBroken.server.state, 'fail');
  assert.match(serverBroken.server.detailText, /audit_99/);
  assert.match(serverBroken.server.detailText, /SHA-256/);

  const clientBroken = combineAuditVerificationVerdicts(
    { ok: true, checkedCount: 10, brokenAtId: null, reason: null },
    { valid: false, checked: 10, brokenAtId: 'audit_7' },
  );
  assert.equal(clientBroken.state, 'fail');
  assert.equal(clientBroken.client.state, 'fail');
  assert.match(clientBroken.summaryText, /audit_7/);

  const serverWarn = combineAuditVerificationVerdicts(
    { ok: false, checkedCount: 0, brokenAtId: null, reason: null, error: 'HTTP 503' },
    { valid: true, checked: 25, brokenAtId: null },
  );
  assert.equal(serverWarn.state, 'warn');
  assert.equal(serverWarn.bannerClass, 'verdict-banner verdict-warn');
  assert.equal(serverWarn.server.state, 'warn');
  assert.equal(serverWarn.client.state, 'ok');

  assert.match(describeAuditChainFailureReason('prev_hash_mismatch'), /prev_hash/);
  assert.match(describeAuditChainFailureReason('corrupt_metadata_json'), /metadata_json/);
});
