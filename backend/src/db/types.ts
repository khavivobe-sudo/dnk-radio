/** Database adapter contract shared by the SQLite and PostgreSQL drivers. */
import type { DbDriver } from '../config.ts';

export type SqlParam = string | number | null | boolean;
export type SqlParams = readonly SqlParam[];

export interface RunResult {
  changes: number;
}

export interface TxOptions {
  /**
   * SQLite: BEGIN IMMEDIATE (default true) — takes the write lock up-front so
   * concurrent balance updates serialize. Ignored by PostgreSQL, which uses
   * `SELECT ... FOR UPDATE` row locks inside the transaction.
   */
  immediate?: boolean;
}

export interface Db {
  readonly driver: DbDriver;
  all<T = Record<string, unknown>>(sql: string, params?: SqlParams): Promise<T[]>;
  one<T = Record<string, unknown>>(sql: string, params?: SqlParams): Promise<T | null>;
  run(sql: string, params?: SqlParams): Promise<RunResult>;
  exec(sql: string): Promise<void>;
  /** Atomic transaction. The callback receives an adapter scoped to the tx. */
  tx<T>(fn: (tx: Db) => Promise<T>, opts?: TxOptions): Promise<T>;
  close(): Promise<void>;
}

/** SQLite/Postgres param normalization: booleans become 0/1, undefined becomes NULL. */
export function normalizeParams(params: SqlParams | undefined): Array<string | number | null> {
  if (!params) return [];
  return params.map((p) => {
    if (p === undefined) return null;
    if (typeof p === 'boolean') return p ? 1 : 0;
    return p;
  });
}
