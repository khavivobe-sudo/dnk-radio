/** Role helpers. */
export function isAdminRole(role: string | null | undefined): boolean {
  return role === 'admin' || role === 'superadmin';
}

export function isAdmin(user: { role: string } | null | undefined): boolean {
  return Boolean(user && isAdminRole(user.role));
}

export function isSuperadmin(user: { role: string } | null | undefined): boolean {
  return user?.role === 'superadmin';
}

/**
 * Ghost mode applies only to admins/superadmins — enforced server-side on
 * every path (listener count, viewer list, join announcements, leaderboards).
 */
export function isGhostUser(
  user: { role: string; ghost_mode?: number | boolean | null } | null | undefined,
): boolean {
  if (!user || !isAdminRole(user.role)) return false;
  return user.ghost_mode === 1 || user.ghost_mode === true;
}
