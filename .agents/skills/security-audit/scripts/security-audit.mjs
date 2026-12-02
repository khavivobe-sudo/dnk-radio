#!/usr/bin/env node
/**
 * DNK Radio v6.0 — Deterministic Security, Reverse-Engineering & Decree 147 Audit
 *
 * Usage:
 *   node .agents/skills/security-audit/scripts/security-audit.mjs [--json]
 */
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..', '..', '..', '..');
const MOBILE_DIR = path.join(ROOT, 'apps', 'mobile');
const EDGE_DIR = path.join(ROOT, 'apps', 'edge-backend');
const ADMIN_PORTAL_DIR = path.join(ROOT, 'apps', 'admin-portal');
const BACKEND_DIR = path.join(ROOT, 'backend');

const wantJson = process.argv.includes('--json');

const SKIP_DIRS = new Set([
  '.dart_tool',
  'build',
  'node_modules',
  '.git',
  'Pods',
  '.gradle',
  '.idea',
]);

const TEXT_EXTS = new Set([
  '.dart',
  '.yaml',
  '.yml',
  '.json',
  '.xml',
  '.plist',
  '.kt',
  '.java',
  '.swift',
  '.m',
  '.h',
  '.gradle',
  '.kts',
  '.pro',
  '.html',
  '.js',
  '.ts',
  '.md',
  '.env',
]);

function walkFiles(dir, out = []) {
  if (!existsSync(dir)) return out;
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (SKIP_DIRS.has(entry.name)) continue;
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      walkFiles(full, out);
    } else if (entry.isFile()) {
      const ext = path.extname(entry.name).toLowerCase();
      if (TEXT_EXTS.has(ext) || entry.name.startsWith('.env')) {
        out.push(full);
      }
    }
  }
  return out;
}

const checks = [];
function addCheck(id, title, passed, details = []) {
  checks.push({ id, title, passed, details });
}

// ---------------------------------------------------------------------------
// 1. Zero Forbidden Admin & Secret Footprint in apps/mobile/
// ---------------------------------------------------------------------------
const FORBIDDEN_MOBILE_PATTERNS = [
  { label: 'staff admin identifier (thuyduy)', regex: /thuyduy/i },
  { label: 'staff admin identifier (chubosua)', regex: /chubosua/i },
  { label: 'Supabase service_role key', regex: /SUPABASE_SERVICE_ROLE_KEY|service_role/i },
  { label: 'Admin portal secret', regex: /ADMIN_PORTAL_JWT_SECRET|admin_secret/i },
  { label: 'PEM private key', regex: /BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY/ },
  { label: 'QA auto-login backdoor', regex: /QA_AUTO_LOGIN_USER|QA_AUTO_LOGIN_PASS|QA_PASS_/ },
  {
    label: 'Embedded mobile admin UI/API',
    regex: /\b(?:AdminDashboardPage|AdminReportsPage|AdminUsersPage|AdminFeedbackPage|HiddenInsightsPage|AdminOnly|AdminGuard|adminLogin)\b/,
  },
];

const mobileViolations = [];
for (const file of walkFiles(MOBILE_DIR)) {
  const rel = path.relative(ROOT, file).replace(/\\/g, '/');
  if (path.basename(file).startsWith('.env')) {
    mobileViolations.push(`${rel}: forbidden .env file inside apps/mobile`);
    continue;
  }
  const text = readFileSync(file, 'utf8');
  const lines = text.split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    for (const rule of FORBIDDEN_MOBILE_PATTERNS) {
      if (rule.regex.test(lines[i])) {
        mobileViolations.push(`${rel}:${i + 1} -> ${rule.label}`);
      }
    }
  }
}
addCheck(
  'MOBILE_ZERO_ADMIN_FOOTPRINT',
  'Zero admin identifiers, backdoors, or service secrets in apps/mobile/',
  mobileViolations.length === 0,
  mobileViolations,
);

// ---------------------------------------------------------------------------
// 2. Mobile Manifests (Android 14+ ForegroundService, iOS VoIP/Audio) & Assets
// ---------------------------------------------------------------------------
const manifestIssues = [];
const pubspecPath = path.join(MOBILE_DIR, 'pubspec.yaml');
if (!existsSync(pubspecPath)) {
  manifestIssues.push('Missing apps/mobile/pubspec.yaml');
} else {
  const pubspec = readFileSync(pubspecPath, 'utf8');
  if (/^\s*-\s*.*(?:\.env|\.jks|\.keystore|\.p12|key\.properties)/m.test(pubspec)) {
    manifestIssues.push('apps/mobile/pubspec.yaml bundles secret/signing files under assets');
  }
}

const androidManifestPath = path.join(
  MOBILE_DIR,
  'android',
  'app',
  'src',
  'main',
  'AndroidManifest.xml',
);
if (!existsSync(androidManifestPath)) {
  manifestIssues.push('Missing AndroidManifest.xml');
} else {
  const xml = readFileSync(androidManifestPath, 'utf8');
  for (const perm of [
    'android.permission.RECORD_AUDIO',
    'android.permission.FOREGROUND_SERVICE',
    'android.permission.FOREGROUND_SERVICE_MICROPHONE',
    'android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK',
    'android.permission.POST_NOTIFICATIONS',
  ]) {
    if (!xml.includes(perm)) {
      manifestIssues.push(`AndroidManifest.xml missing permission: ${perm}`);
    }
  }
}

const infoPlistPath = path.join(MOBILE_DIR, 'ios', 'Runner', 'Info.plist');
if (!existsSync(infoPlistPath)) {
  manifestIssues.push('Missing apps/mobile/ios/Runner/Info.plist');
} else {
  const plist = readFileSync(infoPlistPath, 'utf8');
  if (!plist.includes('UIBackgroundModes')) {
    manifestIssues.push('Info.plist missing UIBackgroundModes');
  }
  if (!/<string>\s*audio\s*<\/string>/.test(plist)) {
    manifestIssues.push('Info.plist missing UIBackgroundModes -> audio');
  }
  if (!/<string>\s*voip\s*<\/string>/.test(plist)) {
    manifestIssues.push('Info.plist missing UIBackgroundModes -> voip');
  }
  if (!plist.includes('NSMicrophoneUsageDescription')) {
    manifestIssues.push('Info.plist missing NSMicrophoneUsageDescription');
  }
}

addCheck(
  'MOBILE_MANIFESTS_AND_ASSETS',
  'Android 14+ ForegroundService, iOS Audio/VoIP Info.plist, and clean pubspec assets',
  manifestIssues.length === 0,
  manifestIssues,
);

// ---------------------------------------------------------------------------
// 3. PostgreSQL Row-Level Security (RLS) & Immutable Audit Trigger
// ---------------------------------------------------------------------------
const rlsIssues = [];
const migrationsDir = path.join(EDGE_DIR, 'supabase', 'migrations');
if (!existsSync(migrationsDir)) {
  rlsIssues.push('Missing apps/edge-backend/supabase/migrations directory');
} else {
  const sqlFiles = readdirSync(migrationsDir)
    .filter((f) => f.endsWith('.sql'))
    .sort();
  const combinedSql = sqlFiles
    .map((f) => readFileSync(path.join(migrationsDir, f), 'utf8'))
    .join('\n');

  const requiredRlsTables = [
    'users',
    'diamond_ledger',
    'star_ledger',
    'iap_receipts',
    'cashout_requests',
    'staff_admins',
    'admin_audit_logs',
    'moments_24h',
  ];
  for (const tbl of requiredRlsTables) {
    const enableRe = new RegExp(
      `ALTER\\s+TABLE\\s+(?:public\\.)?${tbl}\\s+ENABLE\\s+ROW\\s+LEVEL\\s+SECURITY`,
      'i',
    );
    const forceRe = new RegExp(
      `ALTER\\s+TABLE\\s+(?:public\\.)?${tbl}\\s+FORCE\\s+ROW\\s+LEVEL\\s+SECURITY`,
      'i',
    );
    if (!enableRe.test(combinedSql)) {
      rlsIssues.push(`Missing ENABLE ROW LEVEL SECURITY on table: ${tbl}`);
    }
    if (!forceRe.test(combinedSql)) {
      rlsIssues.push(`Missing FORCE ROW LEVEL SECURITY on table: ${tbl}`);
    }
  }
  if (!/prevent_admin_audit_mutation/i.test(combinedSql)) {
    rlsIssues.push('Missing immutable append-only trigger (prevent_admin_audit_mutation) on admin_audit_logs');
  }
  if (!/moments_24h_mutual_follow_select/i.test(combinedSql)) {
    rlsIssues.push('Missing server-side mutual-follow RLS policy on moments_24h');
  }
}

addCheck(
  'POSTGRES_RLS_AND_IMMUTABLE_AUDIT',
  'PostgreSQL RLS enabled + forced on all sensitive tables & append-only audit trigger',
  rlsIssues.length === 0,
  rlsIssues,
);

// ---------------------------------------------------------------------------
// 4. Edge High-Load Guardrails, Decree 147 OTP Gate & Zero-Trust Admin Isolation
// ---------------------------------------------------------------------------
const backendIssues = [];

const demoTokensPath = path.join(BACKEND_DIR, 'scripts', '.demo-tokens.json');
if (existsSync(demoTokensPath)) {
  backendIssues.push('backend/scripts/.demo-tokens.json must not exist in repository');
}

const backendConfigPath = path.join(BACKEND_DIR, 'src', 'config.ts');
if (existsSync(backendConfigPath)) {
  const cfgText = readFileSync(backendConfigPath, 'utf8');
  if (/Dnk@ThuyDuy2026|Dnk@ChuBoSua2026/.test(cfgText)) {
    backendIssues.push('backend/src/config.ts contains hardcoded default admin fallback passwords');
  }
}

const liveRoomActorPath = path.join(EDGE_DIR, 'src', 'durable-objects', 'LiveRoomActor.ts');
if (!existsSync(liveRoomActorPath)) {
  backendIssues.push('Missing apps/edge-backend/src/durable-objects/LiveRoomActor.ts');
} else {
  const actorText = readFileSync(liveRoomActorPath, 'utf8');
  if (!actorText.includes('250')) {
    backendIssues.push('LiveRoomActor.ts missing 250ms micro-batching interval');
  }
  if (!actorText.includes('seatVersion')) {
    backendIssues.push('LiveRoomActor.ts missing atomic seatVersion state tracking');
  }
  if (!actorText.includes('ll_hls')) {
    backendIssues.push('LiveRoomActor.ts missing WebRTC -> LL-HLS mega-room tiering');
  }
}

const decreeGatePath = path.join(EDGE_DIR, 'src', 'middleware', 'decree147Gate.ts');
if (!existsSync(decreeGatePath)) {
  backendIssues.push('Missing apps/edge-backend/src/middleware/decree147Gate.ts');
} else {
  const gateText = readFileSync(decreeGatePath, 'utf8');
  if (!gateText.includes('phoneVerified') || !gateText.includes('rateLimit')) {
    backendIssues.push('decree147Gate.ts missing Phone-OTP verification or Upstash Redis rate limit');
  }
}

const adminPortalEntry = path.join(ADMIN_PORTAL_DIR, 'index.html');
const zeroTrustGuard = path.join(EDGE_DIR, 'src', 'middleware', 'zeroTrustAdmin.ts');
if (!existsSync(adminPortalEntry)) {
  backendIssues.push('Missing standalone apps/admin-portal/index.html');
}
if (!existsSync(zeroTrustGuard)) {
  backendIssues.push('Missing Cloudflare Access Zero-Trust guard (zeroTrustAdmin.ts)');
} else {
  const ztText = readFileSync(zeroTrustGuard, 'utf8');
  if (!ztText.includes('cf-access-jwt-assertion')) {
    backendIssues.push('zeroTrustAdmin.ts does not validate Cf-Access-Jwt-Assertion header');
  }
}

addCheck(
  'EDGE_DECREE147_AND_ZERO_TRUST',
  'Decree 147 Phone-OTP gate, 250ms DO batcher, Zero-Trust Admin Portal & secret hygiene',
  backendIssues.length === 0,
  backendIssues,
);

// ---------------------------------------------------------------------------
// Report
// ---------------------------------------------------------------------------
const failed = checks.filter((c) => !c.passed);
if (wantJson) {
  console.log(JSON.stringify({ ok: failed.length === 0, checks }, null, 2));
} else {
  console.log('\nDNK Radio v6.0 — Security & Compliance Audit (/security-audit)');
  console.log('='.repeat(70));
  for (const c of checks) {
    console.log(`  [${c.passed ? 'PASS' : 'FAIL'}] ${c.id}: ${c.title}`);
    for (const d of c.details) {
      console.log(`         - ${d}`);
    }
  }
  console.log('='.repeat(70));
  console.log(
    failed.length === 0
      ? `AUDIT PASSED (${checks.length}/${checks.length} checks green)`
      : `AUDIT FAILED (${failed.length} check(s) failed)`,
  );
}

process.exit(failed.length === 0 ? 0 : 1);
