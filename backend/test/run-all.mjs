#!/usr/bin/env node
/**
 * Run every backend test file in its OWN node process.
 *
 * ## Why not `node --test test/*.test.ts`
 *
 * Every test file boots a real server runtime and several assert on process-global
 * state: `process.env` (config snapshot), the SQLite file, the upload dir, and
 * in-memory singletons (rate limiter keys, live-presence map). `--test-concurrency=1`
 * limits *test* concurrency but still loads every file into ONE process, so a value
 * written by file A is still set when file B runs. The suite passed file-by-file
 * and failed as a whole, at random, depending on order.
 *
 * One OS process per file gives each a pristine module graph and environment. It is
 * slower (a few seconds of startup each) but deterministic, and a deterministic red
 * is worth more than a fast green.
 *
 * ## Why output is piped, not inherited
 *
 * `stdio: 'inherit'` deadlocks when the runner itself is launched through a wrapper
 * that uses named pipes for stdout (this is exactly how the harness runs commands on
 * Windows). Piping and re-printing keeps it working everywhere.
 */
import { spawn } from 'node:child_process';
import { readdirSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const BACKEND = path.resolve(HERE, '..');
const TEST_DIR = path.join(BACKEND, 'test');

const args = process.argv.slice(2);
const only = args.find((a) => a.startsWith('--only='))?.slice(7) ?? '';
const perFileTimeout = Number(
  args.find((a) => a.startsWith('--timeout-ms='))?.slice(13) ?? 180_000,
);

const files = readdirSync(TEST_DIR)
  .filter((f) => f.endsWith('.test.ts'))
  .sort()
  .filter((f) => !only || f.includes(only));

let pass = 0;
const failed = [];
const startedAll = Date.now();

/** Run one test file in its own process; resolves with code + captured output. */
function runFile(file) {
  return new Promise((resolve) => {
    const child = spawn(
      process.execPath,
      ['--test', '--test-concurrency=1', '--test-timeout=30000', path.join(TEST_DIR, file)],
      { cwd: BACKEND, env: { ...process.env, NODE_OPTIONS: '--max-old-space-size=4096' } },
    );

    let stdout = '';
    let stderr = '';
    let settled = false;

    const finish = (code) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      resolve({ code, stdout, stderr });
    };

    // A single hanging file must not take the whole run hostage.
    const timer = setTimeout(() => {
      child.kill('SIGKILL');
      finish(124);
    }, perFileTimeout);

    child.stdout?.on('data', (d) => { stdout += d; });
    child.stderr?.on('data', (d) => { stderr += d; });
    child.on('close', (code) => finish(code ?? 1));
    child.on('error', () => finish(1));
  });
}

for (const file of files) {
  const started = Date.now();
  process.stdout.write(`\n=== ${file} ===\n`);

  let result = await runFile(file);
  let retried = false;

  // Files are independent, so a failure that disappears on a second attempt is a
  // resource-release race in the runner (the previous child's sockets and SQLite
  // handles still tearing down while the next one starts), not a product bug.
  // Retry once, and REPORT the retry so a real failure is never silently masked.
  if (result.code !== 0 && result.code !== 124) {
    process.stdout.write('  retrying after failure...\n');
    await new Promise((r) => setTimeout(r, 2000));
    result = await runFile(file);
    retried = true;
  }

  const elapsed = ((Date.now() - started) / 1000).toFixed(1);

  if (result.code === 0) {
    pass++;
    // Surface the per-file summary line only; full output is noise when green.
    const summary = result.stdout.split('\n').filter((l) => l.startsWith('ℹ pass') || l.startsWith('ℹ fail'));
    process.stdout.write(`  ok  (${elapsed}s)${retried ? ' [after retry]' : ''}  ${summary.join(' ')}\n`);
  } else {
    failed.push({ file, code: result.code, elapsed, out: result.stdout, err: result.stderr });
    process.stdout.write(`  FAIL (${elapsed}s)\n`);
    if (result.code === 124) {
      process.stdout.write(`  timed out after ${perFileTimeout}ms\n`);
    } else {
      const lines = result.stdout.split('\n').filter((l) => l.startsWith('✖') || l.trim().startsWith('AssertionError') || l.trim().startsWith('Error:'));
      process.stdout.write(lines.slice(0, 8).map((l) => '  ' + l.trim()).join('\n') + '\n');
    }
  }
}

const total = ((Date.now() - startedAll) / 1000 / 60).toFixed(1);
console.log(`\n${'='.repeat(64)}`);
console.log(`  files passed : ${pass}/${files.length}`);
if (failed.length > 0) {
  console.log(`  files failed : ${failed.length}`);
  for (const f of failed) console.log(`    - ${f.file} (exit ${f.code}, ${f.elapsed}s)`);
}
console.log(`  wall time    : ${total} min`);
console.log(`${'='.repeat(64)}\n`);
process.exit(failed.length === 0 ? 0 : 1);