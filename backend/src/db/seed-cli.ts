/** CLI: migrate + seed (`npm run seed`). */
import { config } from '../config.ts';
import { createDb } from './index.ts';
import { runMigrations } from './migrations.ts';
import { runSeed } from './seed.ts';

const db = createDb(config);
try {
  await runMigrations(db);
  const summary = await runSeed(db, config);
  process.stdout.write(`${JSON.stringify({ ok: true, driver: db.driver, ...summary })}\n`);
} catch (err) {
  process.stderr.write(`${JSON.stringify({ ok: false, error: (err as Error).message })}\n`);
  process.exitCode = 1;
} finally {
  await db.close();
}
