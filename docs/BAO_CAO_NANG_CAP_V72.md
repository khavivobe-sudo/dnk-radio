# Báo cáo rà soát, vá lỗi và nâng cấp DNK Radio v7.2.0

Ngày: 2026-12-04
Nền mã nguồn: `builds/v7.1.2-2026-12-03/dnk-radio-source.zip` (commit `aa5c5e4`) → nhánh `v7.1.2-base` (nhánh cũ trước khi đồng bộ được giữ nguyên tại `local-v8-backup`).

---

## 1. Các lỗi đấu nối API & lỗi vận hành nghiêm trọng đã vá

1. **Thả cảm xúc trong phòng Live bị hỏng hoàn toàn**: `backend/src/realtime/handlers.ts` gọi `emitRoomExcept` nhưng chưa import từ `./broadcast.ts` → mọi sự kiện `room:reaction` đều ném lỗi `ReferenceError`. Đã import và thêm test 2 socket.
2. **6 thao tác luôn báo lỗi 400 do client gửi `null` (zod 4 `.optional()` từ chối `null`)**:
   - Kết thúc phòng (`endRoom`), mời/cấm ra khỏi phòng (`kickFromRoom`), đánh dấu đã đọc tất cả thông báo (`markNotificationsRead`), gửi góp ý (`sendFeedback`), gửi báo cáo (`createReport`), `devLogin`.
   - Đã sửa cả 2 phía: dùng null-aware map entries (`'key': ?value`) trong `apps/mobile/lib/core/api/api_client.dart` và đổi schema optional sang `.nullish()` trên backend.
3. **Duyệt / bỏ qua hàng chờ phát biểu bị 404**: `live_pro_api.dart` gọi `/rooms/$roomId/queue/$entryId/approve|skip` trong khi backend phục vụ `/rooms/queue/:entryId/approve|skip`. Đã sửa khớp đường dẫn.
4. **Kick / Ban không đuổi được người dùng ra khỏi phòng**:
   - Backend `kickFromRoom` nay gọi `io.in(userChannel).socketsLeave(roomChannel)`, giải phóng ghế và phát `room:kicked`.
   - Socket `room:join` và auto-join trong `chat:send` nay kiểm tra `role_bans` như REST.
   - Mobile `live_room_controller.dart` nay nghe `room:kicked`, tắt âm thanh/nhạc ngay, thoát phòng sạch và hiện thông báo lý do.
5. **Rớt ghế khi chuyển Wi-Fi ↔ 4G & tự bị đá sau 15 phút im lặng**:
   - `presence.ts` chuyển sang đếm theo tập `socketIds` trên mỗi `(roomId, userId)`; chỉ tính rời phòng khi còn 0 socket.
   - Khi ngắt socket của khách đang ngồi ghế, thêm khoảng chờ 25 giây (`SEAT_DISCONNECT_GRACE_MS`) để nối lại không mất ghế.
   - Mobile gửi `room:ping` mỗi 60 giây và phát `room:resync` sau khi reconnect để bù tin nhắn chat bị hụt; giới hạn bộ đệm chat mobile còn 150 dòng theo hiến chương.
6. **Rời phòng không tắt nhạc nền / rò rỉ tài nguyên**: `LiveRoomController.leaveRoom()` và `MiniPlayerState.leaveRoom()` nay tắt và giải phóng nhạc nền (`_music`), `_levelRelay`, `_voicePlayback`, toàn bộ timer và gọi `dispose()`.
7. **250ms Server Micro-Batching (`room:batch`)**: triển khai bộ gom sự kiện 250ms/phòng ở `backend/src/realtime/broadcast.ts` (Lane 0 không drop `seat:*`/`dj:*`/`gift:*`/`moderation:*`/`tier:switch`, Lane 1 tối đa 20 chat/250ms, Lane 2 gom tim/reaction 500ms) khớp định dạng `MicroBatchRoomDecoder` phía mobile và chống trùng lặp tin nhắn/tim.
8. **Máy trạng thái ghế atomic & reaper sạch**: bọc `requestSeat`/`acceptSeat`/`inviteToSeat`/`leaveSeat`/`removeSeat`/`lockSeat`/`hostMuteSeat` trong transaction `BEGIN IMMEDIATE`, tăng `seat_version` đơn điệu, hạn mời 60s, tách biệt mute chat với mute mic, thêm `seat_reaper` (45s heartbeat), sửa `roomReaper` dọn sạch presence/ghế/chat/nhạc.
9. **Like cũ bị xoá khi có reaction**: hợp nhất `likePost`/`unlikePost` sang cùng luồng `post_reactions` trong transaction + migration backfill `post_likes → post_reactions`.
10. **Cộng đồng gọi API không kèm token (`auth: false`)**: bỏ `auth: false` trên các API đọc nhóm & reaction để nút Tham gia/Rời nhóm, vai trò quản trị nhóm, trạng thái đã thích/đã lưu hiển thị đúng.
11. **Lỗi lệch trường dữ liệu v6**: sửa payload `gift:vap_pag` (thêm `eventId` chống phát trùng 2 lần + đọc đúng người gửi), thông báo thưởng +5% Gia tộc (`sameTeamBonusApplied`), rail Đang live & Khoảnh khắc 24h, ngừng render trùng `chat:image_comment`, bỏ URL giả của Cast & Moments (Moments tải ảnh thật qua `POST /media`).
12. **Nạp Kim Cương demo miễn phí & IAP chưa xác minh trên production**: thêm `ENABLE_DEMO_TOPUP` (mặc định `false` trên production → trả `403 DEMO_TOPUP_DISABLED`), `ENABLE_DEV_IAP` (mặc định `false` trên production → từ chối `503` khi chưa cấu hình khoá Apple/Google), và mobile ẩn nút demo khi server tắt.
13. **Khắc phục lỗi web bản cũ**:
    - `ServerConfig` tự nhận `same-origin` trên Flutter Web để không bao giờ trỏ nhầm `http://localhost:8080`.
    - Cập nhật CSP (`securityHeaders.ts`) cho phép script Google Sign-In (`accounts.google.com/gsi/client`).
    - Đặt `Cache-Control: no-cache` cho `main.dart.js`, `flutter_service_worker.js`, `version.json`, `boot-config.js` trong `backend/src/app.ts` để bản deploy mới áp dụng ngay.
    - Xác nhận trực tiếp trên trình duyệt: lỗi trắng màn hình tab Cộng đồng (`minified:tX`) đã **không còn xuất hiện**.

---

## 2. Nâng cấp Live Radio theo trải nghiệm Spoon Radio & Hakuna

- **Trang chủ (Lobby)**: thống nhất danh mục chủ đề giữa Trang chủ và Tạo phòng (gồm Tâm sự đêm khuya, Acoustic/Hát live, Bolero, Nhạc cổ phong, Chữa lành…), lọc `topic` và sắp xếp **Phổ biến · Mới lên sóng · Đông người nghe** (`sort=popular|new|listeners`) trên server, thêm dải **"Sắp lên sóng"** (`GET /rooms/schedule/upcoming`) kèm nút **"Nhắc tôi"** (`POST /rooms/schedule/:id/remind`).
- **Trong phòng Live**:
  - Nút **Theo dõi / Đang theo dõi** DJ ngay trên thanh tiêu đề.
  - Bảng chia sẻ phòng Live (`room_share_sheet.dart`) với link web, deep link, đăng lên dòng thời gian và mời qua tin nhắn DM.
  - **Quản lý phòng (Room Managers)**: DJ có thể bổ nhiệm tối đa 3 quản lý (`POST/DELETE /rooms/:id/managers/:userId`) để hỗ trợ kick, mute chat, khoá chat, quản lý ghế và hàng chờ (không thể tác động lên DJ hay quản lý khác).
  - Bổ sung bước **Kiểm tra micro** ngay trên màn hình tạo phòng (`MicTestSheet`), giới hạn tuỳ chọn sức chứa phòng phù hợp mesh P2P (20 / 50 / 100) cho đến khi đấu nối SFU.
  - Bảo vệ Soundboard & mini-game Nối từ bằng kiểm tra phòng live, vai trò/presence và rate-limit.
- **Bảng xếp hạng (Ranking)**: 3 tab **DJ nổi bật · Fan cứng · Phòng hot** theo **Ngày / Tuần / Tháng** (tính theo múi giờ `Asia/Ho_Chi_Minh` và số Kim Cương thực trả `paid_diamonds`), cộng thêm **Top Fan của DJ** (`/users/:id/top-fans`).

---

## 3. Nâng cấp mục Cộng đồng theo chuẩn mạng xã hội Instagram

- **Tab Cộng đồng mới (`community_tab_page.dart` + `ig_post_card.dart`)**:
  - Thanh đầu trang (Cộng đồng, `+` Đăng bài, Hoạt động, Tin nhắn DM), dải **Stories** ngay dưới, và 4 phân mục: **Bảng tin** (feed dọc full-width mặc định), **Đang theo dõi** (feed dọc người theo dõi), **Khám phá** (thanh tìm kiếm + lưới lọc bài công khai có ảnh, xếp hạng theo độ tương tác suy giảm theo thời gian, loại bỏ bài khoá & người bị chặn), **Nhóm**.
  - Thẻ bài viết `IgPostCard` kiểu Instagram: ảnh/carousel toàn chiều rộng có chấm trang & đếm `1/N`, **double-tap thả tim có hiệu ứng**, thanh tương tác (Tim · Bình luận · Chia sẻ · Lưu), số lượt thích, chú thích thu gọn 2 dòng (`… thêm`) hỗ trợ `#hashtag` và `@mention`, dòng `Xem tất cả N bình luận`.
- **Bình luận dạng Bottom Sheet (`comments_sheet.dart`)**: bình luận 2 tầng, thả tim bình luận, trả lời tự điền `@username`, gợi ý `@mention`.
- **Stories hoàn chỉnh**: tạo tin chọn ảnh trước rồi mới upload khi bấm Đăng (không tạo file rác, `purpose: 'story'`), thêm **Tin văn bản** nền gradient; trình xem Story mở từ tin chưa xem đầu tiên, tải trước ảnh kế tiếp, thêm thanh **Trả lời tin → gửi DM**, xem **Người đã xem** (`GET /stories/:id/viewers`) và **Xoá tin** cho tác giả.
- **Đăng nhiều ảnh & Sửa bài viết**: chọn tối đa **10 ảnh**, sắp xếp thứ tự, chọn tỷ lệ `1:1`/`4:5`/`Gốc`, tải lên kèm thanh tiến độ khi bấm Đăng; thêm **Chỉnh sửa bài viết** (`PATCH /posts/:id`) cho tác giả.
- **Chia sẻ bài viết vào DM thật**: chọn 1 hoặc nhiều cuộc trò chuyện → gọi `POST /posts/:id/share` và hiển thị **thẻ xem trước bài viết** ngay trong bong bóng tin nhắn DM.
- **Hồ sơ cá nhân kiểu Instagram**: 3 tab **Bài viết · Được gắn thẻ · Đã lưu** (lưới ô vuông 3 cột).

---

## 4. Tài khoản, Bảo mật & Tuân thủ (Store & Nghị định 147)

- **Đăng nhập 2FA & Cài đặt 2FA**: xử lý đầy đủ phản hồi `requires2fa` khi đăng nhập (màn hình nhập mã OTP 6 số / mã khôi phục) + bật/tắt 2FA trong Cài đặt.
- **Xoá tài khoản, Xuất dữ liệu, Quản lý phiên & Quyền riêng tư**: đầy đủ trong Cài đặt (`DELETE /me/delete`, `GET /me/export`, `GET/DELETE /auth/sessions`, `GET/PATCH /me/privacy`) đáp ứng yêu cầu Google Play & App Store.
- **Nghị định 147/2024/NĐ-CP & Kiểm duyệt ảnh**:
  - Gắn cổng `assertDecree147ForCoreUgc` cho tạo phòng, lên ghế, chat live, đăng bài, bình luận, đăng story (điều khiển bởi `DECREE147_ENFORCE`; tự cảnh báo nếu production chưa cấu hình `SMS_PROVIDER`), thêm cổng SMS mở rộng (`twilio` / `esms`), và mục **Xác thực số điện thoại** trong Cài đặt.
  - Mọi ảnh tải lên qua `POST /media` đều qua bước kiểm duyệt (`MODERATION_PROVIDER=none|cloudflare`) và ghi nhật ký bắt buộc vào `moderation_logs`; ảnh post/story chỉ chấp nhận URL từ `/uploads/` hoặc `R2_PUBLIC_BASE_URL`.
- **Cách ly quyền Admin trên Mobile**: gỡ bỏ toàn bộ nút quyền admin (`isAdmin`) trong UI mobile (chỉ giữ quyền tác giả / DJ / Quản lý phòng); `/security-audit` pass **4/4**.

---

## 5. Kết quả kiểm thử & Sản phẩm đầu ra

| Hạng mục | Kết quả |
|---|---|
| Backend TypeScript (`tsc --noEmit`) | 0 lỗi |
| Backend Tests | **43/43 file pass** (gồm 15 test mới `live-v72.test.ts` và 11 test mới `social-v72.test.ts`; đã sửa lỗi thứ tự ngắt socket khiến `chat-grade.test.ts` hay timeout → chạy xong trong 27s) |
| Flutter Analyze | **0 lỗi, 0 cảnh báo, 0 gợi ý** (`No issues found!`) |
| Flutter Tests | **770+ test pass, 0 fail** (gồm `live_v72_test.dart`, `community_v72_test.dart`, `account_v72_test.dart`) |
| Security Audit (`/security-audit`) | **4/4 PASS** |
| Kiểm thử trực quan trình duyệt (`http://127.0.0.1:8088`) | **0 lỗi console / 0 lỗi CSP / 0 lỗi HTTP ≥ 400** trên luồng đã đăng nhập |

### File APK v7.2.0 đã ký sẵn (`releases/v7.2.0-2026-12-04/`, trỏ sẵn `https://dnk-api-production.up.railway.app`)

| File | Dung lượng | SHA-256 |
|---|---|---|
| **`dnk-radio-7.2.0-universal.apk`** (cài file này cho mọi máy) | 65.0 MB | `4c220164d7f1ae32b2312fa6076e4f5610592871cdfc98b9b6bfe98958a8149b` |
| `dnk-radio-7.2.0-arm64-v8a.apk` | 35.5 MB | `3b5cba66259e74e2c6a451defadb53747326e35aaaa103ce5e8dbcc66dc8ac1e` |
| `dnk-radio-7.2.0-armeabi-v7a.apk` | 33.5 MB | `28c914d856aba58f5d0c6e9e61ba589bddf707c343f34e580812970fcd755ab4` |
| `dnk-radio-7.2.0-x86_64.apk` | 36.6 MB | `92860aa36c3ba4e4473d57eb39d5346467cfc09e0f26299eaa34658ce186fe9a` |

Đã kiểm chứng `lib/arm64-v8a/libapp.so` bên trong APK chứa đúng `dnk-api-production.up.railway.app` và `wss://dnk-api-production.up.railway.app/rt` (không trỏ `localhost`).
Bản build web mới nhất đã được đồng bộ vào `web-dist/` (sẵn sàng push lên GitHub để Railway tự deploy).

---

## 6. Những việc cần chủ dự án cấu hình tài khoản dịch vụ bên ngoài

1. **Nhà cung cấp SMS OTP (`SMS_PROVIDER=esms|twilio`)**: để bật xác thực SĐT thật theo Nghị định 147 trên production (mã nguồn đã có sẵn adapter `dispatchVietnamSmsOtp`).
2. **Google OAuth Client ID (`GOOGLE_CLIENT_ID`, `GOOGLE_SERVER_CLIENT_ID`)**: chạy `node tools/setup_google_signin.mjs` khi có Client ID từ Google Cloud Console.
3. **Cloudflare Workers AI & R2 (`MODERATION_PROVIDER=cloudflare`, `CF_ACCOUNT_ID`, `CF_API_TOKEN`, `R2_PUBLIC_BASE_URL`)**: để bật kiểm duyệt ảnh AI và lưu ảnh trên R2 thay vì ổ đĩa cục bộ của container.
4. **Apple App Store / Google Play IAP & Push Notification (FCM/APNs)**: cần tài khoản Google Play Console / Apple Developer / Firebase để nạp tiền thật và đẩy thông báo khi tắt app.
5. **Cloudflare Realtime SFU / LiveKit**: hiện tại âm thanh dùng WebRTC mesh (phù hợp phòng nhỏ–trung bình); khi cần phòng hàng trăm/nghìn người nghe đồng thời cần nối khóa tài khoản SFU.
6. **Deploy lên Railway**: push nhánh này lên `https://github.com/khavivobe-sudo/dnk-radio` (và lưu ý hạn mức trial Railway ~21/12/2026, xoá bớt 1 PostgreSQL dư).
