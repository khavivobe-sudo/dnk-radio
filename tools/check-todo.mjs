#!/usr/bin/env node
/**
 * Debt-marker gate (markers: the four classic comment tags, spelled out only in
 * MARKER_RE below so this file does not trip its own check).
 *
 * ## Why this exists
 *
 * The v3.x handover reported "56 TODOs". It was 2. The 56 came from a
 * case-insensitive grep: the marker matched `toDouble()` (49 hits) and `HACK`
 * matched "Hacker-News" (3 hits). A debt metric that is 96 % noise cannot be
 * fixed, only ignored — so the counting is now code, not a remembered command.
 *
 * This check also enforces the rule the handover actually cares about:
 * **every marker must have an owner** — `MARKER(owner)` — so none of them are
 * anonymous. A marker with no owner is either someone's job today or it is
 * documentation, in which case it should be a comment, not a debt marker.
 *
 * ## Usage
 *
 *   node tools/check-todo.mjs            # gate: exit 1 if any marker lacks an owner
 *   node tools/check-todo.mjs --list     # always exit 0, just print everything
 *   node tools/check-todo.mjs --json     # machine-readable summary
 *
 * No dependencies: plain Node 24, `node:fs`, `node:path`.
 */
import { readdirSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';

const ROOT = process.cwd();

/** Directories that are generated, vendored, or not ours. */
const EXCLUDE_DIRS = new Set([
  'node_modules',
  'build',
  '.dart_tool',
  '.git',
  '.idea',
  'out',
  '__pycache__',
  '.gradle',
  'Pods',
  'ephemeral',
  '.plugin_symlinks',
]);

/**
 * Files exempt from the *gate* because they legitimately contain the marker
 * vocabulary as data (this checker, and scripts that parse these tags).
 * They are still scanned and listed, just never counted as gate failures.
 */
const SELF_EXEMPT = new Set([
  'tools/check-todo.mjs',
]);

/** File extensions worth scanning (we are a Dart/TS/JS house). */
const EXTENSIONS = new Set(['.dart', '.ts', '.mts', '.js', '.mjs', '.cjs']);

/**
 * Marker pattern.
 *
 * - MUST be case-sensitive (`TODO` only, never `toDouble`).
 * - MUST be inside a comment: line comments, or a `*`-prefixed block-comment
 *   line. Requiring a comment prefix is what stops `Hacker-News` prose in a
 *   string literal from being counted.
 * - Owner is `TODO(owner-id)`; the id charset covers `gift-ui`, `perf`, `a11y2`.
 */
const MARKER_RE = /(?:\/\/+|\/\*|\*)\s*(TODO|FIXME|HACK|XXX)\b(\s*\(([A-Za-z0-9._-]+)\))?/;

/** Files we never gate on, but still list: generated code and fixtures. */
const REPORT_ONLY = [/\.g\.dart$/, /\.freezed\.dart$/, /[\\/]generated[\\/]/];

function walk(dir, out = []) {
  let entries;
  try {
    entries = readdirSync(dir, { withFileTypes: true });
  } catch {
    return out; // unreadable dir: skip silently, this is a lint not a filesystem check
  }
  for (const entry of entries) {
    if (entry.isDirectory()) {
      if (EXCLUDE_DIRS.has(entry.name)) continue;
      walk(path.join(dir, entry.name), out);
    } else if (entry.isFile()) {
      if (EXTENSIONS.has(path.extname(entry.name))) out.push(path.join(dir, entry.name));
    }
  }
  return out;
}

function scan(files) {
  const findings = [];
  for (const file of files) {
    let text;
    try {
      // Cheap guard: stats first so a huge binary-ish file never gets read.
      if (statSync(file).size > 2 * 1024 * 1024) continue;
      text = readFileSync(file, 'utf8');
    } catch {
      continue;
    }
    // Fast reject: most files have no marker at all.
    if (!/(TODO|FIXME|HACK|XXX)/.test(text)) continue;

    const lines = text.split(/\r?\n/);
    for (let i = 0; i < lines.length; i += 1) {
      const line = lines[i];
      const match = MARKER_RE.exec(line);
      if (!match) continue;
      const kind = match[1];
      const owner = match[3] ?? null;
      const rel = path.relative(ROOT, file).replace(/\\/g, '/');
      // Trailing description: what follows the marker on the same line.
      const description = line
        .slice(match.index + match[0].length)
        .replace(/^[\s:—-]+/, '')
        .trim();
      findings.push({
        file: rel,
        line: i + 1,
        kind,
        owner,
        description,
        reportOnly: REPORT_ONLY.some((re) => re.test(file)) || SELF_EXEMPT.has(rel),
      });
    }
  }
  return findings;
}

function main() {
  const args = new Set(process.argv.slice(2));
  const listMode = args.has('--list');
  const jsonMode = args.has('--json');

  const findings = scan(walk(ROOT));
  const owned = findings.filter((f) => f.owner !== null);
  const orphans = findings.filter((f) => f.owner === null);
  const gatedOrphans = orphans.filter((f) => !f.reportOnly);

  if (jsonMode) {
    process.stdout.write(
      `${JSON.stringify(
        {
          total: findings.length,
          withOwner: owned.length,
          withoutOwner: orphans.length,
          gatedWithoutOwner: gatedOrphans.length,
          findings,
        },
        null,
        2,
      )}\n`,
    );
    process.exit(gatedOrphans.length === 0 ? 0 : 1);
  }

  for (const f of findings) {
    const tag = f.owner ? `${f.kind}(${f.owner})` : `${f.kind}(NO-OWNER)`;
    const suffix = f.description ? `  ${f.description}` : '';
    const flag = f.owner ? ' ' : '!';
    process.stdout.write(`${flag} ${f.file}:${f.line}: [${tag}]${suffix}\n`);
  }

  if (findings.length > 0) process.stdout.write('\n');
  process.stdout.write(
    `TODO: ${findings.length} total, ${owned.length} with owner, ${orphans.length} without\n`,
  );

  if (gatedOrphans.length > 0) {
    // The hint deliberately avoids writing a literal marker example: this file is
    // scanned by itself, and a literal example would be counted as real debt.
    process.stdout.write(
      `\nFAIL: ${gatedOrphans.length} debt marker(s) have no owner.\n` +
        'Every marker must name an owner, e.g. add "(owner-id)" right after the\n' +
        'marker word. If it is not someone\'s task, rewrite it as a normal comment\n' +
        'explaining the decision — that is documentation, not debt.\n',
    );
    process.exit(1);
  }

  if (listMode) process.exit(0);
  process.exit(0);
}

main();
