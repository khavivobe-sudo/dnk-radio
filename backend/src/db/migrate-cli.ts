/** CLI: run database migrations only (`npm run migrate`). */
import { config } from '../config.ts';
import { createDb } from './index.ts';
import { runMigrations } from './migrations.ts';

const db = createDb(config);
try {
  const result = await runMigrations(db);
  process.stdout.write(`${JSON.stringify({ ok: true, driver: db.driver, ...result })}\n`);
} catch (err) {
  process.stderr.write(`${JSON.stringify({ ok: false, error: (err as Error).message })}\n`);
  process.exitCode = 1;
} finally {
  await db.close();
}
