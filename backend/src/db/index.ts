/** Database driver factory. */
import type { Config } from '../config.ts';
import { PostgresDb } from './postgres.ts';
import { SqliteDb } from './sqlite.ts';
import type { Db } from './types.ts';

export type { Db } from './types.ts';
export { normalizeParams } from './types.ts';

export function createDb(config: Pick<Config, 'dbDriver' | 'sqlitePath' | 'databaseUrl'>): Db {
  if (config.dbDriver === 'postgres') {
    return new PostgresDb(config.databaseUrl);
  }
  return new SqliteDb(config.sqlitePath);
}

export async function dbHealth(db: Db): Promise<boolean> {
  try {
    const row = await db.one<{ ok: number }>('SELECT 1 AS ok');
    return row?.ok === 1;
  } catch {
    return false;
  }
}
