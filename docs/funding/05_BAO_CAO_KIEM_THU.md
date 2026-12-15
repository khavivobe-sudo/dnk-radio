# 05. Báo cáo Kiểm thử & Phòng chống Tấn công (`v8.6.0`)

Toàn bộ kết quả dưới đây là số liệu chạy thực tế trên phiên bản `v8.6.0` (Node.js 24, SQLite hermetic runner & Flutter `^3.13.0`):

## 1. Kết quả kiểm thử tổng hợp

| Bộ kiểm thử | Lệnh chạy | Kết quả thực tế |
|---|---|---|
| **Backend toàn phần** (`63` tệp `.test.ts`) | `cd C:\dnk\backend && npm test` (`node test/run-all.mjs`) | **63/63 tệp đạt (0 lỗi)** — thời gian 9.1 phút |
| **Flutter phân tích tĩnh** | `flutter analyze --no-pub` | **0 lỗi** (chỉ 4 gợi ý info lint) |
| **Flutter Unit & Widget Test** | `flutter test --no-pub` | **856 test đạt, 4 test bỏ qua sẵn có, 0 lỗi** |
| **Build Web Production** | `flutter build web --release --no-pub` | **Đạt** (`build/web`) |
| **Build Android APK Release** | `flutter build apk --release` | **Đạt** (`67.1 MB`, trỏ `https://app.dunukha.store`) |

## 2. Những gì đã kiểm thử & chống chặn (Security & Red-Team)

| Nhóm kiểm thử | Tệp kiểm thử | Kết quả | Điểm chặn & cơ chế đã kiểm chứng |
|---|---|---|---|
| **LiveKit SFU & Webhook** | `rtc-livekit.test.ts` | **2/2 đạt** | JWT 15p audio-only (`canPublishSources: [microphone]`, `canPublishData: false`), đồng bộ quyền khi lên/xuống ghế, chặn user bị ban (`403`), từ chối webhook giả (`401`), nhận webhook ký SHA-256 (`200`). |
| **Bảo mật v8.6 mới** | `v86-hardening.test.ts` | **3/3 đạt** | Che `authorization`/`token`/`secret` khỏi log (`[REDACTED]`), mật khẩu mới ≥ 10 ký tự + chặn mật khẩu phổ biến, khóa tài khoản 30 phút khi đăng nhập sai (`429`), endpoint `/.well-known/security.txt`. |
| **Tạm gỡ NĐ 147 / KYC** | `decree147-disabled.test.ts`, `live-v72.test.ts`, `v6-superapp-security.test.ts` | **Đạt hết** | Mặc định tắt chặn SĐT/email/KYC cho phép người dùng mới mở phòng/đăng bài ngay; lệnh rút tiền lần đầu hoặc ≥100k tự chuyển trạng thái `held`; bật lại `DECREE147_ENFORCE=true` vẫn chặn chặt `403`. |
| **Red-Team 21 điểm & Ma trận tấn công** | `red-team-21pt-audit.test.ts` (8/8), `redteam-security-matrix.test.ts` (8/8), `hardening-pentest.test.ts` (15/15) | **31/31 đạt** | Chống leo thang đặc quyền JWT, chống IDOR truy cập chéo user, mã hóa PII AES-256-GCM với AAD gắn `user_id`, kiểm duyệt TOTP Admin Portal, xác thực chuỗi băm Audit Log. |
| **Chống đánh thẳng Origin & Anti-Leech** | `apt-fortress-anti-leech.test.ts` | **11/11 đạt** | Từ chối truy cập thẳng Railway không qua Cloudflare Edge Shield (`403 ORIGIN_DIRECT_ACCESS_DENIED`), URL media ký HMAC hết hạn. |
| **Sổ cái & Kinh tế** | `payment-economy-security.test.ts` (10/10), `ledger.test.ts` (13/13), `gift-pipeline.test.ts` (10/10), `v81-boost-security.test.ts` (8/8) | **41/41 đạt** | Chống race condition tặng quà/rút tiền song song, từ chối hoàn 2 lần đồng thời, sổ cái kép cân bằng `SUM = 0`, idempotency key bắt buộc, circuit breaker 500K/lần · 2M/24h. |
| **Sanitize, Upload & Rate Limit** | `sanitize-security.test.ts` (4/4), `abuse-limits.test.ts` (5/5), `security.test.ts` (10/10) | **19/19 đạt** | Chặn XSS, SSRF, Prototype Pollution, upload file giả mạo magic-byte, tràn 404 / flood quà tặng (`429`). |
| **Hiệu năng & Đa người nói** | `perf.test.ts` (25/25), `multi-speaker-soak.test.ts` (1/1), `live-2device-gift-and-viewer.test.ts` (4/4) | **30/30 đạt** | Đo tải nhiều người nói đồng thời, đồng bộ quà tặng 2 thiết bị. |
| **Engine âm thanh LiveKit (Mobile/Web)** | `apps/mobile/test/livekit_audio_engine_test.dart` | **2/2 đạt** | Ném `AudioEngineException` sạch khi thiếu token (kích hoạt fallback Mesh), clamp âm lượng từng người `0.0..1.5`, idempotent `dispose()`, đọc cờ `features.livekit` / `decree147`. |
