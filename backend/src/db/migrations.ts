/**
 * Idempotent DDL shared by both drivers.
 *
 * All SQL here is generic (TEXT / INTEGER / BIGINT + IF NOT EXISTS), so the
 * exact same statements run on SQLite and PostgreSQL. The emitted PostgreSQL
 * version is checked into `db/postgres/schema.sql`.
 */
import type { DbDriver } from '../config.ts';
import type { Db } from './types.ts';
import { GIFT_CATALOG, GIFT_IDS } from '../config/giftCatalog.ts';

export const SCHEMA_VERSION = '2026-12-04-v72-001';

function tableTypes(driver: DbDriver): { BIG: string } {
  return { BIG: driver === 'postgres' ? 'BIGINT' : 'INTEGER' };
}

export function ddlStatements(driver: DbDriver): string[] {
  const { BIG } = tableTypes(driver);
  return [
    `CREATE TABLE IF NOT EXISTS schema_migrations (
      version TEXT PRIMARY KEY,
      applied_at ${BIG} NOT NULL
    )`,

    `CREATE TABLE IF NOT EXISTS users (
      id TEXT PRIMARY KEY,
      username TEXT NOT NULL UNIQUE,
      email TEXT UNIQUE,
      display_name TEXT NOT NULL,
      bio TEXT NOT NULL DEFAULT '',
      avatar_url TEXT,
      cover_url TEXT,
      role TEXT NOT NULL DEFAULT 'user',
      provider TEXT NOT NULL DEFAULT 'google',
      password_hash TEXT,
      diamonds INTEGER NOT NULL DEFAULT 0,
      coins INTEGER NOT NULL DEFAULT 0,
      is_unlimited_diamonds INTEGER NOT NULL DEFAULT 0,
      is_vfx_test_account INTEGER NOT NULL DEFAULT 0,
      ghost_mode INTEGER NOT NULL DEFAULT 0,
      is_banned INTEGER NOT NULL DEFAULT 0,
      ban_reason TEXT,
      ban_expires_at ${BIG},
      level INTEGER NOT NULL DEFAULT 1,
      xp INTEGER NOT NULL DEFAULT 0,
      vip_points INTEGER NOT NULL DEFAULT 0,
      vip_tier INTEGER NOT NULL DEFAULT 0,
      vip_lifetime_spent INTEGER NOT NULL DEFAULT 0,
      vip_since ${BIG},
      deleted_at ${BIG},
      created_at ${BIG} NOT NULL,
      last_seen_at ${BIG} NOT NULL,
      updated_at ${BIG} NOT NULL
    )`,

    `CREATE TABLE IF NOT EXISTS devices (
      id TEXT PRIMARY KEY,
      user_id TEXT NOT NULL,
      device_id TEXT NOT NULL,
      fingerprint TEXT,
      platform TEXT,
      app_version TEXT,
      created_at ${BIG} NOT NULL,
      last_seen_at ${BIG} NOT NULL,
      UNIQUE (user_id, device_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_devices_device_id ON devices (device_id, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_devices_user_id ON devices (user_id)`,

    `CREATE TABLE IF NOT EXISTS banned_devices (
      device_id TEXT PRIMARY KEY,
      reason TEXT,
      created_at ${BIG} NOT NULL
    )`,

    `CREATE TABLE IF NOT EXISTS refresh_tokens (
      id TEXT PRIMARY KEY,
      user_id TEXT NOT NULL,
      token_hash TEXT NOT NULL UNIQUE,
      family_id TEXT NOT NULL,
      device_id TEXT,
      ip TEXT,
      user_agent TEXT,
      platform TEXT,
      app_version TEXT,
      expires_at ${BIG} NOT NULL,
      revoked INTEGER NOT NULL DEFAULT 0,
      replaced_by TEXT,
      created_at ${BIG} NOT NULL,
      last_used_at ${BIG}
    )`,
    `CREATE INDEX IF NOT EXISTS idx_refresh_tokens_user ON refresh_tokens (user_id, revoked)`,
    `CREATE INDEX IF NOT EXISTS idx_refresh_tokens_family ON refresh_tokens (family_id)`,

    `CREATE TABLE IF NOT EXISTS rooms (
      id TEXT PRIMARY KEY,
      dj_id TEXT NOT NULL,
      title TEXT NOT NULL,
      topic TEXT NOT NULL DEFAULT '',
      cover_url TEXT,
      status TEXT NOT NULL DEFAULT 'live',
      max_listeners INTEGER NOT NULL DEFAULT 100,
      like_total INTEGER NOT NULL DEFAULT 0,
      gift_diamond_total INTEGER NOT NULL DEFAULT 0,
      peak_listeners INTEGER NOT NULL DEFAULT 0,
      score ${BIG} NOT NULL DEFAULT 0,
      tags TEXT NOT NULL DEFAULT '[]',
      started_at ${BIG} NOT NULL,
      ended_at ${BIG},
      end_reason TEXT,
      created_at ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_rooms_status_started ON rooms (status, started_at)`,
    `CREATE INDEX IF NOT EXISTS idx_rooms_dj ON rooms (dj_id, status)`,
    `CREATE INDEX IF NOT EXISTS idx_rooms_score ON rooms (score)`,

    `CREATE TABLE IF NOT EXISTS seats (
      room_id TEXT NOT NULL,
      seat_index INTEGER NOT NULL,
      state TEXT NOT NULL DEFAULT 'empty',
      user_id TEXT,
      mic_muted INTEGER NOT NULL DEFAULT 0,
      updated_at ${BIG} NOT NULL,
      PRIMARY KEY (room_id, seat_index)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_seats_user ON seats (user_id)`,

    `CREATE TABLE IF NOT EXISTS seat_invites (
      room_id TEXT NOT NULL,
      seat_index INTEGER NOT NULL,
      user_id TEXT NOT NULL,
      invited_by TEXT NOT NULL,
      created_at ${BIG} NOT NULL,
      PRIMARY KEY (room_id, seat_index, user_id)
    )`,

    `CREATE TABLE IF NOT EXISTS role_bans (
      room_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      reason TEXT,
      created_at ${BIG} NOT NULL,
      PRIMARY KEY (room_id, user_id)
    )`,

    `CREATE TABLE IF NOT EXISTS room_mutes (
      room_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      muted_by TEXT NOT NULL,
      created_at ${BIG} NOT NULL,
      PRIMARY KEY (room_id, user_id)
    )`,

    `CREATE TABLE IF NOT EXISTS messages (
      id TEXT PRIMARY KEY,
      room_id TEXT NOT NULL,
      user_id TEXT,
      type TEXT NOT NULL,
      text TEXT,
      image_url TEXT,
      media_url TEXT,
      duration_ms INTEGER NOT NULL DEFAULT 0,
      gift_code TEXT,
      gift_count INTEGER,
      gift_receiver_id TEXT,
      client_msg_id TEXT,
      created_at ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_messages_room_created ON messages (room_id, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_messages_room_user ON messages (room_id, user_id)`,

    `CREATE TABLE IF NOT EXISTS gifts (
      code TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      description TEXT NOT NULL DEFAULT '',
      diamonds INTEGER NOT NULL,
      emoji TEXT NOT NULL DEFAULT '',
      effect TEXT NOT NULL DEFAULT 'none',
      sound_url TEXT,
      rarity TEXT NOT NULL DEFAULT 'common',
      enabled INTEGER NOT NULL DEFAULT 1,
      duration_ms INTEGER NOT NULL DEFAULT 4000,
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at ${BIG} NOT NULL
    )`,

    `CREATE TABLE IF NOT EXISTS gift_events (
      id TEXT PRIMARY KEY,
      room_id TEXT NOT NULL,
      sender_id TEXT NOT NULL,
      receiver_id TEXT NOT NULL,
      gift_code TEXT NOT NULL,
      count INTEGER NOT NULL,
      starts_at_ms ${BIG} NOT NULL,
      duration_ms INTEGER NOT NULL,
      like_boost INTEGER NOT NULL DEFAULT 0,
      created_at ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_gift_events_room_created ON gift_events (room_id, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_gift_events_created ON gift_events (created_at)`,

    `CREATE TABLE IF NOT EXISTS transactions (
      id TEXT PRIMARY KEY,
      user_id TEXT NOT NULL,
      type TEXT NOT NULL,
      amount INTEGER NOT NULL,
      balance_after INTEGER NOT NULL,
      currency TEXT NOT NULL DEFAULT 'diamond',
      description TEXT NOT NULL DEFAULT '',
      room_id TEXT,
      counterparty_id TEXT,
      gift_event_id TEXT,
      created_at ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_transactions_user_created ON transactions (user_id, created_at)`,

    `CREATE TABLE IF NOT EXISTS idempotency_keys (
      scope TEXT NOT NULL,
      user_id TEXT NOT NULL,
      key TEXT NOT NULL,
      resource_id TEXT,
      response_json TEXT,
      created_at ${BIG} NOT NULL,
      PRIMARY KEY (scope, user_id, key)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_idempotency_created ON idempotency_keys (created_at)`,

    // ---- gift pipeline (v4.1.0): transaction log + outbox --------------------
    //
    // `gift_transactions` is the *money* record: one row per committed charge,
    // written inside the same DB transaction that moves the balance. It exists
    // as its own table (rather than only `transactions`) because it carries the
    // pipeline's own columns — the idempotency key it was accepted under and the
    // combo count the post-commit step resolved — and because the unique index
    // below is what makes a duplicate key a *database* error rather than a
    // read-then-write race.
    //
    // `combo_count` starts at 0 as a placeholder and is updated after commit:
    // the combo counter is resolved outside the money transaction, so a slow
    // Redis (here: in-memory) call can never hold a row lock.
    `CREATE TABLE IF NOT EXISTS gift_transactions (
      id TEXT PRIMARY KEY,
      event_id TEXT NOT NULL,
      room_id TEXT NOT NULL,
      sender_id TEXT NOT NULL,
      receiver_id TEXT NOT NULL,
      gift_code TEXT NOT NULL,
      count INTEGER NOT NULL,
      total_coin INTEGER NOT NULL,
      combo_count INTEGER NOT NULL DEFAULT 0,
      idempotency_key TEXT NOT NULL,
      created_at ${BIG} NOT NULL
    )`,
    // The idempotency guarantee, enforced by the index rather than by a SELECT
    // that another request can overtake between the read and the INSERT.
    `CREATE UNIQUE INDEX IF NOT EXISTS idx_gift_txn_idem ON gift_transactions (sender_id, idempotency_key)`,
    `CREATE UNIQUE INDEX IF NOT EXISTS idx_gift_txn_event ON gift_transactions (event_id)`,
    `CREATE INDEX IF NOT EXISTS idx_gift_txn_room_created ON gift_transactions (room_id, created_at)`,

    // Transactional outbox. The row is written in the money transaction and
    // published *after* commit, so a crashed process cannot lose a committed
    // gift: reconciliation republishes whatever is still PENDING. The payload
    // column is the source of truth for a replay — a replayed request reads the
    // advertised `comboCount`/`totalCoin` from here, not from the live counters,
    // because those have moved on since.
    `CREATE TABLE IF NOT EXISTS outbox_events (
      id TEXT PRIMARY KEY,
      event_id TEXT NOT NULL,
      room_id TEXT NOT NULL,
      topic TEXT NOT NULL,
      payload TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'PENDING',
      attempts INTEGER NOT NULL DEFAULT 0,
      last_error TEXT,
      created_at ${BIG} NOT NULL,
      published_at ${BIG}
    )`,
    `CREATE INDEX IF NOT EXISTS idx_outbox_status_created ON outbox_events (status, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_outbox_event ON outbox_events (event_id)`,

    `CREATE TABLE IF NOT EXISTS follows (
      follower_id TEXT NOT NULL,
      following_id TEXT NOT NULL,
      created_at ${BIG} NOT NULL,
      PRIMARY KEY (follower_id, following_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_follows_following ON follows (following_id)`,

    `CREATE TABLE IF NOT EXISTS blocks (
      blocker_id TEXT NOT NULL,
      blocked_id TEXT NOT NULL,
      created_at ${BIG} NOT NULL,
      PRIMARY KEY (blocker_id, blocked_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_blocks_blocked ON blocks (blocked_id)`,

    `CREATE TABLE IF NOT EXISTS posts (
      id TEXT PRIMARY KEY,
      author_id TEXT NOT NULL,
      content TEXT NOT NULL,
      mood TEXT NOT NULL DEFAULT 'neutral',
      image_urls TEXT NOT NULL DEFAULT '[]',
      like_count INTEGER NOT NULL DEFAULT 0,
      comment_count INTEGER NOT NULL DEFAULT 0,
      share_count INTEGER NOT NULL DEFAULT 0,
      reaction_counts TEXT NOT NULL DEFAULT '{}',
      deleted INTEGER NOT NULL DEFAULT 0,
      archived_at ${BIG},
      created_at ${BIG} NOT NULL,
      visibility TEXT NOT NULL DEFAULT 'public'
    )`,
    `CREATE INDEX IF NOT EXISTS idx_posts_created ON posts (deleted, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_posts_author ON posts (author_id, created_at)`,

    `CREATE TABLE IF NOT EXISTS post_likes (
      post_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      created_at ${BIG} NOT NULL,
      PRIMARY KEY (post_id, user_id)
    )`,

    `CREATE TABLE IF NOT EXISTS comments (
      id TEXT PRIMARY KEY,
      post_id TEXT NOT NULL,
      author_id TEXT NOT NULL,
      content TEXT NOT NULL,
      parent_id TEXT,
      like_count INTEGER NOT NULL DEFAULT 0,
      deleted INTEGER NOT NULL DEFAULT 0,
      created_at ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_comments_post_created ON comments (post_id, created_at)`,

    `CREATE TABLE IF NOT EXISTS notifications (
      id TEXT PRIMARY KEY,
      user_id TEXT NOT NULL,
      type TEXT NOT NULL,
      title TEXT NOT NULL,
      body TEXT NOT NULL DEFAULT '',
      data TEXT NOT NULL DEFAULT '{}',
      read INTEGER NOT NULL DEFAULT 0,
      created_at ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_notifications_user_created ON notifications (user_id, created_at)`,

    `CREATE TABLE IF NOT EXISTS reports (
      id TEXT PRIMARY KEY,
      reporter_id TEXT NOT NULL,
      target_type TEXT NOT NULL,
      target_id TEXT NOT NULL,
      target_label TEXT NOT NULL DEFAULT '',
      reason TEXT NOT NULL,
      description TEXT,
      screenshot_url TEXT,
      status TEXT NOT NULL DEFAULT 'pending',
      resolution_action TEXT,
      admin_note TEXT,
      resolved_by TEXT,
      created_at ${BIG} NOT NULL,
      resolved_at ${BIG}
    )`,
    `CREATE INDEX IF NOT EXISTS idx_reports_status_created ON reports (status, created_at)`,

    `CREATE TABLE IF NOT EXISTS feedback (
      id TEXT PRIMARY KEY,
      user_id TEXT,
      subject TEXT NOT NULL,
      content TEXT NOT NULL,
      contact TEXT,
      screenshot_url TEXT,
      status TEXT NOT NULL DEFAULT 'open',
      created_at ${BIG} NOT NULL
    )`,

    `CREATE TABLE IF NOT EXISTS wallet_orders (
      id TEXT PRIMARY KEY,
      user_id TEXT NOT NULL,
      package_id TEXT NOT NULL,
      diamonds INTEGER NOT NULL,
      amount_vnd INTEGER NOT NULL,
      method TEXT NOT NULL,
      status TEXT NOT NULL,
      idempotency_key TEXT NOT NULL,
      payment_url TEXT,
      created_at ${BIG} NOT NULL,
      completed_at ${BIG}
    )`,
    `CREATE UNIQUE INDEX IF NOT EXISTS idx_wallet_orders_idem ON wallet_orders (user_id, idempotency_key)`,

    // ---- security suite (additive): privacy, 2FA/OTP, audit, recovery ----------
    `CREATE TABLE IF NOT EXISTS privacy_settings (
      user_id TEXT PRIMARY KEY,
      who_can_see_profile TEXT NOT NULL DEFAULT 'everyone',
      who_can_message TEXT NOT NULL DEFAULT 'everyone',
      who_can_invite_to_mic TEXT NOT NULL DEFAULT 'everyone',
      hide_online_status INTEGER NOT NULL DEFAULT 0,
      updated_at ${BIG} NOT NULL
    )`,

    `CREATE TABLE IF NOT EXISTS two_factor (
      user_id TEXT PRIMARY KEY,
      enabled INTEGER NOT NULL DEFAULT 0,
      enabled_at ${BIG},
      updated_at ${BIG} NOT NULL
    )`,

    `CREATE TABLE IF NOT EXISTS otp_challenges (
      id TEXT PRIMARY KEY,
      user_id TEXT NOT NULL,
      purpose TEXT NOT NULL,
      code_hash TEXT NOT NULL,
      context TEXT NOT NULL DEFAULT '{}',
      expires_at ${BIG} NOT NULL,
      attempts INTEGER NOT NULL DEFAULT 0,
      consumed INTEGER NOT NULL DEFAULT 0,
      created_at ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_otp_challenges_user ON otp_challenges (user_id, purpose, created_at)`,

    `CREATE TABLE IF NOT EXISTS recovery_codes (
      user_id TEXT NOT NULL,
      code_hash TEXT NOT NULL,
      used_at ${BIG},
      created_at ${BIG} NOT NULL,
      PRIMARY KEY (user_id, code_hash)
    )`,

    `CREATE TABLE IF NOT EXISTS audit_logs (
      id TEXT PRIMARY KEY,
      actor_id TEXT,
      action TEXT NOT NULL,
      target_type TEXT,
      target_id TEXT,
      ip TEXT,
      user_agent TEXT,
      metadata TEXT NOT NULL DEFAULT '{}',
      created_at ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_audit_logs_created ON audit_logs (created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_audit_logs_action ON audit_logs (action, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_audit_logs_actor ON audit_logs (actor_id, created_at)`,

    // ---- live-room extras (additive): queue, moderation, schedule ------------
    `CREATE TABLE IF NOT EXISTS room_queue (
      id TEXT PRIMARY KEY,
      room_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'waiting',
      seat_index INTEGER,
      created_at ${BIG} NOT NULL,
      updated_at ${BIG} NOT NULL,
      UNIQUE (room_id, user_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_room_queue_room ON room_queue (room_id, status, created_at)`,

    `CREATE TABLE IF NOT EXISTS room_moderation (
      room_id TEXT PRIMARY KEY,
      chat_locked INTEGER NOT NULL DEFAULT 0,
      listen_only INTEGER NOT NULL DEFAULT 0,
      updated_by TEXT,
      updated_at ${BIG} NOT NULL
    )`,

    `CREATE TABLE IF NOT EXISTS room_schedule (
      id TEXT PRIMARY KEY,
      dj_id TEXT NOT NULL,
      title TEXT NOT NULL,
      topic TEXT NOT NULL DEFAULT '',
      category TEXT NOT NULL DEFAULT '',
      max_listeners INTEGER NOT NULL DEFAULT 100,
      scheduled_at ${BIG} NOT NULL,
      status TEXT NOT NULL DEFAULT 'scheduled',
      reminder_sent INTEGER NOT NULL DEFAULT 0,
      created_at ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_room_schedule_time ON room_schedule (status, scheduled_at)`,
    `CREATE INDEX IF NOT EXISTS idx_room_schedule_dj ON room_schedule (dj_id, scheduled_at)`,

    // ---- hidden insights (super-admin only; never exposed in public shapes)
    `CREATE TABLE IF NOT EXISTS profile_visits (
      profile_id TEXT NOT NULL,
      visitor_id TEXT NOT NULL,
      visited_at ${BIG} NOT NULL,
      PRIMARY KEY (profile_id, visitor_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_profile_visits_profile ON profile_visits (profile_id, visited_at)`,
    `CREATE TABLE IF NOT EXISTS post_views (
      post_id TEXT NOT NULL,
      viewer_id TEXT NOT NULL,
      viewed_at ${BIG} NOT NULL,
      PRIMARY KEY (post_id, viewer_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_post_views_post ON post_views (post_id, viewed_at)`,

    // ---- direct messages (1:1, additive) ------------------------------------
    `CREATE TABLE IF NOT EXISTS conversations (
      id TEXT PRIMARY KEY,
      created_at ${BIG} NOT NULL,
      updated_at ${BIG} NOT NULL,
      last_message_id TEXT,
      last_message_at ${BIG}
    )`,
    `CREATE INDEX IF NOT EXISTS idx_conversations_activity ON conversations (last_message_at, updated_at)`,

    `CREATE TABLE IF NOT EXISTS conversation_participants (
      conversation_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      last_read_message_id TEXT,
      last_read_at ${BIG},
      PRIMARY KEY (conversation_id, user_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_conversation_participants_user ON conversation_participants (user_id)`,

    `CREATE TABLE IF NOT EXISTS dm_messages (
      id TEXT PRIMARY KEY,
      conversation_id TEXT NOT NULL,
      sender_id TEXT NOT NULL,
      type TEXT NOT NULL DEFAULT 'text',
      text TEXT NOT NULL DEFAULT '',
      media_url TEXT,
      duration_ms INTEGER NOT NULL DEFAULT 0,
      created_at ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_dm_messages_conversation ON dm_messages (conversation_id, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_dm_messages_sender ON dm_messages (sender_id, created_at)`,

    // ---- Instagram layer (additive): stories, hashtags, saved, comment likes
    `CREATE TABLE IF NOT EXISTS stories (
      id TEXT PRIMARY KEY,
      author_id TEXT NOT NULL,
      media_url TEXT NOT NULL,
      caption TEXT NOT NULL DEFAULT '',
      close_friends_only INTEGER NOT NULL DEFAULT 0,
      expires_at ${BIG} NOT NULL,
      deleted INTEGER NOT NULL DEFAULT 0,
      created_at ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_stories_author ON stories (author_id, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_stories_expiry ON stories (expires_at)`,

    `CREATE TABLE IF NOT EXISTS story_views (
      story_id TEXT NOT NULL,
      viewer_id TEXT NOT NULL,
      viewed_at ${BIG} NOT NULL,
      PRIMARY KEY (story_id, viewer_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_story_views_viewer ON story_views (viewer_id, viewed_at)`,

    `CREATE TABLE IF NOT EXISTS post_hashtags (
      post_id TEXT NOT NULL,
      tag TEXT NOT NULL,
      PRIMARY KEY (post_id, tag)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_post_hashtags_tag ON post_hashtags (tag, post_id)`,

    `CREATE TABLE IF NOT EXISTS post_saves (
      post_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      created_at ${BIG} NOT NULL,
      PRIMARY KEY (post_id, user_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_post_saves_user ON post_saves (user_id, created_at)`,

    `CREATE TABLE IF NOT EXISTS comment_likes (
      comment_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      created_at ${BIG} NOT NULL,
      PRIMARY KEY (comment_id, user_id)
    )`,

    // ---- DM v2 (additive): reactions, replies, unsend, forward, pins ---------
    `CREATE TABLE IF NOT EXISTS dm_reactions (
      message_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      emoji TEXT NOT NULL,
      created_at ${BIG} NOT NULL,
      PRIMARY KEY (message_id, user_id, emoji)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_dm_reactions_message ON dm_reactions (message_id)`,

    `CREATE TABLE IF NOT EXISTS conversation_pins (
      conversation_id TEXT NOT NULL,
      message_id TEXT NOT NULL,
      pinned_by TEXT NOT NULL,
      pinned_at ${BIG} NOT NULL,
      PRIMARY KEY (conversation_id, message_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_conversation_pins_conversation ON conversation_pins (conversation_id, pinned_at)`,

    // ---- Social v2 (additive): share tracking -------------------------------
    // `post_shares` is the source of truth for a post's share count; the legacy
    // `posts.share_count` column (when present) is kept in sync for old clients.
    `CREATE TABLE IF NOT EXISTS post_shares (
      id TEXT PRIMARY KEY,
      post_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      channel TEXT NOT NULL DEFAULT 'link',
      conversation_id TEXT,
      created_at ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_post_shares_post ON post_shares (post_id, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_post_shares_user ON post_shares (user_id, created_at)`,

    // ---- Community / social discovery (additive) ----------------------------
    // Six-emoji reactions. One row per (post, user) so switching from `like` to
    // `love` is a single UPDATE, and `posts.reaction_counts` is the denormalised
    // JSON tally kept in sync inside the same transaction.
    `CREATE TABLE IF NOT EXISTS post_reactions (
      post_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      type TEXT NOT NULL,
      created_at ${BIG} NOT NULL,
      PRIMARY KEY (post_id, user_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_post_reactions_post ON post_reactions (post_id, type)`,
    `CREATE INDEX IF NOT EXISTS idx_post_reactions_user ON post_reactions (user_id, created_at)`,

    // ---- Double-entry ledger (additive) --------------------------------------
    // Every balance change is one transaction made of >= 2 balancing rows.
    // Invariants (enforced by jobs/ledger.ts): SUM(amount) per txn_id == 0 and
    // users.diamonds == SUM(amount) over user_diamond rows.
    `CREATE TABLE IF NOT EXISTS ledger_entries (
      id TEXT PRIMARY KEY,
      txn_id TEXT NOT NULL,
      account TEXT NOT NULL,
      user_id TEXT,
      amount ${BIG} NOT NULL,
      balance_after ${BIG},
      ref_type TEXT NOT NULL,
      ref_id TEXT,
      idempotency_key TEXT,
      created_at ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_ledger_txn ON ledger_entries (txn_id)`,
    `CREATE INDEX IF NOT EXISTS idx_ledger_user_created ON ledger_entries (user_id, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_ledger_created ON ledger_entries (created_at)`,
    `CREATE UNIQUE INDEX IF NOT EXISTS idx_ledger_idem ON ledger_entries (idempotency_key) WHERE idempotency_key IS NOT NULL`,

    // ---- Gift render assets (additive): server-driven renderer + quality tiers -
    // One row per (gift, tier). `renderer='video'` points at a static MP4 + a
    // detachable audio track; `renderer='puppet'` means "keep using the in-app
    // CustomPainter puppet" (the low tier / universal fallback). The migration
    // only creates the table — rows are seeded by db/seed.ts from GIFT_SEED.
    `CREATE TABLE IF NOT EXISTS vip_events (
      id TEXT PRIMARY KEY,
      user_id TEXT NOT NULL,
      points_before INTEGER NOT NULL,
      points_after INTEGER NOT NULL,
      tier_before INTEGER NOT NULL,
      tier_after INTEGER NOT NULL,
      reason TEXT NOT NULL,
      created_at ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_vip_events_user ON vip_events (user_id, created_at)`,

    `CREATE TABLE IF NOT EXISTS gift_asset_tiers (
      gift_code   TEXT NOT NULL,
      tier        TEXT NOT NULL,
      renderer    TEXT NOT NULL,
      video_url   TEXT,
      audio_url   TEXT,
      bytes       ${BIG},
      width       INTEGER,
      height      INTEGER,
      fps         INTEGER,
      updated_at  ${BIG},
      PRIMARY KEY (gift_code, tier)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_gift_asset_tiers_tier ON gift_asset_tiers (tier)`,

    // ---- v3.5.0: DJ background music -------------------------------------
    // One row per room at most (room_id is the primary key): a room plays one
    // track at a time, and replacing it overwrites the row.
    //
    // `started_at` is the wall-clock anchor that makes synchronisation possible:
    // every client derives its position as
    //   playing ? (now - started_at) : position_ms
    // so a listener joining mid-song is instantly in sync with the DJ.
    `CREATE TABLE IF NOT EXISTS room_music (
      room_id      TEXT PRIMARY KEY,
      url          TEXT NOT NULL,
      title        TEXT NOT NULL,
      duration_ms  ${BIG} NOT NULL DEFAULT 0,
      started_at   ${BIG} NOT NULL DEFAULT 0,
      position_ms  ${BIG} NOT NULL DEFAULT 0,
      playing      INTEGER NOT NULL DEFAULT 0,
      volume       REAL NOT NULL DEFAULT 1,
      dj_id        TEXT NOT NULL,
      dj_name      TEXT NOT NULL DEFAULT '',
      updated_at   ${BIG} NOT NULL DEFAULT 0
    )`,

    // ---- v3.5.1: saved-post collections ----------------------------------
    // A flat `post_saves` table already exists; these two add the *named
    // collections* a user can file a saved post into ("Công thức", "Nhạc hay",
    // …). `saved_items` is keyed by (collection, post) so saving the same post
    // twice into one collection is idempotent.
    `CREATE TABLE IF NOT EXISTS saved_collections (
      id          TEXT PRIMARY KEY,
      user_id     TEXT NOT NULL,
      name        TEXT NOT NULL,
      created_at  ${BIG} NOT NULL DEFAULT 0
    )`,
    `CREATE INDEX IF NOT EXISTS idx_saved_collections_user ON saved_collections (user_id, created_at)`,
    `CREATE TABLE IF NOT EXISTS saved_items (
      collection_id  TEXT NOT NULL,
      post_id        TEXT NOT NULL,
      user_id        TEXT NOT NULL,
      created_at     ${BIG} NOT NULL DEFAULT 0,
      PRIMARY KEY (collection_id, post_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_saved_items_user ON saved_items (user_id, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_saved_items_post ON saved_items (post_id)`,

    // ---- v3.9.0: polls ------------------------------------------------
    // One poll per post (post_id is unique). Options are separate rows so the
    // vote tally is a plain COUNT and cannot drift; `post_polls.total_votes` is
    // a denormalised counter for cheap reads of big polls.
    `CREATE TABLE IF NOT EXISTS post_polls (
      post_id      TEXT PRIMARY KEY,
      question     TEXT NOT NULL,
      ends_at      ${BIG},
      total_votes  INTEGER NOT NULL DEFAULT 0,
      created_at   ${BIG} NOT NULL DEFAULT 0
    )`,
    `CREATE TABLE IF NOT EXISTS poll_options (
      id         TEXT PRIMARY KEY,
      post_id    TEXT NOT NULL,
      text       TEXT NOT NULL,
      votes      INTEGER NOT NULL DEFAULT 0,
      position   INTEGER NOT NULL DEFAULT 0
    )`,
    `CREATE INDEX IF NOT EXISTS idx_poll_options_post ON poll_options (post_id, position)`,
    // One vote per user per poll: the PK makes a repeat vote an UPDATE, which is
    // how "change your answer" works without a delete+insert race.
    `CREATE TABLE IF NOT EXISTS poll_votes (
      post_id    TEXT NOT NULL,
      user_id    TEXT NOT NULL,
      option_id  TEXT NOT NULL,
      created_at ${BIG} NOT NULL DEFAULT 0,
      PRIMARY KEY (post_id, user_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_poll_votes_option ON poll_votes (option_id)`,

    // ---- v3.9.0: communities (groups) ---------------------------------
    // `slug` is the public, human-readable key used in URLs; `id` stays internal
    // so a rename never breaks a link.
    `CREATE TABLE IF NOT EXISTS communities (
      id            TEXT PRIMARY KEY,
      slug          TEXT NOT NULL UNIQUE,
      name          TEXT NOT NULL,
      description   TEXT NOT NULL DEFAULT '',
      cover_url     TEXT,
      owner_id      TEXT NOT NULL,
      member_count  INTEGER NOT NULL DEFAULT 0,
      post_count    INTEGER NOT NULL DEFAULT 0,
      is_public     INTEGER NOT NULL DEFAULT 1,
      created_at    ${BIG} NOT NULL DEFAULT 0
    )`,
    `CREATE INDEX IF NOT EXISTS idx_communities_popular ON communities (is_public, member_count)`,
    `CREATE TABLE IF NOT EXISTS community_members (
      community_id  TEXT NOT NULL,
      user_id       TEXT NOT NULL,
      role          TEXT NOT NULL DEFAULT 'member',
      joined_at     ${BIG} NOT NULL DEFAULT 0,
      PRIMARY KEY (community_id, user_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_community_members_user ON community_members (user_id, joined_at)`,

    // ---- v3.9.0: social indexes for the heavier feeds ------------------
    // The "following" and "for you" feeds both order by created_at within an
    // author set; without these the queries degrade to full scans as the posts
    // table grows.
    `CREATE INDEX IF NOT EXISTS idx_posts_author_created ON posts (author_id, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_posts_created ON posts (created_at)`,

    // ---- v3.9.0: hot-path indexes (perf) -------------------------------
    // Home feed: live rooms ordered by score/created — the first query every
    // user runs on open.
    `CREATE INDEX IF NOT EXISTS idx_rooms_live_score ON rooms (status, score)`,
    `CREATE INDEX IF NOT EXISTS idx_rooms_status_started ON rooms (status, started_at)`,
    // Room chat: the ephemeral buffer is memory, but the REST history path and
    // the "last message" lookup both filter by room + time.
    `CREATE INDEX IF NOT EXISTS idx_messages_room_created ON messages (room_id, created_at)`,
    // Gift leaderboard and gift history are per-room and time-ordered.
    `CREATE INDEX IF NOT EXISTS idx_gift_events_room_created ON gift_events (room_id, created_at)`,
    // DM list: the conversation list is ordered by the newest message.
    `CREATE INDEX IF NOT EXISTS idx_dm_messages_conv_created ON dm_messages (conversation_id, created_at)`,
    // Notification badge: unread count per user is queried on every app resume.
    `CREATE INDEX IF NOT EXISTS idx_notifications_user_unread ON notifications (user_id, read)`,
    // Follower/following lists and the "following feed".
    `CREATE INDEX IF NOT EXISTS idx_follows_follower ON follows (follower_id, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_follows_followee ON follows (following_id, created_at)`,
    // Search by username prefix (mention autocomplete, suggested users).
    `CREATE INDEX IF NOT EXISTS idx_users_username ON users (username)`,
    // Session validation runs on every authenticated request.
    `CREATE INDEX IF NOT EXISTS idx_refresh_tokens_hash ON refresh_tokens (token_hash)`,

    // ---- v6.0: 5-Layer Zero-Trust Staff Admins & Immutable Hash-Chained Audit Ledger ----
    `CREATE TABLE IF NOT EXISTS staff_admins (
      id               TEXT PRIMARY KEY,
      username         TEXT NOT NULL UNIQUE,
      display_name     TEXT NOT NULL,
      cf_access_email  TEXT NOT NULL UNIQUE,
      password_hash    TEXT NOT NULL,
      totp_secret      TEXT NOT NULL,
      totp_enabled     INTEGER NOT NULL DEFAULT 1,
      is_active        INTEGER NOT NULL DEFAULT 1,
      last_login_at    ${BIG},
      last_login_ip    TEXT,
      last_totp_step   ${BIG},
      created_at       ${BIG} NOT NULL,
      updated_at       ${BIG} NOT NULL
    )`,

    `CREATE TABLE IF NOT EXISTS admin_audit_logs (
      id              TEXT PRIMARY KEY,
      admin_id        TEXT NOT NULL,
      admin_username  TEXT NOT NULL,
      action          TEXT NOT NULL,
      target_type     TEXT NOT NULL,
      target_id       TEXT NOT NULL,
      reason          TEXT NOT NULL,
      ip_address      TEXT NOT NULL,
      cf_ray          TEXT,
      metadata_json   TEXT NOT NULL DEFAULT '{}',
      prev_hash       TEXT NOT NULL,
      entry_hash      TEXT NOT NULL UNIQUE,
      created_at      ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_admin_audit_logs_created ON admin_audit_logs (created_at)`,

    `CREATE TABLE IF NOT EXISTS revoked_access_tokens (
      jti         TEXT PRIMARY KEY,
      user_id     TEXT NOT NULL,
      expires_at  ${BIG} NOT NULL,
      revoked_at  ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_revoked_access_tokens_exp ON revoked_access_tokens (expires_at)`,

    `CREATE TABLE IF NOT EXISTS upload_quota_events (
      id          TEXT PRIMARY KEY,
      user_id     TEXT NOT NULL,
      bytes       ${BIG} NOT NULL,
      purpose     TEXT NOT NULL,
      created_at  ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_upload_quota_user_created ON upload_quota_events (user_id, created_at)`,

    `CREATE TABLE IF NOT EXISTS signup_ip_events (
      id          TEXT PRIMARY KEY,
      ip          TEXT NOT NULL,
      user_id     TEXT NOT NULL,
      created_at  ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_signup_ip_created ON signup_ip_events (ip, created_at)`,

    ...(driver === 'sqlite'
      ? [
          `CREATE TRIGGER IF NOT EXISTS trg_admin_audit_no_update
           BEFORE UPDATE ON admin_audit_logs
           BEGIN
             SELECT RAISE(ABORT, 'IMMUTABLE_AUDIT_LEDGER');
           END`,
          `CREATE TRIGGER IF NOT EXISTS trg_admin_audit_no_delete
           BEFORE DELETE ON admin_audit_logs
           BEGIN
             SELECT RAISE(ABORT, 'IMMUTABLE_AUDIT_LEDGER');
           END`,
        ]
      : [
          `CREATE OR REPLACE FUNCTION prevent_admin_audit_mutation()
           RETURNS TRIGGER
           LANGUAGE plpgsql
           AS $$
           BEGIN
             RAISE EXCEPTION 'IMMUTABLE_AUDIT_LEDGER: admin_audit_logs is append-only (operation: %)', TG_OP;
           END;
           $$`,
          `DROP TRIGGER IF EXISTS trg_admin_audit_no_mutation ON admin_audit_logs`,
          `CREATE TRIGGER trg_admin_audit_no_mutation
           BEFORE UPDATE OR DELETE ON admin_audit_logs
           FOR EACH ROW
           EXECUTE FUNCTION prevent_admin_audit_mutation()`,
        ]),

    // ---- v6.0: Dual-Ledger Stars, IAP Receipts & DJ Cashouts (KYC 18+) ----
    `CREATE TABLE IF NOT EXISTS star_ledger (
      id              TEXT PRIMARY KEY,
      txn_id          TEXT NOT NULL,
      account         TEXT NOT NULL,
      user_id         TEXT,
      amount          ${BIG} NOT NULL,
      balance_after   ${BIG},
      ref_type        TEXT NOT NULL,
      ref_id          TEXT NOT NULL,
      idempotency_key TEXT UNIQUE,
      created_at      ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_star_ledger_user ON star_ledger (user_id, created_at)`,

    `CREATE TABLE IF NOT EXISTS iap_receipts (
      id                  TEXT PRIMARY KEY,
      user_id             TEXT NOT NULL,
      store               TEXT NOT NULL,
      product_id          TEXT NOT NULL,
      transaction_id      TEXT NOT NULL UNIQUE,
      gross_vnd           ${BIG} NOT NULL,
      store_fee_bps       INTEGER NOT NULL DEFAULT 1500,
      net_revenue_vnd     ${BIG} NOT NULL,
      diamonds_credited   INTEGER NOT NULL,
      idempotency_key     TEXT NOT NULL UNIQUE,
      attestation_verdict TEXT NOT NULL DEFAULT 'verified',
      verified_payload    TEXT NOT NULL DEFAULT '{}',
      created_at          ${BIG} NOT NULL
    )`,

    `CREATE TABLE IF NOT EXISTS cashout_requests (
      id                   TEXT PRIMARY KEY,
      user_id              TEXT NOT NULL,
      stars_debited        ${BIG} NOT NULL,
      rate_vnd_per_star    INTEGER NOT NULL DEFAULT 50,
      payout_vnd           ${BIG} NOT NULL,
      bank_code            TEXT NOT NULL,
      bank_account_masked  TEXT NOT NULL,
      account_holder_name  TEXT NOT NULL,
      status               TEXT NOT NULL DEFAULT 'pending',
      idempotency_key      TEXT NOT NULL UNIQUE,
      reviewed_by_admin_id TEXT,
      review_reason        TEXT,
      created_at           ${BIG} NOT NULL,
      reviewed_at          ${BIG}
    )`,
    `CREATE INDEX IF NOT EXISTS idx_cashout_requests_status ON cashout_requests (status, created_at)`,

    // ---- v6.0: Khoanh Khac Tha Troi 24h (Mutual-Follow Ephemeral Moments) ----
    `CREATE TABLE IF NOT EXISTS moments_24h (
      id            TEXT PRIMARY KEY,
      author_id     TEXT NOT NULL,
      r2_object_key TEXT NOT NULL,
      media_url     TEXT NOT NULL,
      media_type    TEXT NOT NULL DEFAULT 'webp',
      duration_ms   INTEGER NOT NULL DEFAULT 0,
      caption       TEXT NOT NULL DEFAULT '',
      created_at    ${BIG} NOT NULL,
      expires_at    ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_moments_24h_author_exp ON moments_24h (author_id, expires_at)`,
    `CREATE INDEX IF NOT EXISTS idx_moments_24h_expires ON moments_24h (expires_at)`,

    // ---- v6.0: Social Retention, Gamification & Decree 147 Moderation ----
    `CREATE TABLE IF NOT EXISTS teams (
      id              TEXT PRIMARY KEY,
      code            TEXT NOT NULL UNIQUE,
      name            TEXT NOT NULL UNIQUE,
      badge_label     TEXT NOT NULL,
      emblem_id       TEXT NOT NULL DEFAULT 'phoenix_gold',
      motto           TEXT NOT NULL DEFAULT '',
      founder_id      TEXT NOT NULL,
      bonus_star_bps  INTEGER NOT NULL DEFAULT 500,
      member_count    INTEGER NOT NULL DEFAULT 1,
      created_at      ${BIG} NOT NULL,
      updated_at      ${BIG}
    )`,
    `CREATE TABLE IF NOT EXISTS team_members (
      team_id    TEXT NOT NULL,
      user_id    TEXT NOT NULL,
      role       TEXT NOT NULL DEFAULT 'member',
      joined_at  ${BIG} NOT NULL,
      PRIMARY KEY (team_id, user_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_team_members_user ON team_members (user_id)`,
    `CREATE INDEX IF NOT EXISTS idx_team_members_role ON team_members (team_id, role, joined_at)`,
    `CREATE TABLE IF NOT EXISTS team_messages (
      id          TEXT PRIMARY KEY,
      team_id     TEXT NOT NULL,
      sender_id   TEXT NOT NULL,
      type        TEXT NOT NULL DEFAULT 'text',
      content     TEXT NOT NULL,
      created_at  ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_team_messages_team_created ON team_messages (team_id, created_at, id)`,
    `CREATE TABLE IF NOT EXISTS team_invites (
      id           TEXT PRIMARY KEY,
      team_id      TEXT NOT NULL,
      inviter_id   TEXT NOT NULL,
      invitee_id   TEXT NOT NULL,
      status       TEXT NOT NULL DEFAULT 'pending',
      created_at   ${BIG} NOT NULL,
      responded_at ${BIG},
      UNIQUE (team_id, invitee_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_team_invites_invitee ON team_invites (invitee_id, status, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_team_invites_team ON team_invites (team_id, status)`,
    `CREATE TABLE IF NOT EXISTS fanboard_messages (
      id          TEXT PRIMARY KEY,
      dj_id       TEXT NOT NULL,
      author_id   TEXT NOT NULL,
      content     TEXT NOT NULL,
      pinned      INTEGER NOT NULL DEFAULT 0,
      created_at  ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_fanboard_dj ON fanboard_messages (dj_id, created_at)`,

    `CREATE TABLE IF NOT EXISTS voice_profile_votes (
      target_user_id TEXT NOT NULL,
      voter_user_id  TEXT NOT NULL,
      voice_tag      TEXT NOT NULL,
      created_at     ${BIG} NOT NULL,
      PRIMARY KEY (target_user_id, voter_user_id)
    )`,

    `CREATE TABLE IF NOT EXISTS dj_pokes (
      id         TEXT PRIMARY KEY,
      dj_id      TEXT NOT NULL,
      poker_id   TEXT NOT NULL,
      created_at ${BIG} NOT NULL
    )`,

    `CREATE TABLE IF NOT EXISTS room_casts (
      id           TEXT PRIMARY KEY,
      room_id      TEXT NOT NULL,
      dj_id        TEXT NOT NULL,
      title        TEXT NOT NULL,
      summary_ai   TEXT NOT NULL DEFAULT '',
      audio_r2_key TEXT NOT NULL,
      audio_url    TEXT NOT NULL,
      duration_ms  INTEGER NOT NULL,
      play_count   INTEGER NOT NULL DEFAULT 0,
      created_at   ${BIG} NOT NULL
    )`,

    `CREATE TABLE IF NOT EXISTS moderation_logs (
      id               TEXT PRIMARY KEY,
      content_type     TEXT NOT NULL,
      content_id       TEXT NOT NULL,
      author_id        TEXT,
      room_id          TEXT,
      ai_model         TEXT NOT NULL,
      nsfw_score       REAL NOT NULL DEFAULT 0,
      toxicity_score   REAL NOT NULL DEFAULT 0,
      verdict          TEXT NOT NULL,
      decree147_clause TEXT,
      action_taken_ms  ${BIG} NOT NULL,
      created_at       ${BIG} NOT NULL
    )`,

    // ---- v7.0: community hub (danh mục, luật nhóm, kiểm duyệt mềm) --------
    // Why a queue instead of "just flag the post": a soft flag must be visible to
    // the group's moderators as work to do, and it must be *reversible*. The
    // queue row is that state machine (`pending → approved | rejected`); the
    // append-only `moderation_logs` table keeps the audit trail of every verdict
    // so a rejected post can never lose its history.
    //
    // `UNIQUE (community_id, post_id)` makes the auto-flag idempotent: the post
    // creation hook can run twice (retry, outbox replay) without opening two
    // cases for the same post.
    `CREATE TABLE IF NOT EXISTS community_moderation_queue (
      id           TEXT PRIMARY KEY,
      community_id TEXT NOT NULL,
      post_id      TEXT NOT NULL,
      author_id    TEXT NOT NULL,
      status       TEXT NOT NULL DEFAULT 'pending',
      reason       TEXT NOT NULL DEFAULT '',
      keywords     TEXT NOT NULL DEFAULT '[]',
      created_at   ${BIG} NOT NULL,
      reviewed_by  TEXT,
      reviewed_at  ${BIG},
      UNIQUE (community_id, post_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_cmq_community_status ON community_moderation_queue (community_id, status, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_cmq_post ON community_moderation_queue (post_id)`,

    // Community follow/mute is deliberately out of scope; the two columns below
    // are the durable half of the notification debounce (the in-memory Map in
    // services/communitySafety.ts is the fast path, this row is what survives a
    // restart — one row per (community, user), always overwritten in place).
    `CREATE TABLE IF NOT EXISTS community_notify_state (
      community_id    TEXT NOT NULL,
      user_id         TEXT NOT NULL,
      last_notified_at ${BIG} NOT NULL DEFAULT 0,
      PRIMARY KEY (community_id, user_id)
    )`,

    // ---- v7.2: room managers (Spoon/Hakuna co-host moderators, max 3/room) ---
    `CREATE TABLE IF NOT EXISTS room_managers (
      room_id    TEXT NOT NULL,
      user_id    TEXT NOT NULL,
      granted_by TEXT NOT NULL,
      created_at ${BIG} NOT NULL,
      PRIMARY KEY (room_id, user_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_room_managers_room ON room_managers (room_id)`,

    // ---- v7.2: listener subscriptions to scheduled shows ("Nhắc tôi") --------
    `CREATE TABLE IF NOT EXISTS room_schedule_reminders (
      schedule_id TEXT NOT NULL,
      user_id     TEXT NOT NULL,
      created_at  ${BIG} NOT NULL,
      PRIMARY KEY (schedule_id, user_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_room_schedule_reminders_user ON room_schedule_reminders (user_id)`,

    // ---- v7.4: durable media blob backing store (survives container redeploys) ---
    `CREATE TABLE IF NOT EXISTS media_blobs (
      relative_path TEXT PRIMARY KEY,
      mime_type     TEXT NOT NULL,
      size_bytes    ${BIG} NOT NULL,
      data_b64      TEXT NOT NULL,
      created_at    ${BIG} NOT NULL
    )`,

    // ---- v7.5: signup log (max accounts per IP per day + farm forensics) ---------
    `CREATE TABLE IF NOT EXISTS signup_ips (
      id          TEXT PRIMARY KEY,
      ip          TEXT NOT NULL,
      user_id     TEXT NOT NULL,
      device_id   TEXT,
      fingerprint TEXT,
      created_at  ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_signup_ips_ip ON signup_ips (ip, created_at)`,

    // ---- v7.9: Zero-Trust Admin Control Plane (Permanent IP Bans + PR Live Hosts)
    `CREATE TABLE IF NOT EXISTS admin_ip_bans (
      ip              TEXT PRIMARY KEY,
      reason          TEXT NOT NULL,
      failed_attempts INTEGER NOT NULL DEFAULT 0,
      last_username   TEXT,
      banned_at       ${BIG} NOT NULL,
      banned_by       TEXT NOT NULL DEFAULT 'system_auto_firewall',
      is_active       INTEGER NOT NULL DEFAULT 1,
      unbanned_at     ${BIG},
      unbanned_by     TEXT
    )`,
    `CREATE INDEX IF NOT EXISTS idx_admin_ip_bans_active ON admin_ip_bans (is_active, banned_at)`,

    `CREATE TABLE IF NOT EXISTS admin_login_failures (
      id         TEXT PRIMARY KEY,
      ip         TEXT NOT NULL,
      username   TEXT NOT NULL,
      reason     TEXT NOT NULL,
      created_at ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_admin_login_failures_ip_time ON admin_login_failures (ip, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_admin_login_failures_user_time ON admin_login_failures (username, created_at)`,

    // ---- v9.0: Zero-Trust Admin Control Plane Sessions & Emergency DEFCON State ----
    `CREATE TABLE IF NOT EXISTS admin_portal_sessions (
      jti            TEXT PRIMARY KEY,
      admin_id       TEXT NOT NULL,
      admin_username TEXT NOT NULL,
      ip_address     TEXT NOT NULL,
      user_agent     TEXT NOT NULL DEFAULT '',
      cf_ray         TEXT,
      created_at     ${BIG} NOT NULL,
      last_seen_at   ${BIG} NOT NULL,
      expires_at     ${BIG} NOT NULL,
      revoked_at     ${BIG},
      revoke_reason  TEXT
    )`,
    `CREATE INDEX IF NOT EXISTS idx_admin_portal_sessions_admin ON admin_portal_sessions (admin_id, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_admin_portal_sessions_exp ON admin_portal_sessions (expires_at)`,

    `CREATE TABLE IF NOT EXISTS admin_security_state (
      key        TEXT PRIMARY KEY,
      value_json TEXT NOT NULL DEFAULT '{}',
      updated_by TEXT NOT NULL,
      updated_at ${BIG} NOT NULL
    )`,

    `CREATE TABLE IF NOT EXISTS admin_pr_hosts (
      user_id            TEXT PRIMARY KEY,
      tier_label         TEXT NOT NULL DEFAULT 'CTV PR Khai Trương',
      hourly_rate_vnd    INTEGER NOT NULL DEFAULT 0,
      target_hours_daily ${driver === 'postgres' ? 'DOUBLE PRECISION' : 'REAL'} NOT NULL DEFAULT 2.0,
      notes              TEXT NOT NULL DEFAULT '',
      is_active          INTEGER NOT NULL DEFAULT 1,
      updated_by         TEXT NOT NULL,
      updated_at         ${BIG} NOT NULL
    )`,

    // ---- v8.0: Real MB Bank Payment Reconciliation, 30% Buyback Cashout & 1-Time Bouquet Tip
    `CREATE TABLE IF NOT EXISTS bank_transactions (
      bank_txn_id       TEXT PRIMARY KEY,
      provider          TEXT NOT NULL DEFAULT 'sieuthicode_mb',
      account_number    TEXT NOT NULL,
      amount_vnd        ${BIG} NOT NULL,
      description       TEXT NOT NULL,
      transfer_code     TEXT,
      order_id          TEXT,
      user_id           TEXT,
      credited_diamonds INTEGER NOT NULL DEFAULT 0,
      bank_balance_vnd  ${BIG},
      status            TEXT NOT NULL DEFAULT 'credited',
      raw_json          TEXT NOT NULL DEFAULT '{}',
      created_at        ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_bank_txn_order ON bank_transactions (order_id, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_bank_txn_user ON bank_transactions (user_id, created_at)`,

    `CREATE TABLE IF NOT EXISTS diamond_cashout_requests (
      id                   TEXT PRIMARY KEY,
      user_id              TEXT NOT NULL,
      diamonds_gross       INTEGER NOT NULL,
      fee_pct              INTEGER NOT NULL DEFAULT 30,
      fee_diamonds         INTEGER NOT NULL,
      gross_vnd            ${BIG} NOT NULL DEFAULT 0,
      fee_vnd              ${BIG} NOT NULL DEFAULT 0,
      net_payout_vnd       ${BIG} NOT NULL,
      bank_name            TEXT NOT NULL,
      bank_account_number  TEXT NOT NULL,
      account_holder_name  TEXT NOT NULL,
      user_note            TEXT NOT NULL DEFAULT '',
      status               TEXT NOT NULL DEFAULT 'pending',
      idempotency_key      TEXT UNIQUE,
      reviewed_by_admin_id TEXT,
      review_reason        TEXT,
      created_at           ${BIG} NOT NULL,
      reviewed_at          ${BIG}
    )`,
    `CREATE INDEX IF NOT EXISTS idx_diamond_cashout_user ON diamond_cashout_requests (user_id, created_at)`,
    `CREATE INDEX IF NOT EXISTS idx_diamond_cashout_status ON diamond_cashout_requests (status, created_at)`,

    `CREATE TABLE IF NOT EXISTS post_bouquet_tips (
      post_id         TEXT NOT NULL,
      sender_id       TEXT NOT NULL,
      author_id       TEXT NOT NULL,
      diamonds        INTEGER NOT NULL DEFAULT 1,
      comment_id      TEXT,
      idempotency_key TEXT,
      created_at      ${BIG} NOT NULL,
      PRIMARY KEY (post_id, sender_id)
    )`,
    `CREATE INDEX IF NOT EXISTS idx_post_bouquet_post ON post_bouquet_tips (post_id, created_at)`,

    // ---- v8.1: True E2EE DM Public Key Registry & Global 15s Broadcasts ----
    `CREATE TABLE IF NOT EXISTS user_e2ee_keys (
      user_id             TEXT PRIMARY KEY,
      identity_public_key TEXT NOT NULL,
      key_fingerprint     TEXT NOT NULL,
      algorithm           TEXT NOT NULL DEFAULT 'X25519-CHACHA20-POLY1305',
      key_version         INTEGER NOT NULL DEFAULT 1,
      updated_at          ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_user_e2ee_keys_updated ON user_e2ee_keys (updated_at)`,

    `CREATE TABLE IF NOT EXISTS user_e2ee_backups (
      user_id    TEXT PRIMARY KEY,
      backup     TEXT NOT NULL,
      updated_at ${BIG} NOT NULL
    )`,

    `CREATE TABLE IF NOT EXISTS global_broadcasts (
      id            TEXT PRIMARY KEY,
      kind          TEXT NOT NULL,
      sender_id     TEXT NOT NULL,
      sender_name   TEXT NOT NULL,
      message       TEXT NOT NULL,
      style         TEXT NOT NULL DEFAULT 'imperial_gold',
      room_id       TEXT,
      room_title    TEXT,
      receiver_name TEXT,
      gift_code     TEXT,
      gift_name     TEXT,
      duration_ms   INTEGER NOT NULL DEFAULT 15000,
      created_at    ${BIG} NOT NULL,
      expires_at    ${BIG} NOT NULL
    )`,
    `CREATE INDEX IF NOT EXISTS idx_global_broadcasts_created ON global_broadcasts (created_at)`,
  ];
}

export interface MigrationResult {
  version: string;
  statements: number;
  alreadyApplied: boolean;
  /** Additive `ALTER TABLE ADD COLUMN` steps applied to pre-existing databases. */
  columnsAdded: string[];
}

interface AdditiveColumn {
  table: string;
  column: string;
  sqlite: string;
  postgres: string;
}

/** Columns added after the initial schema — applied to old databases too. */
const ADDITIVE_COLUMNS: AdditiveColumn[] = [
  { table: 'users', column: 'deleted_at', sqlite: 'INTEGER', postgres: 'BIGINT' },
  // ---- v7.3: five-gift catalog ----
  { table: 'gifts', column: 'render_type', sqlite: "TEXT NOT NULL DEFAULT 'COMBO_TOAST'", postgres: "TEXT NOT NULL DEFAULT 'COMBO_TOAST'" },
  { table: 'gifts', column: 'priority', sqlite: 'INTEGER NOT NULL DEFAULT 1', postgres: 'INTEGER NOT NULL DEFAULT 1' },
  { table: 'gifts', column: 'audio_volume', sqlite: 'REAL NOT NULL DEFAULT 0.5', postgres: 'DOUBLE PRECISION NOT NULL DEFAULT 0.5' },
  { table: 'refresh_tokens', column: 'ip', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'refresh_tokens', column: 'user_agent', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'refresh_tokens', column: 'platform', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'refresh_tokens', column: 'app_version', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'posts', column: 'archived_at', sqlite: 'BIGINT', postgres: 'BIGINT' },
  { table: 'comments', column: 'parent_id', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'comments', column: 'like_count', sqlite: 'INTEGER', postgres: 'INTEGER' },
  { table: 'messages', column: 'media_url', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'messages', column: 'duration_ms', sqlite: 'INTEGER', postgres: 'INTEGER' },
  { table: 'rooms', column: 'peak_listeners', sqlite: 'INTEGER', postgres: 'INTEGER' },
  // ---- DM v2 (additive columns on existing rows) ----
  { table: 'dm_messages', column: 'reply_to_id', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'dm_messages', column: 'forwarded_from_id', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'dm_messages', column: 'deleted_at', sqlite: 'BIGINT', postgres: 'BIGINT' },
  { table: 'dm_messages', column: 'edited_at', sqlite: 'BIGINT', postgres: 'BIGINT' },
  // ---- group conversations (additive) ----
  { table: 'conversations', column: 'kind', sqlite: "TEXT NOT NULL DEFAULT 'direct'", postgres: "TEXT NOT NULL DEFAULT 'direct'" },
  { table: 'conversations', column: 'title', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'conversations', column: 'avatar_url', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'conversations', column: 'created_by', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'conversation_participants', column: 'role', sqlite: "TEXT NOT NULL DEFAULT 'member'", postgres: "TEXT NOT NULL DEFAULT 'member'" },
  { table: 'conversation_participants', column: 'joined_at', sqlite: 'BIGINT', postgres: 'BIGINT' },
  { table: 'conversation_participants', column: 'muted', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  // ---- v3: VIP economy + gift combos ----
  { table: 'users', column: 'vip_points', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  { table: 'users', column: 'vip_tier', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  { table: 'users', column: 'vip_lifetime_spent', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  { table: 'users', column: 'vip_since', sqlite: 'BIGINT', postgres: 'BIGINT' },
  { table: 'gift_events', column: 'combo_id', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'gift_events', column: 'combo_seq', sqlite: 'INTEGER', postgres: 'INTEGER' },
  { table: 'gift_events', column: 'bonus_multiplier', sqlite: 'INTEGER NOT NULL DEFAULT 1', postgres: 'INTEGER NOT NULL DEFAULT 1' },
  { table: 'gift_events', column: 'paid_diamonds', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  { table: 'gift_events', column: 'discount_pct', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  { table: 'rooms', column: 'min_vip_tier', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  // Admin-only control: broadcast "X joined" system messages in the room.
  // Default 1 keeps existing rooms behaving exactly as before.
  { table: 'rooms', column: 'announce_join', sqlite: 'INTEGER NOT NULL DEFAULT 1', postgres: 'INTEGER NOT NULL DEFAULT 1' },
  // ---- v3.4.0: kill abandoned "ghost" live rooms ----
  // Last time the DJ proved they were still there (join / rtc:announce / mic
  // toggle). `listRooms` hides rooms whose heartbeat is older than ~2 min and
  // `roomReaper` ends them, so a room can never stay "live" forever just because
  // the process that created it died. NULL means "created before this column
  // existed": such rows are treated as stale, which is the correct reading —
  // they are exactly the abandoned rooms this feature exists to remove.
  { table: 'rooms', column: 'dj_heartbeat_at', sqlite: 'BIGINT', postgres: 'BIGINT' },
  { table: 'rooms', column: 'cover_scale', sqlite: 'REAL NOT NULL DEFAULT 1.0', postgres: 'DOUBLE PRECISION NOT NULL DEFAULT 1.0' },
  // ---- v3.5.0: community / social discovery ----
  // Share counter surfaced directly on the post card (post_shares stays the
  // source of truth for the share *audit trail*; this is the cheap read path).
  { table: 'posts', column: 'share_count', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  // Denormalised six-emoji tally, `{"like":3,"love":1}` — never null so the
  // client can parse it without a fallback branch.
  { table: 'posts', column: 'reaction_counts', sqlite: "TEXT NOT NULL DEFAULT '{}'", postgres: "TEXT NOT NULL DEFAULT '{}'" },
  // ---- v3.9.0: social upgrade ----
  // Repost / quote: a repost row points at the original, and `quote_text` turns
  // it into a quote-post. NULL on both means an ordinary post.
  { table: 'posts', column: 'repost_of_id', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'posts', column: 'quote_text', sqlite: 'TEXT', postgres: 'TEXT' },
  // Optional community a post belongs to (NULL = the main feed).
  { table: 'posts', column: 'community_id', sqlite: 'TEXT', postgres: 'TEXT' },
  // ---- v5.1.0: followers-only posts ---------------------------------------
  // `public` (default) keeps every existing row exactly as it was; `followers`
  // hides the body from anyone who does not follow the author. The default is
  // in the DDL so an old client that never sends the field still writes a
  // normal public post.
  {
    table: 'posts',
    column: 'visibility',
    sqlite: "TEXT NOT NULL DEFAULT 'public'",
    postgres: "TEXT NOT NULL DEFAULT 'public'",
  },
  // ---- v3.5.0 R1: Telegram-grade chat (stickers + receipts safety) ---------
  // A sticker message carries no mediaUrl: it references a built-in sticker id
  // from the static catalog in services/stickers.ts. Kept nullable so every
  // existing text/image/voice row keeps working untouched.
  { table: 'dm_messages', column: 'sticker_id', sqlite: 'TEXT', postgres: 'TEXT' },
  // Read receipts live on `conversation_participants.last_read_at` (present in
  // the initial schema). Listed here as well so databases created by the very
  // first release — before the column was part of CREATE TABLE — are upgraded
  // in place instead of throwing on the first `markRead`. No-op when present.
  { table: 'conversation_participants', column: 'last_read_at', sqlite: 'BIGINT', postgres: 'BIGINT' },
  { table: 'conversation_participants', column: 'last_read_message_id', sqlite: 'TEXT', postgres: 'TEXT' },
  // ---- v6.0: Decree 147 Phone OTP, Dual-Ledger Stars/KYC, Voice Bio, 8-Seat Rooms ----
  { table: 'users', column: 'phone_e164', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'users', column: 'phone_verified_at', sqlite: 'BIGINT', postgres: 'BIGINT' },
  { table: 'users', column: 'verification_method', sqlite: "TEXT NOT NULL DEFAULT 'unverified'", postgres: "TEXT NOT NULL DEFAULT 'unverified'" },
  { table: 'users', column: 'is_minor_under_16', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  { table: 'users', column: 'guardian_phone_e164', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'users', column: 'guardian_verified_at', sqlite: 'BIGINT', postgres: 'BIGINT' },
  { table: 'users', column: 'stars', sqlite: 'BIGINT NOT NULL DEFAULT 0', postgres: 'BIGINT NOT NULL DEFAULT 0' },
  { table: 'users', column: 'kyc_status', sqlite: "TEXT NOT NULL DEFAULT 'unverified'", postgres: "TEXT NOT NULL DEFAULT 'unverified'" },
  { table: 'users', column: 'kyc_full_name', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'users', column: 'kyc_verified_at', sqlite: 'BIGINT', postgres: 'BIGINT' },
  { table: 'users', column: 'age_18_verified', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  { table: 'users', column: 'crown_tier', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  { table: 'users', column: 'team_id', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'users', column: 'voice_bio_url', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'users', column: 'voice_bio_duration_ms', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  { table: 'users', column: 'last_daily_room_exp_day', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'posts', column: 'voice_url', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'posts', column: 'voice_duration_ms', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  { table: 'rooms', column: 'guest_seat_count', sqlite: 'INTEGER NOT NULL DEFAULT 8', postgres: 'INTEGER NOT NULL DEFAULT 8' },
  { table: 'rooms', column: 'seat_version', sqlite: 'INTEGER NOT NULL DEFAULT 1', postgres: 'INTEGER NOT NULL DEFAULT 1' },
  { table: 'rooms', column: 'audio_mode', sqlite: "TEXT NOT NULL DEFAULT 'speech_mono'", postgres: "TEXT NOT NULL DEFAULT 'speech_mono'" },
  { table: 'rooms', column: 'ai_topic_summary', sqlite: "TEXT NOT NULL DEFAULT ''", postgres: "TEXT NOT NULL DEFAULT ''" },
  { table: 'rooms', column: 'followers_only_queue', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  { table: 'rooms', column: 'transport_tier', sqlite: "TEXT NOT NULL DEFAULT 'webrtc'", postgres: "TEXT NOT NULL DEFAULT 'webrtc'" },
  { table: 'seats', column: 'host_muted', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  { table: 'seats', column: 'seat_locked', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  { table: 'seats', column: 'last_heartbeat_at', sqlite: 'BIGINT', postgres: 'BIGINT' },
  // ---- v7.0: community hub -------------------------------------------------
  // `rules` is a JSON array of short strings (max 10 × 200 chars, validated in
  // services/socialCommunities.ts). NOT NULL DEFAULT '[]' means every pre-v7 row
  // reads as "no rules yet" instead of NULL, so the client has no null branch.
  { table: 'communities', column: 'rules', sqlite: "TEXT NOT NULL DEFAULT '[]'", postgres: "TEXT NOT NULL DEFAULT '[]'" },
  // Square avatar for the group (the legacy `cover_url` is the wide banner).
  { table: 'communities', column: 'avatar_url', sqlite: 'TEXT', postgres: 'TEXT' },
  // Exactly one pinned post per community (NULL = none). No FK: posts are
  // soft-deleted, so a dangling id is normal and must not block the delete.
  { table: 'communities', column: 'pinned_post_id', sqlite: 'TEXT', postgres: 'TEXT' },
  // Denormalised "newest post" timestamp, bumped on post creation. The `hot`
  // and `active` sorts read it, and it is what makes them indexable — ordering
  // by a correlated MAX() would scan posts for every row of every page.
  { table: 'communities', column: 'last_activity_at', sqlite: 'BIGINT', postgres: 'BIGINT' },
  // ---- v7.0: membership read state ----------------------------------------
  // Last time the member opened the group. `GET /communities/mine` counts posts
  // newer than this to produce `unreadCount`. 0 = never opened → everything is
  // unread, which is the honest answer for a member who joined and never looked.
  { table: 'community_members', column: 'last_seen_at', sqlite: 'BIGINT', postgres: 'BIGINT' },
  // Muted members still count as members but get no `community_post` pushes.
  { table: 'community_members', column: 'muted', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  // ---- v7.0: group category (the hub's filter chips) -----------------------
  // A closed vocabulary validated in services/socialCommunities.ts; `general` is
  // the default so every pre-v7 group falls into a real, filterable bucket
  // instead of an "unknown" branch the client has to special-case.
  { table: 'communities', column: 'category', sqlite: "TEXT NOT NULL DEFAULT 'general'", postgres: "TEXT NOT NULL DEFAULT 'general'" },
  // ---- v7.0: post counters the ranked feed reads --------------------------
  // `repost_count` is the cheap read path for the ranking; `posts.repost_of_id`
  // remains the source of truth for the repost *graph*.
  { table: 'posts', column: 'repost_count', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  // ---- v7.2: post edits, shared posts in DM, schedule cover/room link, seat invite expiry
  { table: 'posts', column: 'edited_at', sqlite: 'BIGINT', postgres: 'BIGINT' },
  { table: 'dm_messages', column: 'shared_post_id', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'room_schedule', column: 'cover_url', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'room_schedule', column: 'room_id', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'seat_invites', column: 'expires_at', sqlite: 'BIGINT', postgres: 'BIGINT' },
  // ---- v7.9: feedback resolution tracking for Admin Portal Inbox -----------
  { table: 'feedback', column: 'admin_note', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'feedback', column: 'resolved_by', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'feedback', column: 'resolved_at', sqlite: 'BIGINT', postgres: 'BIGINT' },
  // ---- v8.0: MB Bank VietQR orders + 10-tier recharge-based VIP ------------
  { table: 'wallet_orders', column: 'transfer_code', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'wallet_orders', column: 'expires_at', sqlite: 'BIGINT', postgres: 'BIGINT' },
  { table: 'wallet_orders', column: 'bank_txn_id', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'wallet_orders', column: 'received_vnd', sqlite: 'INTEGER', postgres: 'INTEGER' },
  { table: 'wallet_orders', column: 'credited_diamonds', sqlite: 'INTEGER', postgres: 'INTEGER' },
  { table: 'users', column: 'vip_recharged_diamonds', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'BIGINT NOT NULL DEFAULT 0' },
  { table: 'users', column: 'is_vfx_test_account', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  { table: 'diamond_cashout_requests', column: 'fee_pct', sqlite: 'INTEGER NOT NULL DEFAULT 30', postgres: 'INTEGER NOT NULL DEFAULT 30' },
  { table: 'diamond_cashout_requests', column: 'reviewed_by_admin_id', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'post_bouquet_tips', column: 'idempotency_key', sqlite: 'TEXT', postgres: 'TEXT' },
  // ---- v8.1: E2EE encrypted DM message envelope columns -------------------
  { table: 'dm_messages', column: 'is_encrypted', sqlite: 'INTEGER NOT NULL DEFAULT 0', postgres: 'INTEGER NOT NULL DEFAULT 0' },
  { table: 'dm_messages', column: 'encryption_algo', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'dm_messages', column: 'ciphertext', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'dm_messages', column: 'nonce', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'dm_messages', column: 'sender_public_key', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'dm_messages', column: 'recipient_public_key', sqlite: 'TEXT', postgres: 'TEXT' },
  { table: 'dm_messages', column: 'key_version', sqlite: 'INTEGER NOT NULL DEFAULT 1', postgres: 'INTEGER NOT NULL DEFAULT 1' },
  // ---- v8.4: Family / Clan (Gia tộc) emblem crest + motto + updated_at ----
  { table: 'teams', column: 'emblem_id', sqlite: "TEXT NOT NULL DEFAULT 'phoenix_gold'", postgres: "TEXT NOT NULL DEFAULT 'phoenix_gold'" },
  { table: 'teams', column: 'motto', sqlite: "TEXT NOT NULL DEFAULT ''", postgres: "TEXT NOT NULL DEFAULT ''" },
  { table: 'teams', column: 'updated_at', sqlite: 'BIGINT', postgres: 'BIGINT' },
  // ---- v8.4.1: Exact last-logout timestamp for accurate inactivity duration -
  { table: 'users', column: 'last_logout_at', sqlite: 'BIGINT', postgres: 'BIGINT' },
  // ---- v8.7: Reason why a refresh_tokens family was revoked (e.g. 'replaced')
  { table: 'refresh_tokens', column: 'revoked_reason', sqlite: 'TEXT', postgres: 'TEXT' },
  // ---- v9.0: Persistent RFC 6238 §5.2 TOTP replay step tracker on staff_admins
  { table: 'staff_admins', column: 'last_totp_step', sqlite: 'BIGINT', postgres: 'BIGINT' },
];

async function tableColumns(db: Db, table: string): Promise<Set<string>> {
  if (db.driver === 'postgres') {
    const rows = await db.all<{ column_name: string }>(
      'SELECT column_name FROM information_schema.columns WHERE table_name = ?',
      [table],
    );
    return new Set(rows.map((row) => String(row.column_name)));
  }
  const rows = await db.all<Record<string, unknown>>(`PRAGMA table_info(${table})`);
  return new Set(rows.map((row) => String(row.name)));
}

export async function applyAdditiveColumnMigrations(db: Db): Promise<string[]> {
  const added: string[] = [];
  for (const spec of ADDITIVE_COLUMNS) {
    const current = await tableColumns(db, spec.table);
    if (current.size === 0) continue; // table missing for some reason — DDL handles it next boot
    if (current.has(spec.column)) continue;
    const typeSql = db.driver === 'postgres' ? spec.postgres : spec.sqlite;
    await db.exec(`ALTER TABLE ${spec.table} ADD COLUMN ${spec.column} ${typeSql}`);
    added.push(`${spec.table}.${spec.column}`);
  }
  return added;
}

/**
 * Indexes over columns that arrive through [ADDITIVE_COLUMNS].
 *
 * They cannot live in the DDL block: on an existing database the table is
 * created before the column exists, so `CREATE INDEX ... (visibility)` would
 * fail the whole boot. Running them *after* the column step makes them correct
 * on a fresh database and on a years-old one.
 */
const POST_COLUMN_INDEXES = [
  // v5.1.0 — every feed query that can surface a followers-only post filters
  // on (author_id, visibility); without this it is a full posts scan.
  `CREATE INDEX IF NOT EXISTS idx_posts_author_visibility ON posts (author_id, visibility)`,
  // v7.0 — the four community sort orders each need a matching index or the hub
  // degrades to a full scan + sort as the table grows:
  //   hot/active → last_activity_at DESC     new → created_at DESC
  //   members    → member_count DESC
  // The `id` tie-breaker is included so the keyset predicate
  // `(last_activity_at, id) < (?, ?)` is served entirely from the index.
  `CREATE INDEX IF NOT EXISTS idx_communities_activity ON communities (is_public, last_activity_at, id)`,
  `CREATE INDEX IF NOT EXISTS idx_communities_created ON communities (is_public, created_at, id)`,
  `CREATE INDEX IF NOT EXISTS idx_communities_members ON communities (is_public, member_count, id)`,
  // The ranked community grid filters by group + recency.
  `CREATE INDEX IF NOT EXISTS idx_posts_community_created ON posts (community_id, created_at)`,
  // Member paging orders by role then join time inside one group.
  `CREATE INDEX IF NOT EXISTS idx_community_members_role ON community_members (community_id, role, joined_at)`,
];

/**
 * Idempotent data backfill for columns that arrived with a *meaningful* default.
 *
 * `last_activity_at` starts NULL on every pre-v7 row. That is not merely untidy:
 * both the `hot` and `active` sorts order by it, and SQLite sorts NULLs first in
 * `DESC`, so a single un-backfilled legacy group would pin itself to the top of
 * "Đang sôi nổi" for every viewer forever. Backfilling from the newest post (or
 * the creation time when the group has no posts yet) makes the column total.
 *
 * Runs only against rows where the column is still NULL, so it is a no-op on
 * the second boot and never overwrites a value the write path has since set.
 */
async function backfillCommunityActivity(db: Db): Promise<void> {
  try {
    const touched = await db.run(
      `UPDATE communities
          SET last_activity_at = COALESCE(
            (SELECT MAX(p.created_at) FROM posts p WHERE p.community_id = communities.id AND p.deleted = 0),
            created_at
          )
        WHERE last_activity_at IS NULL`,
    );
    void touched;
  } catch {
    // A partial schema (no `posts.community_id`, or no `communities` at all):
    // the next boot after the DDL catches up will do it. Never block a boot.
  }
}

/**
 * Idempotent v7.2 backfill: copy any legacy `post_likes` rows that are not yet
 * in `post_reactions` as `'like'`, so unifying the two like systems never drops
 * pre-existing likes.
 */
async function backfillPostReactionsFromLikes(db: Db): Promise<void> {
  try {
    if (db.driver === 'postgres') {
      await db.run(
        `INSERT INTO post_reactions (post_id, user_id, type, created_at)
         SELECT post_id, user_id, 'like', created_at
           FROM post_likes
         ON CONFLICT (post_id, user_id) DO NOTHING`,
      );
    } else {
      await db.run(
        `INSERT OR IGNORE INTO post_reactions (post_id, user_id, type, created_at)
         SELECT post_id, user_id, 'like', created_at
           FROM post_likes`,
      );
    }
  } catch {
    // Partial schema during legacy test fixtures — safe to skip.
  }
}

async function applyPostColumnIndexes(db: Db): Promise<string[]> {
  const applied: string[] = [];
  for (const sql of POST_COLUMN_INDEXES) {
    try {
      await db.exec(sql);
      applied.push(sql);
    } catch {
      // Table or column genuinely absent (a partial schema): the next boot's
      // DDL + column step will bring it up, and the index is not correctness —
      // it only makes the read fast. Never fail a boot over it.
    }
  }
  return applied;
}

/** Idempotent: safe to call on every boot. */
/**
 * v8.3: only the 6 official catalog gifts stay enabled; every other row is disabled
 * (never deleted: gift_events / gift_transactions reference them) and all 6 catalog
 * gifts (including gift_fireworks 10 xu / 8500ms) are idempotently upserted in place
 * on both SQLite and existing PostgreSQL DBs.
 */
export async function retireLegacyGifts(db: Db): Promise<void> {
  const now = Date.now();
  const ids = GIFT_IDS as string[];
  const marks = ids.map(() => '?').join(', ');
  await db.run(`UPDATE gifts SET enabled = 0 WHERE code NOT IN (${marks})`, ids);
  for (const g of GIFT_CATALOG) {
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
        g.id,
        g.name,
        g.description,
        g.price,
        g.emoji,
        g.renderType.toLowerCase(),
        g.audioAsset,
        g.rarity,
        g.durationMs,
        g.sortOrder,
        now,
        g.renderType,
        g.priority,
        g.audioVolume,
      ],
    );
  }
}

/**
 * v8.1: Idempotently guarantees VIP 10 prestige on existing `thuyduy` and `testqua`
 * accounts across both SQLite and PostgreSQL without touching balances or paid leaderboards.
 */
async function ensureFounderVip10(db: Db): Promise<void> {
  try {
    const now = Date.now();
    await db.run(
      `UPDATE users
          SET vip_tier = 10,
              vip_points = CASE WHEN COALESCE(vip_points, 0) < 20000 THEN 20000 ELSE vip_points END,
              vip_recharged_diamonds = CASE WHEN COALESCE(vip_recharged_diamonds, 0) < 20000 THEN 20000 ELSE vip_recharged_diamonds END,
              vip_since = COALESCE(vip_since, ?),
              updated_at = ?
        WHERE LOWER(username) IN ('thuyduy', 'testqua')`,
      [now, now],
    );
  } catch {
    // Partial legacy fixture schema — safe to skip.
  }
}

export async function runMigrations(db: Db): Promise<MigrationResult> {
  const statements = ddlStatements(db.driver);
  await db.tx(async (tx) => {
    for (const sql of statements) {
      await tx.exec(sql);
    }
  }, { immediate: true });

  const columnsAdded = await applyAdditiveColumnMigrations(db);
  await applyPostColumnIndexes(db);
  // Only worth running when this boot actually created the column; on every
  // later boot the WHERE clause matches zero rows anyway, so it is cheap either
  // way and keeping it unconditional is one less branch to get wrong.
  if (columnsAdded.includes('communities.last_activity_at')) {
    await backfillCommunityActivity(db);
  }
  await backfillPostReactionsFromLikes(db);
  await retireLegacyGifts(db);
  await ensureFounderVip10(db);

  const existing = await db.one<{ version: string }>('SELECT version FROM schema_migrations WHERE version = ?', [
    SCHEMA_VERSION,
  ]);
  if (existing) {
    return { version: SCHEMA_VERSION, statements: statements.length, alreadyApplied: true, columnsAdded };
  }
  await db.run('INSERT INTO schema_migrations (version, applied_at) VALUES (?, ?)', [SCHEMA_VERSION, Date.now()]);
  return { version: SCHEMA_VERSION, statements: statements.length, alreadyApplied: false, columnsAdded };
}
