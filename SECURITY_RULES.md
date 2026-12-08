# DNK Radio — Mandatory Security & Quality Rules (`SECURITY_RULES.md`)

> Binding engineering policy for every backend, mobile, web studio, landing store, edge worker, and admin portal change in this repository. Every pull request and release MUST comply with all rules below.

---

## 1. NEVER DO (Tuyệt đối không)

- ❌ **Hardcode secrets**: Never commit API keys, JWT secrets, database passwords, encryption keys, webhook tokens, or TOTP seeds in source code. Load strictly from environment variables and fail closed at boot in production.
- ❌ **String-concatenated SQL**: Never interpolate untrusted input into SQL queries (`` `SELECT ... ${userInput}` ``). Always use parameterized placeholders (`?` / `$1`) or hardcoded static allowlists.
- ❌ **Unsanitized HTML sinks**: Never pass user-supplied or API-supplied data into `innerHTML`, `outerHTML`, `document.write`, `eval`, or `new Function`. Use `document.createElement` + `textContent` and validate every URL against `https://` or `/uploads/` allowlists (reject `javascript:`, `data:`, `vbscript:`).
- ❌ **Client-side-only authorization**: Never trust `user_id`, `role`, `price`, `amount`, or moderation verdicts sent by the client. Always derive identity from verified server-side auth state and re-verify live DB role/ban/active status.
- ❌ **Wildcard CORS in production**: Never allow `Access-Control-Allow-Origin: *` in `NODE_ENV=production` or on authenticated/sensitive API routes.
- ❌ **Unvalidated file uploads**: Never trust client-declared `Content-Type` or filenames. Always enforce magic-byte sniffing, dangerous extension/polyglot blocking (`.php`, `.jsp`, `.svg`, `.html`, `<?php`, `<script`), per-purpose byte caps, and randomized UUID filenames.
- ❌ **Leak internal errors**: Never expose stack traces, raw PostgreSQL/SQLite error messages, table/column names, or filesystem paths in HTTP or Socket.IO error responses. Log internally and return generic user-safe error messages.
- ❌ **Silent empty `catch {}` blocks**: Never silently swallow exceptions in security, auth, payment, or data integrity paths. Log or explicitly handle every error.
- ❌ **Non-strict `==` / `!=` in JS/TS**: Always use `===` and `!==`.
- ❌ **Debug leftovers in production code**: Never ship `console.log`, `debugger`, `.map` source maps, `.bak`, `.sql`, `.zip`, or `.env*` files.

---

## 2. ALWAYS DO (Luôn luôn làm)

- ✅ **Validate & sanitize every input**: Enforce strict `zod` schemas (types, bounds, formats, lengths) at every route boundary and validate `:id` / `:slug` / query parameters before DB access.
- ✅ **Enforce Object-Level Ownership & Privacy (Anti-IDOR)**: Verify ownership, membership (DM participants, private community members, followers-only posts, close-friends stories), and bi-directional block rules on EVERY read and write path — including secondary surfaces (hashtags, saved items, collections, polls, reposts, forwards, comments, reactions, Socket.IO broadcasts).
- ✅ **Immediate Server-Side Session Revocation**: Persist access token `jti` revocations + revoke refresh-token families on logout, password change, session revocation, account deletion, and ban, and immediately disconnect active Socket.IO sockets (`disconnectUserSockets`).
- ✅ **Strict JWT Verification**: Enforce `alg: "HS256"` explicitly (reject `alg: "none"`), verify timing-safe HMAC signatures, require exact `iss` and `aud` claims, and isolate Mobile JWTs from Zero-Trust Admin Portal MFA JWTs.
- ✅ **Atomic Money & Economy Transactions**: Wrap every balance debit/credit (IAP, VietQR/SePay webhooks, gifts, tips, cashouts, admin grants) inside `db.tx(..., { immediate: true })` with `FOR UPDATE` row locking in deterministic ID order, balanced double-entry ledger entries (`SUM = 0`), idempotency keys, timing-safe webhook signatures, and Financial Circuit Breakers (`500,000` max single grant, `2,000,000`/24h rolling cap).
- ✅ **Rate Limiting & Brute-Force Protection**: Protect login, OTP request/verify, payment/IAP/cashout, upload, search, admin, and WebSocket events with scoped rate limits + login throttle + Admin Portal 5-fail permanent IP ban firewall.
- ✅ **Outbound Network Hygiene**: Enforce SSRF allowlists (`assertSafeOutboundUrl` / `isSafeMediaUrlString`) and explicit `AbortSignal.timeout(...)` / `AbortController` timeouts on every outbound `fetch()`.
- ✅ **Eliminate N+1 Queries**: Batch-load related users, stats, reactions, polls, and memberships using `IN (...)` queries and bounded pagination (`LIMIT`).
- ✅ **Encrypted PII & Tamper-Evident Audits**: Encrypt sensitive KYC/banking PII at rest (AES-256-GCM via `DATA_ENCRYPTION_KEY`) and record every administrative mutation in append-only SHA-256 hash-chained `admin_audit_logs`.
- ✅ **Zero High/Critical Production CVEs**: Run `npm audit --omit=dev` before every release, patch high/critical dependency vulnerabilities immediately, and build container images with `npm ci --omit=dev --ignore-scripts`.

---

## 3. MANDATORY PRE-RELEASE SECURITY AUDIT

Before every production deployment, run and verify:

1. **Full automated test suite**: `node test/run-all.mjs` (100% green, including `redteam-security-matrix.test.ts`, `hardening-pentest.test.ts`, `payment-economy-security.test.ts`, `v6-superapp-security.test.ts`, `v81-boost-security.test.ts`).
2. **All 8 Red-Team Attack Vectors PASS**:
   1. SQL Injection (`' OR '1'='1`)
   2. XSS (`<img src=x onerror=alert(1)>` & `javascript:` URLs)
   3. IDOR (cross-user DMs, collections, sessions, followers-only/private-community/archived posts, close-friends stories, blocked targets)
   4. Privilege Escalation (`alg:none`, tampered JWT, cross-audience JWT, revoked token after logout, zombie WS disconnect, Financial Circuit Breaker, prod `CORS_ORIGIN=*` fail-closed)
   5. Payment / IAP / Gift / Cashout Replay & Double-Spend Race
   6. Brute-Force Login Lockout & Admin 5-Fail Permanent IP Ban
   7. `.php` / `.jsp` / HTML / SVG Polyglot Webshell Upload
   8. `../../etc/passwd` & Dotfile Path Traversal
3. **21-Point Security Checklist Report** verified with zero unresolved `❌` items.
