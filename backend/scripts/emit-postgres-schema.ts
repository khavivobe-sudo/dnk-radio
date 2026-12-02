/**
 * Dev tool: emit the PostgreSQL DDL mirror of `src/db/migrations.ts`.
 * Usage: node scripts/emit-postgres-schema.ts
 */
import { writeFileSync, mkdirSync } from 'node:fs';
import path from 'node:path';
import { ddlStatements } from '../src/db/migrations.ts';

const statements = ddlStatements('postgres');
const header = `-- DNK RADIO — PostgreSQL schema (generated from src/db/migrations.ts)
-- Used by docker-compose to initialise a fresh database; the server also runs
-- the same statements idempotently on every boot (CREATE ... IF NOT EXISTS).

`;
const body = statements.map((sql) => `${sql};\n`).join('\n');
mkdirSync(path.resolve('db/postgres'), { recursive: true });
writeFileSync(path.resolve('db/postgres/schema.sql'), header + body, 'utf8');
process.stdout.write(`wrote db/postgres/schema.sql (${statements.length} statements)\n`);
