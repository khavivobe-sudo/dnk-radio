-- ============================================================================
-- DNK Radio v6.0 — Live Radio Social Super-App (Vietnam Market)
-- Supabase / PostgreSQL Complete Schema, Dual-Ledger & Row-Level Security (RLS)
-- Compliance: Vietnam Decree 147/2024/ND-CP & 5-Layer Zero-Trust Admin Isolation
-- ============================================================================

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ----------------------------------------------------------------------------
-- 0. JWT Context Helpers (Compatible with Supabase PostgREST & Edge Poolers)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.current_app_user_id()
RETURNS TEXT
LANGUAGE sql
STABLE
AS $$
  SELECT COALESCE(
    NULLIF(current_setting('request.jwt.claim.sub', true), ''),
    (NULLIF(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')
  );
$$;

CREATE OR REPLACE FUNCTION public.current_jwt_audience()
RETURNS TEXT
LANGUAGE sql
STABLE
AS $$
  SELECT COALESCE(
    NULLIF(current_setting('request.jwt.claim.aud', true), ''),
    (NULLIF(current_setting('request.jwt.claims', true), '')::jsonb ->> 'aud')
  );
$$;

-- ----------------------------------------------------------------------------
-- 1. Public Mobile Users & Decree 147/2024/ND-CP Verification Columns
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.users (
  id                    TEXT PRIMARY KEY,
  username              TEXT NOT NULL UNIQUE,
  email                 TEXT UNIQUE,
  display_name          TEXT NOT NULL,
  bio                   TEXT NOT NULL DEFAULT '',
  avatar_url            TEXT,
  cover_url             TEXT,
  provider              TEXT NOT NULL DEFAULT 'phone_otp',
  password_hash         TEXT,

  -- Decree 147/2024/ND-CP Mandatory Identity Verification
  phone_e164            TEXT UNIQUE,
  phone_verified_at     BIGINT,
  verification_method   TEXT NOT NULL DEFAULT 'unverified'
    CHECK (verification_method IN ('unverified', 'vn_phone_otp', 'citizen_id', 'foreign_passport')),
  citizen_id_sha256     TEXT,
  birth_date            TEXT,
  is_minor_under_16     BOOLEAN NOT NULL DEFAULT FALSE,
  guardian_name         TEXT,
  guardian_phone_e164   TEXT,
  guardian_verified_at  BIGINT,

  -- Dual-Ledger Balances (Diamonds = Spendable, Stars = DJ Cashout Earnings)
  diamonds              INTEGER NOT NULL DEFAULT 0 CHECK (diamonds >= 0),
  stars                 BIGINT NOT NULL DEFAULT 0 CHECK (stars >= 0),
  kyc_status            TEXT NOT NULL DEFAULT 'unverified'
    CHECK (kyc_status IN ('unverified', 'pending', 'verified', 'rejected')),
  kyc_full_name         TEXT,
  kyc_verified_at       BIGINT,
  age_18_verified       BOOLEAN NOT NULL DEFAULT FALSE,

  -- Retention, Gamification & Voice Identity
  exp_points            BIGINT NOT NULL DEFAULT 0 CHECK (exp_points >= 0),
  level                 INTEGER NOT NULL DEFAULT 1 CHECK (level >= 1),
  crown_tier            INTEGER NOT NULL DEFAULT 0 CHECK (crown_tier >= 0),
  vip_tier              INTEGER NOT NULL DEFAULT 0,
  vip_points            INTEGER NOT NULL DEFAULT 0,
  team_id               TEXT,
  voice_bio_url         TEXT,
  voice_bio_duration_ms INTEGER NOT NULL DEFAULT 0,

  -- Safety Status
  is_banned             BOOLEAN NOT NULL DEFAULT FALSE,
  ban_reason            TEXT,
  ban_expires_at        BIGINT,
  deleted_at            BIGINT,
  created_at            BIGINT NOT NULL,
  last_seen_at          BIGINT NOT NULL,
  updated_at            BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_users_phone_e164 ON public.users (phone_e164);
CREATE INDEX IF NOT EXISTS idx_users_team_id ON public.users (team_id);

-- ----------------------------------------------------------------------------
-- 2. Social Graph & Mutual-Follow Helper
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.follows (
  follower_id  TEXT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  following_id TEXT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  created_at   BIGINT NOT NULL,
  PRIMARY KEY (follower_id, following_id),
  CHECK (follower_id <> following_id)
);

CREATE INDEX IF NOT EXISTS idx_follows_following ON public.follows (following_id, created_at);

CREATE OR REPLACE FUNCTION public.is_mutual_follow(uid_a TEXT, uid_b TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.follows f1
    INNER JOIN public.follows f2
      ON f1.follower_id = f2.following_id
     AND f1.following_id = f2.follower_id
    WHERE f1.follower_id = uid_a
      AND f1.following_id = uid_b
  );
$$;

-- ----------------------------------------------------------------------------
-- 3. Physical Staff Admin Isolation (thuyduy & chubosua ONLY via SQL Migration)
--    Zero API exists to self-register or promote a mobile user into staff_admins.
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.staff_admins (
  id                   TEXT PRIMARY KEY,
  username             TEXT NOT NULL UNIQUE CHECK (username IN ('thuyduy', 'chubosua')),
  display_name         TEXT NOT NULL,
  cf_access_email      TEXT NOT NULL UNIQUE,
  password_hash        TEXT NOT NULL,
  totp_secret_enc      TEXT NOT NULL,
  totp_enabled         BOOLEAN NOT NULL DEFAULT TRUE,
  is_active            BOOLEAN NOT NULL DEFAULT TRUE,
  last_login_at        BIGINT,
  last_login_ip        TEXT,
  created_at           BIGINT NOT NULL,
  updated_at           BIGINT NOT NULL
);

-- Seed locked staff_admins placeholders (passwords MUST be rotated via server CLI / SQL before live login)
INSERT INTO public.staff_admins (
  id, username, display_name, cf_access_email, password_hash, totp_secret_enc, totp_enabled, is_active, created_at, updated_at
)
VALUES
  (
    'staff_admin_thuyduy',
    'thuyduy',
    'Thuy Duy (Root Admin)',
    'thuyduy@admin.dnkradio.internal',
    'LOCKED_UNTIL_PROVISIONED_VIA_SERVER_SECRET',
    'LOCKED_TOTP_SECRET',
    TRUE,
    TRUE,
    (EXTRACT(EPOCH FROM NOW()) * 1000)::BIGINT,
    (EXTRACT(EPOCH FROM NOW()) * 1000)::BIGINT
  ),
  (
    'staff_admin_chubosua',
    'chubosua',
    'Chu Bo Sua (Root Admin)',
    'chubosua@admin.dnkradio.internal',
    'LOCKED_UNTIL_PROVISIONED_VIA_SERVER_SECRET',
    'LOCKED_TOTP_SECRET',
    TRUE,
    TRUE,
    (EXTRACT(EPOCH FROM NOW()) * 1000)::BIGINT,
    (EXTRACT(EPOCH FROM NOW()) * 1000)::BIGINT
  )
ON CONFLICT (username) DO NOTHING;

-- ----------------------------------------------------------------------------
-- 4. Immutable Append-Only & Hash-Chained Admin Audit Ledger
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.admin_audit_logs (
  id             TEXT PRIMARY KEY,
  seq_no         BIGSERIAL UNIQUE,
  admin_id       TEXT NOT NULL REFERENCES public.staff_admins(id),
  admin_username TEXT NOT NULL,
  action         TEXT NOT NULL,
  target_type    TEXT NOT NULL,
  target_id      TEXT NOT NULL,
  reason         TEXT NOT NULL CHECK (char_length(reason) >= 3),
  ip_address     TEXT NOT NULL,
  cf_ray         TEXT,
  metadata_json  JSONB NOT NULL DEFAULT '{}'::jsonb,
  prev_hash      TEXT NOT NULL,
  entry_hash     TEXT NOT NULL UNIQUE,
  created_at     BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_admin_audit_logs_created ON public.admin_audit_logs (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_admin_audit_logs_admin ON public.admin_audit_logs (admin_id, created_at DESC);

CREATE OR REPLACE FUNCTION public.prevent_admin_audit_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'IMMUTABLE_AUDIT_LEDGER: UPDATE and DELETE are strictly forbidden on admin_audit_logs'
    USING ERRCODE = '55000';
END;
$$;

DROP TRIGGER IF EXISTS trg_admin_audit_logs_immutable ON public.admin_audit_logs;
CREATE TRIGGER trg_admin_audit_logs_immutable
  BEFORE UPDATE OR DELETE ON public.admin_audit_logs
  FOR EACH ROW
  EXECUTE FUNCTION public.prevent_admin_audit_mutation();

-- ----------------------------------------------------------------------------
-- 5. Dual-Ledger Economy: Diamonds, Stars, IAP Receipts & DJ Cashouts
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.teams (
  id               TEXT PRIMARY KEY,
  code             TEXT NOT NULL UNIQUE,
  name             TEXT NOT NULL UNIQUE,
  badge_label      TEXT NOT NULL,
  founder_id       TEXT NOT NULL REFERENCES public.users(id),
  bonus_star_bps   INTEGER NOT NULL DEFAULT 500 CHECK (bonus_star_bps BETWEEN 0 AND 2000), -- 500 bps = +5%
  member_count     INTEGER NOT NULL DEFAULT 1,
  created_at       BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS public.team_members (
  team_id    TEXT NOT NULL REFERENCES public.teams(id) ON DELETE CASCADE,
  user_id    TEXT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  role       TEXT NOT NULL DEFAULT 'member' CHECK (role IN ('leader', 'officer', 'member')),
  joined_at  BIGINT NOT NULL,
  PRIMARY KEY (team_id, user_id)
);

CREATE TABLE IF NOT EXISTS public.diamond_ledger (
  id              TEXT PRIMARY KEY,
  txn_id          TEXT NOT NULL,
  account         TEXT NOT NULL, -- 'user_diamond' | 'system_iap_clearing' | 'system_gift_sink' | 'system_admin_reserve'
  user_id         TEXT REFERENCES public.users(id),
  amount          BIGINT NOT NULL,
  balance_after   BIGINT,
  ref_type        TEXT NOT NULL,
  ref_id          TEXT NOT NULL,
  idempotency_key TEXT UNIQUE,
  created_at      BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_diamond_ledger_user ON public.diamond_ledger (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_diamond_ledger_txn ON public.diamond_ledger (txn_id);

CREATE TABLE IF NOT EXISTS public.star_ledger (
  id              TEXT PRIMARY KEY,
  txn_id          TEXT NOT NULL,
  account         TEXT NOT NULL, -- 'dj_star' | 'system_star_mint' | 'system_team_bonus_pool' | 'system_cashout_burn'
  user_id         TEXT REFERENCES public.users(id),
  amount          BIGINT NOT NULL,
  balance_after   BIGINT,
  ref_type        TEXT NOT NULL,
  ref_id          TEXT NOT NULL,
  idempotency_key TEXT UNIQUE,
  created_at      BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_star_ledger_user ON public.star_ledger (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_star_ledger_txn ON public.star_ledger (txn_id);

CREATE TABLE IF NOT EXISTS public.iap_receipts (
  id                  TEXT PRIMARY KEY,
  user_id             TEXT NOT NULL REFERENCES public.users(id),
  store               TEXT NOT NULL CHECK (store IN ('apple_app_store', 'google_play')),
  product_id          TEXT NOT NULL,
  transaction_id      TEXT NOT NULL UNIQUE,
  gross_vnd           BIGINT NOT NULL CHECK (gross_vnd > 0),
  store_fee_bps       INTEGER NOT NULL DEFAULT 1500 CHECK (store_fee_bps IN (1500, 3000)),
  net_revenue_vnd     BIGINT NOT NULL CHECK (net_revenue_vnd >= 0),
  diamonds_credited   INTEGER NOT NULL CHECK (diamonds_credited > 0),
  idempotency_key     TEXT NOT NULL UNIQUE,
  attestation_verdict TEXT NOT NULL DEFAULT 'verified',
  verified_payload    JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at          BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_iap_receipts_user ON public.iap_receipts (user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.cashout_requests (
  id                    TEXT PRIMARY KEY,
  user_id               TEXT NOT NULL REFERENCES public.users(id),
  stars_debited         BIGINT NOT NULL CHECK (stars_debited >= 20000), -- Min 20,000 Stars = 1,000,000 VND
  rate_vnd_per_star     INTEGER NOT NULL DEFAULT 50 CHECK (rate_vnd_per_star = 50),
  payout_vnd            BIGINT NOT NULL CHECK (payout_vnd = stars_debited * 50),
  bank_code             TEXT NOT NULL,
  bank_account_masked   TEXT NOT NULL,
  account_holder_name   TEXT NOT NULL,
  status                TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'approved', 'rejected')),
  idempotency_key       TEXT NOT NULL UNIQUE,
  reviewed_by_admin_id  TEXT REFERENCES public.staff_admins(id),
  review_reason         TEXT,
  created_at            BIGINT NOT NULL,
  reviewed_at           BIGINT
);

CREATE INDEX IF NOT EXISTS idx_cashout_requests_status ON public.cashout_requests (status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_cashout_requests_user ON public.cashout_requests (user_id, created_at DESC);

-- ----------------------------------------------------------------------------
-- 6. Khoanh Khac Tha Troi 24h (Locket-Style Mutual-Follow Ephemeral Moments)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.moments_24h (
  id            TEXT PRIMARY KEY,
  author_id     TEXT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  r2_object_key TEXT NOT NULL,
  media_url     TEXT NOT NULL,
  media_type    TEXT NOT NULL DEFAULT 'webp' CHECK (media_type IN ('webp', 'voice')),
  duration_ms   INTEGER NOT NULL DEFAULT 0,
  caption       TEXT NOT NULL DEFAULT '' CHECK (char_length(caption) <= 280),
  created_at    BIGINT NOT NULL,
  expires_at    BIGINT NOT NULL CHECK (expires_at = created_at + 86400000)
);

CREATE INDEX IF NOT EXISTS idx_moments_24h_author_exp ON public.moments_24h (author_id, expires_at DESC);
CREATE INDEX IF NOT EXISTS idx_moments_24h_expires ON public.moments_24h (expires_at);

-- ----------------------------------------------------------------------------
-- 7. Social Retention & Decree 147 Content Moderation Tables
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.fanboard_messages (
  id          TEXT PRIMARY KEY,
  dj_id       TEXT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  author_id   TEXT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  content     TEXT NOT NULL CHECK (char_length(content) BETWEEN 1 AND 500),
  pinned      BOOLEAN NOT NULL DEFAULT FALSE,
  created_at  BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_fanboard_dj_created ON public.fanboard_messages (dj_id, pinned DESC, created_at DESC);

CREATE TABLE IF NOT EXISTS public.voice_profile_votes (
  target_user_id TEXT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  voter_user_id  TEXT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  voice_tag      TEXT NOT NULL CHECK (voice_tag IN (
    'ngot_ngao', 'am_ap', 'de_thuong', 'tram_am', 'hai_huoc', 'quyen_ru', 'truyen_cam',
    'trong_treo', 'ca_tinh', 'sau_lang', 'nang_luong', 'bi_an', 'diu_dang', 'moc_mac'
  )),
  created_at     BIGINT NOT NULL,
  PRIMARY KEY (target_user_id, voter_user_id),
  CHECK (target_user_id <> voter_user_id)
);

CREATE TABLE IF NOT EXISTS public.dj_pokes (
  id           TEXT PRIMARY KEY,
  dj_id        TEXT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  poker_id     TEXT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  created_at   BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS public.room_casts (
  id            TEXT PRIMARY KEY,
  room_id       TEXT NOT NULL,
  dj_id         TEXT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  title         TEXT NOT NULL,
  summary_ai    TEXT NOT NULL DEFAULT '',
  audio_r2_key  TEXT NOT NULL,
  audio_url     TEXT NOT NULL,
  duration_ms   INTEGER NOT NULL CHECK (duration_ms > 0),
  play_count    INTEGER NOT NULL DEFAULT 0,
  created_at    BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS public.moderation_logs (
  id               TEXT PRIMARY KEY,
  content_type     TEXT NOT NULL CHECK (content_type IN ('room_image_comment', 'room_chat', 'community_post', 'moment_24h', 'voice_post', 'live_room')),
  content_id       TEXT NOT NULL,
  author_id        TEXT REFERENCES public.users(id),
  room_id          TEXT,
  ai_model         TEXT NOT NULL,
  nsfw_score       NUMERIC(5,4) NOT NULL DEFAULT 0,
  toxicity_score   NUMERIC(5,4) NOT NULL DEFAULT 0,
  verdict          TEXT NOT NULL CHECK (verdict IN ('allow', 'block', 'escalate')),
  decree147_clause TEXT,
  action_taken_ms  BIGINT NOT NULL,
  created_at       BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_moderation_logs_verdict ON public.moderation_logs (verdict, created_at DESC);

-- ----------------------------------------------------------------------------
-- 8. Atomic Stored Procedures (SELECT ... FOR UPDATE + Idempotency Key)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.execute_gift_dual_ledger_tx(
  p_txn_id          TEXT,
  p_sender_id       TEXT,
  p_receiver_id     TEXT,
  p_room_id         TEXT,
  p_gift_code       TEXT,
  p_diamond_cost    INTEGER,
  p_idempotency_key TEXT,
  p_now_ms          BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_existing_balance BIGINT;
  v_sender           public.users%ROWTYPE;
  v_receiver         public.users%ROWTYPE;
  v_same_team        BOOLEAN := FALSE;
  v_base_stars       BIGINT;
  v_bonus_stars      BIGINT := 0;
  v_total_stars      BIGINT;
  v_new_diamonds     INTEGER;
  v_new_stars        BIGINT;
BEGIN
  IF p_diamond_cost <= 0 THEN
    RAISE EXCEPTION 'INVALID_GIFT_COST';
  END IF;

  -- Idempotency short-circuit before taking balance changes
  SELECT balance_after INTO v_existing_balance
  FROM public.diamond_ledger
  WHERE idempotency_key = p_idempotency_key
  LIMIT 1;

  IF FOUND THEN
    RETURN jsonb_build_object(
      'replayed', true,
      'senderDiamondsAfter', v_existing_balance,
      'idempotencyKey', p_idempotency_key
    );
  END IF;

  -- Deterministic lock ordering (avoid deadlocks when two users gift each other simultaneously)
  IF p_sender_id < p_receiver_id THEN
    SELECT * INTO v_sender FROM public.users WHERE id = p_sender_id FOR UPDATE;
    SELECT * INTO v_receiver FROM public.users WHERE id = p_receiver_id FOR UPDATE;
  ELSIF p_sender_id > p_receiver_id THEN
    SELECT * INTO v_receiver FROM public.users WHERE id = p_receiver_id FOR UPDATE;
    SELECT * INTO v_sender FROM public.users WHERE id = p_sender_id FOR UPDATE;
  ELSE
    RAISE EXCEPTION 'SELF_GIFT_FORBIDDEN';
  END IF;

  IF v_sender.id IS NULL OR v_receiver.id IS NULL THEN
    RAISE EXCEPTION 'USER_NOT_FOUND';
  END IF;

  IF v_sender.diamonds < p_diamond_cost THEN
    RAISE EXCEPTION 'INSUFFICIENT_DIAMONDS';
  END IF;

  v_same_team := (v_sender.team_id IS NOT NULL AND v_sender.team_id = v_receiver.team_id);
  v_base_stars := p_diamond_cost;
  IF v_same_team THEN
    v_bonus_stars := CEIL(p_diamond_cost * 0.05)::BIGINT; -- +5% Hakuna-style Team bonus
  END IF;
  v_total_stars := v_base_stars + v_bonus_stars;

  v_new_diamonds := v_sender.diamonds - p_diamond_cost;
  v_new_stars := v_receiver.stars + v_total_stars;

  -- Update balances + EXP (+1 EXP/Diamond for sender, +0.3 EXP/Star rounded for receiver)
  UPDATE public.users
     SET diamonds = v_new_diamonds,
         exp_points = exp_points + p_diamond_cost,
         updated_at = p_now_ms
   WHERE id = p_sender_id;

  UPDATE public.users
     SET stars = v_new_stars,
         exp_points = exp_points + GREATEST(1, FLOOR(v_total_stars * 0.3)::BIGINT),
         updated_at = p_now_ms
   WHERE id = p_receiver_id;

  -- Balanced Double-Entry Diamond Ledger (SUM = 0)
  INSERT INTO public.diamond_ledger (
    id, txn_id, account, user_id, amount, balance_after, ref_type, ref_id, idempotency_key, created_at
  ) VALUES
    (p_txn_id || '_d_dr', p_txn_id, 'user_diamond', p_sender_id, -p_diamond_cost, v_new_diamonds, 'gift:' || p_gift_code, p_room_id, p_idempotency_key, p_now_ms),
    (p_txn_id || '_d_cr', p_txn_id, 'system_gift_sink', NULL, p_diamond_cost, NULL, 'gift:' || p_gift_code, p_room_id, NULL, p_now_ms);

  -- Balanced Double-Entry Star Ledger (SUM = 0)
  INSERT INTO public.star_ledger (
    id, txn_id, account, user_id, amount, balance_after, ref_type, ref_id, idempotency_key, created_at
  ) VALUES
    (p_txn_id || '_s_cr', p_txn_id, 'dj_star', p_receiver_id, v_total_stars, v_new_stars, 'gift:' || p_gift_code, p_room_id, p_idempotency_key, p_now_ms),
    (p_txn_id || '_s_dr', p_txn_id, 'system_star_mint', NULL, -v_base_stars, NULL, 'gift:' || p_gift_code, p_room_id, NULL, p_now_ms);

  IF v_bonus_stars > 0 THEN
    INSERT INTO public.star_ledger (
      id, txn_id, account, user_id, amount, balance_after, ref_type, ref_id, idempotency_key, created_at
    ) VALUES (
      p_txn_id || '_s_team', p_txn_id, 'system_team_bonus_pool', NULL, -v_bonus_stars, NULL, 'team_bonus_5pct', v_sender.team_id, NULL, p_now_ms
    );
  END IF;

  RETURN jsonb_build_object(
    'replayed', false,
    'senderDiamondsAfter', v_new_diamonds,
    'receiverStarsAfter', v_new_stars,
    'baseStars', v_base_stars,
    'teamBonusStars', v_bonus_stars,
    'sameTeamBonusApplied', v_same_team
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 9. Strict PostgreSQL Row-Level Security (RLS) Policies
--    Every sensitive table has BOTH ENABLE and FORCE ROW LEVEL SECURITY.
-- ----------------------------------------------------------------------------
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.users FORCE ROW LEVEL SECURITY;

ALTER TABLE public.diamond_ledger ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.diamond_ledger FORCE ROW LEVEL SECURITY;

ALTER TABLE public.star_ledger ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.star_ledger FORCE ROW LEVEL SECURITY;

ALTER TABLE public.iap_receipts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.iap_receipts FORCE ROW LEVEL SECURITY;

ALTER TABLE public.cashout_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cashout_requests FORCE ROW LEVEL SECURITY;

ALTER TABLE public.staff_admins ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staff_admins FORCE ROW LEVEL SECURITY;

ALTER TABLE public.admin_audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.admin_audit_logs FORCE ROW LEVEL SECURITY;

ALTER TABLE public.moments_24h ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.moments_24h FORCE ROW LEVEL SECURITY;

ALTER TABLE public.moderation_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.moderation_logs FORCE ROW LEVEL SECURITY;

-- Users: mobile JWTs may read non-deleted profiles and update only their own non-financial bio/avatar fields
DROP POLICY IF EXISTS users_self_or_public_select ON public.users;
CREATE POLICY users_self_or_public_select ON public.users
  FOR SELECT
  USING (deleted_at IS NULL AND is_banned = FALSE);

DROP POLICY IF EXISTS users_self_update ON public.users;
CREATE POLICY users_self_update ON public.users
  FOR UPDATE
  USING (
    id = public.current_app_user_id()
    AND public.current_jwt_audience() = 'dnk-mobile-app'
  )
  WITH CHECK (
    id = public.current_app_user_id()
    AND public.current_jwt_audience() = 'dnk-mobile-app'
  );

-- Column-level self-escalation guard: PostgreSQL RLS is row-level, so enforce in a BEFORE UPDATE trigger
-- that mobile client JWTs (`aud = 'dnk-mobile-app'`) can NEVER mutate financial, KYC, Decree 147, VIP,
-- auth, or moderation columns directly via PostgREST.
CREATE OR REPLACE FUNCTION public.prevent_mobile_sensitive_user_column_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF public.current_jwt_audience() = 'dnk-mobile-app' THEN
    IF NEW.id IS DISTINCT FROM OLD.id
      OR NEW.email IS DISTINCT FROM OLD.email
      OR NEW.provider IS DISTINCT FROM OLD.provider
      OR NEW.password_hash IS DISTINCT FROM OLD.password_hash
      OR NEW.phone_e164 IS DISTINCT FROM OLD.phone_e164
      OR NEW.phone_verified_at IS DISTINCT FROM OLD.phone_verified_at
      OR NEW.verification_method IS DISTINCT FROM OLD.verification_method
      OR NEW.citizen_id_sha256 IS DISTINCT FROM OLD.citizen_id_sha256
      OR NEW.is_minor_under_16 IS DISTINCT FROM OLD.is_minor_under_16
      OR NEW.guardian_phone_e164 IS DISTINCT FROM OLD.guardian_phone_e164
      OR NEW.guardian_verified_at IS DISTINCT FROM OLD.guardian_verified_at
      OR NEW.diamonds IS DISTINCT FROM OLD.diamonds
      OR NEW.stars IS DISTINCT FROM OLD.stars
      OR NEW.kyc_status IS DISTINCT FROM OLD.kyc_status
      OR NEW.kyc_full_name IS DISTINCT FROM OLD.kyc_full_name
      OR NEW.kyc_verified_at IS DISTINCT FROM OLD.kyc_verified_at
      OR NEW.age_18_verified IS DISTINCT FROM OLD.age_18_verified
      OR NEW.exp_points IS DISTINCT FROM OLD.exp_points
      OR NEW.level IS DISTINCT FROM OLD.level
      OR NEW.crown_tier IS DISTINCT FROM OLD.crown_tier
      OR NEW.vip_tier IS DISTINCT FROM OLD.vip_tier
      OR NEW.vip_points IS DISTINCT FROM OLD.vip_points
      OR NEW.is_banned IS DISTINCT FROM OLD.is_banned
      OR NEW.ban_reason IS DISTINCT FROM OLD.ban_reason
      OR NEW.ban_expires_at IS DISTINCT FROM OLD.ban_expires_at
      OR NEW.deleted_at IS DISTINCT FROM OLD.deleted_at
    THEN
      RAISE EXCEPTION 'RLS_FORBIDDEN_COLUMN_MUTATION: mobile JWTs may only update safe profile fields';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_users_guard_mobile_columns ON public.users;
CREATE TRIGGER trg_users_guard_mobile_columns
  BEFORE UPDATE ON public.users
  FOR EACH ROW
  EXECUTE FUNCTION public.prevent_mobile_sensitive_user_column_mutation();

-- Ledgers, IAP Receipts & Cashout Requests: strictly read-only for the owning user; ZERO direct client INSERT/UPDATE/DELETE
DROP POLICY IF EXISTS diamond_ledger_owner_select ON public.diamond_ledger;
CREATE POLICY diamond_ledger_owner_select ON public.diamond_ledger
  FOR SELECT
  USING (
    user_id = public.current_app_user_id()
    AND public.current_jwt_audience() = 'dnk-mobile-app'
  );

DROP POLICY IF EXISTS star_ledger_owner_select ON public.star_ledger;
CREATE POLICY star_ledger_owner_select ON public.star_ledger
  FOR SELECT
  USING (
    user_id = public.current_app_user_id()
    AND public.current_jwt_audience() = 'dnk-mobile-app'
  );

DROP POLICY IF EXISTS iap_receipts_owner_select ON public.iap_receipts;
CREATE POLICY iap_receipts_owner_select ON public.iap_receipts
  FOR SELECT
  USING (
    user_id = public.current_app_user_id()
    AND public.current_jwt_audience() = 'dnk-mobile-app'
  );

DROP POLICY IF EXISTS cashout_requests_owner_select ON public.cashout_requests;
CREATE POLICY cashout_requests_owner_select ON public.cashout_requests
  FOR SELECT
  USING (
    user_id = public.current_app_user_id()
    AND public.current_jwt_audience() = 'dnk-mobile-app'
  );

-- Staff Admins & Admin Audit Logs: ZERO mobile client access (100% blocked for dnk-mobile-app / anon / authenticated)
DROP POLICY IF EXISTS staff_admins_deny_all_clients ON public.staff_admins;
CREATE POLICY staff_admins_deny_all_clients ON public.staff_admins
  FOR ALL
  USING (FALSE)
  WITH CHECK (FALSE);

DROP POLICY IF EXISTS admin_audit_logs_deny_all_clients ON public.admin_audit_logs;
CREATE POLICY admin_audit_logs_deny_all_clients ON public.admin_audit_logs
  FOR ALL
  USING (FALSE)
  WITH CHECK (FALSE);

DROP POLICY IF EXISTS moderation_logs_deny_all_clients ON public.moderation_logs;
CREATE POLICY moderation_logs_deny_all_clients ON public.moderation_logs
  FOR ALL
  USING (FALSE)
  WITH CHECK (FALSE);

-- Moments 24h (Locket-style): ONLY author OR mutual two-way followers may view non-expired moments!
DROP POLICY IF EXISTS moments_24h_mutual_follow_select ON public.moments_24h;
CREATE POLICY moments_24h_mutual_follow_select ON public.moments_24h
  FOR SELECT
  USING (
    public.current_jwt_audience() = 'dnk-mobile-app'
    AND expires_at > (EXTRACT(EPOCH FROM NOW()) * 1000)::BIGINT
    AND (
      author_id = public.current_app_user_id()
      OR public.is_mutual_follow(public.current_app_user_id(), author_id)
    )
  );

DROP POLICY IF EXISTS moments_24h_verified_author_insert ON public.moments_24h;
CREATE POLICY moments_24h_verified_author_insert ON public.moments_24h
  FOR INSERT
  WITH CHECK (
    public.current_jwt_audience() = 'dnk-mobile-app'
    AND author_id = public.current_app_user_id()
    AND expires_at = created_at + 86400000
    AND EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = public.current_app_user_id()
        AND u.phone_verified_at IS NOT NULL
        AND (u.is_minor_under_16 = FALSE OR u.guardian_verified_at IS NOT NULL)
        AND u.is_banned = FALSE
    )
  );

DROP POLICY IF EXISTS moments_24h_author_delete ON public.moments_24h;
CREATE POLICY moments_24h_author_delete ON public.moments_24h
  FOR DELETE
  USING (
    public.current_jwt_audience() = 'dnk-mobile-app'
    AND author_id = public.current_app_user_id()
  );

COMMIT;
