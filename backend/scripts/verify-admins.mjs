/**
 * Verify the two seeded superadmin logins actually work against the RUNNING
 * server, with the exact passwords the owner specified.
 *
 * This is the check that matters: the seed writes a fresh hash only when the
 * configured password changes, so "the row exists" does not prove "the password
 * works". We call the real admin-login endpoint for both accounts.
 */
const BASE = process.env.DNK_BASE ?? 'http://127.0.0.1:8080';

const ACCOUNTS = [
  { username: 'thuyduy', password: 'Dnk@ThuyDuy2026' },
  { username: 'chubosua', password: 'Dnk@ChuBoSua2026' },
];

async function login(base, username, password, deviceId) {
  const res = await fetch(`${base}/api/v1/auth/admin/login`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ username, password, deviceId, platform: 'web', appVersion: '3.5.0' }),
  });
  const text = await res.text();
  let json;
  try {
    json = JSON.parse(text);
  } catch {
    json = { raw: text };
  }
  return { status: res.status, body: json };
}

async function main() {
  const bases = [BASE];
  if (process.env.DNK_PUBLIC) bases.push(process.env.DNK_PUBLIC);

  let failed = 0;
  for (const base of bases) {
    console.log(`\n=== ${base} ===`);
    for (const acc of ACCOUNTS) {
      const r = await login(base, acc.username, acc.password, `verify-${acc.username}-${Date.now()}`);
      const ok = r.status === 200 && Boolean(r.body?.accessToken) && Boolean(r.body?.user?.id);
      if (!ok) failed += 1;
      const d = r.body?.user ?? {};
      console.log(
        `${ok ? 'PASS' : 'FAIL'}  ${acc.username} / ${acc.password}  ` +
          `status=${r.status} role=${d.role ?? '?'} ghost=${d.ghostMode ?? '?'} ` +
          `unlimited=${d.isUnlimitedDiamonds ?? d.unlimited ?? '?'}` +
          (ok ? '' : `  error=${JSON.stringify(r.body?.error ?? r.body).slice(0, 140)}`),
      );
    }
  }

  console.log(`\n${failed === 0 ? 'ALL ADMIN LOGINS OK' : failed + ' LOGIN(S) FAILED'}`);
  process.exit(failed === 0 ? 0 : 1);
}

main().catch((e) => {
  console.error('CRASH:', e?.message ?? e);
  process.exit(1);
});
