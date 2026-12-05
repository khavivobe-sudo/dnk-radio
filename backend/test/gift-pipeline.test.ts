/**
 * The gift pipeline: five steps, and the properties each one is responsible for.
 *
 * These tests are written against observable behaviour (HTTP status, wallet
 * balance, the row in the database) rather than against the internal state
 * machine, because that is what the client and the accountant see. The one
 * exception is the reconciliation job, which has no HTTP surface.
 */
import assert from 'node:assert/strict';
import test from 'node:test';

import { startTestServer, expectOk, uniqueEmail } from './helpers.ts';
import { reconcileGiftOutbox, STALE_AFTER_MS } from '../src/jobs/giftOutbox.ts';
import { resetGiftPipelineStores } from '../src/services/giftPipeline/stores.ts';
import { resetGiftRateLimits } from '../src/services/giftPipeline/rateLimit.ts';
import { resetGiftNotificationWindow } from '../src/services/gifts.ts';

const server = await startTestServer();
test.after(async () => {
  await server.close();
});

/** One DJ with a live room, plus a funded sender who has joined the room. */
async function fixture(label: string, diamonds = 60_000) {
  const admin = await server.adminLogin('thuyduy', 'Dnk@ThuyDuy2026');
  const dj = await server.devLogin(uniqueEmail(`${label}-dj`));
  const sender = await server.devLogin(uniqueEmail(`${label}-sender`));

  const room = expectOk(
    await server.api<{ id: string }>('POST', '/api/v1/rooms', {
      token: dj.accessToken,
      body: { title: `Pipeline ${label}` },
    }),
    'create room',
  );
  // Join over REST so the room-membership mirror is populated for both sides.
  expectOk(await server.api('POST', `/api/v1/rooms/${room.id}/join`, { token: sender.accessToken, body: {} }), 'sender join');

  expectOk(
    await server.api('POST', `/api/v1/admin/users/${sender.user.id}/diamonds`, {
      token: admin.accessToken,
      body: { amount: diamonds, note: 'pipeline test' },
    }),
    'grant diamonds',
  );

  // GET /wallet answers with `diamonds`, not `balance` (the send response is the
  // one that calls it `balance`). Reading the wrong field here would compare
  // `undefined` and pass vacuously.
  const balance = async (): Promise<number> =>
    expectOk(
      await server.api<{ diamonds: number }>('GET', '/api/v1/wallet', { token: sender.accessToken }),
      'wallet',
    ).diamonds;

  return { admin, dj, sender, roomId: room.id, balance };
}

test.beforeEach(() => {
  // The pipeline keeps process-wide state; a leftover rate-limit window or a
  // pending outbox row from another test would make these assertions lie.
  resetGiftPipelineStores();
  resetGiftRateLimits();
  resetGiftNotificationWindow();
});

test('a duplicate idempotency key replays the first answer and charges once', async () => {
  const { sender, dj, roomId, balance } = await fixture('idem');
  const before = await balance();
  const key = `idem-${Date.now()}`;

  const send = () =>
    server.api<Record<string, any>>('POST', `/api/v1/rooms/${roomId}/gifts`, {
      token: sender.accessToken,
      headers: { 'idempotency-key': key },
      body: { giftCode: 'gift_fireworks', count: 1, receiverId: dj.user.id },
    });

  const first = expectOk(await send(), 'first');
  const second = expectOk(await send(), 'replay');

  assert.equal(second.event.eventId, first.event.eventId, 'replay returns the same event');
  assert.equal(second.balance, first.balance, 'replay reports the same balance');
  assert.equal(await balance(), before - first.event.paidDiamonds, 'charged exactly once');

  // The pipeline's own record exists exactly once for this key.
  const rows = await server.runtime.db.all<{ n: number }>(
    'SELECT COUNT(*) AS n FROM gift_transactions WHERE sender_id = ? AND idempotency_key = ?',
    [sender.user.id, key],
  );
  assert.equal(Number(rows[0]?.n ?? 0), 1, 'one gift_transactions row');
});

test('every committed gift leaves a PUBLISHED outbox row', async () => {
  const { sender, dj, roomId } = await fixture('outbox');
  const sent = expectOk(
    await server.api<Record<string, any>>('POST', `/api/v1/rooms/${roomId}/gifts`, {
      token: sender.accessToken,
      body: { giftCode: 'gift_countryside_couple', receiverId: dj.user.id },
    }),
    'send',
  );

  const row = await server.runtime.db.one<{ status: string; payload: string; topic: string }>(
    'SELECT status, payload, topic FROM outbox_events WHERE event_id = ?',
    [sent.event.eventId],
  );
  assert.ok(row, 'outbox row written');
  assert.equal(row.status, 'PUBLISHED');
  assert.equal(row.topic, `gift:${roomId}`);

  const payload = JSON.parse(String(row.payload));
  assert.equal(payload.result.event.eventId, sent.event.eventId, 'payload carries the published event');
  assert.ok(payload.comboCount >= 1, 'payload carries the resolved combo count');
  assert.equal(payload.totalCoin, sent.event.paidDiamonds, 'payload carries the charged total');
});

test('combo count escalates across rapid sends and is 1 for a lone gift', async () => {
  const { sender, dj, roomId } = await fixture('combo');

  const lone = expectOk(
    await server.api<Record<string, any>>('POST', `/api/v1/rooms/${roomId}/gifts`, {
      token: sender.accessToken,
      body: { giftCode: 'gift_fireworks', receiverId: dj.user.id },
    }),
    'lone',
  );
  assert.equal(lone.event.comboCount, 1, 'a first gift has comboCount 1');

  const second = expectOk(
    await server.api<Record<string, any>>('POST', `/api/v1/rooms/${roomId}/gifts`, {
      token: sender.accessToken,
      body: { giftCode: 'gift_fireworks', receiverId: dj.user.id },
    }),
    'second',
  );
  assert.equal(second.event.comboCount, 2, 'the same sender/gift chain escalates');

  // The persisted transaction record agrees with what the client was told.
  const row = await server.runtime.db.one<{ combo_count: number }>(
    'SELECT combo_count FROM gift_transactions WHERE event_id = ?',
    [second.event.eventId],
  );
  assert.equal(Number(row?.combo_count), 2);
});

test('a gift to somebody who is not in the room is refused before anything is charged', async () => {
  const { sender, roomId, balance } = await fixture('absent');
  const stranger = await server.devLogin(uniqueEmail('absent-stranger'));
  const before = await balance();

  const res = await server.api('POST', `/api/v1/rooms/${roomId}/gifts`, {
    token: sender.accessToken,
    body: { giftCode: 'gift_countryside_couple', receiverId: stranger.user.id },
  });
  assert.equal(res.status, 400, `expected 400, got ${res.status}: ${res.text}`);
  assert.equal(await balance(), before, 'no diamonds were taken');
});

test('self-gifting is refused', async () => {
  const { sender, roomId } = await fixture('self');
  const res = await server.api('POST', `/api/v1/rooms/${roomId}/gifts`, {
    token: sender.accessToken,
    body: { giftCode: 'gift_countryside_couple', receiverId: sender.user.id },
  });
  assert.equal(res.status, 400, `expected 400, got ${res.status}`);
});

test('an unknown gift code is a 400 INVALID_GIFT and costs nothing', async () => {
  const { sender, dj, roomId, balance } = await fixture('nogift');
  const before = await balance();
  const res = await server.api('POST', `/api/v1/rooms/${roomId}/gifts`, {
    token: sender.accessToken,
    body: { giftCode: 'khong_co_mon_nay', receiverId: dj.user.id },
  });
  assert.equal(res.status, 400, `expected 400, got ${res.status}`);
  assert.equal(await balance(), before);
});

test('the per-room fullscreen window refuses the 6th legendary gift in 10 s', async () => {
  const { sender, dj, roomId } = await fixture('ratelimit-room', 200_000);

  // Every catalogue gift is `legendary`, so every send also counts against the
  // room's full-screen window (5 per 10 s) — and that window is reached before
  // the sender's own 20/s one. The room limit is the one worth asserting end to
  // end: it is what stops ten viewers burying a stream in overlays.
  let allowed = 0;
  let firstRefusal = -1;
  for (let i = 0; i < 10; i += 1) {
    const res = await server.api('POST', `/api/v1/rooms/${roomId}/gifts`, {
      token: sender.accessToken,
      body: { giftCode: 'gift_countryside_couple', receiverId: dj.user.id },
    });
    if (res.status === 429) {
      firstRefusal = i;
      assert.ok(res.headers.get('retry-after'), 'a 429 carries Retry-After');
      assert.match(res.text, /RATE_LIMITED/);
      break;
    }
    assert.equal(res.status, 200, `unexpected ${res.status}: ${res.text}`);
    allowed += 1;
  }
  assert.equal(allowed, 5, 'the per-room allowance is 5');
  assert.equal(firstRefusal, 5, 'the sixth request is the one refused');
});

test('the per-user window is 20 per second, independent of the room limit', async () => {
  const { enforceGiftRateLimits, resetGiftRateLimits } = await import('../src/services/giftPipeline/rateLimit.ts');
  resetGiftRateLimits();
  const userId = `unit-${Date.now()}`;
  // A non-fullscreen gift only touches the per-user window, so this isolates it.
  let allowed = 0;
  for (let i = 0; i < 25; i += 1) {
    try {
      enforceGiftRateLimits({ userId, roomId: `unit-room-${Date.now()}`, isFullscreen: false });
      allowed += 1;
    } catch (err) {
      assert.equal((err as { status?: number }).status, 429);
      break;
    }
  }
  assert.equal(allowed, 20, 'exactly 20 per second per sender');
  resetGiftRateLimits();
});

test('reconciliation republishes a PENDING row and leaves a stale one alone', async () => {
  const { sender, dj, roomId } = await fixture('reconcile');
  const sent = expectOk(
    await server.api<Record<string, any>>('POST', `/api/v1/rooms/${roomId}/gifts`, {
      token: sender.accessToken,
      body: { giftCode: 'gift_campfire_meteor_vip', receiverId: dj.user.id },
    }),
    'send',
  );

  // Simulate the crash-between-commit-and-publish: the money moved, the row was
  // written, the publish never happened.
  await server.runtime.db.run("UPDATE outbox_events SET status = 'PENDING', published_at = NULL WHERE event_id = ?", [
    sent.event.eventId,
  ]);

  const first = await reconcileGiftOutbox(server.runtime.db);
  assert.ok(first.scanned >= 1);
  const republished = await server.runtime.db.one<{ status: string }>(
    'SELECT status FROM outbox_events WHERE event_id = ?',
    [sent.event.eventId],
  );
  assert.equal(republished?.status, 'PUBLISHED', 'the row was republished');

  // A row old enough that republishing it would show an overlay for a moment
  // long past is counted and skipped, not re-sent.
  await server.runtime.db.run("UPDATE outbox_events SET status = 'PENDING', created_at = ? WHERE event_id = ?", [
    Date.now() - STALE_AFTER_MS - 60_000,
    sent.event.eventId,
  ]);
  const second = await reconcileGiftOutbox(server.runtime.db);
  assert.ok(second.stale >= 1, 'the stale row was counted');
  const stillPending = await server.runtime.db.one<{ status: string }>(
    'SELECT status FROM outbox_events WHERE event_id = ?',
    [sent.event.eventId],
  );
  assert.equal(stillPending?.status, 'PENDING', 'a stale row is not republished');
});

test('a replay after a process restart is answered from the database', async () => {
  const { sender, dj, roomId } = await fixture('restart');
  const key = `restart-${Date.now()}`;
  const first = expectOk(
    await server.api<Record<string, any>>('POST', `/api/v1/rooms/${roomId}/gifts`, {
      token: sender.accessToken,
      headers: { 'idempotency-key': key },
      body: { giftCode: 'gift_campfire_meteor_vip', receiverId: dj.user.id },
    }),
    'first',
  );

  // A restart loses every in-memory structure. The unique index on
  // gift_transactions is the only thing left that knows this key was used.
  resetGiftPipelineStores();

  const replay = expectOk(
    await server.api<Record<string, any>>('POST', `/api/v1/rooms/${roomId}/gifts`, {
      token: sender.accessToken,
      headers: { 'idempotency-key': key },
      body: { giftCode: 'gift_campfire_meteor_vip', receiverId: dj.user.id },
    }),
    'replay after restart',
  );
  assert.equal(replay.event.eventId, first.event.eventId);
  assert.equal(replay.event.comboCount, first.event.comboCount, 'the announced combo count is preserved');
});
