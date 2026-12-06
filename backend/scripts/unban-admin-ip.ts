/**
 * Emergency Owner Recovery CLI: Unban permanently blocked IP(s) from the Zero-Trust Admin Portal.
 *
 * Usage:
 *   node backend/scripts/unban-admin-ip.ts <ip>
 *   node backend/scripts/unban-admin-ip.ts --all
 *   node backend/scripts/unban-admin-ip.ts --list
 */
import { loadConfig } from '../src/config.ts';
import { createDb } from '../src/db/index.ts';
import { nowMs } from '../src/lib/clock.ts';

async function main(): Promise<void> {
  const arg = (process.argv[2] ?? '').trim();
  if (!arg) {
    console.error('Usage: node backend/scripts/unban-admin-ip.ts <ip | --all | --list>');
    process.exit(1);
  }
  const cfg = loadConfig();
  const db = createDb(cfg);
  try {
    if (arg === '--list') {
      const rows = await db.all<{ ip: string; reason: string; failed_attempts: number; banned_at: number }>(
        'SELECT ip, reason, failed_attempts, banned_at FROM admin_ip_bans WHERE is_active = 1 ORDER BY banned_at DESC',
      );
      console.log(JSON.stringify({ activeIpBans: rows }, null, 2));
      return;
    }
    const now = nowMs();
    if (arg === '--all') {
      await db.run("UPDATE admin_ip_bans SET is_active = 0, unbanned_at = ?, unbanned_by = 'cli_recovery' WHERE is_active = 1", [
        now,
      ]);
      await db.run('DELETE FROM admin_login_failures');
      console.log('Unbanned all active admin portal IP bans.');
      return;
    }
    await db.run("UPDATE admin_ip_bans SET is_active = 0, unbanned_at = ?, unbanned_by = 'cli_recovery' WHERE ip = ?", [
      now,
      arg,
    ]);
    await db.run('DELETE FROM admin_login_failures WHERE ip = ?', [arg]);
    console.log(`Unbanned IP: ${arg}`);
  } finally {
    await db.close();
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
