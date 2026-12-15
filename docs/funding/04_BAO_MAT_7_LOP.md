# 04. Kiến trúc Bảo mật 7 Lớp (Cập nhật `v8.6.0`)

DNK Radio áp dụng nguyên tắc phòng thủ theo chiều sâu (*Defense in Depth*): giả định lớp trước có thể bị vượt qua, fail-closed cho tiền và xác thực, máy chủ là nguồn chân lý duy nhất.

> **Ghi chú lộ trình pháp lý:** Các cổng bắt buộc KYC 18+ và xác thực OTP SĐT / email theo Nghị định 147 đang được **tạm tắt bằng cờ cấu hình** (`DECREE147_ENFORCE=false`, `REQUIRE_EMAIL_VERIFY=false`) để ưu tiên vá triệt để các điểm yếu kỹ thuật trước và thuận tiện cho giai đoạn kiểm thử; cơ chế hold tiền rút (`status: 'held'`) và giới hạn vẫn hoạt động để chống trục lợi, và có thể bật lại toàn bộ NĐ 147 bằng biến môi trường khi tích hợp cổng SMS thương mại.

## Bảng đối chiếu kiểm soát 7 lớp

| Lớp & Mục | Kiểm soát | Trạng thái | Tệp thực thi chính | Kiểm thử nghiệm thu |
|---|---|---|---|---|
| **Lớp 1 (1.2)** | Tách biến môi trường bí mật, không hardcode token | Đã có / `MEDIA_SIGNING_SECRET` fallback cảnh báo → **Cần chủ dự án đặt env riêng** | `backend/src/config.ts` | `backend/test/rtc-livekit.test.ts` (không lộ key/secret) |
| **Lớp 1 (1.1, 1.5)** | Repo private, xoay vòng secret, 2FA GitHub/Railway/Cloudflare | **Cần chủ dự án thao tác trên dashboard** | — | — |
| **Lớp 2 (2.2)** | Khóa origin Railway (`EDGE_ORIGIN_SECRET` -> `403 ORIGIN_DIRECT_ACCESS_DENIED`) | Đã có | `backend/src/middleware/edgeOriginGuard.ts` | `backend/test/apt-fortress-anti-leech.test.ts` |
| **Lớp 2 (2.4, 2.5, 2.8)** | Turnstile fail-closed, Rate-limit nhiều tầng, IP Quarantine khi dò 404 | Đã có | `backend/src/services/turnstile.ts`, `intrusionGuard.ts`, `middleware/rateLimit.ts` | `backend/test/red-team-21pt-audit.test.ts`, `abuse-limits.test.ts` |
| **Lớp 2 (2.1)** | Cloudflare Access cho `admin.dunukha.store` | **Cần chủ dự án bật trên Cloudflare Zero Trust** | — | — |
| **Lớp 3 (3.1, 3.2)** | JWT `HS256` TTL 15 phút, xoay refresh token & phát hiện dùng lại thu hồi family | Đã có | `backend/src/lib/jwt.ts`, `services/auth.ts` | `backend/test/auth.test.ts` |
| **Lớp 3 (3.3)** | Khóa tài khoản 30 phút khi đăng nhập sai liên tiếp (`ACCOUNT_LOCKOUT_THRESHOLD`) | **Mới v8.6** | `backend/src/services/auth.ts` | `backend/test/v86-hardening.test.ts` |
| **Lớp 3 (3.4, 3.5)** | Mật khẩu mới ≥ 10 ký tự + chặn mật khẩu phổ biến; thông báo lỗi chung chống dò nick | **Mới v8.6** (3.4) / Đã có (3.5) | `backend/src/lib/password.ts`, `services/auth.ts` | `backend/test/v86-hardening.test.ts`, `auth.test.ts` |
| **Lớp 3 (3.9, 3.10)** | Identity Vault mã hóa PII; NĐ 147 OTP qua cờ `DECREE147_ENFORCE` | Tạm tắt mặc định (`v8.6`) — bật lại qua 1 biến env | `backend/src/config.ts`, `services/v6SuperApp.ts` | `backend/test/decree147-disabled.test.ts`, `live-v72.test.ts` |
| **Lớp 4 (4.1–4.12)** | Kiểm quyền từng `:id`, Zod mọi đầu vào, SQL placeholder + allowlist `ORDER BY`, sanitize XSS, CSP chặt, kiểm tra magic-byte upload, chống SSRF, chặn `__proto__`, giới hạn 512KB JSON | Đã có | `middleware/requestFirewall.ts`, `securityHeaders.ts`, `services/media.ts`, `lib/ssrf.ts` | `sanitize-security.test.ts`, `redteam-security-matrix.test.ts`, `security.test.ts` |
| **Lớp 5 (5.1–5.9)** | Khóa dòng giao dịch, sổ cái kép `SUM=0`, Idempotency key bắt buộc, `UNIQUE(bank_txn_id)`, circuit breaker `500K/lần · 2M/24h`, hold rút tiền lần đầu/≥100k, **cảnh báo velocity (>5 nick mới tặng 1 người/24h)** | Đã có + **Mới v8.6** (hold + velocity) | `backend/src/services/gifts.ts`, `ledger.ts`, `wallet.ts`, `v6SuperApp.ts`, `sieuthicodeMb.ts` | `gift-pipeline.test.ts`, `ledger.test.ts`, `payment-economy-security.test.ts` |
| **Lớp 6 (6.1–6.6)** | Mã hóa PII AES-256-GCM với AAD theo `user_id`, ẩn `****1234` khi gửi thông báo/admin, E2EE X25519 cho tin nhắn riêng, xuất/xóa dữ liệu người dùng | Đã có | `backend/src/lib/piiVault.ts`, `services/dm.ts`, `services/privacy.ts` | `hardening-pentest.test.ts`, `dm-v2.test.ts` |
| **Lớp 7 (7.2–7.8)** | Audit trail nối chuỗi băm (hash chain), cảnh báo Telegram, endpoint `GET /.well-known/security.txt`, tự động che `authorization/token/secret` trong log JSON | Đã có + **Mới v8.6** (7.7, 7.8) | `backend/src/app.ts`, `lib/logger.ts`, `services/telegramNotify.ts`, `adminPortalService.ts` | `v86-hardening.test.ts`, `hardening-pentest.test.ts` |
| **Lớp 7 (7.3)** | Uptime monitor 1 phút (BetterStack / UptimeRobot) | **Cần chủ dự án đăng ký** | — | — |
