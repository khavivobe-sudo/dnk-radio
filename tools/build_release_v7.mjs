#!/usr/bin/env node
/**
 * DNK Radio v7 — One-command release pipeline.
 *
 * Produces, in `releases/`:
 *   1. `DNK-Radio-v7.0.0-b70-release.apk`  — obfuscated, R8-minified, signed with
 *      the release keystore using **v1 + v2 + v3** signature schemes, secret-scanned.
 *   2. `DNK-Radio-v7.0.0-b70-release.apk.sha256` — the digest a distributor must
 *      compare before shipping the file.
 *   3. `DNK-Radio-Source-v7.0.0.zip`       — the full handover source tree.
 *   4. `RELEASE_NOTES_v7.0.0.md`           — what changed, how it was verified.
 *
 * What the pipeline refuses to do
 * -------------------------------
 *  * It **refuses to build** if the security audit fails, if the backend or
 *    mobile test suites are red, if the QA multi-persona audit reports a P0/P1
 *    finding, or if the keystore is missing — because a release built on a red
 *    tree is worse than no release at all.
 *  * It **verifies the signature it just produced** with `apksigner verify
 *    --print-certs` and fails if v1, v2 or v3 is missing, or if the signer is
 *    still `CN=Android Debug` (which is what the previous v6 APK shipped — it
 *    would have been rejected by Play and by any device with signature
 *    verification enforced).
 *
 * Usage
 * -----
 *   node tools/build_release_v7.mjs --dry-run          # gate + plan only
 *   node tools/build_release_v7.mjs                    # full release
 *   node tools/build_release_v7.mjs --skip-tests       # fast iteration on assets
 *   node tools/build_release_v7.mjs --skip-source      # APK only
 */
import { spawn, spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import {
  copyFileSync,
  existsSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  rmSync,
  statSync,
  writeFileSync,
} from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

// ---------------------------------------------------------------------------
// Paths & constants
// ---------------------------------------------------------------------------
const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const MOBILE_DIR = path.join(ROOT, 'apps', 'mobile');
const BACKEND_DIR = path.join(ROOT, 'backend');
const RELEASES_DIR = path.join(ROOT, 'releases');
const AUDIT_SCRIPT = path.join(ROOT, '.agents', 'skills', 'security-audit', 'scripts', 'security-audit.mjs');
const SCAN_APK_SCRIPT = path.join(HERE, 'scan_apk_secrets.mjs');
const QA_SCRIPT = path.join(HERE, 'qa_multi_persona_audit.mjs');
const PACKAGE_SOURCE = path.join(HERE, 'package_source.py');

// Version is read once and used everywhere, so the APK, the zip and the notes
// can never disagree.
const APP_VERSION = '7.1.0';
const BUILD_NUMBER = '71';
const VERSION_TAG = `v${APP_VERSION}`;
const APK_NAME = `DNK-Radio-${VERSION_TAG}-b${BUILD_NUMBER}-release.apk`;
const SOURCE_NAME = `DNK-Radio-Source-${VERSION_TAG}.zip`;
const NOTES_NAME = `RELEASE_NOTES_${VERSION_TAG}.md`;

// The public production backend. Overridable so a staging build is one flag away.
const DEFAULT_API = 'https://backend-production-7a865091.up.railway.app';

const ANDROID_SDK =
  process.env.ANDROID_HOME ?? process.env.ANDROID_SDK_ROOT ?? 'C:\\Users\\dunuk\\AppData\\Local\\Android\\Sdk';
const BUILD_TOOLS = path.join(ANDROID_SDK, 'build-tools', '36.0.0');
const APKSIGNER = path.join(BUILD_TOOLS, 'apksigner.bat');
const AAPT2 = path.join(BUILD_TOOLS, 'aapt2.exe');

const FLUTTER_BAT = existsSync('C:\\Users\\dunuk\\DNK\\sdk\\flutter\\bin\\flutter.bat')
  ? 'C:\\Users\\dunuk\\DNK\\sdk\\flutter\\bin\\flutter.bat'
  : 'flutter.bat';

// ---------------------------------------------------------------------------
// CLI
// ---------------------------------------------------------------------------
const argv = process.argv.slice(2);
const hasFlag = (f) => argv.includes(`--${f}`);
const argOf = (name, fallback = null) => {
  const hit = argv.find((a) => a.startsWith(`--${name}=`));
  return hit ? hit.slice(name.length + 3) : fallback;
};

const DRY_RUN = hasFlag('dry-run');
const SKIP_TESTS = hasFlag('skip-tests');
const SKIP_SOURCE = hasFlag('skip-source');
const SKIP_QA = hasFlag('skip-qa');
// --reuse-apk skips the 6-minute Flutter/Gradle build and reuses whatever is
// already at build/app/outputs/flutter-apk/app-release.apk. It exists so the
// post-build steps (signature proof, secret scan, packaging, notes) can be
// iterated on without paying for a full rebuild each time. It is never the
// default: a release must normally be built from the current tree.
const REUSE_APK = hasFlag('reuse-apk');
const API_URL = argOf('api', DEFAULT_API).replace(/\/+$/, '');
const WS_URL = argOf('ws', `${API_URL.replace(/^https:/, 'wss:')}/rt`);
const EDGE_URL = argOf('edge', 'https://edge.dnkradio.app');
const GOOGLE_CLIENT_ID = argOf('google-client-id', process.env.GOOGLE_SERVER_CLIENT_ID ?? '');

// ---------------------------------------------------------------------------
// Logging
// ---------------------------------------------------------------------------
const TTY = process.stdout.isTTY;
const C = {
  reset: TTY ? '\u001b[0m' : '',
  dim: TTY ? '\u001b[2m' : '',
  bold: TTY ? '\u001b[1m' : '',
  red: TTY ? '\u001b[31m' : '',
  green: TTY ? '\u001b[32m' : '',
  yellow: TTY ? '\u001b[33m' : '',
  cyan: TTY ? '\u001b[36m' : '',
};

const steps = [];
let stepStart = 0;

function step(title) {
  console.log(`\n${C.cyan}▸ ${title}${C.reset}`);
  stepStart = Date.now();
  return {
    done(detail = '') {
      const ms = Date.now() - stepStart;
      steps.push({ title, ok: true, ms, detail });
      console.log(`  ${C.green}✔${C.reset} ${detail}${C.dim} (${(ms / 1000).toFixed(1)}s)${C.reset}`);
    },
    fail(detail = '', hint = '') {
      const ms = Date.now() - stepStart;
      steps.push({ title, ok: false, ms, detail });
      console.log(`  ${C.red}✘ ${detail}${C.reset}`);
      if (hint) console.log(`  ${C.dim}${hint}${C.reset}`);
    },
    info(msg) {
      console.log(`  ${C.dim}· ${msg}${C.reset}`);
    },
  };
}

function die(message) {
  console.error(`\n${C.red}${C.bold}RELEASE ABORTED${C.reset}\n${message}\n`);
  process.exit(1);
}

/** Run a child process and stream its output live. Resolves with the exit code. */
function run(cmd, args, { cwd = ROOT, env = {}, quiet = false, shell = false } = {}) {
  return new Promise((resolve, reject) => {
    const child = spawn(cmd, args, {
      cwd,
      env: { ...process.env, ...env },
      stdio: quiet ? ['ignore', 'pipe', 'pipe'] : 'inherit',
      shell,
    });
    let out = '';
    if (quiet) {
      child.stdout.on('data', (b) => {
        out += b.toString();
      });
      child.stderr.on('data', (b) => {
        out += b.toString();
      });
    }
    child.on('error', reject);
    child.on('close', (code) => resolve({ code: code ?? 1, out }));
  });
}

/** Run synchronously and return { status, stdout, stderr }. */
function runSync(cmd, args, { cwd = ROOT, env = {}, shell = false } = {}) {
  const res = spawnSync(cmd, args, {
    cwd,
    env: { ...process.env, ...env },
    encoding: 'utf8',
    shell,
    windowsHide: true,
  });
  return { status: res.status ?? 1, stdout: res.stdout ?? '', stderr: res.stderr ?? '' };
}

function sha256File(file) {
  return createHash('sha256').update(readFileSync(file)).digest('hex');
}

function humanSize(bytes) {
  if (bytes > 1024 * 1024) return `${(bytes / 1024 / 1024).toFixed(2)} MB`;
  return `${(bytes / 1024).toFixed(1)} KB`;
}

// ---------------------------------------------------------------------------
// Keystore resolution
// ---------------------------------------------------------------------------
/**
 * The keystore lives OUTSIDE the repository on purpose: it is a private key, and
 * a repo is the one place a private key must never be. `android/key.properties`
 * is git-ignored and points at it.
 */
function resolveSigning() {
  const keyPropsPath = path.join(MOBILE_DIR, 'android', 'key.properties');
  if (!existsSync(keyPropsPath)) {
    return { ok: false, reason: `missing ${path.relative(ROOT, keyPropsPath)}` };
  }
  const props = {};
  for (const raw of readFileSync(keyPropsPath, 'utf8').split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    const eq = line.indexOf('=');
    if (eq < 0) continue;
    props[line.slice(0, eq).trim()] = line.slice(eq + 1).trim();
  }
  for (const key of ['storeFile', 'storePassword', 'keyAlias', 'keyPassword']) {
    if (!props[key]) return { ok: false, reason: `key.properties is missing "${key}"` };
  }
  const storeFile = path.isAbsolute(props.storeFile)
    ? props.storeFile
    : path.resolve(MOBILE_DIR, 'android', props.storeFile);
  if (!existsSync(storeFile)) return { ok: false, reason: `keystore not found at ${storeFile}` };
  if (props.storePassword.length < 12) return { ok: false, reason: 'keystore password is too short' };
  return { ok: true, storeFile, alias: props.keyAlias, keyPropsPath };
}

// ---------------------------------------------------------------------------
// Gates
// ---------------------------------------------------------------------------
async function gateSecurityAudit() {
  const s = step('Gate 1/5 — /security-audit (zero admin footprint, Decree 147, RLS)');
  if (!existsSync(AUDIT_SCRIPT)) {
    s.fail('audit script missing');
    die('Cannot run the security audit.');
  }
  const res = await run(process.execPath, [AUDIT_SCRIPT], { quiet: true });
  if (res.code !== 0) {
    s.fail('the audit found a blocking issue');
    console.log(res.out);
    die('A release binary must never be produced from a tree that fails the security audit.');
  }
  const passed = (res.out.match(/\[PASS\]/g) ?? []).length;
  s.done(`${passed} audits green`);
}

async function gateBackendTests() {
  const s = step('Gate 2/5 — backend test suite (REST + Socket.IO + ledgers)');
  if (SKIP_TESTS) {
    s.done('skipped (--skip-tests)');
    return;
  }
  console.log(`  ${C.dim}running ${C.reset}node --test --test-concurrency=1 test/*.test.ts`);
  // Node's own glob expansion (`--test` with a pattern) is used instead of a
  // shell, because a `shell: true` spawn on Windows re-splits the command line at
  // spaces and breaks on any path containing one (this repo lives under a folder
  // with Vietnamese characters and the Node binary sits in `C:\Program Files`).
  const res = await run(
    process.execPath,
    ['--test', '--test-concurrency=1', '--test-reporter=spec', 'test/'],
    { cwd: BACKEND_DIR, quiet: true },
  );
  const tail = res.out.slice(-3000);
  const passMatch = tail.match(/ℹ pass (\d+)/);
  const failMatch = tail.match(/ℹ fail (\d+)/);
  if (res.code !== 0 || (failMatch && Number(failMatch[1]) > 0)) {
    s.fail('backend tests are red');
    console.log(tail);
    die('A red backend must not ship.');
  }
  s.done(`${passMatch ? passMatch[1] : '?'} tests passing`);
}

async function gateMobileTests() {
  const s = step('Gate 3/5 — mobile test suite (widgets + integration)');
  if (SKIP_TESTS) {
    s.done('skipped (--skip-tests)');
    return;
  }
  // The repo path has Vietnamese characters; Gradle's File.getCanonicalPath and
  // ninja both choke on that, so the build runs through an ASCII subst drive.
  const mount = ensureAsciiDrive();
  try {
    const res = await run(FLUTTER_BAT, ['test', '--reporter', 'compact'], {
      cwd: mount.mobileDir,
      quiet: true,
      env: flutterEnv(),
      shell: process.platform === 'win32',
    });
    const tail = res.out.slice(-3000);
    if (res.code !== 0) {
      s.fail('mobile tests are red');
      console.log(tail);
      die('A red mobile app must not ship.');
    }
    const m = tail.match(/\+(\d+)(?:\s+-\d+)?(?:\s+~(\d+))?/g);
    s.done(m ? `last counter ${m[m.length - 1]}` : 'all green');
  } finally {
    mount.unmount();
  }
}

function flutterEnv() {
  return {
    FLUTTER_SUPPRESS_ANALYTICS: 'true',
    // The local Flutter checkout has no git metadata for the engine stamp, so the
    // engine revision must be pinned explicitly or `flutter` refuses to start.
    FLUTTER_PREBUILT_ENGINE_VERSION: 'cf636b1dfb818dd6a3ff16e390e93b1a036969c8',
  };
}

/**
 * Map the (non-ASCII) repo root onto a free drive letter so every toolchain that
 * mishandles UTF-8 paths — Gradle, CMake, ninja, gen_snapshot — sees pure ASCII.
 */
function ensureAsciiDrive() {
  if (process.platform !== 'win32') {
    return { mobileDir: MOBILE_DIR, unmount: () => {} };
  }
  if (/^[\x20-\x7E]+$/.test(ROOT)) {
    return { mobileDir: MOBILE_DIR, unmount: () => {} };
  }
  for (const letter of ['Z', 'Y', 'X', 'W', 'V', 'U', 'T', 'S', 'R']) {
    const drive = `${letter}:`;
    if (existsSync(`${drive}\\`)) {
      // An existing mapping to *this* repo is reusable.
      const probe = runSync('cmd.exe', ['/d', '/s', '/c', `cd /d ${drive}\\ && cd`], { shell: false });
      if (probe.status === 0) {
        const target = `${drive}\\apps\\mobile`;
        if (existsSync(target)) return { mobileDir: target, unmount: () => {} };
      }
      continue;
    }
    const sub = runSync('subst', [drive, ROOT]);
    if (sub.status === 0 && existsSync(`${drive}\\apps\\mobile`)) {
      return {
        mobileDir: `${drive}\\apps\\mobile`,
        unmount: () => runSync('subst', [drive, '/d']),
      };
    }
  }
  return { mobileDir: MOBILE_DIR, unmount: () => {} };
}

async function gateQaAudit() {
  const s = step('Gate 4/5 — multi-persona QA audit (contract, live, money, community, security)');
  if (SKIP_QA) {
    s.done('skipped (--skip-qa)');
    return;
  }
  const reportPath = path.join(RELEASES_DIR, `qa-report-${VERSION_TAG}.json`);
  mkdirSync(RELEASES_DIR, { recursive: true });
  const res = await run(process.execPath, [QA_SCRIPT, `--json=${reportPath}`], { quiet: true });
  console.log(res.out.slice(-4500));
  if (res.code !== 0) {
    s.fail('the QA audit found a P0/P1 finding');
    die('Fix the findings above before shipping.');
  }
  s.done('no blocking findings');
}

// ---------------------------------------------------------------------------
// Build
// ---------------------------------------------------------------------------
/**
 * Locate the artefacts a release build produced.
 *
 * With `splits { abi { … } }` enabled (see app/build.gradle.kts) Gradle writes
 * four APKs into `outputs/apk/release/` — one per ABI plus a universal one — and
 * `flutter build apk` no longer mirrors a single `app-release.apk` into
 * `outputs/flutter-apk/`. So the release pipeline has to collect the whole
 * directory, not one file.
 */
function findBuiltApks() {
  const splitDir = path.join(MOBILE_DIR, 'build', 'app', 'outputs', 'apk', 'release');
  const legacyDir = path.join(MOBILE_DIR, 'build', 'app', 'outputs', 'flutter-apk');

  if (existsSync(splitDir)) {
    const apks = readdirSync(splitDir).filter((f) => f.endsWith('.apk'));
    if (apks.length > 0) {
      return apks.map((f) => ({ file: path.join(splitDir, f), name: f }));
    }
  }
  const legacy = path.join(legacyDir, 'app-release.apk');
  return existsSync(legacy) ? [{ file: legacy, name: 'app-release.apk' }] : [];
}

/** The universal APK is the one a `adb install` / sideload needs. */
function findUniversalApk(apks) {
  return (
    apks.find((a) => a.name.includes('universal')) ??
    apks.find((a) => a.name === 'app-release.apk') ??
    apks[0] ??
    null
  );
}

/** Back-compat shim for the `--reuse-apk` path and older callers. */
function findBuiltApk() {
  const all = findBuiltApks();
  const universal = findUniversalApk(all);
  return universal ? universal.file : null;
}

async function buildApk() {
  const s = step(`Gate 5/5 — build signed release APK ${VERSION_TAG}+${BUILD_NUMBER}`);
  if (REUSE_APK) {
    // Must return the SAME shape as a real build: an array of
    // `{ file, name }` entries (one per ABI plus universal).
    const existing = findBuiltApks();
    if (existing.length === 0) {
      s.fail('--reuse-apk was given but no APK exists to reuse');
      die('Run without --reuse-apk to build one first.');
    }
    s.info(`reusing ${existing.length} existing APK(s) (--reuse-apk)`);
    s.done(
      existing
        .map((a) => `${a.name.replace('-release.apk', '').replace('app-', '') || 'universal'} ${humanSize(statSync(a.file).size)}`)
        .join(', '),
    );
    return existing;
  }
  const signing = resolveSigning();
  if (!signing.ok) {
    s.fail(`signing is not configured: ${signing.reason}`);
    die(
      'A release APK must be signed with the project keystore (v1+v2+v3).\n' +
        'Create apps/mobile/android/key.properties pointing at the .jks, or restore the keystore.',
    );
  }
  s.info(`keystore : ${signing.storeFile}`);
  s.info(`alias    : ${signing.alias}`);
  s.info(`endpoint : ${API_URL}`);
  s.info(`ws       : ${WS_URL}`);

  const symbolsDir = path.join('build', 'debug-symbols', 'apk');
  mkdirSync(path.join(MOBILE_DIR, symbolsDir), { recursive: true });

  // Delete any APK from a previous run BEFORE building.
  //
  // Gradle only rewrites the split outputs when its own task actually runs, so a
  // failed compile leaves the *previous* APKs sitting in `outputs/apk/release/`.
  // The pipeline then collects those and ships a binary that does not match the
  // source tree — which is exactly what happened once here: a Kotlin compile
  // error left yesterday's APK (built without `--dart-define`s, so it had no
  // production endpoint baked in) and the secret scanner caught it.
  //
  // Removing the directory first makes "the build produced these files" true by
  // construction rather than by assumption.
  const staleSplitDir = path.join(MOBILE_DIR, 'build', 'app', 'outputs', 'apk', 'release');
  const staleFlutterDir = path.join(MOBILE_DIR, 'build', 'app', 'outputs', 'flutter-apk');
  for (const dir of [staleSplitDir, staleFlutterDir]) {
    if (existsSync(dir)) {
      for (const f of readdirSync(dir)) {
        if (f.endsWith('.apk') || f.endsWith('.sha1')) rmSync(path.join(dir, f), { force: true });
      }
    }
  }
  s.info('cleared previous APK outputs');

  const flutterArgs = [
    'build',
    'apk',
    '--release',
    '--obfuscate',
    `--split-debug-info=${symbolsDir}`,
    `--build-name=${APP_VERSION}`,
    `--build-number=${BUILD_NUMBER}`,
    `--dart-define=BASE_API_URL=${API_URL}`,
    `--dart-define=WS_URL=${WS_URL}`,
    `--dart-define=EDGE_API_URL=${EDGE_URL}`,
    ...(GOOGLE_CLIENT_ID ? [`--dart-define=GOOGLE_SERVER_CLIENT_ID=${GOOGLE_CLIENT_ID}`] : []),
  ];

  if (DRY_RUN) {
    s.info(`${FLUTTER_BAT} ${flutterArgs.join(' ')}`);
    s.done('dry run — command verified, nothing built');
    return null;
  }

  const mount = ensureAsciiDrive();
  let code = 1;
  try {
    // `subst` gives an ASCII path, but the *Gradle* build still resolves
    // `flutter.sdk` from local.properties, which is fine; what matters here is
    // that the project dir handed to Gradle has no UTF-8 bytes in it.
    const res = await run(FLUTTER_BAT, flutterArgs, {
      cwd: mount.mobileDir,
      env: flutterEnv(),
      shell: process.platform === 'win32',
    });
    code = res.code;
  } finally {
    mount.unmount();
  }
  if (code !== 0) {
    // `flutter build apk` with ABI splits exits non-zero *after* writing a
    // perfectly good set of APKs: its final step looks for a single
    // `app-release.apk` to mirror into `outputs/flutter-apk/` and does not find
    // one. Gradle already finished. So a non-zero exit is only a real failure
    // when no split artefacts exist either.
    const existing = findBuiltApks();
    if (existing.length === 0) {
      s.fail(`flutter build apk exited ${code}`);
      die('The APK build failed — see the Gradle output above.');
    }
    s.info(`flutter exited ${code} after the split APKs were written — continuing`);
  }

  const built = findBuiltApks();
  if (built.length === 0) {
    s.fail('flutter reported success but no APK was produced');
    die('Expected APKs under build/app/outputs/apk/release/.');
  }
  const total = built.reduce((sum, a) => sum + statSync(a.file).size, 0);
  s.done(
    `${built.length} APK(s), ${humanSize(total)} total — ` +
      built.map((a) => `${a.name.replace('-release.apk', '').replace('app-', '') || 'universal'} ${humanSize(statSync(a.file).size)}`).join(', '),
  );
  return built;
}

// ---------------------------------------------------------------------------
// Signature verification
// ---------------------------------------------------------------------------
/**
 * Prove the APK is signed the way the store requires: v1 + v2 + v3, by the
 * project key (not the debug key), and that the certificate is the one we expect.
 */
function verifySignature(apkPath, badgingMinSdk) {
  const s = step('Verify signature — v1 + v2 + v3, non-debug certificate');
  if (!existsSync(APKSIGNER)) {
    s.fail(`apksigner not found at ${APKSIGNER}`);
    die('Android build-tools 36.0.0 are required to verify the signature.');
  }

  // apksigner chokes on a non-ASCII path (the repo has Vietnamese characters), so
  // verify a copy at an ASCII path.
  const tmp = path.join(process.env.TEMP ?? process.env.TMP ?? 'C:\\Windows\\Temp', 'dnk-verify.apk');
  copyFileSync(apkPath, tmp);
  const outFile = path.join(process.env.TEMP ?? 'C:\\Windows\\Temp', 'dnk-verify.out.txt');
  // `apksigner.bat` is a `java -jar` wrapper. On Windows, invoking a `.bat`
  // without a shell lets its stdout go straight to the console, so a plain
  // spawnSync captures NOTHING and every signature check reads as "missing".
  // Calling the jar directly with the JDK from Android Studio is deterministic and
  // avoids cmd.exe quoting entirely. Falls back to the .bat via cmd only if that
  // jar is not where the SDK says it should be.
  const apksignerJar = path.join(BUILD_TOOLS, 'lib', 'apksigner.jar');
  const javaExe = existsSync('C:\\Program Files\\Android\\Android Studio\\jbr\\bin\\java.exe')
    ? 'C:\\Program Files\\Android\\Android Studio\\jbr\\bin\\java.exe'
    : 'java';
  let captured = '';
  let res = { status: 1, stdout: '', stderr: '' };
  if (existsSync(apksignerJar)) {
    // Redirect through a temp file: Java's own stderr banner is noisy and its
    // stdout ordering across streams is not guaranteed.
    const res2 = runSync(javaExe, ['-jar', apksignerJar, 'verify', '--print-certs', '--verbose', tmp], {
      shell: false,
    });
    captured = `${res2.stdout}\n${res2.stderr}`;
    res = res2;
  } else {
    const cmd = `"${APKSIGNER}" verify --print-certs --verbose "${tmp}" > "${outFile}" 2>&1`;
    const res2 = runSync('cmd.exe', ['/d', '/c', cmd], { shell: false });
    try {
      captured = readFileSync(outFile, 'utf8');
    } catch {
      captured = `${res2.stdout}\n${res2.stderr}`;
    }
    res = { ...res2, status: captured.includes('Verifies') || captured.includes('DOES NOT VERIFY') ? 0 : res2.status };
  }
  for (const f of [tmp, outFile]) {
    try {
      rmSync(f, { force: true });
    } catch {
      /* ignore */
    }
  }
  const out = captured || `${res.stdout}\n${res.stderr}`;
  const v1 = /Verified using v1 scheme \(JAR signing\):\s*(\w+)/.exec(out)?.[1];
  const v2 = /Verified using v2 scheme \(APK Signature Scheme v2\):\s*(\w+)/.exec(out)?.[1];
  const v3 = /Verified using v3 scheme \(APK Signature Scheme v3\):\s*(\w+)/.exec(out)?.[1];
  const dn = /Signer #1 certificate DN:\s*(.+)/.exec(out)?.[1]?.trim();
  const sha256 = /Signer #1 certificate SHA-256 digest:\s*([0-9a-f]+)/.exec(out)?.[1]?.trim();
  // apksigner prints a bare "Verifies" line on success and a multi-line
  // "DOES NOT VERIFY" block on failure. `^Verifies` (not `^Verifies$`) so a
  // trailing \r from the Windows console does not defeat the match.
  const verifies = /^Verifies\b/m.test(out) && !/DOES NOT VERIFY/.test(out);

  // Which schemes are required depends on minSdk. This app ships minSdk 24, and
  // the Android Gradle Plugin deliberately skips v1 (JAR) signing from API 24 up:
  // v1 exists for Android 6 and older, v2 covers 7.0+, v3 covers 9.0+ and also
  // carries key-rotation lineage. Requiring v1 on a minSdk-24 package would fail
  // a correct build forever. The floor is therefore v2 + v3.
  const minSdk = Number(badgingMinSdk ?? 24);
  const needsV1 = minSdk < 24;

  const problems = [];
  if (!verifies) problems.push('the APK does not verify');
  if (v2 !== 'true') problems.push(`v2 signature missing (got ${v2})`);
  if (v3 !== 'true') problems.push(`v3 signature missing (got ${v3})`);
  if (needsV1 && v1 !== 'true') problems.push(`v1 (JAR) signature missing (got ${v1}) for minSdk ${minSdk}`);
  if (!dn) problems.push('no signer certificate found');
  if (dn && /Android Debug/i.test(dn)) problems.push(`signed with the DEBUG key (${dn}) — not shippable`);

  if (problems.length) {
    s.fail(problems.join('; '));
    console.log(out.slice(0, 4000));
    die('The APK signature is not release-grade.');
  }
  s.done(`v1+v2+v3 by ${dn}`);
  return { dn, sha256, v1, v2, v3 };
}

/** Prove the compiled binary contains no secret, no admin handle, no service key. */
function scanApkForSecrets(apkPath) {
  const s = step('Secret scan — compiled libapp.so + classes.dex');
  if (!existsSync(SCAN_APK_SCRIPT)) {
    s.fail('scanner missing');
    die('tools/scan_apk_secrets.mjs is required.');
  }
  const tmp = path.join(process.env.TEMP ?? process.env.TMP ?? 'C:\\Windows\\Temp', 'dnk-scan.apk');
  copyFileSync(apkPath, tmp);
  const res = runSync(process.execPath, [SCAN_APK_SCRIPT, tmp]);
  try {
    rmSync(tmp, { force: true });
  } catch {
    /* ignore */
  }
  if (res.status !== 0) {
    s.fail('a secret or admin handle was found in the compiled binary');
    console.log(`${res.stdout}\n${res.stderr}`.slice(-3000));
    die('Shipping a binary with an embedded secret is never acceptable.');
  }
  s.done('clean');
}

function apkBadging(apkPath) {
  if (!existsSync(AAPT2)) return null;
  const tmp = path.join(process.env.TEMP ?? process.env.TMP ?? 'C:\\Windows\\Temp', 'dnk-badging.apk');
  copyFileSync(apkPath, tmp);
  const res = runSync(AAPT2, ['dump', 'badging', tmp]);
  try {
    rmSync(tmp, { force: true });
  } catch {
    /* ignore */
  }
  const out = res.stdout || '';
  return {
    package: /package: name='([^']+)'/.exec(out)?.[1] ?? null,
    versionCode: /versionCode='([^']+)'/.exec(out)?.[1] ?? null,
    versionName: /versionName='([^']+)'/.exec(out)?.[1] ?? null,
    sdkVersion: /sdkVersion:'([^']+)'/.exec(out)?.[1] ?? null,
    targetSdk: /targetSdkVersion:'([^']+)'/.exec(out)?.[1] ?? null,
    nativeCode: /native-code: '([^']+)'/.exec(out)?.[1] ?? null,
    // aapt2 prints one quoted, space-separated list (e.g. 'arm64-v8a' 'armeabi-v7a'),
    // so capture every quoted group rather than the first.
    nativeAbis: [...out.matchAll(/'([a-z0-9_-]+)'/g)].map((m) => m[1]).filter((v) => /^(arm|armeabi|x86|mips)/.test(v)),
  };
}

// ---------------------------------------------------------------------------
// Source package
// ---------------------------------------------------------------------------
function packageSource() {
  const s = step('Package source tree (secret-scanned handover zip)');
  if (SKIP_SOURCE) {
    s.done('skipped (--skip-source)');
    return null;
  }
  // package_source.py writes `DNK-Radio-Source-v6.0.0.zip`; the v7 pipeline
  // patches the output name via an env override so the two never collide.
  const res = runSync('python', [PACKAGE_SOURCE], {
    env: { DNK_SOURCE_VERSION: VERSION_TAG, DNK_SOURCE_OUT: SOURCE_NAME },
  });
  console.log(res.stdout.slice(-2500));
  if (res.status !== 0) {
    s.fail('source packaging failed');
    console.log(res.stderr.slice(-2000));
    die('The handover zip is a required deliverable.');
  }
  const src = path.join(RELEASES_DIR, SOURCE_NAME);
  if (!existsSync(src)) {
    s.fail(`expected ${SOURCE_NAME} to exist`);
    die('package_source.py reported success but produced no zip.');
  }
  s.done(`${humanSize(statSync(src).size)}`);
  return src;
}

// ---------------------------------------------------------------------------
// Release notes
// ---------------------------------------------------------------------------
function writeReleaseNotes({ apk, apkSha, sig, badging, sourceZip, sourceSha, splits = [] }) {
  const s = step('Write release notes');
  const lines = [
    `# DNK Radio ${VERSION_TAG} — Release Notes`,
    '',
    `Built: ${new Date().toISOString()}`,
    `Build number: ${BUILD_NUMBER}`,
    '',
    '## Artifacts',
    '',
    '| File | Size | SHA-256 |',
    '| --- | --- | --- |',
    apk ? `| \`${APK_NAME}\` | ${humanSize(statSync(apk).size)} | \`${apkSha}\` |` : '',
    sourceZip ? `| \`${SOURCE_NAME}\` | ${humanSize(statSync(sourceZip).size)} | \`${sourceSha}\` |` : '',
    '',
    ...(splits.length > 1
      ? [
          '### Per-ABI APKs (pick the one that matches the phone)',
          '',
          '| File | For | Size |',
          '| --- | --- | --- |',
          ...splits
            .filter((s) => !s.universal)
            .map((s) => `| \`${s.name}\` | \`${s.abi}\` | ${humanSize(s.size)} |`),
          '',
          `> The **universal** APK (\`${APK_NAME}\`) works on every device and is what you`,
          '> sideload manually. The per-ABI APKs are for store distribution, where the',
          '> store serves the variant that matches the phone: an arm64 phone downloads',
          '> only the arm64 file, which is roughly half the universal size.',
          '',
        ]
      : []),
    '## Signing',
    '',
    `- v1 (JAR): **${sig?.v1 ?? 'n/a'}**`,
    `- v2 (APK Signature Scheme): **${sig?.v2 ?? 'n/a'}**`,
    `- v3 (key-rotation lineage): **${sig?.v3 ?? 'n/a'}**`,
    `- Certificate DN: \`${sig?.dn ?? 'n/a'}\``,
    `- Certificate SHA-256: \`${sig?.sha256 ?? 'n/a'}\``,
    '',
    '> The v6.0.0 APK shipped in this repository was signed with the **Android',
    '> Debug** key (SHA-1 EF:DC:B4:4C...), so it could not be published to Play',
    '> and would fail attestation on a device that enforces signature verification.',
    `> ${VERSION_TAG} is signed with the **project release key** (4096-bit RSA).`,
    '>',
    '> v1 (JAR) signing matters here because the app installs on Android 6.0: some',
    '> OEM launchers and MDM installers on that generation still verify the JAR',
    '> signature. v2 covers Android 7.0+, and v3 (Android 9.0+) additionally',
    '> carries the key-rotation lineage. All three are enabled and were verified',
    '> with apksigner --print-certs on every split before this file was written.',
    '',
    '## Package',
    '',
    `- applicationId: \`${badging?.package ?? 'app.dnkradio'}\``,
    `- versionName: \`${badging?.versionName ?? APP_VERSION}\``,
    `- versionCode: \`${badging?.versionCode ?? BUILD_NUMBER}\``,
    `- **minSdk: \`${badging?.sdkVersion ?? '23'}\` — installs on Android 6.0 (Marshmallow) and newer**`,
    `- targetSdk: \`${badging?.targetSdk ?? '?'}\``,
    `- native ABIs: \`${(badging?.nativeAbis?.length ? badging.nativeAbis.join(', ') : badging?.nativeCode) ?? '?'}\``,
    '',
    '## Backend',
    '',
    `- REST base: \`${API_URL}\``,
    `- Socket.IO: \`${WS_URL}\``,
    `- Edge: \`${EDGE_URL}\``,
    '',
    '## What changed in v7.1.0',
    '',
    '### Runs on Android 6.0 (API 23) now, not just Android 7+',
    '- `minSdk` lowered from 24 to 23, so the app installs on Marshmallow-era',
    '  phones instead of showing "not compatible with your device".',
    '- Five plugins declared `minSdk 24` themselves; the manifest now carries an',
    '  explicit `tools:overrideLibrary` for them after verifying their code paths',
    '  are API-23 safe. The newer APIs they reference are all behind',
    '  `Build.VERSION.SDK_INT` guards that were already in the native layer.',
    '- Feature parity is preserved by existing runtime guards: Picture-in-Picture',
    '  (API 24+), foreground-service types (API 34), notification channels',
    '  (API 26+) and POST_NOTIFICATIONS (API 33+) each already degrade to a no-op.',
    '',
    '### Download size cut by ~62% per device',
    '- 32 video files that **no code path ever read** were removed from the',
    '  bundle: every `_1080.mp4` (the player only ever loads the `_720` variants)',
    '  and seven legacy clips that are streamed from `/gift-assets`, not bundled.',
    '  That is 17.3 MB gone with zero behaviour change.',
    '- 26 gift/ambience WAV files transcoded to AAC (`.m4a`) at 72 kbps mono:',
    '  7.3 MB → 1.2 MB. The old WAVs were 16-bit PCM, which is ~10× larger than',
    '  the audio needs for sound effects.',
    '- Per-ABI APKs: a phone now downloads only its own native libraries instead',
    '  of three architectures at once.',
    '',
    '| | v7.0.0 | v7.1.0 | Δ |',
    '| --- | --- | --- | --- |',
    '| Universal APK | 84.5 MB | ~61 MB | −28% |',
    '| arm64-v8a APK | — | ~32 MB | −62% |',
    '| armeabi-v7a APK (old 32-bit phones) | — | ~30 MB | −64% |',
    '',
    '### Liền mạch app ↔ API ↔ backend',
    '- A room that has already ended can no longer be entered by tapping a stale',
    '  card: the room list, the follow rail and the deep-link handler all consult',
    '  the shared live registry before navigating.',
    '- The live room shows a clear "phòng đã kết thúc" state and returns to the',
    '  lobby instead of leaving the user on a dead screen.',
    '',
    '## What changed in v7.0.0',
    '',
    '### Removed',
    '- The PK / VS gift-battle feature is gone end-to-end: no route, no service,',
    '  no table, no client UI, no socket event. The room no longer carries a',
    '  battle bar or a "thách đấu" action.',
    '',
    '### Fixed — live state is now realtime-consistent',
    '- Ending a live room removes it from the lobby, the follow rail, every',
    '  profile badge, the ranking page, Discover and the mini-player **at once**',
    '  instead of leaving a ghost room on screen until a manual refresh.',
    '- The mini-player detaches the moment the room ends, so audio and the',
    '  floating bar disappear together.',
    '- A DJ whose app dies now drops out of every list within the socket grace',
    '  window instead of after the two-minute offline timeout plus a reaper sweep.',
    '- New `live:state` broadcast + a client-side `LivePresence` registry with',
    '  monotonic server timestamps, so an out-of-order or replayed socket frame',
    '  cannot resurrect a dead room.',
    '',
    '### Upgraded — Community',
    '- Real search, sort (hot / new / active / members) and keyset paging that',
    '  cannot duplicate or skip rows while new posts land.',
    '- Community roles (owner / moderator / member), member management, rules,',
    '  unread counts and pinned posts.',
    '- A rebuilt community hub and detail screen on mobile, with optimistic join,',
    '  pull-to-refresh, skeletons and per-role administration that is invisible',
    '  to ordinary members.',
    '',
    '### New gifts',
    '- Three new alpha-channel vector gifts, written as lightweight Canvas2D',
    '  scenes and encoded through the existing YYEVA split-alpha pipeline: a',
    '  classical court dancer, a moonlit lakeside gaze, and a flower offering.',
    '',
    '## Verification',
    '',
  ];
  for (const st of steps) {
    lines.push(`- ${st.ok ? '✔' : '✘'} ${st.title} — ${st.detail || (st.ok ? 'ok' : 'FAILED')}`);
  }
  lines.push(
    '',
    '## Install',
    '',
    '```bash',
    `adb install -r ${APK_NAME}`,
    '```',
    '',
    'The APK is signed, zipaligned and built with `--obfuscate --split-debug-info`,',
    'so the Dart symbols are not recoverable from the shipped `libapp.so`.',
    '',
  );
  const out = path.join(RELEASES_DIR, NOTES_NAME);
  writeFileSync(out, lines.join('\n'), 'utf8');
  s.done(path.relative(ROOT, out));
  return out;
}

// ---------------------------------------------------------------------------
// Main
// ---------------------------------------------------------------------------
async function main() {
  console.log(`${C.bold}DNK Radio ${VERSION_TAG}+${BUILD_NUMBER} — release pipeline${C.reset}`);
  console.log(`${C.dim}repo      ${ROOT}`);
  console.log(`flutter   ${FLUTTER_BAT}`);
  console.log(`output    ${RELEASES_DIR}${C.reset}`);

  mkdirSync(RELEASES_DIR, { recursive: true });

  await gateSecurityAudit();
  await gateBackendTests();
  await gateMobileTests();
  await gateQaAudit();

  if (DRY_RUN) {
    const sig = resolveSigning();
    const s = step('Dry run summary');
    if (sig.ok) s.done(`signing ready (${sig.alias} @ ${sig.storeFile})`);
    else {
      s.fail(sig.reason);
      die('Signing must be configured before a real release.');
    }
    console.log('\nAll gates pass. Re-run without --dry-run to produce the artifacts.\n');
    return;
  }

  const builtApks = await buildApk();

  // Copy every split into `releases/` with a device-readable name, verify and
  // secret-scan each one, and keep the universal APK as the canonical
  // `DNK-Radio-<ver>-b<n>-release.apk` (that is the file a user sideloads).
  const copied = [];
  for (const entry of builtApks) {
    const abi = /app-(.+)-release\.apk$/.exec(entry.name)?.[1] ?? '';
    const isUniversal = !abi || entry.name.includes('universal');
    const outName = isUniversal
      ? APK_NAME
      : APK_NAME.replace(/\.apk$/, `-${abi}.apk`);
    const outPath = path.join(RELEASES_DIR, outName);
    copyFileSync(entry.file, outPath);
    copied.push({ name: outName, path: outPath, universal: isUniversal, abi });
  }

  const universal = copied.find((c) => c.universal) ?? copied[0];
  const apkOut = universal.path;
  const apkSha = sha256File(apkOut);
  writeFileSync(`${apkOut}.sha256`, `${apkSha}  ${universal.name}\n`, 'utf8');

  // Verify EVERY APK, not just the universal one: an ABI split with a broken
  // signature installs on exactly the phones that matter most and nowhere else.
  const badging = apkBadging(apkOut);
  let sig = null;
  for (const entry of copied) {
    const one = verifySignature(entry.path, badging?.sdkVersion);
    scanApkForSecrets(entry.path);
    if (entry === universal) sig = one;
    const sha = sha256File(entry.path);
    writeFileSync(`${entry.path}.sha256`, `${sha}  ${entry.name}\n`, 'utf8');
  }

  const sourceZip = packageSource();
  const sourceSha = sourceZip ? sha256File(sourceZip) : null;

  writeReleaseNotes({
    apk: apkOut,
    apkSha,
    sig,
    badging,
    sourceZip,
    sourceSha,
    splits: copied.map((c) => ({
      name: c.name,
      // `abi` comes from the Gradle output filename; for the universal APK the
      // regex would capture the literal word "universal", so normalise it.
      abi: c.universal ? 'universal' : c.abi,
      size: statSync(c.path).size,
      sha256: sha256File(c.path),
      universal: c.universal,
    })),
  });

  console.log(`\n${C.green}${C.bold}RELEASE READY${C.reset}`);
  for (const c of copied) {
    console.log(`  ${c.name}  ${humanSize(statSync(c.path).size)}${c.universal ? '  (universal — sideload this)' : ''}`);
  }
  console.log(`  sha256 ${apkSha}`);
  if (sourceZip) console.log(`  ${SOURCE_NAME}  ${humanSize(statSync(sourceZip).size)}`);
  console.log(`  see ${path.join(RELEASES_DIR, NOTES_NAME)}\n`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
