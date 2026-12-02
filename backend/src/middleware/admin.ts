/** Admin / superadmin guard (use after requireAuth). */
import type { NextFunction, Request, Response } from 'express';
import { ApiError, ErrorCodes, notAdmin, unauthorized } from '../lib/errors.ts';
import { currentUserOrNull } from '../lib/http.ts';
import { isAdmin, isSuperadmin } from '../lib/roles.ts';

export function requireAdmin(req: Request, _res: Response, next: NextFunction): void {
  try {
    const user = currentUserOrNull(req);
    if (!user) throw unauthorized();
    if (!isAdmin(user)) throw notAdmin();
    next();
  } catch (err) {
    next(err);
  }
}

/**
 * Hidden-insight guard: ONLY the two super-admin accounts (thuyduy, chubosua).
 *
 * Ordinary `admin` accounts also get 403 here — the client requirement is that
 * these surfaces exist for the two super-admins only. Use after `requireAuth`.
 */
export function requireSuperAdmin(req: Request, _res: Response, next: NextFunction): void {
  try {
    const user = currentUserOrNull(req);
    if (!user) throw unauthorized();
    if (!isSuperadmin(user)) {
      throw new ApiError(
        403,
        ErrorCodes.FORBIDDEN,
        'Chỉ quản trị viên cấp cao mới có thể xem thông tin này',
        { requiredRole: 'superadmin' },
      );
    }
    next();
  } catch (err) {
    next(err);
  }
}
