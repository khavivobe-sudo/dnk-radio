---
trigger: glob
globs:
  - "apps/edge-backend/**"
  - "backend/**"
  - "apps/admin-portal/**"
description: Enforce 250ms Durable Object micro-batching, atomic seat_version state machine, Decree 147 OTP gates, Dual-Ledger SELECT FOR UPDATE + idempotency, and PostgreSQL RLS.
---

# High-Load Edge Realtime, Decree 147 & Atomic Dual-Ledger Rules

1. **250ms Room WebSocket Micro-Batching**:
   - Every active room (`LiveRoomActor` Durable Object / room broadcaster) must buffer outbound events and flush compressed batch frames every `250ms` (`4 Hz`).
   - **Priority 0 (Zero-Drop)**: `seat:*`, `dj:*`, `gift:*`, `moderation:*`, and `tier:switch` events are NEVER dropped under backpressure.
   - **Priority 1 (Chat Cap)**: Normal viewer chat lines are capped at `20` messages per `250ms` tick (excess shed gracefully with `droppedChatCount`).
   - **Priority 2 (Heart Aggregation)**: Hearts and tap reactions aggregate into `500ms` delta frames (`heartDelta`).
2. **Atomic Seat State Machine & Tiered Scaling**:
   - Rooms support **1 Host DJ + 4..8 Guest Seats** serialized inside a single sequential queue per room with monotonic `seat_version`. Reject stale `expectedSeatVersion` mutations with `409 SEAT_VERSION_CONFLICT`.
   - Enforce `15s` seat heartbeats to automatically reclaim zombie seats on abrupt disconnects.
   - Automatically switch passive listeners above the SFU threshold (`350` listeners) to `ll_hls` CDN playback while keeping DJ + seated speakers on `webrtc`, promoting listeners back to `webrtc` immediately upon seat approval.
3. **Atomic Dual-Ledger (`Diamonds` & `Stars`) & IAP**:
   - Separate spendable **Diamonds** (`100,000 VND = 700 Diamonds`) from earned **Stars** (`1 Diamond = 1 Star`, `+5%` platform-funded Star bonus for same-Team members, fixed cashout `1 Star = 50 VND` requiring `18+` verified KYC and minimum threshold).
   - Every wallet mutation, gift transaction, cashout request, and Apple/Google IAP receipt credit must execute inside an atomic transaction (`SELECT ... FOR UPDATE` on Postgres / `BEGIN IMMEDIATE` on SQLite) guarded by a unique `(user_id, idempotency_key)` constraint and balanced double-entry `ledger_entries` (`SUM(amount) = 0`).
4. **Decree 147/2024/ND-CP & PostgreSQL RLS**:
   - Enforce verified Vietnam Phone OTP (`phone_verified_at IS NOT NULL`, plus guardian consent for `<16` users) and Upstash Redis / sliding-window rate limits on room creation, mic seat requests, chat/image comments, Community posts, and 24h Moments.
   - Enable and force Row-Level Security (`RLS`) on `users`, `diamond_ledger`, `star_ledger`, `iap_receipts`, `cashout_requests`, `staff_admins`, `admin_audit_logs`, and `moments_24h` (enforcing mutual-follow `A <-> B` and `expires_at > now` at the database policy layer).
