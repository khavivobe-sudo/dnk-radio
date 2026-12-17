import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath, pathToFileURL } from 'node:url';

import { buildHashChainedAuditEntry } from '../../edge-backend/src/middleware/zeroTrustAdmin.ts';
import {
  ADMIN_MAX_24H_DIAMOND_GRANT_TOTAL,
  ADMIN_MAX_SINGLE_DIAMOND_GRANT,
  buildFinanceHoldersCsv,
  buildKycReviewPayload,
  buildLiveHoursCsv,
  buildMembersCsv,
  buildQuickReportResolutionPayload,
  classifyAuditActionGroup,
  combineAuditVerificationVerdicts,
  computeRowEconomics,
  computeSocGaugeArc,
  describeAuditChainFailureReason,
  fetchWithTimeout,
  formatDurationHms,
  formatDurationHoursMin,
  formatExactActivityAgo,
  formatFortressTelemetrySummary,
  formatKycStatusMeta,
  formatOnlinePlatformSummary,
  formatReportReasonLabel,
  formatSecurityPostureMeta,
  formatSessionCountdown,
  getAvailableReportQuickActions,
  IAP_UNIT_ECONOMICS_TABLE,
  isDecoupledProductionHost,
  maskPiiDisplay,
  PRODUCTION_API_ORIGIN,
  sanitizeClientErrorMessage,
  sanitizeDownloadFilename,
  sanitizeSafeUrl,
  SIGNATURE_3D_GIFTS,
  TRUSTED_PRODUCTION_API_ORIGINS,
  validateDiamondGrantAmount,
  validatePortalApiBase,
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

  // Automated anti-XSS, strict equality, zero console.log/debugger, timeout, & in-memory token checks
  assert.doesNotMatch(jsSource, /\b(innerHTML|outerHTML|insertAdjacentHTML)\b/);
  assert.doesNotMatch(jsSource, /\bdocument\.write\s*\(/);
  assert.doesNotMatch(jsSource, /\beval\s*\(|\bnew\s+Function\s*\(/);
  assert.doesNotMatch(jsSource, /\b(localStorage|sessionStorage)\b/);
  assert.doesNotMatch(jsSource, /\b(window\.)?(alert|prompt|confirm)\s*\(/);
  assert.doesNotMatch(jsSource, /\.setAttribute\(\s*['"]style['"]/);
  assert.doesNotMatch(jsSource, /\bconsole\.log\s*\(/);
  assert.doesNotMatch(jsSource, /\bdebugger\b/);
  assert.doesNotMatch(jsSource, /(?<![=!<>])={2}(?!=)|(?<![!])!={1}(?!=)/, 'Must use strict === / !== only');
  assert.match(jsSource, /AbortSignal\.timeout/);
  assert.doesNotMatch(jsSource, /BEGIN\s+(?:RSA\s+)?PRIVATE\s+KEY|sk_live_|ghp_[A-Za-z0-9]{20,}/);

  // Verify Cloudflare Pages middleware hygiene (strict ===, AbortSignal.timeout, unconditional iss check)
  const mwSource = readFileSync(path.join(PORTAL_ROOT, 'functions', '_middleware.ts'), 'utf8');
  assert.doesNotMatch(mwSource, /\bconsole\.log\s*\(|\bdebugger\b/);
  assert.doesNotMatch(mwSource, /(?<![=!<>])={2}(?!=)|(?<![!])!={1}(?!=)/);
  assert.match(mwSource, /AbortSignal\.timeout/);
  assert.match(mwSource, /typeof payload\.iss !== 'string' \|\| payload\.iss !==/);

  // Strict CSP HTML checks: no inline scripts, no inline event handlers, no inline styles
  const scriptTags = htmlSource.match(/<script\b[^>]*>[\s\S]*?<\/script>/gi) || [];
  assert.equal(scriptTags.length, 1, 'Expected exactly one external module script tag');
  assert.match(scriptTags[0], /src="\.\/src\/portal-app\.js"/);
  assert.doesNotMatch(htmlSource, /\son[a-z]+\s*=/i);
  assert.doesNotMatch(htmlSource, /\sstyle\s*=/i);

  // Required UI elements: IP-ban warning, Railway default API base, all 9 tab panes, new security endpoints, and DOM IDs
  assert.match(htmlSource, /5 lần trong 5 phút/);
  assert.match(htmlSource, /CHẶN VĨNH VIỄN/);
  assert.match(htmlSource, /https:\/\/app\.dunukha\.store/);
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

test('Admin Portal: sanitizeSafeUrl strictly permits only safe https:// and relative /uploads/ URLs (blocks path traversal)', () => {
  assert.equal(sanitizeSafeUrl('https://cdn.dnkradio.app/proof/img.webp'), 'https://cdn.dnkradio.app/proof/img.webp');
  assert.equal(sanitizeSafeUrl('/uploads/reports/shot1.png'), '/uploads/reports/shot1.png');
  assert.equal(sanitizeSafeUrl('javascript:alert(1)'), null);
  assert.equal(sanitizeSafeUrl('data:text/html,<script>alert(1)</script>'), null);
  assert.equal(sanitizeSafeUrl('http://insecure.example.com/img.png'), null);
  assert.equal(sanitizeSafeUrl('//evil.example.com/uploads/x.png'), null);
  // Path traversal, backslash, encoded traversal, and credential smuggling probes MUST be rejected
  assert.equal(sanitizeSafeUrl('/uploads/../../etc/passwd'), null);
  assert.equal(sanitizeSafeUrl('/uploads/%2e%2e/secret.png'), null);
  assert.equal(sanitizeSafeUrl('/uploads/reports/..\\..\\win.ini'), null);
  assert.equal(sanitizeSafeUrl('/uploads//double.png'), null);
  assert.equal(sanitizeSafeUrl('https://user:pass@cdn.dnkradio.app/img.png'), null);
  assert.equal(sanitizeSafeUrl('https://cdn.dnkradio.app/../../etc/passwd'), null);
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

test('Admin Portal: API base origin allowlist blocks credential-phishing third-party origins on production', () => {
  const prodLoc = {
    protocol: 'https:',
    hostname: 'admin.dunukha.store',
    origin: 'https://admin.dunukha.store',
  };
  const localLoc = {
    protocol: 'http:',
    hostname: 'localhost',
    origin: 'http://localhost:5173',
  };

  assert.equal(isDecoupledProductionHost('admin.dunukha.store'), true);
  assert.equal(isDecoupledProductionHost('localhost'), false);
  assert.ok(TRUSTED_PRODUCTION_API_ORIGINS.includes(PRODUCTION_API_ORIGIN));

  // Production host MUST ONLY accept official Cloudflare Edge Fortress DNK API origins (never raw Railway origin)
  assert.equal(validatePortalApiBase('https://app.dunukha.store', prodLoc), PRODUCTION_API_ORIGIN);
  assert.equal(validatePortalApiBase('https://api.dnkradio.app/', prodLoc), 'https://api.dnkradio.app');
  assert.equal(validatePortalApiBase('https://dnk-api-production.up.railway.app', prodLoc), null);
  assert.equal(validatePortalApiBase('https://evil.example.com', prodLoc), null);
  assert.equal(validatePortalApiBase('https://app.dunukha.store.evil.com', prodLoc), null);
  assert.equal(validatePortalApiBase('https://user:pass@app.dunukha.store', prodLoc), null);
  assert.equal(validatePortalApiBase('https://app.dunukha.store/phish', prodLoc), null);
  assert.equal(validatePortalApiBase('http://127.0.0.1:8080', prodLoc), null);
  assert.equal(validatePortalApiBase('javascript:alert(1)', prodLoc), null);

  // Local dev host allows loopback + official API origins, but STILL rejects untrusted external hosts / metadata IP
  assert.equal(validatePortalApiBase('http://127.0.0.1:8080', localLoc), 'http://127.0.0.1:8080');
  assert.equal(validatePortalApiBase('http://localhost:8080', localLoc), 'http://localhost:8080');
  assert.equal(validatePortalApiBase('https://app.dunukha.store', localLoc), PRODUCTION_API_ORIGIN);
  assert.equal(validatePortalApiBase('https://evil.example.com', localLoc), null);
  assert.equal(validatePortalApiBase('http://169.254.169.254', localLoc), null);
});

test('Admin Portal: fetchWithTimeout aborts stalled requests and sanitizes error messages without stack leaks', async () => {
  await assert.rejects(
    () =>
      fetchWithTimeout(
        'https://app.dunukha.store/api/v1/admin-portal/overview',
        {},
        1000,
        (_url, { signal }) =>
          new Promise((_resolve, reject) => {
            assert.ok(signal instanceof AbortSignal, 'Expected AbortSignal passed to fetch');
            const err = new Error('The operation was aborted due to timeout');
            err.name = 'TimeoutError';
            reject(err);
          }),
      ),
    (err) => err.code === 'REQUEST_TIMEOUT' && /quá hạn/.test(err.message),
  );

  await assert.rejects(
    () =>
      fetchWithTimeout(
        'https://app.dunukha.store/api/v1/admin-portal/overview',
        {},
        1000,
        async () => {
          throw new TypeError('fetch failed: ECONNREFUSED internal-host:5432');
        },
      ),
    (err) => err.code === 'NETWORK_ERROR' && !err.message.includes('internal-host'),
  );

  const cleaned = sanitizeClientErrorMessage(
    'Lỗi truy vấn nội bộ\n    at Object.run (C:\\secret\\path\\db.ts:99:12)',
    'Fallback',
  );
  assert.equal(cleaned, 'Lỗi truy vấn nội bộ');
  assert.ok(!cleaned.includes('db.ts'));
});

test('Admin Portal Edge Worker: enforces strict methods, path traversal/dotfile/sourcemap blocks, UTF-8 headers, observability, and zero stack leaks', async () => {
  const scratchRoot = path.resolve(process.env.USERPROFILE || '', '.gemini', 'antigravity', 'scratch', 'dnk-admin-portal');
  const workerFile = path.join(scratchRoot, 'worker', 'index.ts');
  const configFile = path.join(scratchRoot, 'cloudflare.config.ts');
  if (!existsSync(workerFile) || !existsSync(configFile)) return;

  const workerSrc = readFileSync(workerFile, 'utf8');
  const configSrc = readFileSync(configFile, 'utf8');
  assert.doesNotMatch(workerSrc, /\bconsole\.log\s*\(|\bdebugger\b/);
  assert.doesNotMatch(workerSrc, /(?<![=!<>])={2}(?!=)|(?<![!])!={1}(?!=)/);
  assert.match(configSrc, /runWorkerFirst:\s*(?:true|\[\s*['"]\/\*['"]\s*\])/);
  assert.match(configSrc, /observability:\s*\{/);
  assert.match(configSrc, /redactQueryString:\s*true/);

  const mod = await import(pathToFileURL(workerFile).href);
  const worker = mod.default;
  const okAssets = {
    async fetch(req) {
      const u = new URL(typeof req === 'string' ? req : req.url);
      if (u.pathname === '/') return new Response('<!doctype html>', { status: 200 });
      if (u.pathname.endsWith('.js')) return new Response('console.warn(1);', { status: 200 });
      if (u.pathname.endsWith('.css')) return new Response('body{}', { status: 200 });
      return new Response('Not Found', { status: 404 });
    },
  };

  // Non-GET/HEAD -> 405 + Allow + strict security headers
  const postRes = await worker.fetch(new Request('https://admin.dunukha.store/', { method: 'POST' }), { ASSETS: okAssets });
  assert.equal(postRes.status, 405);
  assert.equal(postRes.headers.get('allow'), 'GET, HEAD');
  assert.equal(postRes.headers.get('x-frame-options'), 'DENY');
  assert.equal(postRes.headers.get('content-type'), 'text/plain; charset=utf-8');

  // Dotfile, path traversal, and sourcemap probes -> 404 + full security headers
  for (const probe of ['/.env', '/.git/config', '/%2e%2e/.env', '/assets/index-abc.js.map', '/../../etc/passwd']) {
    const r = await worker.fetch(new Request(`https://admin.dunukha.store${probe}`), { ASSETS: okAssets });
    assert.equal(r.status, 404, `Expected 404 for ${probe}`);
    assert.equal(r.headers.get('x-frame-options'), 'DENY');
    assert.equal(r.headers.get('content-type'), 'text/plain; charset=utf-8');
    assert.match(r.headers.get('content-security-policy') || '', /script-src 'self'/);
  }

  // Root & assets -> 200 with explicit UTF-8 Content-Type
  const rootRes = await worker.fetch(new Request('https://admin.dunukha.store/'), { ASSETS: okAssets });
  assert.equal(rootRes.status, 200);
  assert.equal(rootRes.headers.get('content-type'), 'text/html; charset=utf-8');
  const jsRes = await worker.fetch(new Request('https://admin.dunukha.store/assets/index-abc.js'), { ASSETS: okAssets });
  assert.equal(jsRes.status, 200);
  assert.equal(jsRes.headers.get('content-type'), 'application/javascript; charset=utf-8');
  const cssRes = await worker.fetch(new Request('https://admin.dunukha.store/assets/index-abc.css'), { ASSETS: okAssets });
  assert.equal(cssRes.status, 200);
  assert.equal(cssRes.headers.get('content-type'), 'text/css; charset=utf-8');

  // Upstream asset error -> 500 with ZERO stack/internal message leak + full security headers
  const errRes = await worker.fetch(new Request('https://admin.dunukha.store/'), {
    ASSETS: {
      async fetch() {
        throw new Error('SECRET_INTERNAL_STACK_TRACE');
      },
    },
  });
  assert.equal(errRes.status, 500);
  assert.equal(errRes.headers.get('x-frame-options'), 'DENY');
  const errBody = await errRes.text();
  assert.equal(errBody, 'Internal Server Error');
  assert.ok(!errBody.includes('SECRET_INTERNAL_STACK_TRACE'));
});

test('Admin Portal: online Web App vs Mobile App connection breakdown formats accurately and stays zero-innerHTML', () => {
  const empty = formatOnlinePlatformSummary({});
  assert.equal(empty.total, 0);
  assert.equal(empty.web, 0);
  assert.equal(empty.mobile, 0);
  assert.match(empty.totalPill, /0 đang kết nối/);

  const active = formatOnlinePlatformSummary({
    onlineUsersTotal: 15,
    onlineWebUsers: 6,
    onlineMobileUsers: 9,
    onlineAndroidUsers: 7,
    onlineIosUsers: 2,
    activeSocketsTotal: 18,
  });
  assert.equal(active.total, 15);
  assert.equal(active.web, 6);
  assert.equal(active.mobile, 9);
  assert.match(active.webPill, /Web App: 6/);
  assert.match(active.mobilePill, /App: 9/);
  assert.match(active.mobilePill, /Android 7/);
  assert.match(active.mobilePill, /iOS 2/);
  assert.match(active.kpiSub, /18 kết nối socket/);

  const html = readFileSync(path.join(PORTAL_ROOT, 'index.html'), 'utf8');
  assert.ok(html.includes('id="online-users-tbody"'));
  assert.ok(html.includes('id="online-web-pill"'));
  assert.ok(html.includes('id="online-mobile-pill"'));
  const js = readFileSync(path.join(PORTAL_ROOT, 'src', 'portal-app.js'), 'utf8');
  assert.ok(!/\.\s*innerHTML\s*=/.test(js), 'Admin Portal JS must remain strictly zero-innerHTML');
});

test('Admin Portal: formatExactActivityAgo renders exact online/hours/minutes/days since logout', () => {
  const now = 1_760_000_000_000;
  assert.equal(formatExactActivityAgo(now, { isOnline: true, platforms: ['web', 'android'] }), 'Đang hoạt động (Web App · Android)');
  assert.equal(formatExactActivityAgo(now - 25_000, { nowMs: now }), 'Hoạt động vừa xong');
  assert.equal(formatExactActivityAgo(now - 18 * 60_000, { nowMs: now }), 'Hoạt động 18 phút trước');
  assert.equal(formatExactActivityAgo(now - (2 * 3600 + 15 * 60) * 1000, { nowMs: now }), 'Hoạt động 2 giờ 15 phút trước');
  assert.equal(formatExactActivityAgo(now - 3 * 3600 * 1000, { nowMs: now }), 'Hoạt động 3 giờ trước');
  assert.equal(formatExactActivityAgo(now - (2 * 86400 + 5 * 3600) * 1000, { nowMs: now }), 'Hoạt động 2 ngày 5 giờ trước');
  assert.equal(formatExactActivityAgo(now - 10 * 86400 * 1000, { nowMs: now }), 'Hoạt động 10 ngày trước');
  assert.equal(formatExactActivityAgo(0, { nowMs: now }), 'Chưa có dữ liệu hoạt động');
});

test('Admin Portal: Operation Fortress security & anti-leech telemetry renders cleanly with zero innerHTML', () => {
  assert.ok(TRUSTED_PRODUCTION_API_ORIGINS.includes('https://app.dunukha.store'));
  const summary = formatFortressTelemetrySummary({
    shields: {
      edgeOriginLockArmed: true,
      turnstileArmed: true,
      antiHotlinkActive: true,
      deepJsonAndHppGuardActive: true,
    },
    intrusion: { activeQuarantinedCount: 2, totalStrikesRecorded: 19 },
    antiLeech24h: { uploadsCount: 14, uploadsBytes: 12 * 1024 * 1024, signupsCount: 5, uniqueSignupIps: 4 },
  });
  assert.equal(summary.activeQuarantined, 2);
  assert.equal(summary.totalStrikes, 19);
  assert.equal(summary.uploadsCount24h, 14);
  assert.equal(summary.uploadsMb24h, '12.00 MB');
  assert.equal(summary.signupsCount24h, 5);
  assert.equal(summary.edgeOriginLockArmed, true);
  assert.equal(summary.turnstileArmed, true);

  const html = readFileSync(path.join(PORTAL_ROOT, 'index.html'), 'utf8');
  assert.ok(html.includes('id="fortress-telemetry-card"'));
  assert.ok(html.includes('id="fortress-quarantine-tbody"'));
  assert.ok(html.includes('id="fortress-events-tbody"'));
});

test('Admin Portal v9.0 SOC: posture formatter, PII masking, CSV formula neutralization (Members & Finance), and makeKpiCard regression check', () => {
  // Regression proof: makeKpiCard MUST be defined inside portal-app.js (fixes Tab 7 ReferenceError crash)
  const jsSource = readFileSync(path.join(PORTAL_ROOT, 'src', 'portal-app.js'), 'utf8');
  const htmlSource = readFileSync(path.join(PORTAL_ROOT, 'index.html'), 'utf8');
  assert.match(jsSource, /function\s+makeKpiCard\s*\(/);
  assert.ok(htmlSource.includes('id="tab-security"'), 'Missing Tab 10 SOC pane #tab-security');
  assert.ok(htmlSource.includes('id="cmd-palette-backdrop"'), 'Missing Quick Command Palette');
  assert.ok(htmlSource.includes('id="privacy-lock-overlay"'), 'Missing Privacy Lock Screen overlay');
  assert.ok(htmlSource.includes('id="lockdown-active-banner"'), 'Missing DEFCON Lockdown banner');
  assert.match(jsSource, /\/api\/v1\/admin-portal\/security\/command-center/);
  assert.match(jsSource, /\/api\/v1\/admin-portal\/security\/redteam-drill/);
  assert.match(jsSource, /\/api\/v1\/admin-portal\/security\/lockdown/);
  assert.match(jsSource, /\/api\/v1\/admin-portal\/security\/sessions\/revoke-all/);
  assert.match(jsSource, /\/api\/v1\/admin-portal\/auth\/refresh/);
  assert.ok(htmlSource.includes('id="soc-score-ring-svg"'), 'Missing CSP-safe SVG ring host #soc-score-ring-svg');
  assert.ok(htmlSource.includes('id="soc-run-redteam-drill-btn"'), 'Missing Red-Team Self-Probe button');
  assert.ok(htmlSource.includes('id="soc-drill-tbody"'), 'Missing Red-Team Self-Probe results table');
  assert.match(jsSource, /http:\/\/www\.w3\.org\/2000\/svg/);
  assert.match(jsSource, /document\.createElementNS\(/);
  assert.doesNotMatch(jsSource, /\.style\.[a-zA-Z]+\s*=/, 'Must not mutate inline .style properties under strict style-src self CSP');

  // CSP-safe SVG gauge arc geometry
  const arc0 = computeSocGaugeArc(0, 40);
  const arc50 = computeSocGaugeArc(50, 40);
  const arc100 = computeSocGaugeArc(100, 40);
  assert.equal(arc0.score, 0);
  assert.equal(arc0.dashOffset, arc0.circumference);
  assert.ok(Math.abs(arc50.dashOffset - arc50.circumference / 2) < 0.05);
  assert.equal(arc100.dashOffset, 0);

  // Red-Team drill audit classification & session cleanup / reentrancy / PII masking guards
  assert.equal(classifyAuditActionGroup('redteam_self_drill'), 'security');
  assert.match(jsSource, /let isRedTeamDrillRunning = false;/);
  assert.match(jsSource, /const drillMeta = document\.getElementById\('soc-drill-meta'\);/);
  assert.match(jsSource, /maskPiiDisplay\(session\.ipAddress, 'ip'\)/);
  assert.match(jsSource, /maskPiiDisplay\(ban\.ip, 'ip'\)/);
  assert.match(jsSource, /maskPiiDisplay\(item\.bankAccountNumber, 'bank'\)/);
  assert.match(jsSource, /maskPiiDisplay\(item\.accountHolderName, 'generic'\)/);

  // Security posture meta
  assert.equal(formatSecurityPostureMeta(96, 0).badgeVariant, 'emerald');
  assert.equal(formatSecurityPostureMeta(82, 0).badgeVariant, 'amber');
  assert.equal(formatSecurityPostureMeta(95, 1).badgeVariant, 'crimson');
  assert.equal(formatSecurityPostureMeta(40, 0).badgeVariant, 'crimson');

  // Session countdown & filename sanitizer & action classifier & PII masker
  assert.equal(formatSessionCountdown(0), '00:00');
  assert.equal(formatSessionCountdown(3599), '59:59');
  assert.equal(sanitizeDownloadFilename('../../evil<file>.csv'), 'evil-file-.csv');
  assert.equal(maskPiiDisplay('founder@dunukha.store', 'email'), 'fo***@dunukha.store');
  assert.equal(maskPiiDisplay('030903030309', 'bank'), '********0309');
  assert.equal(maskPiiDisplay('203.0.113.45', 'ip'), '203.0.*.*');
  assert.equal(classifyAuditActionGroup('admin_session_hijack_blocked'), 'auth');
  assert.equal(classifyAuditActionGroup('emergency_lockdown_armed'), 'security');
  assert.equal(classifyAuditActionGroup('grant_diamonds'), 'finance');
  assert.equal(classifyAuditActionGroup('force_stop_room'), 'moderation');

  // Finance & Members CSV formula-injection neutralization (OWASP CWE-1236)
  const finCsv = buildFinanceHoldersCsv([
    {
      userId: 'u1',
      username: 'whale1',
      displayName: '=HYPERLINK("http://evil","click")',
      vipTier: 9,
      isBanned: false,
      diamonds: 50000,
      diamondsValueVnd: 50000000,
      totalTopup: 50000,
      totalGiftReceived: 0,
      totalAdminGrant: 0,
      totalSpent: 0,
      totalCashedOut: 0,
      ledgerDrift: 0,
      isAnomaly: true,
      anomalyReason: '+SUM(A1:A9)',
    },
  ]);
  assert.equal(finCsv.charCodeAt(0), 0xfeff);
  assert.ok(finCsv.includes("'=HYPERLINK("));
  assert.ok(finCsv.includes("'+SUM(A1:A9)"));

  const memCsv = buildMembersCsv([
    {
      id: 'u2',
      username: 'mem1',
      displayName: '@CMD|calc',
      email: 'a@b.com',
      phoneE164: '+84901234567',
      phoneVerified: true,
      kycStatus: 'pending',
      vipTier: 2,
      diamonds: 100,
      stars: 20,
      totalRoomsCount: 1,
      totalLiveSeconds: 3600,
      isBanned: false,
      lastIp: '203.0.113.5',
    },
  ]);
  assert.equal(memCsv.charCodeAt(0), 0xfeff);
  assert.ok(memCsv.includes("'@CMD|calc"));
  assert.ok(memCsv.includes("'+84901234567"));
});

test('Admin Portal Edge Worker Red-Team: blocks scanner UAs, header smuggling, oversized URLs, and enforces Cloudflare Access RS256 JWKS when configured', async () => {
  const scratchRoot = path.resolve(process.env.USERPROFILE || '', '.gemini', 'antigravity', 'scratch', 'dnk-admin-portal');
  const workerFile = path.join(scratchRoot, 'worker', 'index.ts');
  if (!existsSync(workerFile)) return;

  const mod = await import(pathToFileURL(workerFile).href);
  const worker = mod.default;
  const okAssets = {
    async fetch() {
      return new Response('<!doctype html>', { status: 200 });
    },
  };

  // 1. Scanner UA -> 403
  const scanRes = await worker.fetch(
    new Request('https://admin.dunukha.store/', { headers: { 'User-Agent': 'sqlmap/1.8.4' } }),
    { ASSETS: okAssets },
  );
  assert.equal(scanRes.status, 403);
  assert.equal(scanRes.headers.get('x-dnk-admin-shield'), 'fortress-v90');

  // 2. Method / URL smuggling headers -> 400
  const smuggleRes = await worker.fetch(
    new Request('https://admin.dunukha.store/', { headers: { 'X-HTTP-Method-Override': 'POST' } }),
    { ASSETS: okAssets },
  );
  assert.equal(smuggleRes.status, 400);

  // 3. Oversized URL > 2048 chars -> 414
  const longUrlRes = await worker.fetch(
    new Request(`https://admin.dunukha.store/?q=${'a'.repeat(2100)}`),
    { ASSETS: okAssets },
  );
  assert.equal(longUrlRes.status, 414);

  // 4. Cryptographic Cloudflare Access RS256 JWKS Gate when CF_ACCESS_AUD + CF_ACCESS_TEAM_DOMAIN are set
  const kp = await crypto.subtle.generateKey(
    { name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' },
    true,
    ['sign', 'verify'],
  );
  const pubJwk = await crypto.subtle.exportKey('jwk', kp.publicKey);
  pubJwk.kid = 'test-kid-1';

  const b64u = (buf) => Buffer.from(buf).toString('base64url');
  const signAccessJwt = async (payloadObj) => {
    const hdr = b64u(JSON.stringify({ alg: 'RS256', kid: 'test-kid-1', typ: 'JWT' }));
    const pay = b64u(JSON.stringify(payloadObj));
    const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', kp.privateKey, new TextEncoder().encode(`${hdr}.${pay}`));
    return `${hdr}.${pay}.${b64u(new Uint8Array(sig))}`;
  };

  const nowSec = Math.floor(Date.now() / 1000);
  const validJwt = await signAccessJwt({
    aud: ['aud-dnk-admin-123'],
    iss: 'https://dnkteam.cloudflareaccess.com',
    exp: nowSec + 300,
    nbf: nowSec - 10,
  });
  const wrongAudJwt = await signAccessJwt({
    aud: ['aud-other-app'],
    iss: 'https://dnkteam.cloudflareaccess.com',
    exp: nowSec + 300,
  });
  const expiredJwt = await signAccessJwt({
    aud: ['aud-dnk-admin-123'],
    iss: 'https://dnkteam.cloudflareaccess.com',
    exp: nowSec - 60,
  });

  mod.clearJwksCacheForTest();
  const mockJwksFetch = async () => new Response(JSON.stringify({ keys: [pubJwk] }), { status: 200 });
  assert.equal(await mod.verifyCfAccessJwt(validJwt, 'aud-dnk-admin-123', 'dnkteam.cloudflareaccess.com', mockJwksFetch), true);
  assert.equal(await mod.verifyCfAccessJwt(wrongAudJwt, 'aud-dnk-admin-123', 'dnkteam.cloudflareaccess.com', mockJwksFetch), false);
  assert.equal(await mod.verifyCfAccessJwt(expiredJwt, 'aud-dnk-admin-123', 'dnkteam.cloudflareaccess.com', mockJwksFetch), false);

  // Missing assertion when Access Gate is armed -> 403 fail-closed
  const missingAssertionRes = await worker.fetch(new Request('https://admin.dunukha.store/'), {
    ASSETS: okAssets,
    CF_ACCESS_AUD: 'aud-dnk-admin-123',
    CF_ACCESS_TEAM_DOMAIN: 'dnkteam.cloudflareaccess.com',
  });
  assert.equal(missingAssertionRes.status, 403);
  assert.equal(missingAssertionRes.headers.get('x-dnk-access-gate'), 'armed');

  // Partial misconfiguration (CF_ACCESS_AUD set WITHOUT CF_ACCESS_TEAM_DOMAIN) MUST fail closed (503), NEVER fail open!
  const partialMisconfigRes = await worker.fetch(new Request('https://admin.dunukha.store/'), {
    ASSETS: okAssets,
    CF_ACCESS_AUD: 'aud-dnk-admin-123',
  });
  assert.equal(partialMisconfigRes.status, 503);
  assert.equal(partialMisconfigRes.headers.get('x-dnk-access-gate'), 'armed');
});

test('Admin Portal Reports 1-click intervention payloads, context actions, reason labels, and live pending badge', () => {
  const htmlSource = readFileSync(path.join(PORTAL_ROOT, 'index.html'), 'utf8');
  assert.match(htmlSource, /id="reports-pending-pill"/);
  assert.match(htmlSource, /id="subbadge-reports"/);
  assert.match(htmlSource, /id="badge-inbox-open"/);

  assert.equal(formatReportReasonLabel('abuse'), 'Xúc phạm / Quấy rối');
  assert.equal(formatReportReasonLabel('spam'), 'Spam / Quảng cáo');

  const roomActs = getAvailableReportQuickActions({ targetType: 'room' }).map((a) => a.action);
  assert.deepEqual(roomActs, ['stop_room', 'warn', 'ban_user', 'none']);

  const postActs = getAvailableReportQuickActions({ targetType: 'post' }).map((a) => a.action);
  assert.deepEqual(postActs, ['delete_post', 'warn', 'ban_user', 'none']);

  const userActs = getAvailableReportQuickActions({ targetType: 'user' }).map((a) => a.action);
  assert.deepEqual(userActs, ['warn', 'ban_user', 'stop_room', 'none']);

  const stopPayload = buildQuickReportResolutionPayload(
    { targetType: 'room', targetLabel: 'Room: Night Talk' },
    'stop_room',
  );
  assert.equal(stopPayload.status, 'resolved');
  assert.equal(stopPayload.action, 'stop_room');
  assert.ok(stopPayload.reason.length >= 3);

  const delPayload = buildQuickReportResolutionPayload(
    { targetType: 'post', targetLabel: 'Post: Spam' },
    'delete_post',
  );
  assert.equal(delPayload.status, 'resolved');
  assert.equal(delPayload.action, 'delete_post');

  const dismissPayload = buildQuickReportResolutionPayload({ targetType: 'user', targetLabel: 'User: Test' }, 'none');
  assert.equal(dismissPayload.status, 'dismissed');
  assert.equal(dismissPayload.action, 'none');
});
