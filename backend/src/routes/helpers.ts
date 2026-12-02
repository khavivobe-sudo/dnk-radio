/** Shared route helpers + dependency container. */
import type { NextFunction, Request, Response } from 'express';
import type { Config } from '../config.ts';
import type { Db } from '../db/types.ts';

export interface RouteDeps {
  db: Db;
  config: Config;
}

/** Wrap an async handler so rejections reach the error middleware. */
export function h(fn: (req: Request, res: Response) => Promise<unknown>) {
  return (req: Request, res: Response, next: NextFunction): void => {
    fn(req, res).catch(next);
  };
}

export function bodyOf(req: Request): Record<string, unknown> {
  const body = req.body as unknown;
  if (body && typeof body === 'object' && !Buffer.isBuffer(body)) return body as Record<string, unknown>;
  return {};
}

export function queryOf(req: Request): Record<string, unknown> {
  return (req.query ?? {}) as Record<string, unknown>;
}

export function param(req: Request, name: string): string {
  const value = req.params[name];
  return Array.isArray(value) ? String(value[0]) : String(value ?? '');
}
