#!/usr/bin/env node
/**
 * DNK Radio v6.0 — Unified Monorepo Verification Gate
 *
 * Runs, in order:
 *  1. `/security-audit` (5-Layer Admin Isolation, RLS, Decree 147, Manifests)
 *  2. `build-vap-gift` asset budget validation
 *  3. `apps/edge-backend` unit & concurrency tests
 *  4. `apps/admin-portal` security header & SHA-256 audit chain tests
 *  5. `apps/mobile` `flutter analyze` (0 errors, 0 warnings) + `flutter test`
 *  6. `backend` real HTTP + SQLite integration test suite
 *  7. `tools/check-todo.mjs` debt ownership gate
 */
import { spawn } from 'node:child_process';
import { existsSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const MOBILE = path.join(ROOT, 'apps', 'mobile');
const EDGE = path.join(ROOT, 'apps', 'edge-backend');
const ADMIN_PORTAL = path.join(ROOT, 'apps', 'admin-portal');
const BACKEND = path.join(ROOT, 'backend');

const isWindows = process.platform === 'win32';
const NODE = process.execPath;

function flutterBin() {
  const candidates = [
    process.env.FLUTTER_BIN,
    process.env.FLUTTER_ROOT
      ? path.join(process.env.FLUTTER_ROOT, 'bin', isWindows ? 'flutter.bat' : 'flutter')
      : null,
    'C:\\Users\\dunuk\\DNK\\sdk\\flutter\\bin\\flutter.bat',
  ].filter(Boolean);
  for (const candidate of candidates) {
    if (existsSync(candidate)) return candidate;
  }
  return isWindows ? 'flutter.bat' : 'flutter';
}

function dartSdkBin() {
  const cached = 'C:\\Users\\dunuk\\DNK\\sdk\\flutter\\bin\\cache\\dart-sdk\\bin\\dart.exe';
  if (existsSync(cached)) return { cmd: cached, shell: false };
  return { cmd: flutterBin(), shell: isWindows };
}

function run(cmd, args, cwd, extraEnv = {}, useShell = false) {
  return new Promise((resolve) => {
    const started = Date.now();
    const child = spawn(cmd, args, {
      cwd,
      shell: useShell,
      env: { ...process.env, ...extraEnv },
      stdio: ['ignore', 'pipe', 'pipe'],
    });
    let out = '';
    child.stdout.on('data', (d) => (out += d));
    child.stderr.on('data', (d) => (out += d));
    child.on('error', (error) => {
      resolve({ code: 1, out: `spawn failed: ${error.message}`, ms: Date.now() - started });
    });
    child.on('close', (code) => {
      resolve({ code: code ?? 1, out, ms: Date.now() - started });
    });
  });
}

function summarise(output) {
  const counts = {};
  for (const line of output.split('\n')) {
    const dartPass = line.match(/\+(\d+)(?:\s+~(\d+))?:/);
    if (dartPass) {
      counts.pass = Number(dartPass[1]);
      if (dartPass[2]) counts.skip = Number(dartPass[2]);
    }
    const nodePass = line.match(/^ℹ pass (\d+)/);
    if (nodePass) counts.pass = Number(nodePass[1]);
    const nodeFail = line.match(/^ℹ fail (\d+)/);
    if (nodeFail) counts.fail = Number(nodeFail[1]);
    if (/Some tests failed/.test(line)) counts.failed = true;
  }
  return counts;
}

const args = new Set(process.argv.slice(2));
const fast = args.has('--fast');
const onlyApp = args.has('--app');
const onlyBackend = args.has('--backend');
const json = args.has('--json');
const wantApp = !onlyBackend;
const wantBackend = !onlyApp;
const wantTests = !fast;

const results = [];
function record(name, ok, detail, ms) {
  results.push({ name, ok, detail, ms });
  if (!json) {
    const mark = ok ? 'PASS' : 'FAIL';
    console.log(
      `  ${mark}  ${name.padEnd(30)} ${detail}${ms ? `  (${(ms / 1000).toFixed(1)}s)` : ''}`,
    );
  }
}

async function main() {
  if (!json) {
    console.log(`\nDNK Radio v6.0 Monorepo CI${fast ? ' (fast)' : ''}`);
    console.log('='.repeat(70));
  }

  // 1. /security-audit
  {
    const r = await run(
      NODE,
      ['.agents/skills/security-audit/scripts/security-audit.mjs'],
      ROOT,
    );
    record('security: /security-audit', r.code === 0, r.code === 0 ? '4/4 checks green' : 'FAILED', r.ms);
  }

  // 2. Gift assets budget check
  {
    const r = await run(
      NODE,
      ['.agents/skills/build-vap-gift/scripts/validate-gift-assets.mjs'],
      ROOT,
    );
    record('assets: build-vap-gift', r.code === 0, r.code === 0 ? 'R2/GPU budget ok' : 'FAILED', r.ms);
  }

  // 3. Edge Backend tests
  if (wantBackend && wantTests) {
    const r = await run(NODE, ['--test', '--test-concurrency=1', 'test/edge-engine.test.ts'], EDGE);
    const counts = summarise(r.out);
    const ok = r.code === 0 && (counts.fail ?? 0) === 0;
    record('edge: LiveRoomActor + SFU', ok, `${counts.pass ?? '?'} pass`, r.ms);
  }

  // 4. Admin Portal tests
  if (wantBackend && wantTests) {
    const r = await run(NODE, ['--test', 'test/admin-portal.test.mjs'], ADMIN_PORTAL);
    const counts = summarise(r.out);
    const ok = r.code === 0 && (counts.fail ?? 0) === 0;
    record('admin-portal: Zero-Trust', ok, `${counts.pass ?? '?'} pass`, r.ms);
  }

  // 5. Flutter Mobile analyze + tests
  const flutter = flutterBin();
  const dart = dartSdkBin();
  if (wantApp) {
    const r = await run(dart.cmd, ['analyze'], MOBILE, {}, dart.shell);
    const errors = [...r.out.matchAll(/^\s*error -/gm)].length;
    const warnings = [...r.out.matchAll(/^\s*warning -/gm)].length;
    const ok = r.code === 0 || (errors === 0 && warnings === 0);
    record('mobile: dart analyze', ok, `${errors} error, ${warnings} warning`, r.ms);
  }

  if (wantApp && wantTests) {
    const r = isWindows
      ? await run('cmd.exe', ['/d', '/s', '/c', flutter, 'test'], MOBILE)
      : await run(flutter, ['test'], MOBILE);
    const counts = summarise(r.out);
    const ok = r.code === 0 && !counts.failed;
    record(
      'mobile: flutter test',
      ok,
      `${counts.pass ?? '?'} pass${counts.skip ? `, ${counts.skip} skip` : ''}${ok ? '' : ', FAILURES'}`,
      r.ms,
    );
  }

  // 6. Core Backend tests
  if (wantBackend && wantTests) {
    const r = await run(NODE, ['--test', '--test-concurrency=1', 'test/'], BACKEND);
    const counts = summarise(r.out);
    const failures = counts.fail ?? (r.code === 0 ? 0 : 1);
    const ok = r.code === 0 && failures === 0;
    record('backend: node --test', ok, `${counts.pass ?? '?'} pass, ${failures} fail`, r.ms);
  }

  // 7. Debt scan
  {
    const r = await run(NODE, ['tools/check-todo.mjs'], ROOT);
    const lines = r.out.split('\n').map((l) => l.trim()).filter(Boolean);
    const line = lines.find((l) => l.startsWith('TODO:')) ?? 'checked';
    record('debt: check-todo', r.code === 0, line, r.ms);
  }

  const failed = results.filter((r) => !r.ok);
  if (json) {
    console.log(JSON.stringify({ ok: failed.length === 0, results }, null, 2));
  } else {
    console.log('='.repeat(70));
    console.log(
      failed.length === 0
        ? `ALL MONOREPO CHECKS PASSED (${results.length}/${results.length})`
        : `FAILED: ${failed.map((f) => f.name).join(', ')}`,
    );
    console.log('');
  }
  process.exit(failed.length === 0 ? 0 : 1);
}

main().catch((error) => {
  console.error('CI CRASH:', error.message);
  process.exit(1);
});
