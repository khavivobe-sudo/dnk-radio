# Báo cáo Phát hành & Đồng bộ Hệ thống DNK Radio v8.7.0 (Build 95)

**Ngày thực hiện:** 2026-12-16 (`+07:00`)  
**Nhánh / Đích đẩy:** `v7.1.2-base` -> `master` (`https://github.com/khavivobe-sudo/dnk-radio.git`)  
**Hạ tầng Production:** Railway `dnk-api` (`https://app.dunukha.store`, `https://dnk-api-production.up.railway.app`) + LiveKit Cloud (`wss://dnk-radio-pxzsc6bw.livekit.cloud`)

---

## 1. Tổng hợp Sửa lỗi & Nâng cấp (Phases 1–5)

| Giai đoạn | Commit | Nội dung thay đổi chính |
| --- | --- | --- |
| **Phase 1** — Auth Gate, Login & Socket Refresh | `f3997b3` | Bổ sung `_AuthGate` và `_EmptyRoomRedirect` trong `app_router.dart` (chặn truy cập `/#/shell` chưa đăng nhập gây lỗi *"Có gì đó không ổn"* do 401 hàng loạt); tách `Future.wait` trên `home_page.dart`/`discover_page.dart`/`search_page.dart`; bỏ polling khi `!hasSession` ở `feed_page.dart`; bổ sung `refreshAccessTokenNow()` + đồng bộ cross-tab và tự làm mới JWT theo chu kỳ 30s trên lỗi kết nối `SocketClient`; xử lý đăng nhập mượt tránh báo lỗi giả khi `auth.isLoggedIn` đã hợp lệ. |
| **Phase 2** — Backend Đơn Phiên Hoạt Động (`SINGLE_ACTIVE_SESSION`) | `f1c1545` | Thêm `revoked_reason` vào `refresh_tokens`, cấu hình `singleActiveSession` (`SINGLE_ACTIVE_SESSION`, mặc định `true`). Khi đăng nhập cùng tài khoản trên thiết bị mới, hệ thống thu hồi refresh token cũ (`revoked_reason = 'replaced'`), ngắt toàn bộ Socket.IO cũ với sự kiện `session:revoked` (`reason: 'session_replaced'`) và trả HTTP `401 SESSION_REPLACED` cho access token cũ. |
| **Phase 3** — Âm thanh LiveKit Cloud & Mic Thông minh | `2233184` | Gỡ fallback về WebRTC mesh khi `useLiveKit == true`; thêm 3 lần retry (`1s / 2s / 4s`) + `markFailed()` trên `LiveKitAudioEngine`; luôn bật `echoCancellation`, hạ giới hạn khuếch đại peer về `0.0..1.0` chống rè/vỡ tiếng; chờ quyền publish (`_ensureCanPublish()`) trước khi mở mic lên ghế; thêm `MicPermission.warmUp()` xin quyền trước khi xin/nhận ghế và hướng dẫn quyền mic theo nền tảng (iOS Safari / Desktop Web / Native). |
| **Phase 4** — Sao lưu Khóa E2EE Theo Mật khẩu | `8ca29fc` | Bổ sung bảng `user_e2ee_backups` và cột `dm_messages.recipient_public_key`. Client nâng cấp keyring v2 (`dnk_e2ee_keyring_v2_<userId>`, tối đa 8 khóa cũ), dẫn xuất khóa bằng PBKDF2-HMAC-SHA256 (60.000 vòng, có yield cho Web UI) + mã hóa ChaCha20-Poly1305 đồng bộ `GET/PUT /api/v1/e2ee/backup`; tự động khôi phục khi đổi nick/đổi máy bằng đúng mật khẩu tài khoản và thử giải mã đa khóa cho lịch sử tin nhắn. |
| **Phase 5** — Sửa Tải ảnh Web & Quota | `de07e6e` | Cập nhật `web-platform.js` (`forceJpeg` và nén đa tầng xuống `<= 4.5 MB` với bước dự phòng `1024px / q=0.65`), `normalizePickedImageBytes` trong `common.dart` (tự động thử lại JPEG 1280px khi >5.5 MB, gắn đúng MIME từ magic bytes, chặn sớm `>5.8 MB` bằng thông báo rõ ràng), chuyển ảnh bìa Live trên Web (`create_room_page.dart`) sang JPEG, hạ `maxUploadSafeBytes` PNG native xuống `3.8 MB` trong `live_cover_editor_sheet.dart` để khớp giới hạn DB mirror (`4 MB`). |
| **Release Prep & QA** | `fdef6a6` | Đồng bộ phiên bản `8.7.0 (95)` (`pubspec.yaml`, `app_config.dart`, `backend/package.json`, `backend/src/app.ts`, `index.html`, `manifest.json`), cập nhật `web-dist-studio.test.ts` & `livekit_audio_engine_test.dart`, thêm bộ kiểm thử `tools/qa/multiuser-e2e.mjs` & `upload-e2e.mjs`, biên dịch và đồng bộ `web-dist/`. |
| **Download Page & Sync Docs** | *(commit tiếp theo)* | Bổ sung `download.html` và `download.css` (tuân thủ CSP nghiêm ngặt, 0 script/style nội tuyến) kèm hướng dẫn iOS Safari PWA và tài liệu phát hành này. |

---

## 2. Cấu hình Môi trường Railway Production đã cập nhật

- `MAX_DAILY_UPLOAD_MB_PER_USER`: `50` → **`150`**
- `UPLOAD_QUOTA_REGULAR_MB`: `60` (mặc định) → **`150`**
- `UPLOAD_QUOTA_VIP_MB`: `80` (mặc định) → **`200`**
- `MODERATION_PROVIDER`: giữ nguyên không đặt biến (mặc định `'none'`).

---

## 3. Kết quả Kiểm thử Thực tế (Verified Runs)

1. **`tools/qa/multiuser-e2e.mjs`** (chạy trên backend cục bộ + **LiveKit Cloud SFU thật** `wss://dnk-radio-pxzsc6bw.livekit.cloud`): **7/7 PASS**
   - Đăng ký 10 tài khoản (1 DJ chủ phòng + 8 khách lên ghế + 1 người nghe): **PASS**
   - Tạo phòng 8 ghế, 9 khách join, 8 ghế request & accept (`0..7`): **PASS**
   - Cấp LiveKit token: 9 `canPublish = true`, 1 người nghe `canPublish = false`: **PASS**
   - **9 luồng phát 48kHz truyền 15 giây liên tục qua LiveKit Cloud SFU** được 1 client `@livekit/rtc-node` thu đủ cả 9 track với âm lượng thực không rỗng:
     - `fccda0(frames=2274, maxRms=6683)`
     - `8c2913(frames=2176, maxRms=6619)`
     - `fa03a5(frames=2077, maxRms=6626)`
     - `71ec11(frames=1977, maxRms=6547)`
     - `c92221(frames=1885, maxRms=6535)`
     - `80f72f(frames=1777, maxRms=6604)`
     - `113a30(frames=1689, maxRms=6579)`
     - `9248fd(frames=1604, maxRms=6593)`
     - `3a6327(frames=1496, maxRms=7336)`
   - Kiểm thử đơn phiên (`SINGLE_ACTIVE_SESSION=true`): đăng nhập thiết bị thứ 2 đẩy socket cũ với `session:revoked` (`reason = 'session_replaced'`) và JWT cũ gọi `GET /api/v1/auth/me` trả **`401 SESSION_REPLACED`**: **PASS**
   - Kiểm thử sao lưu E2EE `PUT/GET /api/v1/e2ee/backup` + cô lập liên tài khoản: **PASS**
   - Dọn 10/10 tài khoản QA: **PASS**

2. **`tools/qa/upload-e2e.mjs`** (trên backend cục bộ): **7/7 PASS**
   - Upload JPEG 4.94 MB (4,945,634 bytes) cho cả 3 mục đích `post`, `avatar`, `room` -> HTTP `200`, `GET` lại URL trả HTTP `200 image/jpeg` đúng kích thước gốc.
   - Tạo bài viết cộng đồng gắn ảnh (`POST /api/v1/posts`), cập nhật avatar (`PATCH /api/v1/users/me`), tạo phòng live gắn ảnh bìa (`POST /api/v1/rooms`): **PASS**
   - Upload ảnh JPEG > 6 MB (`7,042,786` bytes) cho `purpose='post'` bị từ chối sạch với HTTP **`400`** (không lỗi `413` hay `500`): **PASS**

3. **Flutter Static Analysis & Unit/Widget Tests:**
   - `dart analyze lib test`: **0 errors, 0 warnings** (4 info sẵn có `prefer_initializing_formals` trong `livekit_audio_engine.dart`).
   - `flutter test --no-pub`: **`856 passed, 4 pre-existing skipped, 0 failed`** (`All tests passed!`).

4. **Backend Test Suite (`npm test`):**
   - Lần chạy tổng lúc `02:04 +07:00`: **64/65 file PASS**; 1 file fail duy nhất là `admin-portal-ops.test.ts` (`AssertionError [ERR_ASSERTION]: got 4758s`) do lỗi lệ thuộc mốc nửa đêm (`00:00–03:15 +07:00`) khi test seed phiên trước hiện tại 180 phút còn `vnTodayRangeMs()` cắt mốc ngày mới tại `00:00 +07:00`.
   - **Kiểm tra lại sau `03:15 +07:00` (`node --test test/admin-portal-ops.test.ts` lúc `03:20:18 +07:00`):** **2/2 PASS, 0 FAIL** (`3514.58ms`) — xác nhận toàn bộ **65/65 file test backend** đều đạt.
   - `backend/test/web-dist-studio.test.ts` (chạy lại sau khi thêm `download.html` & `download.css`): **7/7 PASS**.

5. **Kiểm thử Trình duyệt (`webview_browser` trên `http://localhost:8080`):**
   - **Flow 1 (Auth Gate `/#/shell` -> `/#/login`):** **PASS** (chưa đăng nhập tự chuyển về `/#/login`, không lỗi shell rỗng).
   - **Hiển thị phiên bản sau rebuild:** Footer trang đăng nhập hiển thị **`DNK RADIO v8.7.0 (95) · NỬA ĐÊM`**.
   - **Console & Mạng:** **`0` JS console errors**, **`0` HTTP `>= 400`** (`0/47` lượt đầu và `0/21` lượt reload).
   - **Giới hạn driver trình duyệt:** Các thao tác click/fill UI (Flow 2–5: đăng ký/đăng nhập, đăng bài/đổi avatar/tạo phòng live trực tiếp trên CanvasKit) không tự động hóa được do trình điều khiển `webview_browser` phát sinh lỗi `SUBFRAME_TREE_UNAVAILABLE: cannot locate subframes` ngay khi click phần tử Flutter Web. Toàn bộ các luồng nghiệp vụ này đã được xác minh ở tầng API qua `upload-e2e.mjs` (7/7 PASS).

---

## 4. Trạng thái Android APK v8.7.0

- Lệnh build bản phát hành làm rối mã nguồn (`flutter build apk --release --no-pub --obfuscate --split-debug-info=build\symbols`) đã chạy **3 lần** nhưng đều bị hệ điều hành Windows chặn do khóa thư mục trong `apps\mobile\build\app`:
  - Lần 1: `:app:compileFlutterBuildRelease` không xóa được `...\native_assets\jniLibs`.
  - Lần 2: `:app:mergeReleaseNativeLibs` gặp `java.nio.file.AccessDeniedException: ...\merged_native_libs\release\mergeReleaseNativeLibs\out\lib\arm64-v8a`.
  - Lần 3 (sau `flutter clean` + `flutter pub get`): `:app:cleanMergeReleaseAssets` gặp `java.io.IOException: Unable to delete directory 'C:\dnk\apps\mobile\build\app\intermediates\assets\release\mergeReleaseAssets'`.
- Do đó bản APK `DNK-Radio-Android-v8.7.0.apk` và tệp `.sha256` chưa được đóng gói trên máy này; trang `download.html` trỏ về `https://github.com/khavivobe-sudo/dnk-radio/releases/latest`.
- **Khắc phục:** Khởi động lại Windows (hoặc tạm tắt real-time scan trên `C:\dnk\apps\mobile\build`), sau đó chạy lại:
  ```powershell
  cd C:\dnk\apps\mobile
  flutter build apk --release --no-pub --obfuscate --split-debug-info=build\symbols
  ```
  rồi copy `build\app\outputs\flutter-apk\app-release.apk` lên GitHub Release `v8.7.0`.

---

## 5. Liên kết & Hạn chế Đã biết

- **Web App Production:** `https://app.dunukha.store/`
- **Trang Tải App & Hướng dẫn iOS:** `https://app.dunukha.store/download.html`
- **Pitch Video Startup:** `https://app.dunukha.store/pitch.html`
- **Health Deep & Version:** `https://app.dunukha.store/health/deep` | `https://app.dunukha.store/version.json`
- **GitHub Releases:** `https://github.com/khavivobe-sudo/dnk-radio/releases/latest`

**Hạn chế / Thao tác thủ công còn lại:**
1. **Cloudflare Turnstile trên Production:** Đăng ký/đăng nhập trên `https://app.dunukha.store` yêu cầu tương tác người thật qua Turnstile nên chưa thể tự động hóa headless hoàn toàn trên production; luồng E2EE/LiveKit/upload/đăng nhập đã được kiểm chứng cục bộ không Turnstile.
2. **Landing Page `dunukha.store`:** Mã nguồn trang `dunukha.store` (chứa nút *"Tải Android APK"* cũ `v8.5.2`) **không nằm trong kho mã nguồn `C:\dnk`**, cần cập nhật thủ công tại dự án landing/Cloudflare Worker ngoài repo để trỏ về `https://app.dunukha.store/download.html` hoặc `https://github.com/khavivobe-sudo/dnk-radio/releases/latest`.
3. **APK v8.7.0:** Cần chạy lại lệnh build trên Windows sau khi giải phóng khóa thư mục `apps\mobile\build` rồi tải asset lên GitHub Release `v8.7.0`.
