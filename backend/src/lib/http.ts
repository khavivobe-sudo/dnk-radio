/** HTTP request helpers shared by routes. */
import type { Request } from 'express';
import type { UserRow } from './shapes.ts';
import { unauthorized } from './errors.ts';

interface AugmentedRequest extends Request {
  user?: UserRow;
  requestId?: string;
  dnkClientIp?: string;
  auth?: { sub: string; role: string; deviceId?: string; sid?: string; exp: number };
}

export function currentUserOrNull(req: Request): UserRow | null {
  return (req as AugmentedRequest).user ?? null;
}

export function currentUser(req: Request): UserRow {
  const user = currentUserOrNull(req);
  if (!user) throw unauthorized();
  return user;
}

export function currentUserId(req: Request): string {
  return currentUser(req).id;
}

export function accessClaims(req: Request): AugmentedRequest['auth'] {
  return (req as AugmentedRequest).auth;
}

export function requestId(req: Request): string {
  return (req as AugmentedRequest).requestId ?? 'unknown';
}

export function clientIp(req: Request): string {
  return (req as AugmentedRequest).dnkClientIp ?? req.ip ?? req.socket.remoteAddress ?? 'unknown';
}

/** Attach a cryptographically authenticated client IP (e.g. Cloudflare Edge CF-Connecting-IP). */
export function attachClientIp(req: Request, ip: string): void {
  (req as AugmentedRequest).dnkClientIp = ip;
}

/** Attach to the augmented request (used by middleware). */
export function attachUser(req: Request, user: UserRow): void {
  (req as AugmentedRequest).user = user;
}

export function attachRequestId(req: Request, id: string): void {
  (req as AugmentedRequest).requestId = id;
}

export function attachClaims(req: Request, claims: AugmentedRequest['auth']): void {
  (req as AugmentedRequest).auth = claims;
}
