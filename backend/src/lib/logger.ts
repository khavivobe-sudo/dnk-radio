/**
 * Structured JSON-lines logger (zero dependency).
 * One JSON object per line on stdout (warn/error also on stderr? no — single stream keeps ordering).
 */
import { config, type LogLevel } from '../config.ts';

const ORDER: Record<LogLevel, number> = { debug: 10, info: 20, warn: 30, error: 40, silent: 100 };

export interface LogFields {
  [key: string]: unknown;
}

const REDACT_KEY_RE = /^(authorization|cookie|password|token|secret|api_?key|refresh_?token)$/i;

function sanitizeFields(obj: Record<string, unknown>): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(obj)) {
    if (REDACT_KEY_RE.test(k)) {
      out[k] = '[REDACTED]';
    } else if (k.toLowerCase() === 'headers' && v && typeof v === 'object' && !Array.isArray(v)) {
      const hOut: Record<string, unknown> = {};
      for (const [hk, hv] of Object.entries(v as Record<string, unknown>)) {
        hOut[hk] = REDACT_KEY_RE.test(hk) ? '[REDACTED]' : hv;
      }
      out[k] = hOut;
    } else {
      out[k] = v;
    }
  }
  return out;
}

export class Logger {
  private readonly level: LogLevel;
  private readonly base: LogFields;

  constructor(level: LogLevel, base: LogFields = {}) {
    this.level = level;
    this.base = base;
  }

  child(fields: LogFields): Logger {
    return new Logger(this.level, { ...this.base, ...fields });
  }

  private write(level: Exclude<LogLevel, 'silent'>, msg: string, fields?: LogFields): void {
    if (ORDER[level] < ORDER[this.level]) return;
    const record: Record<string, unknown> = {
      ts: new Date().toISOString(),
      level,
      msg,
      ...sanitizeFields(this.base),
      ...sanitizeFields(fields ?? {}),
    };
    let line: string;
    try {
      line = JSON.stringify(record);
    } catch {
      line = JSON.stringify({ ts: record.ts, level, msg: String(msg), logError: 'unserializable fields' });
    }
    process.stdout.write(`${line}\n`);
  }

  debug(msg: string, fields?: LogFields): void {
    this.write('debug', msg, fields);
  }
  info(msg: string, fields?: LogFields): void {
    this.write('info', msg, fields);
  }
  warn(msg: string, fields?: LogFields): void {
    this.write('warn', msg, fields);
  }
  error(msg: string, fields?: LogFields): void {
    this.write('error', msg, fields);
  }
}

export const logger: Logger = new Logger(config.logLevel);
