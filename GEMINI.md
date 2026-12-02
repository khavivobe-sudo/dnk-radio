# Project Constitution: DNK Radio — Live Radio Social Super-App (VN v6.0)

## 1. Tech Stack & Monorepo Lock ($0 Free-Tier First, Mega-Scale Ready)

- **Workspace Layout**:
  - `apps/mobile/`: Flutter (stable, Dart 3.13+), Provider (`ChangeNotifier` / `ValueNotifier` / `StreamController` — never call screen-wide `notifyListeners()` on high-frequency pulses), `MediaEngineAdapter` over WebRTC + LL-HLS, PAG + VAP/VAPX 3D Alpha-Channel Gift Playback Queue, CallKit/PushKit & Android 14+ ForegroundService.
  - `apps/edge-backend/`: Cloudflare Workers + Cloudflare Durable Objects (`LiveRoomActor` — 1 DO per active live room) + Cloudflare Realtime (SFU + TURN, 1,000 GB/mo free egress) + Cloudflare R2 ($0 egress object storage) + Cloudflare Workers AI (edge image/text moderation) + Upstash Redis (room index, live-dot presence, sliding-window rate limits) + Supabase PostgreSQL (`supabase/migrations/` with full Row-Level Security). Never use Supabase Realtime for live room chat or heart broadcasts.
  - `apps/admin-portal/`: Completely isolated Zero-Trust internal web application exclusively for `staff_admins`, deployed behind Cloudflare Access (`Cf-Access-Jwt-Assertion`) + TOTP MFA + backend RBAC.
  - `backend/`: Node 24+ TypeScript Core API & Hermetic Test Runtime (type-stripped direct execution, dual-engine SQLite/PostgreSQL, zero build step, full parity with Edge security/compliance/ledger contracts).
- **Vietnam Decree 147/2024/ND-CP Legal & Technical Compliance**:
  - Mandatory **Vietnam Mobile Phone OTP verification** (`+84...` E.164, or Citizen ID / Passport verification where legally applicable) BEFORE allowing any user to open a live room, take a mic seat, post to Community / 24h Moments, or send text/image comments.
  - Under-16 users (`is_minor_under_16 = true`) require verified parent/guardian registration (`guardian_phone_e164`, `guardian_verified_at`) before UGC actions.
  - Every live-room WebP image comment and Community upload must pass **AI safety moderation** and write to `moderation_logs` for 24h takedown SLA and annual November 25 compliance reporting.

## 2. Hard Security & 5-Layer Admin Isolation Rules

1. **Zero Client Footprint**: NEVER include the strings `thuyduy`, `chubosua`, `QA_AUTO_LOGIN`, admin credentials, admin routes, admin UI views, `AdminOnly` widgets, or `SUPABASE_SERVICE_ROLE_KEY` anywhere inside `apps/mobile/`.
2. **Zero Trust Network Isolation**: `apps/admin-portal/` must remain a completely separate deployable web app protected behind Cloudflare Access + TOTP MFA + dedicated JWT audience (`aud: 'dnk-admin-portal'`), completely separate from mobile client JWTs (`aud: 'dnk-mobile-app'`).
3. **Hard Backend RBAC & PostgreSQL RLS**: Staff admin accounts reside strictly in `staff_admins` (seeded only via server-side migration / hashed secrets, never hardcoded production fallback passwords) with PostgreSQL Row-Level Security (`ENABLE` + `FORCE ROW LEVEL SECURITY`) on `users`, `diamond_ledger`, `star_ledger`, `iap_receipts`, `cashout_requests`, `staff_admins`, `admin_audit_logs`, and `moments_24h` (enforcing mutual-follow server-side).
4. **Immutable Append-Only Audit Ledger**: Every manual Diamond grant, DJ Star cashout approval/rejection, room force-stop, or account ban must write an append-only, SHA-256 hash-chained record into `admin_audit_logs` protected by DB `BEFORE UPDATE / DELETE` triggers.
5. **Release Binary Hardening & Atomic Money**:
   - Build mobile releases with Dart obfuscation (`--obfuscate --split-debug-info`), Play Integrity / App Attest attestation headers on OTP/IAP/Cashout, and zero `.env` files bundled in `pubspec.yaml` assets.
   - Every Diamond debit, Star credit, gift send (+5% same-Team bonus), cashout request (`1 Star = 50 VND`, 18+ KYC), and Apple/Google IAP receipt validation must execute server-side inside an atomic SQL transaction (`SELECT ... FOR UPDATE` / `BEGIN IMMEDIATE`) with a mandatory client-supplied `idempotency_key`.

## 3. High-Load & Audio Quality Non-Negotiables

- **250ms Server Micro-Batching**: Room WebSocket fan-out in Durable Objects (`LiveRoomActor`) and realtime broadcasters MUST micro-batch every `250ms`:
  - Priority Lane 0 (Zero-Drop, never discarded): `seat:*`, `dj:*`, `gift:*`, `moderation:*`, `tier:switch`.
  - Priority Lane 1 (Capped): Max `20` normal chat lines per `250ms` tick; mobile chat keeps a bounded `150`-line circular ring buffer rendered via `ListView.builder`.
  - Priority Lane 2 (Aggregated): Aggregate hearts/reactions every `500ms` into compact delta counters.
- **Tiered Room Scaling & Atomic Seats**:
  - Support **1 DJ + 4..8 Guest Seats** governed by a sequential atomic state machine with monotonic `seat_version` and `15s` seat heartbeats.
  - Hybrid audio scaling: WebRTC SFU (`<350` listeners and all seated speakers) + automatic **LL-HLS CDN** fallback for passive listeners in mega-rooms, with seamless WebRTC promotion when a listener is approved onto a seat.
- **Dual-Mode Opus & Mobile OS Backgrounding**:
  - Expose Dual Audio Mode: **Speech Mono** (`32–48 kbps` Opus + DTX + hardware AEC/NS/AGC + RED + Opus in-band FEC) and **DJ Music Stereo** (`96–128 kbps` Opus stereo + RED + FEC, disabling aggressive speech NS/AGC/voice-isolation + direct Soundboard mixing).
  - Implement explicit wired/Bluetooth headset mic input enumeration and switching on Android (`AudioManager`) and iOS (`AVAudioSession`).
  - Android 14+ requires `FOREGROUND_SERVICE_MICROPHONE` and `FOREGROUND_SERVICE_MEDIA_PLAYBACK` with foreground runtime permission checks before service start; iOS requires `UIBackgroundModes` (`audio`, `voip`) + CallKit/PushKit bridge.
