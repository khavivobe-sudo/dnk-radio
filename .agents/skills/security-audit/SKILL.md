---
name: security-audit
description: >-
  Audits the Flutter mobile codebase, Cloudflare Edge backend, Core backend, and Admin Portal
  for leaked admin credentials, hardcoded secrets, missing PostgreSQL RLS policies, Decree 147
  unauthenticated livestream/comment endpoints, or mobile binary asset leaks. Use before releases
  or after auth, admin, or payment changes.
---

# Security, Compliance & Reverse-Engineering Audit Procedure

Run this skill whenever auditing repository security or preparing a release build.

## Automated Execution

1. Run the deterministic audit scanner from the workspace root:
   ```powershell
   node .agents/skills/security-audit/scripts/security-audit.mjs
   ```
2. Inspect the JSON/console report. Every check **MUST** report `PASS` (exit code `0`) before shipping.

## Audit Checklist Enforced by [security-audit.mjs](./scripts/security-audit.mjs)

1. **Zero Mobile Admin & Secret Footprint**:
   - Recursively scans `apps/mobile/` for forbidden strings (`thuyduy`, `chubosua`, `service_role`, `SUPABASE_SERVICE_ROLE_KEY`, `admin_secret`, `private_key`, `QA_AUTO_LOGIN_USER`, `QA_AUTO_LOGIN_PASS`, `AdminDashboardPage`, `HiddenInsightsPage`, `adminLogin`). Fails immediately if any match exists.
2. **Mobile Manifests & Bundled Assets**:
   - Inspects `apps/mobile/android/app/src/main/AndroidManifest.xml` (verifying `FOREGROUND_SERVICE_MICROPHONE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `RECORD_AUDIO`, `POST_NOTIFICATIONS`), `apps/mobile/ios/Runner/Info.plist` (verifying `UIBackgroundModes` includes `audio` and `voip` plus `NSMicrophoneUsageDescription`), and `apps/mobile/pubspec.yaml` (verifying zero `.env`, `.jks`, `.keystore`, or `.p12` files in `assets:`).
3. **PostgreSQL Row-Level Security (RLS) & Immutable Audit Ledger**:
   - Verifies `apps/edge-backend/supabase/migrations/` enables `ROW LEVEL SECURITY` on `users`, `diamond_ledger`, `star_ledger`, `iap_receipts`, `cashout_requests`, `staff_admins`, `admin_audit_logs`, and `moments_24h` (including server-side mutual-follow policy and `admin_audit_logs` immutability trigger).
4. **Decree 147/2024/ND-CP & High-Load Backend Guards**:
   - Verifies Cloudflare Edge and Core Backend routes enforce verified Phone-OTP (`decree147Gate` / `requireVerifiedPhoneForUgc`), rate limits, `idempotency_key` on Diamond/Gift mutations, `250ms` micro-batching in `LiveRoomActor`, and Cloudflare Access + MFA isolation on `apps/admin-portal/`.
