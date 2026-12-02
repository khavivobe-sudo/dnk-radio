#!/usr/bin/env node
/**
 * Validates rendered gift MP4/WebP assets and ensures sizes stay within mobile GPU & R2 budgets.
 */
import { existsSync, readdirSync, statSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..', '..', '..', '..');
const GIFT_ASSETS = path.join(ROOT, 'gift-assets');

const MAX_VAP_BYTES = 6 * 1024 * 1024; // 6 MB ceiling per spec

if (!existsSync(GIFT_ASSETS)) {
  console.error('Missing gift-assets directory:', GIFT_ASSETS);
  process.exit(1);
}

const files = readdirSync(GIFT_ASSETS).filter((f) => f.endsWith('.mp4') || f.endsWith('.pag') || f.endsWith('.webp'));
const issues = [];

for (const f of files) {
  const full = path.join(GIFT_ASSETS, f);
  const st = statSync(full);
  if (st.size < 1024) {
    issues.push(`${f}: truncated asset (${st.size} bytes)`);
  }
  if (st.size > MAX_VAP_BYTES) {
    issues.push(`${f}: exceeds 6 MB mobile GPU/R2 budget (${st.size} bytes)`);
  }
}

if (issues.length > 0) {
  console.error('Gift asset validation failed:\n' + issues.map((i) => `  - ${i}`).join('\n'));
  process.exit(1);
}

console.log(`Validated ${files.length} gift media files in gift-assets/ (all within 6 MB budget).`);
