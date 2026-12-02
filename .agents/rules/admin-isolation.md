---
trigger: always_on
description: Enforce strict 5-layer physical and logical separation between apps/mobile and staff admin accounts.
---

# Admin Separation Guardrail (5-Layer Zero Client Footprint)

1. **Zero Forbidden Identifiers in Mobile**: Before finalizing any file under `apps/mobile/`, verify **zero** occurrences of staff admin identifiers (`thuyduy`, `chubosua`), QA auto-login backdoors (`QA_AUTO_LOGIN_USER`, `QA_AUTO_LOGIN_PASS`), admin UI routes/widgets (`AdminDashboardPage`, `AdminOnly`, `AdminGuard`, `HiddenInsightsPage`), or server secrets (`SUPABASE_SERVICE_ROLE_KEY`, `service_role`, `ADMIN_PORTAL_JWT_SECRET`).
2. **Scoped Client Credentials**: Mobile API clients (`apps/mobile/`) may only hold public configuration URLs, public anon keys, and short-lived user JWTs scoped to `aud: 'dnk-mobile-app'`. They must never authenticate against `/admin-portal/*` or access `staff_admins`.
3. **Host-Only In-Room Controls**: All moderation controls inside `apps/mobile/` are strictly scoped to **Room Host (DJ)** and **Seated Co-Host** permissions verified by the room Durable Object / backend service (`seat_version` + host check). Platform-wide takedowns, bans, KYC cashout approvals, and manual ledger grants belong exclusively in `apps/admin-portal/`.
4. **Separate Identity Domains**: Staff administrators reside strictly in `staff_admins`, protected behind Cloudflare Access (`Cf-Access-Jwt-Assertion`), TOTP MFA, and append-only hash-chained `admin_audit_logs`.
