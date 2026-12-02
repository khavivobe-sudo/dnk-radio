/**
 * [ADMIN-ONLY] Hidden-insight endpoints must exist ONLY for the two super-admins
 * (role === 'superadmin'). Normal users AND ordinary `admin` accounts get 403;
 * unauthenticated calls get 401. When super-admins read them they return real
 * data (profile visitors / post viewers / room insights / hidden inbox).
 */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { startTestServer, expectError, expectOk, uniqueEmail } from './helpers.ts';

const SUPERADMIN_USER = 'thuyduy';
const SUPERADMIN_PASSWORD = 'Dnk@ThuyDuy2026';

interface ItemWithUser {
  items: Array<{ user?: { id: string } | null; visitedAt?: string; viewedAt?: string }>;
}

test('hidden insight endpoints: 401 anon, 403 user, 403 admin, 200 superadmin', async (t) => {
  const server = await startTestServer();
  t.after(() => server.close());

  const owner = await server.devLogin(uniqueEmail('insight_owner'));
  const visitor = await server.devLogin(uniqueEmail('insight_visitor'));
  const plainAdmin = await server.devLogin(uniqueEmail('plain_admin'));
  // Promote a normal account to `admin` (not superadmin) for the 403 case.
  await server.runtime.db.run('UPDATE users SET role = ? WHERE id = ?', ['admin', plainAdmin.user.id]);
  const superadmin = await server.adminLogin(SUPERADMIN_USER, SUPERADMIN_PASSWORD);

  assert.equal(superadmin.user.role, 'superadmin', 'seeded superadmin must have role=superadmin');

  // ---- real data to inspect -------------------------------------------------
  const post = expectOk(
    await server.api('POST', '/api/v1/posts', {
      token: owner.accessToken,
      body: { content: 'hidden insight target post' },
    }),
    'create post',
  );
  const room = expectOk(
    await server.api('POST', '/api/v1/rooms', {
      token: owner.accessToken,
      body: { title: 'Hidden insight room' },
    }),
    'create room',
  );

  // The visitor opens the owner's profile + post — these hooks feed the insights.
  const profile = expectOk(
    await server.api('GET', `/api/v1/users/${owner.user.id}`, { token: visitor.accessToken }),
    'visitor opens profile',
  );
  expectOk(
    await server.api('GET', `/api/v1/posts/${post.id}`, { token: visitor.accessToken }),
    'visitor opens post',
  );

  // ---- no hidden data leaks into a normal response shape --------------------
  const profileObj = profile as Record<string, unknown>;
  for (const forbidden of [
    'visitors',
    'viewers',
    'insights',
    'viewerCount',
    'visitedAt',
    'peakListeners',
    'ghostCount',
  ]) {
    assert.ok(!(forbidden in profileObj), `profile response must not expose "${forbidden}"`);
  }
  // Real notification for the hidden inbox: visitor follows the owner.
  expectOk(
    await server.api('POST', `/api/v1/users/${owner.user.id}/follow`, { token: visitor.accessToken }),
    'visitor follows owner',
  );

  const paths = [
    `/api/v1/insights/profile-visitors/${owner.user.id}`,
    `/api/v1/insights/post-viewers/${post.id}`,
    `/api/v1/insights/rooms/${room.id}`,
    '/api/v1/insights/hidden-notifications',
  ];

  // ---- gating: anonymous 401, normal user 403, plain admin 403 -------------
  for (const path of paths) {
    expectError(await server.api('GET', path), 401, 'UNAUTHORIZED', `anonymous ${path}`);
    expectError(await server.api('GET', path, { token: visitor.accessToken }), 403, 'FORBIDDEN', `user ${path}`);
    const adminDenied = await server.api('GET', path, { token: plainAdmin.accessToken });
    expectError(adminDenied, 403, 'FORBIDDEN', `admin ${path}`);
    assert.equal(
      (adminDenied.body as { error?: { details?: { requiredRole?: string } } }).error?.details?.requiredRole,
      'superadmin',
      `403 details.requiredRole for ${path}`,
    );
  }

  // ---- super-admin sees real data ------------------------------------------
  const visitors = expectOk<ItemWithUser>(
    await server.api('GET', paths[0], { token: superadmin.accessToken }),
    'superadmin visitors',
  );
  assert.equal(visitors.items.length, 1, 'exactly one unique profile visitor');
  assert.equal(visitors.items[0]?.user?.id, visitor.user.id);
  assert.ok(typeof visitors.items[0]?.visitedAt === 'string', 'visitedAt is ISO string');

  // A second visit by the same visitor must not duplicate the row.
  expectOk(
    await server.api('GET', `/api/v1/users/${owner.user.id}`, { token: visitor.accessToken }),
    'visitor opens profile again',
  );
  const visitorsAgain = expectOk<ItemWithUser>(
    await server.api('GET', paths[0], { token: superadmin.accessToken }),
    'superadmin visitors again',
  );
  assert.equal(visitorsAgain.items.length, 1, 'visits are de-duplicated per visitor');

  const viewers = expectOk<ItemWithUser & { viewerCount: number }>(
    await server.api('GET', paths[1], { token: superadmin.accessToken }),
    'superadmin viewers',
  );
  assert.equal(viewers.viewerCount, 1);
  assert.equal(viewers.items[0]?.user?.id, visitor.user.id);

  const insights = expectOk<{
    roomId: string;
    peakListeners: number;
    currentListeners: number;
    uniqueViewers: number;
    lurkers: unknown[];
    ghostCount: number;
  }>(await server.api('GET', paths[2], { token: superadmin.accessToken }), 'superadmin room insights');
  assert.equal(insights.roomId, room.id);
  assert.equal(typeof insights.peakListeners, 'number');
  assert.equal(typeof insights.currentListeners, 'number');
  assert.equal(typeof insights.uniqueViewers, 'number');
  assert.ok(Array.isArray(insights.lurkers));
  assert.equal(insights.ghostCount, 0);

  const hidden = expectOk<{ items: Array<{ id: string; type: string; user?: unknown }> }>(
    await server.api('GET', paths[3], { token: superadmin.accessToken }),
    'superadmin hidden inbox',
  );
  assert.ok(hidden.items.length >= 1, 'hidden inbox sees real notifications');
  assert.ok(hidden.items.every((item) => typeof item.type === 'string'));

  // ---- ghost admins leave no trace in the visitor list ---------------------
  expectOk(
    await server.api('POST', '/api/v1/admin/ghost-mode', {
      token: superadmin.accessToken,
      body: { enabled: true },
    }),
    'enable ghost mode',
  );
  expectOk(
    await server.api('GET', `/api/v1/users/${owner.user.id}`, { token: superadmin.accessToken }),
    'ghost superadmin opens profile',
  );
  const afterGhost = expectOk<ItemWithUser>(
    await server.api('GET', paths[0], { token: superadmin.accessToken }),
    'visitors after ghost visit',
  );
  assert.equal(afterGhost.items.length, 1, 'ghost admin visits are not recorded');
  assert.ok(
    !afterGhost.items.some((item) => item.user?.id === superadmin.user.id),
    'ghost admin must never appear in profile visitors',
  );
});
