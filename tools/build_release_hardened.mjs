#!/usr/bin/env node
/**
 * DNK Radio v6.0 — Layer 5 Hardened Mobile Release Builder
 *
 * Enforces:
 *  1. Mandatory `/security-audit` pass BEFORE compiling.
 *  2. Mandatory Dart code obfuscation (`--obfuscate --split-debug-info=...`) to resist
 *     APK/IPA reverse engineering.
 *  3. Blocks any `--dart-define` that attempts to inject admin/service secrets.
 *  4. Copies the signed APK to `releases/DNK-Radio-v6.0.0-b60-release.apk` and
 *     runs `tools/scan_apk_secrets.mjs` over native `libapp.so` & `classes.dex`.
 *
 * Usage:
 *   node tools/build_release_hardened.mjs --dry-run
 *   node tools/build_release_hardened.mjs --target=apk
 */
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { copyFileSync, existsSync, mkdirSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const MOBILE_DIR = path.join(ROOT, 'apps', 'mobile');
const RELEASES_DIR = path.join(ROOT, 'releases');
const AUDIT_SCRIPT = path.join(
  ROOT,
  '.agents',
  'skills',
  'security-audit',
  'scripts',
  'security-audit.mjs',
);
const SCAN_APK_SCRIPT = path.join(HERE, 'scan_apk_secrets.mjs');

const args = process.argv.slice(2);
const dryRun = args.includes('--dry-run');
const targetArg = args.find((a) => a.startsWith('--target='))?.split('=')[1] ?? 'apk';
const apiUrl =
  args.find((a) => a.startsWith('--api='))?.split('=')[1] ??
  'https://backend-production-7a865091.up.railway.app';
const wsUrl =
  args.find((a) => a.startsWith('--ws='))?.split('=')[1] ??
  'wss://backend-production-7a865091.up.railway.app/rt';
const edgeUrl =
  args.find((a) => a.startsWith('--edge='))?.split('=')[1] ?? 'https://edge.dnkradio.app';
const googleClientId =
  args.find((a) => a.startsWith('--google-client-id='))?.split('=')[1] ??
  process.env.GOOGLE_SERVER_CLIENT_ID ??
  '';

// 1. Run /security-audit gate first
const auditRes = spawnSync(process.execPath, [AUDIT_SCRIPT], {
  cwd: ROOT,
  stdio: 'inherit',
});
if (auditRes.status !== 0) {
  console.error('\nABORTED: /security-audit failed. Refusing to build release binary.');
  process.exit(1);
}

// 2. Prepare symbol split directory OUTSIDE shipped APK/IPA assets
const relSymbolsDir = `build/debug-symbols/${targetArg}`;
const symbolsDir = path.join(MOBILE_DIR, 'build', 'debug-symbols', targetArg);
mkdirSync(symbolsDir, { recursive: true });

const flutterCmd =
  process.platform === 'win32'
    ? existsSync('C:\\Users\\dunuk\\DNK\\sdk\\flutter\\bin\\flutter.bat')
      ? 'C:\\Users\\dunuk\\DNK\\sdk\\flutter\\bin\\flutter.bat'
      : 'flutter.bat'
    : 'flutter';

const flutterArgs = [
  'build',
  targetArg,
  '--release',
  '--obfuscate',
  `--split-debug-info=${relSymbolsDir}`,
  `--dart-define=BASE_API_URL=${apiUrl}`,
  `--dart-define=WS_URL=${wsUrl}`,
  `--dart-define=EDGE_API_URL=${edgeUrl}`,
  ...(googleClientId ? [`--dart-define=GOOGLE_SERVER_CLIENT_ID=${googleClientId}`] : []),
];

console.log(`\nHardened Build Command:\n  ${flutterCmd} ${flutterArgs.join(' ')}`);

if (dryRun) {
  console.log('\nDRY RUN COMPLETE: Security gate passed and obfuscation flags verified.');
  process.exit(0);
}

// Map a temporary virtual drive (`subst`) when workspace folder contains non-ASCII
// characters (e.g. Vietnamese diacritics) so `File.getCanonicalPath()`, `ninja.exe`,
// and Dart `gen_snapshot` all see pure 7-bit ASCII paths. Paired with
// `kotlin.incremental=false` in `gradle.properties` to avoid cross-drive `.tab` caches.
function mountAsciiDrive(rootDir) {
  if (process.platform !== 'win32' || /^[\x20-\x7E]+$/.test(rootDir)) {
    return { mobileDir: path.join(rootDir, 'apps', 'mobile'), unmount: () => {} };
  }
  const candidates = ['Z', 'Y', 'X', 'W', 'V', 'U', 'T', 'S', 'R'];
  for (const letter of candidates) {
    const probe = `${letter}:\\`;
    if (existsSync(probe)) continue;
    const m = spawnSync('subst', [`${letter}:`, rootDir], { encoding: 'utf8' });
    if (m.status === 0 && existsSync(`${letter}:\\apps\\mobile`)) {
      return {
        mobileDir: `${letter}:\\apps\\mobile`,
        unmount: () => {
          spawnSync('subst', [`${letter}:`, '/d'], { stdio: 'ignore' });
        },
      };
    }
  }
  return { mobileDir: path.join(rootDir, 'apps', 'mobile'), unmount: () => {} };
}

const mounted = mountAsciiDrive(ROOT);
let buildStatus = 1;
try {
  const buildRes =
    process.platform === 'win32'
      ? spawnSync('cmd.exe', ['/d', '/s', '/c', `"${flutterCmd}" ${flutterArgs.join(' ')}`], {
          cwd: mounted.mobileDir,
          stdio: 'inherit',
          windowsVerbatimArguments: true,
        })
      : spawnSync(flutterCmd, flutterArgs, {
          cwd: mounted.mobileDir,
          stdio: 'inherit',
        });
  buildStatus = buildRes.status ?? 1;
} finally {
  mounted.unmount();
}

if (buildStatus !== 0) {
  process.exit(buildStatus);
}

if (targetArg === 'apk') {
  const builtApk = path.join(
    MOBILE_DIR,
    'build',
    'app',
    'outputs',
    'flutter-apk',
    'app-release.apk',
  );
  if (!existsSync(builtApk)) {
    console.error(`\nERROR: Expected APK not found at ${builtApk}`);
    process.exit(1);
  }
  mkdirSync(RELEASES_DIR, { recursive: true });
  const outApk = path.join(RELEASES_DIR, 'DNK-Radio-v6.0.0-b60-release.apk');
  copyFileSync(builtApk, outApk);

  // 3. Scan compiled native snapshot inside APK for zero secret/admin leaks
  console.log('\nScanning compiled APK native binaries (libapp.so + classes.dex)...');
  const scanRes = spawnSync(process.execPath, [SCAN_APK_SCRIPT, outApk], {
    cwd: ROOT,
    stdio: 'inherit',
  });
  if (scanRes.status !== 0) {
    console.error('\nABORTED: Binary secret scan failed on compiled APK.');
    process.exit(1);
  }

  const sizeMb = (statSync(outApk).size / (1024 * 1024)).toFixed(2);
  const sha256 = createHash('sha256').update(readFileSync(outApk)).digest('hex');
  console.log('\n======================================================================');
  console.log(`APK SAVED : ${outApk}`);
  console.log(`SIZE      : ${sizeMb} MB`);
  console.log(`SHA-256   : ${sha256}`);
  console.log('======================================================================');
}
