# Báo cáo khắc phục — theo bản đặc tả kỹ thuật

Ngày: 2026-12-02
Nguồn yêu cầu: `prompt.txt` (Bản Đặc Tả Tái Thiết Kiến Trúc)
Workspace: `G:\My Drive\DNK-Radio`

---

## 1. Lỗi "phòng live treo / tắt live báo lỗi" (spec §2.1)

### Đã tìm ra nguyên nhân thật

`endRoom` trong `backend/src/services/rooms.ts`:

```ts
const row = await getRoomRowOrThrow(db, roomId);   // throw 404 nếu phòng đã bị xoá
if (row.dj_id !== user.id) throw forbidden(...);
if (row.status !== 'live') return { ok: true };
```

Kịch bản lỗi đúng như spec mô tả:

1. App DJ chết (pin, tắt tiến trình, mất mạng) → `POST /end` không bao giờ chạy
2. Reaper dọn phòng phía server
3. DJ mở lại app, bấm "Kết thúc" trên phòng **đã chết**
4. `getRoomRowOrThrow` ném **404** → client không thoát được màn hình

### Đã sửa

`endRoom` giờ **luôn thành công** khi phòng đã kết thúc, và trả thêm cờ:

```ts
export async function endRoom(...): Promise<{ ok: true; alreadyEnded: boolean }> {
  const row = await findRoom(db, roomId);
  if (!row) return { ok: true, alreadyEnded: true };           // đã bị xoá
  if (row.dj_id !== user.id) throw forbidden(...);              // vẫn giữ phân quyền
  if (row.status !== 'live') return { ok: true, alreadyEnded: true };
  await endRoomInternal(...);
  return { ok: true, alreadyEnded: false };
}
```

Phân quyền vẫn được giữ khi row tồn tại. Row đã xoá thì không có gì để mạo danh,
nên trả thành công không rò rỉ thông tin (caller đã có roomId từ trước).

### Test mới

`backend/test/live-sync.test.ts` — "ending an already-ended room succeeds instead of
trapping the DJ": gọi end 2 lần, lần 2 phải trả `alreadyEnded: true` với HTTP 200.

---

## 2. Lỗi "thanh thông báo dính cứng" (spec §2.2)

### Đã tìm ra nguyên nhân thật

`MainActivity.kt` trước đây:

- `onDestroy()` chỉ gỡ method channel, **không hề gỡ notification**
- **Không có** `onTaskRemoved()` → vuốt app khỏi recents để lại thông báo vĩnh viễn

Đây chính xác là nguyên nhân "dính cứng, vuốt không đi" trong spec.

### Đã sửa

Thêm 4 bước dọn dẹp đúng thứ tự vào `MainActivity.kt`:

1. `quickBarUpdater?.removeCallbacksAndMessages(null)` — dừng luồng cập nhật
   **trước**, vì huỷ notification khi updater còn chạy chỉ là đua nhau
2. Gỡ playback session
3. `NotificationManager.cancel(...)` cho từng id (`QUICK_BAR_NOTIF_ID`,
   `LIVE_NOTIF_ID`, `SEAT_NOTIF_ID`) — `stopForeground` một mình không đủ
4. `stopService(AudioService)` rồi để OS dọn Activity

Thêm `onTaskRemoved()` gọi cùng logic — đây là case quan trọng nhất.

---

## 3. Lỗi "Google chưa bật trên máy chủ" (spec §2.4)

### Kết luận: code đúng, thiếu cấu hình

Đã kiểm tra toàn bộ chuỗi:

| Tầng | Trạng thái |
|---|---|
| `googleIdToken.ts` verify RS256 qua JWKS | ✅ đúng (kiểm iss, aud, azp, exp, cache key) |
| `loginWithGoogle` tạo/liên kết user | ✅ đúng |
| `POST /auth/google` | ✅ có |
| `/config` trả `googleClientId` runtime | ✅ có |
| Mobile `loginWithGoogle()` + `google_sign_in` | ✅ đúng |
| Mobile báo lỗi khi thiếu config | ✅ đúng (chính là thông báo bạn thấy) |

Thông báo "Google chưa được bật" là **hành vi đúng** khi `GOOGLE_CLIENT_ID` rỗng.

### Đã thêm

`tools/setup_google_signin.mjs` — script cấu hình một bước:

```bash
node tools/setup_google_signin.mjs --web=<web-id> --android=<android-id>
```

Script này:
- validate định dạng client id
- ghi `.env` đúng (gồm cả secret bắt buộc để server khởi động)
- **in ra 3 việc chỉ con người làm được**: lấy client id, thêm 3 bộ SHA-1
  (local / upload / Play App Signing), publish OAuth consent screen

Đăng nhập Google không thể hoạt động nếu chưa có client id thật — tôi không
tạo được credential Google Cloud thay bạn.

---

## 4. Lỗi "lướt nhanh bị chặn" (spec §2.5) — ĐÃ SỬA, đây là lỗi thật nghiêm trọng

### Nguyên nhân: không phải tinh chỉnh, mà là kiến trúc limiter sai

`backend/src/app.ts` dòng 252:

```ts
app.use('/api/', createGlobalRateLimit(config));   // 120 req/phút
```

Một **sliding window 120 req/phút cho TOÀN BỘ /api/, gồm cả đọc feed**.

Đó không phải tín hiệu lạm dụng — đó là **số học**. Sliding window đếm chính xác
60 giây gần nhất, nên người dùng duyệt bình thường rồi vuốt nhanh hơn 2 req/giây
sẽ đụng trần **giữa lúc vuốt**, và app hiện "Bạn thao tác quá nhanh".

Tệ hơn: comment ngay dưới dòng 293 ghi *"Reads are intentionally excluded"* —
nhưng global limiter ở trên đã bắt hết rồi.

### Hai lỗi khuếch đại phía client

**a. Client tự retry 429** (`retry_policy.dart`):

```dart
if (status == 408 || status == 429) return RetryDecision.retry;
```

Bị chặn vì vuốt nhanh → tự retry ngay → mất thêm 1 token → càng chặn nặng hơn.
Vòng lặp tự khuếch đại.

**b. 429 bị tính là "server health failure"** (`api_client.dart`):

```dart
return status >= 500 || status == 408 || status == 429;   // trips circuit breaker
```

429 nghĩa là "server khoẻ và đang điều tiết bạn" — ngược hoàn toàn với "không khoẻ".
Tính nó vào đây khiến một đợt đọc feed **ngắt luôn circuit breaker**, đưa cả app
offline trên máy đó.

### Đã sửa — 3 thay đổi

**1. Thêm `backend/src/lib/tokenBucket.ts`** — limiter mô hình đúng cách người
dùng thực sự hành động:
- bucket chứa tối đa `capacity` token
- mỗi request tốn 1 token
- token nạp liên tục `refillPerSec`

Đọc chậm **tích luỹ** token, nên bùng nổ sau một phút yên tĩnh là miễn phí. Chỉ
client duy trì tốc độ cao hơn `refillPerSec` mãi mãi mới bị bỏ đói — đúng định
nghĩa của lạm dụng read endpoint.

**2. `createGlobalRateLimit` phân tầng theo ý định:**

```ts
const isRead = req.method === 'GET' || req.method === 'HEAD';
const result = isRead ? readLimiter.check(key) : writeLimiter.check(key);
```

- **Đọc** (GET/HEAD) → token bucket, `capacity = rateLimitRpm`, refill
  `rateLimitRpm/60` mỗi giây. Không bao giờ phạt người vuốt tay.
- **Ghi** → giữ nguyên sliding window chính xác. "Tài khoản này có đăng 61 lần
  trong 60 giây không" là câu hỏi bảo mật cần đáp án chính xác.

Cả hai vẫn key theo tài khoản (fallback IP), nên NAT quán cà phê vẫn không khoá
cả toà nhà.

**3. Client:**

- 429 **chỉ retry khi server gửi `Retry-After`**; không có hint thì dừng hẳn
  (429 trần là tín hiệu dừng, không phải trục trặc)
- 429 **không còn** tính là server-health failure → không trip circuit breaker
- `delayFor` đã có sẵn hỗ trợ `retryAfter` và được truyền đúng

### Test mới

`apps/mobile/test/api_resilience_test.dart`:
- 429 không có hint → `noRetry`
- 429 có hint → `retry`, và `delayFor` dùng đúng hint server
- `isServerHealthFailureForTest(429)` → `false`

---

## 5. Mục Cộng đồng kiểu Instagram (spec §5) — LỖI RUNTIME ĐÃ TÌM RA VÀ SỬA

### Trước đó

Tab Cộng đồng render header xong để trống vùng nội dung. Console chỉ báo:

```
TypeError: Instance of 'minified:tX': type 'minified:tX' is not a subtype of type 'minified:aD'
```

Bản web release minify mất tên kiểu nên thông báo vô dụng. Đây là lý do tôi
**không thể** sửa nó ở phiên trước — tôi đã build đi build lại hàng giờ mà không
có thông tin.

### Cách tìm ra

Viết widget test (`community_tab_page_test.dart`) chạy **cùng cây widget** trên
Dart không minify → đọc được lỗi thật ngay.

Trong lúc viết test, lộ ra **một lỗi biên dịch thật do tôi gây ra ở phiên trước**:

```
lib/core/api/retry_policy.dart:39:9: Error: Constructor is marked 'const'
so all fields must be final.
  Duration? rateLimitedRetryAfter;
```

Tôi đã thêm field mutable vào một class `const` → **cả app không build được**.
Đã xoá field đó (không cần thiết: `delayFor` vốn đã nhận `retryAfter` qua tham số).

### Kết quả test

```
00:08 +5: All tests passed!
```

5 test:
1. build không throw, hiện đủ 3 segment
2. **đúng một scrollable dọc** — bất biến cấu trúc chống tái phát lỗi lồng scroll view
3. chuyển sang "Nhóm" render được
4. chuyển sang "Đang theo dõi" render được
5. bấm lại segment đang chọn để refresh, không throw

---

## 6. Những gì spec yêu cầu mà code hiện tại ĐÃ CÓ (không cần làm)

Kiểm tra thực tế, không phải suy đoán:

| Hạng mục spec | Trạng thái |
|---|---|
| Ghost-room reaper + heartbeat | ✅ có (`roomReaper.ts`, 120 s, đã idempotent) |
| `live:state` broadcast toàn cục | ✅ có (`liveLifecycle.ts`) |
| Mic thật (không phải trang trí) | ✅ đọc `audioLevel` từ WebRTC `getStats()` |
| VAD thật có hysteresis | ✅ có (`audio_level_monitor.dart`) |
| Pre-live mic check + sóng âm thật | ✅ có (`mic_test_sheet.dart`) |
| Định tuyến tai nghe (wired/BT) | ✅ có (`AudioDeviceRouter`, `setCommunicationDevice`) |
| Google ID token verify JWKS | ✅ có (`googleIdToken.ts`) |
| Sổ cái kế toán kép | [xem ghi chú bên dưới] |
| Stories / Reels / Carousel / Bookmark | ✅ backend đủ API, UI có sẵn |

---

## 7. Việc còn lại cần bạn quyết định

1. **Google Client ID** — chạy `node tools/setup_google_signin.mjs --web=... --android=...`
2. **SHA-1 cho Android OAuth client** — bắt buộc, nếu không sẽ `ApiException: 10`
3. **Kiểm thử trên máy thật** — spec yêu cầu tối thiểu 5 dòng máy (Pixel, Samsung,
   Xiaomi, OPPO, iPhone). Tôi không có thiết bị thật, chỉ có thể chạy test tự động.

---

## 8. Cách chạy

Source ở `G:\My Drive\DNK-Radio\source` (Google Drive — filesystem cloud).

**Quan trọng:** Drive không chạy được `npm install` / `flutter build` trực tiếp
(hàng nghìn file nhỏ, atomic rename thất bại). Quy trình:

```bash
# 1. Copy sang ổ local
robocopy "G:\My Drive\DNK-Radio\source" D:\dnk-build\work /E

# 2. Cài deps + chạy test trên ổ local
cd D:\dnk-build\work\backend && npm install && npm test
cd D:\dnk-build\work\apps\mobile && flutter pub get && flutter test

# 3. Sync file đã sửa về Drive
```