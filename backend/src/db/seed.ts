/**
 * Idempotent seed — REAL DATA ONLY.
 *
 * A fresh database gets exactly:
 *  - the 2 superadmins (thuyduy, chubosua) with unlimited diamonds + ghost mode;
 *    the password hash is regenerated whenever the env password changed;
 *  - the 5-gift v7.3 catalog (config/giftCatalog.ts).
 *
 * No demo users, rooms, posts, follows, likes, comments, messages or fake
 * counters are created. Live lists / leaderboard / feed start empty and only
 * ever contain real user activity.
 */
import { existsSync, statSync } from 'node:fs';
import path from 'node:path';
import type { Config } from '../config.ts';
import type { Db } from './types.ts';
import { nowMs } from '../lib/clock.ts';
import { GIFT_ASSETS_URL_PREFIX } from '../lib/shapes.ts';
import { GIFT_CATALOG } from '../config/giftCatalog.ts';
import { uuid } from '../lib/ids.ts';
import { hashPassword, verifyPassword } from '../lib/password.ts';
import { logger } from '../lib/logger.ts';

function statGiftAssetBytes(fileName: string, fallbackBytes: number): number {
  for (const rel of [
    path.resolve(process.cwd(), '..', 'gift-assets', fileName),
    path.resolve(process.cwd(), 'gift-assets', fileName),
    path.resolve(process.cwd(), '..', 'apps', 'mobile', 'assets', 'gift-video', fileName),
  ]) {
    if (existsSync(rel)) {
      try {
        const size = statSync(rel).size;
        if (size > 0) return size;
      } catch {
        // fallback below
      }
    }
  }
  return fallbackBytes;
}

export interface SeedSummary {
  admins: string[];
  adminPasswordsUpdated: string[];
  gifts: number;
  giftAssetTiers: number;
}

interface GiftSeed {
  code: string;
  name: string;
  description: string;
  diamonds: number;
  emoji: string;
  effect: string;
  soundUrl: string | null;
  rarity: string;
  durationMs: number;
  sortOrder: number;
  renderType: string;
  priority: number;
  audioVolume: number;
  /**
   * Optional server-driven render assets (contract PROMPT §3.4).
   *
   * `video` tiers point at `/gift-assets/<file>` served by app.ts from
   * `01-source/app/assets/gift-video/`. The files are NOT shipped yet (see the
   * README there) — the app is expected to fall back to `puppet` when a
   * download fails, which is exactly why `low` is always `puppet`.
   */
  assetTiers?: GiftAssetTierSeed[];
}

interface GiftAssetTierSeed {
  tier: 'high' | 'mid' | 'low';
  renderer: 'video' | 'puppet';
  /** File name inside the `/gift-assets/` static root (null for puppet). */
  videoFile?: string | null;
  /** Detachable audio track file name (null for puppet). */
  audioFile?: string | null;
  bytes?: number | null;
  width?: number | null;
  height?: number | null;
  fps?: number | null;
}

export const GIFT_SEED: GiftSeed[] = GIFT_CATALOG.map((g) => ({
  code: g.id,
  name: g.name,
  description: g.description,
  diamonds: g.price,
  emoji: g.emoji,
  effect: g.renderType.toLowerCase(),
  soundUrl: g.audioAsset,
  rarity: g.rarity,
  durationMs: g.durationMs,
  sortOrder: g.sortOrder,
  renderType: g.renderType,
  priority: g.priority,
  audioVolume: g.audioVolume,
  assetTiers: [],
}));

const ADMIN_SEEDS = [
  { username: 'thuyduy', displayName: 'Thùy Duy', email: 'thuyduy@dnkradio.app', passwordKey: 'thuyduy' as const },
  { username: 'chubosua', displayName: 'Chú Bò Sữa', email: 'chubosua@dnkradio.app', passwordKey: 'chubosua' as const },
];

async function seedAdmin(
  db: Db,
  seed: (typeof ADMIN_SEEDS)[number],
  password: string,
): Promise<{ created: boolean; passwordUpdated: boolean; id: string }> {
  const now = nowMs();
  const existing = await db.one<{ id: string; password_hash: string | null }>(
    'SELECT id, password_hash FROM users WHERE username = ?',
    [seed.username],
  );

  const isVip10Seed = seed.username === 'thuyduy';
  if (!existing) {
    const id = uuid();
    const passwordHash = await hashPassword(password);
    await db.run(
      `INSERT INTO users (id, username, email, display_name, bio, avatar_url, cover_url, role, provider,
        password_hash, diamonds, coins, is_unlimited_diamonds, ghost_mode, is_banned, ban_reason, ban_expires_at,
        level, xp, vip_tier, vip_points, vip_recharged_diamonds, vip_since, created_at, last_seen_at, updated_at)
       VALUES (?, ?, ?, ?, ?, NULL, NULL, 'superadmin', 'admin', ?, 999999, 0, 1, 1, 0, NULL, NULL, 99, 0, ?, ?, ?, ?, ?, ?, ?)`,
      [
        id,
        seed.username,
        seed.email,
        seed.displayName,
        'Quản trị viên DNK Radio',
        passwordHash,
        isVip10Seed ? 10 : 0,
        isVip10Seed ? 20000 : 0,
        isVip10Seed ? 20000 : 0,
        isVip10Seed ? now : null,
        now,
        now,
        now,
      ],
    );
    return { created: true, passwordUpdated: false, id };
  }

  // Keep privileges + ghost mode + VIP 10 (for thuyduy) in sync; rotate the password when the env value changed.
  await db.run(
    `UPDATE users SET role = 'superadmin', provider = 'admin', is_unlimited_diamonds = 1, ghost_mode = 1,
       is_banned = 0,
       vip_tier = CASE WHEN ? = 1 THEN 10 ELSE COALESCE(vip_tier, 0) END,
       vip_points = CASE WHEN ? = 1 AND COALESCE(vip_points, 0) < 20000 THEN 20000 ELSE COALESCE(vip_points, 0) END,
       vip_recharged_diamonds = CASE WHEN ? = 1 AND COALESCE(vip_recharged_diamonds, 0) < 20000 THEN 20000 ELSE COALESCE(vip_recharged_diamonds, 0) END,
       vip_since = CASE WHEN ? = 1 THEN COALESCE(vip_since, ?) ELSE vip_since END,
       updated_at = ? WHERE id = ?`,
    [isVip10Seed ? 1 : 0, isVip10Seed ? 1 : 0, isVip10Seed ? 1 : 0, isVip10Seed ? 1 : 0, now, now, existing.id],
  );
  let passwordUpdated = false;
  const matches = await verifyPassword(password, existing.password_hash);
  if (!matches) {
    const passwordHash = await hashPassword(password);
    await db.run('UPDATE users SET password_hash = ? WHERE id = ?', [passwordHash, existing.id]);
    passwordUpdated = true;
  }
  return { created: false, passwordUpdated, id: existing.id };
}

/**
 * Seeds a dedicated, zero-coin VFX-only gift test account (`testqua`, `role = 'user'`)
 * so the founder can demo & test all live gift animations (including the 12s Vietnam VIP
 * gift) without crediting a single diamond/star/xu to any receiver or risking insolvency.
 *
 * Skipped in automated `NODE_ENV=test` unless explicitly opted in via `VFX_TEST_ACCOUNT_ENABLED=true`.
 */
async function seedVfxTestAccount(db: Db, config: Config): Promise<boolean> {
  const explicit = (process.env.VFX_TEST_ACCOUNT_ENABLED ?? '').trim().toLowerCase();
  // Fail closed in production & test: ONLY seed `testqua` when explicitly opted in via
  // `VFX_TEST_ACCOUNT_ENABLED=true`. Never seed by default in production!
  const enabled =
    explicit === 'false' || explicit === '0'
      ? false
      : explicit === 'true' || explicit === '1'
        ? true
        : !config.isProd && process.env.NODE_ENV !== 'test';
  if (!enabled) return false;

  const username = 'testqua';
  const email = 'testqua@dnkradio.app';
  const displayName = 'Khách Test Quà';
  const envPassword = (process.env.VFX_TEST_ACCOUNT_PASSWORD ?? '').trim();
  if (config.isProd && envPassword.length < 10) {
    logger.warn('seed_vfx_test_skipped_missing_password', {
      reason: 'VFX_TEST_ACCOUNT_PASSWORD (>= 10 chars) is required in production',
    });
    return false;
  }
  const password = envPassword || 'dev-only-vfx-test-password-not-for-prod';
  const now = nowMs();

  const existing = await db.one<{ id: string; password_hash: string | null }>(
    'SELECT id, password_hash FROM users WHERE username = ?',
    [username],
  );
  if (!existing) {
    const id = uuid();
    const passwordHash = await hashPassword(password);
    await db.run(
      `INSERT INTO users (id, username, email, display_name, bio, avatar_url, cover_url, role, provider,
        password_hash, diamonds, coins, is_unlimited_diamonds, is_vfx_test_account, ghost_mode, is_banned,
        ban_reason, ban_expires_at, level, xp, vip_tier, vip_points, vip_recharged_diamonds, vip_since,
        phone_verified_at, created_at, last_seen_at, updated_at)
       VALUES (?, ?, ?, ?, ?, NULL, NULL, 'user', 'email', ?, 0, 0, 0, 1, 0, 0, NULL, NULL, 99, 0, 10, 20000, 20000, ?, ?, ?, ?, ?)`,
      [
        id,
        username,
        email,
        displayName,
        'Tài khoản trải nghiệm hiệu ứng quà tặng & VIP 10 DNK Radio (không cộng xu)',
        passwordHash,
        now,
        now,
        now,
        now,
        now,
      ],
    );
    return true;
  }

  await db.run(
    `UPDATE users SET role = 'user', is_unlimited_diamonds = 0, is_vfx_test_account = 1,
       diamonds = 0, ghost_mode = 0,
       vip_tier = 10,
       vip_points = CASE WHEN COALESCE(vip_points, 0) < 20000 THEN 20000 ELSE vip_points END,
       vip_recharged_diamonds = CASE WHEN COALESCE(vip_recharged_diamonds, 0) < 20000 THEN 20000 ELSE vip_recharged_diamonds END,
       vip_since = COALESCE(vip_since, ?),
       phone_verified_at = COALESCE(phone_verified_at, ?), updated_at = ?
     WHERE id = ?`,
    [now, now, now, existing.id],
  );
  const matches = await verifyPassword(password, existing.password_hash);
  if (!matches) {
    const passwordHash = await hashPassword(password);
    await db.run('UPDATE users SET password_hash = ? WHERE id = ?', [passwordHash, existing.id]);
  }
  return true;
}

async function seedGifts(db: Db): Promise<number> {
  const now = nowMs();
  for (const gift of GIFT_SEED) {
    await db.run(
      `INSERT INTO gifts (code, name, description, diamonds, emoji, effect, sound_url, rarity, enabled, duration_ms, sort_order, created_at, render_type, priority, audio_volume)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?, ?, ?, ?)
       ON CONFLICT (code) DO UPDATE SET
         name = excluded.name,
         description = excluded.description,
         diamonds = excluded.diamonds,
         emoji = excluded.emoji,
         effect = excluded.effect,
         sound_url = excluded.sound_url,
         rarity = excluded.rarity,
         enabled = 1,
         duration_ms = excluded.duration_ms,
         sort_order = excluded.sort_order,
         render_type = excluded.render_type,
         priority = excluded.priority,
         audio_volume = excluded.audio_volume`,
      [
        gift.code,
        gift.name,
        gift.description,
        gift.diamonds,
        gift.emoji,
        gift.effect,
        gift.soundUrl,
        gift.rarity,
        gift.durationMs,
        gift.sortOrder,
        now,
        gift.renderType,
        gift.priority,
        gift.audioVolume,
      ],
    );
  }
  // Retire gifts the seed no longer declares.
  //
  // INSERT-only seeding left the 28 retired painted gifts live forever in any
  // database that had been seeded before the catalogue was cut to six — the
  // production catalog served 34 gifts while every test passed on a fresh DB.
  //
  // Disabled, not deleted: `gift_events.gift_code` references these rows and
  // deleting one would orphan a user's purchase history. The catalog query filters
  // `enabled = 1`, so a retired gift vanishes from the shop and its history stays
  // readable.
  const wanted = GIFT_SEED.map((gift) => gift.code);
  if (wanted.length > 0) {
    const placeholders = wanted.map(() => '?').join(', ');
    await db.run(`UPDATE gifts SET enabled = 0 WHERE code NOT IN (${placeholders})`, wanted);
  }

  return GIFT_SEED.length;
}

/**
 * Build the absolute asset URL from config (never hardcode a domain).
 * `PUBLIC_BASE_URL` is already origin-only (no trailing slash — config normalises it).
 */
function giftAssetUrl(publicBaseUrl: string, file: string): string {
  const base = publicBaseUrl.replace(/\/+$/, '');
  return `${base}${GIFT_ASSETS_URL_PREFIX}/${file.replace(/^\/+/, '')}`;
}

/**
 * Seed the per-tier render assets. Idempotent: `ON CONFLICT (gift_code, tier) DO
 * UPDATE` re-asserts the seed values so a fresh boot is deterministic. Rows the
 * current seed no longer declares are deleted, so downgrading a gift to puppet
 * can never leave a dangling video URL behind.
 */
async function seedGiftAssetTiers(db: Db, publicBaseUrl: string): Promise<number> {
  const now = nowMs();
  let written = 0;
  const expected = new Set<string>();
  for (const gift of GIFT_SEED) {
    for (const tier of gift.assetTiers ?? []) {
      expected.add(`${gift.code}\u0000${tier.tier}`);
      const videoUrl =
        tier.renderer === 'video' && tier.videoFile ? giftAssetUrl(publicBaseUrl, tier.videoFile) : null;
      const audioUrl =
        tier.renderer === 'video' && tier.audioFile ? giftAssetUrl(publicBaseUrl, tier.audioFile) : null;
      await db.run(
        `INSERT INTO gift_asset_tiers (gift_code, tier, renderer, video_url, audio_url, bytes, width, height, fps, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT (gift_code, tier) DO UPDATE SET
           renderer = excluded.renderer,
           video_url = excluded.video_url,
           audio_url = excluded.audio_url,
           bytes = excluded.bytes,
           width = excluded.width,
           height = excluded.height,
           fps = excluded.fps,
           updated_at = excluded.updated_at`,
        [
          gift.code,
          tier.tier,
          tier.renderer,
          videoUrl,
          audioUrl,
          tier.bytes ?? null,
          tier.width ?? null,
          tier.height ?? null,
          tier.fps ?? null,
          now,
        ],
      );
      written += 1;
    }
  }
  // Remove rows for (gift, tier) pairs the current seed no longer declares.
  const existing = await db.all<{ gift_code: string; tier: string }>('SELECT gift_code, tier FROM gift_asset_tiers');
  for (const row of existing) {
    if (expected.has(`${row.gift_code}\u0000${row.tier}`)) continue;
    await db.run('DELETE FROM gift_asset_tiers WHERE gift_code = ? AND tier = ?', [row.gift_code, row.tier]);
  }
  return written;
}

export async function runSeed(db: Db, config: Config): Promise<SeedSummary> {
  const summary: SeedSummary = {
    admins: [],
    adminPasswordsUpdated: [],
    gifts: 0,
    giftAssetTiers: 0,
  };

  for (const seed of ADMIN_SEEDS) {
    const password = seed.passwordKey === 'thuyduy' ? config.adminPasswordThuyDuy : config.adminPasswordChuBoSua;
    const result = await seedAdmin(db, seed, password);
    // v6.0: Also seed isolated staff_admins table for Zero-Trust Admin Portal + TOTP MFA
    const staffId = `staff_admin_${seed.username}`;
    const cfEmail = `${seed.username}@admin.dnkradio.internal`;
    const existingStaff = await db.one<{ password_hash: string | null }>(
      'SELECT password_hash FROM staff_admins WHERE username = ?',
      [seed.username],
    );
    const pwHash =
      existingStaff?.password_hash && (await verifyPassword(password, existingStaff.password_hash))
        ? existingStaff.password_hash
        : await hashPassword(password);
    const totpSecret =
      seed.passwordKey === 'thuyduy' ? config.adminTotpSecretThuyDuy : config.adminTotpSecretChuBoSua;
    const now = nowMs();
    await db.run(
      `INSERT INTO staff_admins (
        id, username, display_name, cf_access_email, password_hash, totp_secret, totp_enabled, is_active, created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, 1, 1, ?, ?)
      ON CONFLICT (username) DO UPDATE SET
        password_hash = excluded.password_hash,
        totp_secret = excluded.totp_secret,
        updated_at = excluded.updated_at`,
      [staffId, seed.username, seed.displayName, cfEmail, pwHash, totpSecret, now, now],
    );
    summary.admins.push(seed.username);
    if (result.passwordUpdated) summary.adminPasswordsUpdated.push(seed.username);
  }
  summary.gifts = await seedGifts(db);
  summary.giftAssetTiers = await seedGiftAssetTiers(db, config.publicBaseUrl);
  await seedVfxTestAccount(db, config);

  logger.info('seed_completed', { ...summary, demoContent: 0 });
  return summary;
}
