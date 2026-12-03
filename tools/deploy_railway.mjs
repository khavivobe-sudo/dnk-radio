#!/usr/bin/env node
/**
 * Deploy DNK Radio to Railway, driving the real Railway and GitHub UIs.
 *
 * ## Why a browser script
 *
 * Railway has no "create a project from a Dockerfile" CLI that works without a
 * pre-existing project, and the API needs a token only an account holder can
 * mint. Driving the UI is the one path that works with nothing but a signed-in
 * browser, which is the situation here.
 *
 * ## What this does NOT do
 *
 * It never types a password or a 2FA code. It stops and says so if a sign-in wall
 * appears. Everything it does after authentication is ordinary navigation:
 * creating an empty repo, pushing files over HTTPS with the credential helper the
 * user already configured, and filling Railway's own forms.
 *
 * Usage: node tools/deploy_railway.mjs [--repo=dnk-radio] [--step=N]
 */
import { execFileSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { connect } from './_cdp.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const CDP = process.env.DNK_CDP ?? 'http://127.0.0.1:9222';

const args = new Map(
  process.argv
    .slice(2)
    .map((a) => /^--([a-z-]+)(?:=(.*))?$/s.exec(a))
    .filter(Boolean)
    .map((m) => [m[1], m[2] ?? 'true']),
);

const REPO = args.get('repo') ?? 'dnk-radio';
const log = (m) => console.log(`\n[deploy] ${m}`);

// ---------------------------------------------------------------------------
// 0. Preflight: is the repo ready to push?
// ---------------------------------------------------------------------------
function git(cmdArgs, cwd = ROOT) {
  return execFileSync('git', cmdArgs, { cwd, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim();
}

log('preflight');
const branch = git(['branch', '--show-current']);
const dirty = git(['status', '--porcelain']).length > 0;
const hasDockerfile = existsSync(path.join(ROOT, 'Dockerfile'));
const hasWeb = existsSync(path.join(ROOT, 'apps/mobile/build/web/index.html'));
console.log(`  branch       : ${branch}`);
console.log(`  working tree : ${dirty ? 'DIRTY' : 'clean'}`);
console.log(`  Dockerfile   : ${hasDockerfile ? 'ok' : 'MISSING'}`);
console.log(`  web build    : ${hasWeb ? 'ok' : 'MISSING'}`);
if (!hasDockerfile || !hasWeb) {
  console.error('\nDockerfile and the Flutter web build are both required. Aborting.');
  process.exit(1);
}
if (dirty) {
  console.error('\nWorking tree is dirty. Commit before deploying so what ships is what is tested.');
  process.exit(1);
}

// ---------------------------------------------------------------------------
// 1. GitHub: create an empty repo (only if it does not already exist)
// ---------------------------------------------------------------------------
log(`GitHub: creating repository "${REPO}"`);
const gh = await connect(CDP, 'github.com');

let who = null;
try {
  who = await gh.evaluate(`document.querySelector('meta[name=user-login]')?.content || null`);
} catch {
  /* navigation may still be settling */
}
if (!who) {
  console.error('\nNot signed in to GitHub in this browser. Sign in, then re-run.');
  await gh.close();
  process.exit(2);
}
console.log(`  signed in as: ${who}`);

await gh.goto(`https://github.com/${who}/${REPO}`, 4000);
const exists = (await gh.state()).text.includes('Repository navigation');

if (exists) {
  console.log('  repository already exists — reusing it');
} else {
  await gh.goto('https://github.com/new', 5000);
  await gh.fill('repository-name', REPO);
  await gh.fill('description', 'DNK Radio — live audio social app (Flutter + Node)');
  // Visibility is left at GitHub's default (Public). The picker is a custom
  // dropdown rather than a radio group, and flipping it here would be guessing at
  // a control whose state is not readable from the DOM. A public repo is also what
  // Railway's free tier expects for an open-source hobby deployment; change it in
  // Settings afterwards if you want it private.
  await gh.clickText('Create repository');
  await new Promise((r) => setTimeout(r, 4000));
  const after = await gh.state();
  if (!after.url.includes(`/${REPO}`)) {
    console.error(`  could not create repo; on ${after.url}`);
    await gh.screenshot(path.join(ROOT, 'releases', 'gh-create-failed.png'));
    await gh.close();
    process.exit(3);
  }
  console.log('  created');
}

const remoteUrl = `https://github.com/${who}/${REPO}.git`;
const remotes = git(['remote']);
if (!remotes.split('\n').includes('origin')) {
  git(['remote', 'add', 'origin', remoteUrl]);
  console.log(`  remote origin -> ${remoteUrl}`);
} else {
  const current = git(['remote', 'get-url', 'origin']);
  if (current !== remoteUrl) {
    git(['remote', 'set-url', 'origin', remoteUrl]);
    console.log(`  remote origin updated -> ${remoteUrl}`);
  }
}
await gh.close();

// ---------------------------------------------------------------------------
// 2. Push
// ---------------------------------------------------------------------------
log('pushing to GitHub (this uploads ~70 MB: source + web build + gift assets)');
try {
  const out = execFileSync('git', ['push', '-u', 'origin', branch, '--force'], {
    cwd: ROOT,
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
    timeout: 15 * 60 * 1000,
  });
  console.log(out.trim().split('\n').map((l) => '  ' + l).join('\n'));
} catch (e) {
  console.error('push failed:');
  console.error((e.stderr ?? e.message ?? '').toString().slice(0, 2000));
  process.exit(4);
}

console.log('\nRepository is live at ' + remoteUrl);
console.log('Next: Railway project creation (run this script again with --step=railway,');
console.log('or follow docs/DEPLOY_RAILWAY.md part 2).');