/**
 * Gifts: catalog + a five-step, race-safe diamond transfer.
 *
 * ## The order of operations (and why it cannot be rearranged)
 *
 * ```
 *  BƯỚC 0  validate      gift meta, room, receiver, self-gift, membership
 *  BƯỚC 1  idempotency   replay a finished request; 409 while one is in flight
 *  BƯỚC 2  rate limit    per-user and per-room sliding windows
 *  BƯỚC 3  DB transaction lock wallets ascending, check balance, move money,
 *                        write gift_transactions + outbox_events, commit
 *  BƯỚC 4  post-commit   combo, room:recent, publish, mark the outbox PUBLISHED
 * ```
 *
 * Every step is *cheaper* than the one after it, and each can reject without
 * holding a lock. That is the point of the order: the two `SELECT … FOR UPDATE`
 * locks and six writes only happen for a request that is already known to be
 * valid, unique and within budget.
 *
 * ## What is atomic, and what is eventual
 *
 * The money moves inside one transaction (BƯỚC 3). Everything the client is
 * *told* about it is published after that transaction commits (BƯỚC 4), through
 * a transactional outbox: the row is written in the same transaction, so a crash
 * between commit and publish leaves a PENDING row that reconciliation
 * republishes rather than a gift the receiver never saw.
 *
 * ## Redis
 *
 * The specification this implements is written against Redis. This service has
 * no Redis (four runtime dependencies, and the policy is not to add a fifth), so
 * the same semantics are provided by `giftPipeline/stores.ts`. The key names are
 * kept identical; see that file for the mapping table. Nothing in memory is
 * load-bearing for correctness of money — the unique index on
 * `gift_transactions(sender_id, idempotency_key)` is.
 */
import { createHmac } from 'node:crypto';
import type { Db } from '../db/types.ts';
import type { DbDriver } from '../config.ts';
import { iso, nowMs } from '../lib/clock.ts';
import { ApiError, ErrorCodes, badRequest, badRequestCode, notFound } from '../lib/errors.ts';
import { COMBO_WINDOW_MS as _CW, HOST_REVENUE_SHARE_RATIO, comboWindowMs, isValidGiftId } from '../config/giftCatalog.ts';
import { uuid, uuidv7 } from '../lib/ids.ts';
import { isAdminRole } from '../lib/roles.ts';
import { incCounter, setGauge } from '../lib/metrics.ts';
import { logger } from '../lib/logger.ts';
import {
  flag,
  GIFT_ASSETS_MIN_APP_VERSION,
  loadGiftAssetTiers,
  loadUserPublics,
  loadRoomDto,
  mapGiftDef,
  type ChatMessageDto,
  type GiftAssetTierMap,
  type GiftDefDto,
  type GiftEventDto,
  type GiftRenderer,
  type GiftRow,
  type TransactionDto,
  type UserPublicDto,
  type UserRow,
} from '../lib/shapes.ts';
import { assertRoomOnAir, getRoomRowOrThrow } from './rooms.ts';
import { createMessage } from './chat.ts';
import { actorOf, createNotification } from './notifications.ts';
import { giftLines, recordLedgerTxn } from './ledger.ts';
import { awardVipPoints, publishVipTransition, type VipTransition } from './vip.ts';
import { emitRoom, emitUser, enqueueRoomPriority } from '../realtime/broadcast.ts';
import { announceGift, publishGlobalVipGiftBroadcast } from './liveAnnouncements.ts';
import {
  assertNotSelfGift,
  assertReceiverActive,
  assertReceiverInRoom,
  giftMeta,
} from './giftPipeline/validation.ts';
import {
  claim,
  findCommitted,
  inFlightError,
  markCommitted,
  markFailed,
  markSuccess,
  peeking,
  readOutboxPayload,
  release,
} from './giftPipeline/idempotency.ts';
import { enforceGiftRateLimits } from './giftPipeline/rateLimit.ts';
import { recentGifts } from './giftPipeline/stores.ts';
import { RECENT_GIFTS_MAX, giftTopic } from './giftPipeline/keys.ts';

/**
 * Fan-out buffer: every client gets `startsAtMs = now + buffer` so slow devices
 * can preload/seek before playback. PROMPT §3.5 mandates 600 ms (was 400 ms) —
 * the extra 200 ms is what makes the 12 s video start in sync on mid devices.
 */
const GIFT_FANOUT_BUFFER_MS = 600;
/** v8.0.0 Anti-Wash-Trading Economy: first 60 💎 per live room are 0% fee; >= 60 💎 takes 10% platform fee. */
export const GIFT_FREE_ROOM_THRESHOLD = 60;
export const GIFT_PLATFORM_FEE_RATE = 0.10;
/** Legacy export retained for reference; v8.0 computes fee dynamically per room threshold. */
const _LEGACY_RECEIVER_SHARE = HOST_REVENUE_SHARE_RATIO;
void _LEGACY_RECEIVER_SHARE;

/**
 * Coalesces heavy full-room `room:update` (`loadRoomDto` DB query + broadcast)
 * during rapid gift combos so 10–30 taps/sec never stall the event loop or flood
 * every viewer's socket buffer. `gift:received` already carries `roomDiamondTotal`
 * immediately for live counters; `room:update` fires leading-edge on the first
 * gift and at most once every 1200 ms with a guaranteed trailing flush.
 */
const GIFT_ROOM_UPDATE_MIN_GAP_MS = 1200;
const giftRoomUpdateLastAt = new Map<string, number>();
const giftRoomUpdateTimers = new Map<string, NodeJS.Timeout>();

function scheduleGiftRoomUpdate(db: Db, roomId: string): void {
  const flush = () => {
    giftRoomUpdateTimers.delete(roomId);
    giftRoomUpdateLastAt.set(roomId, nowMs());
    void (async () => {
      try {
        const freshRoom = await getRoomRowOrThrow(db, roomId);
        emitRoom(roomId, 'room:update', { room: await loadRoomDto(db, freshRoom) });
      } catch {
        // Room ended or closed between gift commit and trailing flush.
      }
    })();
  };

  const now = nowMs();
  const last = giftRoomUpdateLastAt.get(roomId) ?? 0;
  const elapsed = now - last;
  if (elapsed >= GIFT_ROOM_UPDATE_MIN_GAP_MS && !giftRoomUpdateTimers.has(roomId)) {
    flush();
    return;
  }
  if (giftRoomUpdateTimers.has(roomId)) return;
  const delay = Math.max(80, GIFT_ROOM_UPDATE_MIN_GAP_MS - elapsed);
  const timer = setTimeout(flush, delay);
  timer.unref();
  giftRoomUpdateTimers.set(roomId, timer);
}

/** Clears pending coalesced gift room:update timers on graceful shutdown / test cleanup. */
export function clearGiftBroadcastTimers(): void {
  for (const timer of giftRoomUpdateTimers.values()) {
    clearTimeout(timer);
  }
  giftRoomUpdateTimers.clear();
  giftRoomUpdateLastAt.clear();
}

/**
 * Server-authoritative lucky roll, auditable per eventId (HMAC of the event id).
 * 1.2% → x5, 8.8% → x2, 90% → x1. The client never rolls.
 */
export function luckyRoll(eventId: string): { multiplier: number; roll: number } {
  // Deterministic overrides are strictly for non-production automated tests.
  if (process.env.NODE_ENV !== 'production') {
    const mode = process.env.GIFT_LUCK_MODE;
    if (mode === 'off') return { multiplier: 1, roll: 0 };
    if (mode === 'always2') return { multiplier: 2, roll: 500 };
    if (mode === 'always5') return { multiplier: 5, roll: 1 };
  }
  const secret = process.env.GIFT_LUCK_SECRET ?? process.env.JWT_ACCESS_SECRET ?? 'dnk-lucky-dev-secret';
  const digest = createHmac('sha256', secret).update(eventId).digest();
  const roll = digest.readUInt32BE(0) % 10_000;
  if (roll < 120) return { multiplier: 5, roll };
  if (roll < 1_000) return { multiplier: 2, roll };
  return { multiplier: 1, roll };
}

export interface SendGiftInput {
  giftCode: string;
  receiverId?: string | null;
  count?: number;
  /** Client-generated combo id (rapid taps folded into one purchase). */
  comboId?: string | null;
  /** 1-based tick inside the combo, echoed back for de-dup/ordering. */
  comboSeq?: number | null;
}

export interface SendGiftResult {
  event: GiftEventDto;
  balance: number;
  transaction: TransactionDto;
  unlimited: boolean;
  /** VIP transition for the sender (null for unlimited admins). */
  vip: VipTransition | null;
}

/**
 * The outbox payload. It is both the thing that gets published and the thing a
 * replay is answered from, which is why it carries the finished `result`
 * verbatim: a replay must return exactly the combo count and total the event
 * was announced with, not the counter as it stands now.
 */
interface OutboxEnvelope {
  comboCount: number;
  totalCoin: number;
  senderId: string;
  idempotencyKey: string | null;
  result: SendGiftResult;
}

/**
 * Pick the renderer advertised at the gift (catalog) level.
 *
 * The best available tier wins (`high` → `mid` → `low`), because that is the
 * renderer a capable device will use. Devices that must use a lower tier read
 * `assetTiers[<tier>].renderer` instead. A gift with no video tier at all stays
 * on `puppet`, which is exactly the pre-video behaviour (100% backwards compat).
 */
function topRenderer(tiers: GiftAssetTierMap): GiftRenderer {
  for (const name of ['high', 'mid', 'low'] as const) {
    const tier = tiers[name];
    if (tier?.renderer === 'video') return 'video';
  }
  return 'puppet';
}

/**
 * GET /gifts/catalog — additive fields: `durationMs`, `renderer`, `assetTiers`,
 * `minAppVersion`, `painted`. Every pre-existing field is untouched.
 */
export async function giftCatalog(db: Db): Promise<{ items: GiftDefDto[] }> {
  const rows = await db.all<GiftRow>('SELECT * FROM gifts WHERE enabled = 1 ORDER BY sort_order ASC, diamonds ASC');
  const tiers = await loadGiftAssetTiers(
    db,
    rows.map((row) => row.code),
  );
  const items = rows.map((row) => {
    const assetTiers = tiers.get(row.code) ?? {};
    const hasVideoTier = Object.values(assetTiers).some((tier) => tier?.renderer === 'video');
    // v3.4.0: an effect name of the form `painted_*` means the client renders the
    // gift with a code-painted scene — no asset, no download, works on every
    // device tier. Reported explicitly so a future client can skip the tier
    // negotiation entirely instead of sniffing the effect string.
    const painted = (row.effect ?? '').startsWith('painted_');
    const dto: GiftDefDto = {
      ...mapGiftDef(row),
      // `durationMs` mirrors the animation length the client already gets on
      // gift:event, so a preload can size its buffers off the catalog alone.
      durationMs: Number(row.duration_ms ?? 0),
      renderer: topRenderer(assetTiers),
      assetTiers,
      painted,
    };
    // Only gifts that actually ship render assets advertise a min version;
    // `null` means "any build can render this gift" (puppet / painted).
    dto.minAppVersion = hasVideoTier ? GIFT_ASSETS_MIN_APP_VERSION : null;
    return dto;
  });
  return { items };
}

// ------------------------------------------------------- notification anti-spam
/**
 * Last time a notification was created for a (sender, receiver, gift) triple.
 *
 * Why this exists: a combo sends one `sendGift` per tap, and the receiver's bell
 * filled with 20 identical "X đã tặng bạn Trái tim" rows in three seconds. The
 * money and the gift events still all go through — only the persistent bell row
 * is coalesced, because that is the surface a human reads later.
 */
const _lastGiftNotification = new Map<string, number>();
const GIFT_NOTIFY_WINDOW_MS = 10_000;
const _NOTIFY_CACHE_MAX = 5_000;

function _shouldNotifyGift(senderId: string, receiverId: string, giftCode: string): boolean {
  const key = `${senderId}\u0000${receiverId}\u0000${giftCode}`;
  const now = nowMs();
  const last = _lastGiftNotification.get(key);
  if (last !== undefined && now - last < GIFT_NOTIFY_WINDOW_MS) return false;
  // Bounded cache: never grow without limit on a long-running process.
  if (_lastGiftNotification.size >= _NOTIFY_CACHE_MAX) _lastGiftNotification.clear();
  _lastGiftNotification.set(key, now);
  return true;
}

/** Test seam: clear the anti-spam window. */
export function resetGiftNotificationWindow(): void {
  _lastGiftNotification.clear();
}

function lockUserSql(driver: DbDriver): string {
  return driver === 'postgres' ? 'SELECT * FROM users WHERE id = ? FOR UPDATE' : 'SELECT * FROM users WHERE id = ?';
}

function levelForXp(xp: number): number {
  return Math.max(1, Math.floor(xp / 500) + 1);
}

/** PostgreSQL `unique_violation` and SQLite's `UNIQUE constraint failed`. */
function isUniqueViolation(err: unknown): boolean {
  if (!err || typeof err !== 'object') return false;
  const code = (err as { code?: unknown }).code;
  if (code === '23505') return true;
  const message = (err as { message?: unknown }).message;
  return typeof message === 'string' && message.includes('UNIQUE constraint failed');
}

/** v7.3 server-side combo key: `roomId:senderId:receiverId:giftId`. */
export function comboKeyOf(roomId: string, senderId: string, receiverId: string, giftId: string): string {
  return `${roomId}:${senderId}:${receiverId}:${giftId}`;
}

interface ComboEntry {
  count: number;
  expiresAt: number;
  lastEventId: string;
}
const _comboWindows = new Map<string, ComboEntry>();
let _comboSweeper: NodeJS.Timeout | null = null;

function ensureComboSweeper(): void {
  if (_comboSweeper) return;
  _comboSweeper = setInterval(() => {
    const now = nowMs();
    for (const [key, entry] of _comboWindows) {
      if (entry.expiresAt <= now) _comboWindows.delete(key);
    }
    if (_comboWindows.size === 0 && _comboSweeper) {
      clearInterval(_comboSweeper);
      _comboSweeper = null;
    }
  }, Math.max(250, Math.min(_CW, comboWindowMs())));
  _comboSweeper.unref?.();
}

/** Test seam: forget all combo windows. */
export function resetGiftCombos(): void {
  _comboWindows.clear();
}

/**
 * Adds `quantity` to the sender's combo for this (room, sender, receiver, gift).
 * Each send extends the window by COMBO_WINDOW_MS; after the TTL the count restarts.
 * Called once per committed event id (replays never reach here).
 */
function bumpCombo(key: string, quantity: number, eventId: string): number {
  const now = nowMs();
  const current = _comboWindows.get(key);
  const base = current && current.expiresAt > now ? current.count : 0;
  const count = base + quantity;
  _comboWindows.set(key, { count, expiresAt: now + comboWindowMs(), lastEventId: eventId });
  ensureComboSweeper();
  return count;
}

/**
 * The answer for a request whose key is already known.
 *
 * Every branch is a real state, and each has exactly one honest response:
 * replay what happened, or say "still working".
 */
async function replayKnown(
  db: Db,
  senderId: string,
  key: string,
): Promise<SendGiftResult | null> {
  const state = peeking(senderId, key);

  if (state?.state === 'SUCCESS' && state.response) {
    incCounter('dnk_gift_pipeline_total', { outcome: 'replay_success' });
    return state.response as SendGiftResult;
  }
  if (state?.state === 'PROCESSING') {
    incCounter('dnk_gift_pipeline_total', { outcome: 'replay_inflight' });
    throw inFlightError();
  }
  if (state?.state === 'FAILED' && state.error) {
    incCounter('dnk_gift_pipeline_total', { outcome: 'replay_failed' });
    throw new ApiError(state.error.status, state.error.code, state.error.message, state.error.details);
  }
  if (state?.state === 'COMMITTED' && state.eventId) {
    const outbox = await readOutboxPayload(db, state.eventId);
    if (!outbox) throw inFlightError();
    const envelope = parseEnvelope(outbox.payload);
    incCounter('dnk_gift_pipeline_total', { outcome: 'replay_committed' });
    if (envelope) return envelope.result;
    throw inFlightError();
  }

  // No in-memory state: the process may have restarted, or this key belongs to
  // another instance. The database unique index is the authoritative record.
  const committed = await findCommitted(db, senderId, key);
  if (!committed) return null;
  const outbox = await readOutboxPayload(db, committed.eventId);
  if (!outbox || outbox.status !== 'PUBLISHED') {
    incCounter('dnk_gift_pipeline_total', { outcome: 'replay_pending' });
    throw inFlightError();
  }
  const envelope = parseEnvelope(outbox.payload);
  if (!envelope) throw inFlightError();
  markSuccess(senderId, key, committed.eventId, envelope.result);
  incCounter('dnk_gift_pipeline_total', { outcome: 'replay_db' });
  return envelope.result;
}

function parseEnvelope(payload: string): OutboxEnvelope | null {
  try {
    const parsed = JSON.parse(payload) as Partial<OutboxEnvelope>;
    if (!parsed || typeof parsed !== 'object' || !parsed.result) return null;
    return parsed as OutboxEnvelope;
  } catch {
    return null;
  }
}

/**
 * BƯỚC 4, first half — the idempotent combo counter.
 *
 * A combo is a burst of separate purchases, so "how many" is not a property of
 * any one row. The counter lives per (sender, room, gift) window and is bumped
 * once per event id; a republished event must not count twice.
 *
 * If the counter is unavailable the gift must still be announced: falling back
 * to 1 costs the banner an escalation step, while failing here would strand a
 * paid gift that has already committed. The fallback is counted so it is
 * visible, not silent.
 */
function resolveComboCount(comboKey: string, quantity: number, eventId: string): number {
  try {
    return bumpCombo(comboKey, quantity, eventId);
  } catch (err) {
    incCounter('dnk_gift_combo_fallback_total');
    logger.warn('gift_combo_fallback', {
      eventId,
      error: err instanceof Error ? err.message : 'unknown',
    });
    return quantity;
  }
}

/**
 * `room:recent:{roomId}` — written **before** the event is published, so a
 * viewer who joins the room in the same instant sees the gift in the ticker and
 * not only in the overlay.
 *
 * Three attempts with exponential backoff, then a metric. The recent list is a
 * convenience: losing it must never fail a gift that has already been charged.
 */
async function writeRecentGift(roomId: string, eventId: string, at: number): Promise<void> {
  let delayMs = 10;
  for (let attempt = 1; attempt <= 3; attempt += 1) {
    try {
      recentGifts.add(roomId, eventId, at);
      setGauge('dnk_gift_recent_size', recentGifts.list(roomId, RECENT_GIFTS_MAX).length, { room: roomId });
      return;
    } catch (err) {
      if (attempt === 3) {
        incCounter('dnk_gift_recent_write_fail_total');
        logger.warn('gift_recent_write_fail', {
          roomId,
          eventId,
          error: err instanceof Error ? err.message : 'unknown',
        });
        return;
      }
      await new Promise<void>((resolve) => {
        const timer = setTimeout(resolve, delayMs);
        timer.unref?.();
      });
      delayMs *= 2;
    }
  }
}

/** The v7.3 `gift:received` socket payload (contract). */
export function giftReceivedPayload(event: GiftEventDto): Record<string, unknown> {
  const slim = (u: UserPublicDto) => ({ id: u.id, displayName: u.displayName, avatarUrl: u.avatarUrl ?? null });
  return {
    roomId: event.roomId,
    eventId: event.eventId,
    giftId: event.gift.code,
    gift: event.gift,
    sender: slim(event.sender),
    receiver: slim(event.receiver),
    quantity: event.count,
    comboKey: event.comboKey,
    comboCount: event.comboCount,
    serverTimestamp: event.serverTimeMs,
  };
}

/** Response body of POST /gifts/send (superset of the legacy SendGiftResult). */
export function giftSendResponse(result: SendGiftResult): Record<string, unknown> {
  return {
    ok: true,
    ...result,
    comboKey: result.event.comboKey,
    comboCount: result.event.comboCount,
    transactionId: result.transaction.id,
    serverTimestamp: result.event.serverTimeMs,
  };
}

export async function sendGift(
  db: Db,
  sender: UserRow,
  roomId: string,
  input: SendGiftInput,
  idempotencyKey?: string | null,
): Promise<SendGiftResult> {
  const count = input.count === undefined || input.count === null ? 1 : Number(input.count);
  if (!Number.isInteger(count) || count < 1 || count > 99) throw badRequest('count phải là số nguyên từ 1 đến 99');
  const comboId = typeof input.comboId === 'string' && input.comboId.trim() ? input.comboId.trim().slice(0, 64) : null;
  const comboSeqRaw = input.comboSeq === undefined || input.comboSeq === null ? null : Number(input.comboSeq);
  const comboSeq = comboSeqRaw !== null && Number.isFinite(comboSeqRaw) ? Math.max(1, Math.min(9_999, Math.trunc(comboSeqRaw))) : null;

  // ---- BƯỚC 0: validation -------------------------------------------------
  if (!isValidGiftId(input.giftCode)) {
    throw badRequestCode('Món quà này không tồn tại hoặc đã ngừng bán', ErrorCodes.INVALID_GIFT);
  }
  const meta = await giftMeta(db, input.giftCode);
  const gift = await db.one<GiftRow>('SELECT * FROM gifts WHERE code = ? AND enabled = 1', [input.giftCode]);
  if (!gift) {
    // The cache said the gift exists; the table says otherwise (it was disabled
    // a moment ago). Fall through to the normal not-found answer.
    throw notFound('Không tìm thấy món quà này');
  }

  const room = await getRoomRowOrThrow(db, roomId);
  // Diamonds leave the sender's wallet a few lines below. Charging for a gift to
  // a DJ whose app is gone (row still `live`, heartbeat stale) takes real money
  // for a room nobody is in — so the abandoned case is refused here, not just
  // the cleanly-ended one.
  assertRoomOnAir(room);

  const receiverId = input.receiverId ?? room.dj_id;
  assertNotSelfGift(sender.id, receiverId);

  const receiverRow = await db.one<UserRow>('SELECT * FROM users WHERE id = ?', [receiverId]);
  if (!receiverRow) throw notFound('Không tìm thấy người nhận quà');
  assertReceiverActive(receiverRow);
  await assertReceiverInRoom(db, room, receiverId);

  const now = nowMs();
  const baseTotal = meta.diamonds * count;
  const trimmedKey =
    typeof idempotencyKey === 'string' && idempotencyKey.trim() ? idempotencyKey.trim().slice(0, 120) : null;

  // ---- BƯỚC 1: idempotency ------------------------------------------------
  if (trimmedKey) {
    const replayed = await replayKnown(db, sender.id, trimmedKey);
    if (replayed) {
      logger.debug('gift_idempotent_replay', { userId: sender.id, key: trimmedKey });
      return replayed;
    }
  }

  // ---- BƯỚC 2: rate limits, then claim the key ----------------------------
  enforceGiftRateLimits({ userId: sender.id, roomId, isFullscreen: meta.isFullscreen });

  let grabbedKey = false;
  if (trimmedKey) {
    const existing = claim(sender.id, trimmedKey);
    if (existing) {
      // Two requests in the same tick both read "absent" and both reached here.
      // The loser replays (or waits) exactly like any other duplicate.
      const replayed = await replayKnown(db, sender.id, trimmedKey);
      if (replayed) return replayed;
      throw inFlightError();
    }
    grabbedKey = true;
  }

  try {
    const [senderPublic, receiverPublic] = await Promise.all([
      loadUserPublics(db, [sender.id]).then((m) => m.get(sender.id) as UserPublicDto),
      loadUserPublics(db, [receiverId]).then((m) => m.get(receiverId) as UserPublicDto),
    ]);
    const giftDto = mapGiftDef(gift);
    const isHost = receiverId === room.dj_id;

    // ---- BƯỚC 3: the money transaction ------------------------------------
    const outcome = await db.tx(async (tx) => {
      // Lock wallets in ascending user-id order. Two users gifting each other
      // simultaneously would otherwise take the same two rows in opposite order
      // and deadlock; a total order on the lock acquisition makes that
      // impossible. SQLite serialises writes already, so only Postgres needs
      // `FOR UPDATE`, which `lockUserSql` handles.
      const firstId = sender.id < receiverId ? sender.id : receiverId;
      const secondId = sender.id < receiverId ? receiverId : sender.id;
      const firstRow = await tx.one<UserRow>(lockUserSql(tx.driver), [firstId]);
      const secondRow = await tx.one<UserRow>(lockUserSql(tx.driver), [secondId]);
      const senderInside = sender.id === firstId ? firstRow : secondRow;
      const receiverInside = receiverId === firstId ? firstRow : secondRow;
      if (!senderInside) throw notFound('Không tìm thấy người dùng');

      const isVfxOnly = flag(senderInside.is_vfx_test_account);
      const unlimited = flag(senderInside.is_unlimited_diamonds) || isAdminRole(senderInside.role) || isVfxOnly;
      const senderBalance = Number(senderInside.diamonds);
      // v8.0.0 Anti-Exploit: 0% VIP discount (prevents buyback arbitrage) and 0 promo minting.
      const discountPct = 0;
      const total = isVfxOnly ? 0 : baseTotal;
      if (!unlimited && senderBalance < total) {
        throw new ApiError(402, ErrorCodes.INSUFFICIENT_COINS, undefined, {
          required: total,
          balance: senderBalance,
        });
      }

      const roomInside = await tx.one<{ gift_diamond_total: number }>(
        'SELECT gift_diamond_total FROM rooms WHERE id = ?',
        [roomId],
      );
      const roomTotalBefore = Math.max(0, Number(roomInside?.gift_diamond_total ?? 0));

      const eventId = uuidv7();
      const startsAtMs = now + GIFT_FANOUT_BUFFER_MS;
      const durationMs = meta.durationMs;
      const senderBalanceAfter = unlimited ? -1 : senderBalance - total;
      const bonusMultiplier = 1;
      const bonusDiamonds = 0;

      if (!unlimited) {
        const xpRow = await tx.one<{ xp: number }>('SELECT xp FROM users WHERE id = ?', [sender.id]);
        const newXp = Number(xpRow?.xp ?? 0) + total;
        await tx.run('UPDATE users SET diamonds = ?, xp = ?, level = ?, updated_at = ? WHERE id = ?', [
          senderBalanceAfter,
          newXp,
          levelForXp(newXp),
          now,
          sender.id,
        ]);
      }

      // v8.0.0 Anti-Wash-Trading & Small-Room Motivation Rule:
      //  - VFX-only test account: plays full animation/sound/banner with ZERO xu/diamonds credited!
      //  - While room live total < 60 💎: 0% fee (DJ receives 100%).
      //  - Once room reaches >= 60 💎: 10% platform fee (Math.ceil prevents 1 💎 wash-trade bypass).
      const freeRemaining = Math.max(0, GIFT_FREE_ROOM_THRESHOLD - roomTotalBefore);
      const freePortion = isVfxOnly ? 0 : Math.min(total, freeRemaining);
      const taxablePortion = isVfxOnly ? 0 : total - freePortion;
      const platformFee = taxablePortion > 0 ? Math.ceil(taxablePortion * GIFT_PLATFORM_FEE_RATE) : 0;
      const baseReceiverCredit = isVfxOnly ? 0 : (isHost ? Math.max(0, total - platformFee) : 0);
      const receiverCredit = baseReceiverCredit;
      const receiverBalanceBefore = Number(receiverInside?.diamonds ?? 0);
      const receiverBalanceBase = receiverBalanceBefore + baseReceiverCredit;
      const receiverBalanceAfter = receiverBalanceBase;
      if (receiverCredit > 0) {
        await tx.run('UPDATE users SET diamonds = ?, updated_at = ? WHERE id = ?', [receiverBalanceAfter, now, receiverId]);
      }

      await tx.run(
        `INSERT INTO gift_events (id, room_id, sender_id, receiver_id, gift_code, count, starts_at_ms, duration_ms, like_boost, combo_id, combo_seq, bonus_multiplier, paid_diamonds, discount_pct, created_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?)`,
        [eventId, roomId, sender.id, receiverId, gift.code, count, startsAtMs, durationMs, comboId, comboSeq, bonusMultiplier, total, discountPct, now],
      );
      if (!isVfxOnly && total + bonusDiamonds > 0) {
        await tx.run('UPDATE rooms SET gift_diamond_total = gift_diamond_total + ?, score = score + ? WHERE id = ?', [
          total + bonusDiamonds,
          total + bonusDiamonds,
          roomId,
        ]);
      }

      // ---- double-entry journal (skipped for 0-coin VFX-only test account) ----
      if (!isVfxOnly && total > 0) {
        await recordLedgerTxn(tx, {
          txnId: eventId,
          refType: 'gift_sent',
          refId: eventId,
          lines: giftLines({
            total,
            receiverShare: baseReceiverCredit,
            senderId: sender.id,
            receiverId,
            senderBalanceAfter: unlimited ? null : senderBalanceAfter,
            receiverBalanceAfter: receiverBalanceBase,
            fromPromoCredit: unlimited,
          }),
        });
      }

      // Lucky bonus: separate balanced journal txn funded by promo_credit.
      if (bonusDiamonds > 0) {
        await recordLedgerTxn(tx, {
          txnId: uuid(),
          refType: 'adjust',
          refId: eventId,
          lines: [
            { account: 'promo_credit', userId: receiverId, amount: -bonusDiamonds },
            { account: 'user_diamond', userId: receiverId, amount: bonusDiamonds, balanceAfter: receiverBalanceAfter },
          ],
        });
      }

      // VIP points track real money spent (not the promo bonus), inside the same txn.
      const vip = unlimited ? null : await awardVipPoints(tx, sender.id, total);

      const transactionId = uuid();
      const transaction: TransactionDto = {
        id: transactionId,
        type: 'gift_sent',
        amount: isVfxOnly ? 0 : -total,
        balanceAfter: senderBalanceAfter,
        currency: 'diamond',
        description: isVfxOnly
          ? `Tặng hiệu ứng thử nghiệm ${gift.name} x${count} (không cộng xu)`
          : `Tặng ${gift.name} x${count}${discountPct > 0 ? ` (VIP -${discountPct}%)` : ''}`,
        roomId,
        counterparty: receiverPublic,
        createdAt: iso(now) as string,
      };
      await tx.run(
        `INSERT INTO transactions (id, user_id, type, amount, balance_after, currency, description, room_id, counterparty_id, gift_event_id, created_at)
         VALUES (?, ?, 'gift_sent', ?, ?, 'diamond', ?, ?, ?, ?, ?)`,
        [transactionId, sender.id, isVfxOnly ? 0 : -total, senderBalanceAfter, transaction.description, roomId, receiverId, eventId, now],
      );

      if (receiverCredit > 0) {
        await tx.run(
          `INSERT INTO transactions (id, user_id, type, amount, balance_after, currency, description, room_id, counterparty_id, gift_event_id, created_at)
           VALUES (?, ?, 'gift_received', ?, ?, 'diamond', ?, ?, ?, ?, ?)`,
          [
            uuid(),
            receiverId,
            receiverCredit,
            receiverBalanceAfter,
            `Nhận ${gift.name} x${count} từ ${senderPublic?.displayName ?? sender.username}${bonusDiamonds > 0 ? ` + thưởng may mắn x${bonusMultiplier}` : ''}`,
            roomId,
            sender.id,
            eventId,
            now,
          ],
        );
      }

      const event: GiftEventDto = {
        eventId,
        roomId,
        gift: giftDto,
        count,
        sender: senderPublic,
        receiver: receiverPublic,
        startsAtMs,
        durationMs,
        likeBoost: 0,
        comboId,
        comboSeq,
        paidDiamonds: total,
        discountPct,
        bonusMultiplier,
        luckyBonusDiamonds: bonusDiamonds,
        // Placeholder: the combo count is resolved after commit and patched into
        // the outbox payload before publication, so nobody ever sees a zero.
        comboCount: 0,
        serverTimeMs: now,
      };
      const result: SendGiftResult = {
        event,
        balance: unlimited ? -1 : senderBalanceAfter,
        transaction,
        unlimited,
        vip,
      };

      // The pipeline's own records, in the same transaction as the money.
      const giftTransactionId = uuid();
      await tx.run(
        `INSERT INTO gift_transactions (id, event_id, room_id, sender_id, receiver_id, gift_code, count, total_coin, combo_count, idempotency_key, created_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?)`,
        [
          giftTransactionId,
          eventId,
          roomId,
          sender.id,
          receiverId,
          gift.code,
          count,
          total,
          trimmedKey ?? `auto:${eventId}`,
          now,
        ],
      );

      const outboxEventId = uuid();
      const envelope: OutboxEnvelope = {
        comboCount: 0,
        totalCoin: total,
        senderId: sender.id,
        idempotencyKey: trimmedKey,
        result,
      };
      await tx.run(
        `INSERT INTO outbox_events (id, event_id, room_id, topic, payload, status, attempts, created_at)
         VALUES (?, ?, ?, ?, ?, 'PENDING', 0, ?)`,
        [outboxEventId, eventId, roomId, giftTopic(roomId), JSON.stringify(envelope), now],
      );

      return { result, eventId, outboxEventId, giftTransactionId, total, receiverCredit, receiverBalanceAfter };
    }, { immediate: true });

    // ---- BƯỚC 4: post-commit ---------------------------------------------
    if (trimmedKey) markCommitted(sender.id, trimmedKey, outcome.eventId, outcome.outboxEventId);

    const comboKey = comboKeyOf(roomId, sender.id, receiverId, gift.code);
    const comboCount = resolveComboCount(comboKey, count, outcome.eventId);
    const event: GiftEventDto = { ...outcome.result.event, comboCount, comboKey };
    const result: SendGiftResult = { ...outcome.result, event };

    const envelope: OutboxEnvelope = {
      comboCount,
      totalCoin: outcome.total,
      senderId: sender.id,
      idempotencyKey: trimmedKey,
      result,
    };

    // The outbox payload is rewritten *before* publication so a replay served
    // after this point reports the final combo count, and then the row is
    // marked PUBLISHED in the same sequence. A crash in between leaves a
    // PENDING row that reconciliation republishes with the payload as it stands.
    await db.run('UPDATE outbox_events SET payload = ? WHERE id = ?', [JSON.stringify(envelope), outcome.outboxEventId]);
    await db.run('UPDATE gift_transactions SET combo_count = ? WHERE id = ?', [comboCount, outcome.giftTransactionId]);

    await writeRecentGift(roomId, outcome.eventId, now);

    try {
      const receivedPayload = giftReceivedPayload(result.event);
      emitRoom(roomId, 'gift:event', result.event);
      emitRoom(roomId, 'gift:received', receivedPayload);
      // Lane 0 (zero-drop) micro-batch parity: clients dedupe cleanly by eventId + comboKey/comboCount.
      enqueueRoomPriority(roomId, 'gift:received', receivedPayload);
    } catch (err) {
      // A publish failure is not a failed gift: the outbox row stays PENDING and
      // reconciliation republishes it.
      logger.warn('gift_publish_failed', {
        eventId: outcome.eventId,
        error: err instanceof Error ? err.message : 'unknown',
      });
      incCounter('dnk_gift_pipeline_total', { outcome: 'publish_retry' });
      throw err;
    }

    await db.run('UPDATE outbox_events SET status = ?, published_at = ?, attempts = attempts + 1 WHERE id = ?', [
      'PUBLISHED',
      nowMs(),
      outcome.outboxEventId,
    ]);

    if (trimmedKey) markSuccess(sender.id, trimmedKey, outcome.eventId, result);
    incCounter('dnk_gift_pipeline_total', { outcome: 'committed' });
    // `dnk_gift_sent_total` is recorded by middleware/observability.ts on the
    // response, so a replay (a 2xx that moved no money) is not counted here.

    // ---- side effects (after the money has moved) -------------------------
    try {
      const vel = await db.one<{ n: number }>(
        `SELECT COUNT(DISTINCT gt.sender_id) AS n
           FROM gift_transactions gt
           JOIN users u ON u.id = gt.sender_id
          WHERE gt.receiver_id = ? AND gt.created_at >= ? AND u.created_at >= ?`,
        [receiverId, now - 24 * 60 * 60_000, now - 7 * 24 * 60 * 60_000],
      );
      const distinctNewSenders = Number(vel?.n ?? 0);
      if (distinctNewSenders > 5) {
        logger.warn('gift_velocity_flag', { receiverId, distinctNewSenders });
      }
    } catch (_) {
      // non-blocking security telemetry
    }
    publishVipTransition(result.vip, roomId);
    if (result.vip?.upgraded) {
      emitRoom(roomId, 'vip:upgraded', {
        roomId,
        userId: sender.id,
        displayName: senderPublic?.displayName ?? sender.username,
        tier: result.vip.tierAfter,
        points: result.vip.pointsAfter,
        serverTimeMs: now,
      });
    }
    if (comboId) {
      emitRoom(roomId, 'gift:combo', {
        roomId,
        comboId,
        comboSeq,
        eventId: result.event.eventId,
        giftCode: gift.code,
        count,
        senderId: sender.id,
        bonusMultiplier: result.event.bonusMultiplier ?? 1,
        serverTimeMs: now,
      });
    }
    const message = await createMessage(db, {
      roomId,
      userId: sender.id,
      type: 'gift',
      gift: { code: gift.code, count, receiverId },
    });
    const chatMessage: ChatMessageDto = message;
    emitRoom(roomId, 'chat:message', { message: chatMessage });

    // ---- live reactions (v3.4.0) ------------------------------------------
    // Banner + session leaderboard + milestones + legendary announcement. Purely
    // additive: a client that only knows `gift:event` ignores all of it. Called
    // after the money moved and deliberately not awaited — a throw in the
    // announcement layer must never turn a paid gift into a 500.
    try {
      const totalDiamonds = result.event.paidDiamonds ?? baseTotal;
      const isExclusiveVipGift =
        gift.rarity === 'legendary' ||
        gift.code === 'gift_campfire_meteor_vip' ||
        gift.code === 'gift_aurora_symphony' ||
        gift.code === 'gift_galaxy_wedding' ||
        baseTotal >= 500;
      announceGift({
        roomId,
        giftCode: gift.code,
        giftName: gift.name,
        emoji: gift.emoji,
        rarity: gift.rarity,
        senderId: sender.id,
        senderName: senderPublic?.displayName ?? sender.username,
        receiverId,
        receiverName: receiverPublic?.displayName ?? receiverRow.username,
        count,
        totalDiamonds,
        isLegendary: gift.rarity === 'legendary' || isExclusiveVipGift,
      });
      if (isExclusiveVipGift) {
        void publishGlobalVipGiftBroadcast(db, {
          roomId,
          roomTitle: room.title,
          senderId: sender.id,
          senderName: senderPublic?.displayName ?? sender.username,
          senderVipTier: senderPublic?.vipTier ?? Number(sender.vip_tier ?? 0),
          receiverId,
          receiverName: receiverPublic?.displayName ?? receiverRow.username,
          giftCode: gift.code,
          giftName: gift.name,
          giftEmoji: gift.emoji,
          count,
          totalDiamonds,
          isVfxTest: flag(sender.is_vfx_test_account),
        }).catch((broadcastErr) => {
          logger.warn('global_vip_gift_broadcast_failed', {
            roomId,
            giftCode: gift.code,
            error: broadcastErr instanceof Error ? broadcastErr.message : 'unknown',
          });
        });
      }
    } catch (err) {
      logger.warn('gift_announce_failed', {
        roomId,
        giftCode: gift.code,
        error: err instanceof Error ? err.message : 'unknown',
      });
    }

    if (receiverId !== sender.id) {
      // Anti-spam: a combo of 20 hearts must not create 20 bell notifications for
      // the same receiver. One row per (sender, receiver, gift) per 10 s window is
      // what a human would expect to see in the list.
      if (_shouldNotifyGift(sender.id, receiverId, gift.code)) {
        await createNotification(db, {
          userId: receiverId,
          type: 'gift',
          title: `${senderPublic?.displayName ?? sender.username} đã tặng bạn ${gift.name}`,
          body:
            (result.event.paidDiamonds ?? baseTotal) === 0
              ? `x${count} • Hiệu ứng thử nghiệm (không cộng xu)`
              : `x${count} • ${result.event.paidDiamonds ?? baseTotal} kim cương${(result.event.bonusMultiplier ?? 1) > 1 ? ` • may mắn x${result.event.bonusMultiplier}` : ''}`,
          data: { giftCode: gift.code, giftName: gift.name, count, roomId, eventId: result.event.eventId },
          actor: actorOf(sender),
        });
      }
    }
    scheduleGiftRoomUpdate(db, roomId);
    if (!result.unlimited && outcome.total > 0) {
      emitUser(sender.id, 'wallet:update', { diamonds: result.balance });
    }
    if (outcome.receiverCredit > 0) {
      emitUser(receiverId, 'wallet:update', { diamonds: outcome.receiverBalanceAfter });
    }
    return result;
  } catch (err) {
    // A concurrent duplicate lost the unique-index race inside the transaction:
    // the money did not move for *this* request, and the winner's answer is the
    // correct one to return.
    if (grabbedKey && trimmedKey && isUniqueViolation(err)) {
      const replayed = await replayKnown(db, sender.id, trimmedKey);
      if (replayed) return replayed;
    }
    if (grabbedKey && trimmedKey) {
      const apiErr = err instanceof ApiError ? err : null;
      markFailed(sender.id, trimmedKey, {
        status: apiErr?.status ?? 500,
        code: apiErr?.code ?? ErrorCodes.INTERNAL,
        message: err instanceof Error ? err.message : 'Lỗi hệ thống',
      });
      // A validation/balance rejection did not get as far as a commit, so the
      // key is free again for a corrected retry — unless the failure was a
      // 500, where pinning the key for a minute is the kinder answer.
      if (apiErr && apiErr.status < 500) release(sender.id, trimmedKey);
    }
    throw err;
  }
}
