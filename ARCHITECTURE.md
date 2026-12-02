# DNK Radio v7.0 — Kiến trúc Mạng Xã hội Live Radio Quy mô lớn

> Tài liệu này mô tả **chính xác** mã nguồn v7.0 trong kho lưu trữ hiện tại — bản nâng cấp
> toàn diện từ v6.0 lên chuẩn **Live Radio Social Super-App**, đáp ứng Nghị định
> 147/2024/NĐ-CP, mô hình Cách ly Quản trị 5 Lớp (Zero-Trust Admin Isolation), kiến trúc
> Edge $0 khởi điểm (Cloudflare Realtime SFU/TURN + Workers/Durable Objects + R2 +
> Workers AI + Upstash Redis + Supabase PostgreSQL RLS) và khả năng mở rộng lên hàng chục
> nghìn thính giả đồng thời.

## 0. Tóm tắt thay đổi v7.0

| Hạng mục | v6.0 | v7.0 |
|---|---|---|
| Tính năng PK/VS đấu quà | Có (backend + mobile + edge) | **Đã xoá hoàn toàn** — không route, không service, không bảng, không UI, không socket event |
| Đồng bộ trạng thái live | Fan-out hẹp (`room:ended` chỉ tới room channel + followers) | **`live:state` toàn cục** + registry phía client có mốc thời gian đơn điệu |
| Mini-player khi phòng kết thúc | Vẫn hiện thanh nổi, tiếp tục phát audio | **Tự gỡ ngay lập tức** |
| Cộng đồng (API) | Danh sách cơ bản, 1 kiểu sắp xếp | **4 kiểu sắp xếp, tìm kiếm thật, keyset paging, vai trò, unread** |
| Cộng đồng (mobile) | List + join | **Hub có tab sắp xếp, tìm kiếm debounce, badge chưa đọc, trang chi tiết** |
| Quà tặng | 27 quà | **30 quà** (thêm 3 quà vector alpha: Dâng Hoa, Soi Trăng, Vũ Khúc Cổ Trang) |
| Chữ ký APK | v2, **debug key** | **v1 + v2 + v3, release key** |
| Kiểm thử | 401 backend / 700 mobile | **+21 backend (community v7) / +8 (live-sync) / +17 (mobile live presence)** |
| QA đa vai trò | Không có | **`tools/qa_multi_persona_audit.mjs` — 38 kiểm tra, 12 lĩnh vực** |

## 1. Cấu trúc Monorepo

```text
/
├── GEMINI.md                          # Hiến pháp dự án (<24KB, luôn bật)
├── ARCHITECTURE.md                    # Tài liệu này
├── .agents/
│   ├── rules/
│   │   ├── admin-isolation.md         # Cấm tuyệt đối rò rỉ tài khoản/quyền Admin vào mobile
│   │   ├── audio-webrtc.md            # Opus Dual-Mode, RED/FEC, Headset, OS Background
│   │   └── highload-ledger.md         # 250ms batching, seatVersion, Dual-Ledger, RLS
│   └── skills/
│       ├── security-audit/            # Rà soát bảo mật tự động trước khi đóng gói
│       └── build-vap-gift/            # Kiểm định & đóng gói quà 3D tách nền
├── apps/
│   ├── mobile/                        # Flutter (Android 14+ · iOS CallKit/VoIP · Web)
│   ├── edge-backend/                  # Cloudflare Workers + LiveRoomActor DO + Supabase RLS
│   └── admin-portal/                  # Cổng quản trị sau Cloudflare Access + TOTP MFA
├── backend/                           # Node 24+ TypeScript (SQLite/PostgreSQL, không bước build)
├── gift-assets/                       # MP4/WebP quà tặng (< 6 MB/asset)
├── tools/                             # CI, renderer quà, đóng gói, QA đa vai trò
└── releases/                          # APK đã ký + source zip + báo cáo QA
```

## 2. Đồng bộ trạng thái Live theo thời gian thực (v7.0)

Đây là **lỗi gốc** mà chủ dự án báo cáo: *"khi tôi live xong tôi tắt live nó vẫn hiện,
không mất"*.

### 2.1 Nguyên nhân

Đường kết thúc phòng cũ **không hỏng, nó hẹp**. `endRoomInternal()` phát:

- `room:ended` → room channel (chỉ tới người đang ở trong phòng)
- `room:ended` → personal channel của từng follower
- `rooms:changed` → toàn cục nhưng không mang trạng thái per-room

Không có gì tới được:

- một thiết bị đang reconnect và **không** ở trong room channel tại thời điểm đó;
- màn hình profile đang vẽ `user.isLive` từ DTO fetch từ một phút trước;
- **mini-player** — nó không phải màn hình, không subscribe gì cả;
- thiết bị thứ hai đăng nhập cùng tài khoản.

Mỗi surface tự phát minh cách refresh riêng. Vài chỗ làm, phần lớn không.

### 2.2 Hợp đồng mới

Một broadcast tới **mọi socket**, kèm mốc thời gian server:

```jsonc
// event: live:state
{
  "roomId": "…", "djId": "…", "isLive": false,
  "reason": "dj_ended" | "admin_stop" | "timeout" | "stale" | "started",
  "endedAtMs": 1700000000000, "serverTimeMs": 1700000000000
}
```

Kèm hai event toàn cục:

- `user:live` — `{userId, isLive, liveRoomId, serverTimeMs}`, vì badge profile khoá theo
  **user**, không phải theo room.
- `rooms:changed` — `{roomId, reason, serverTimeMs}`, nhắc lobby refetch.

`serverTimeMs` là thứ làm cho việc áp dụng out-of-order an toàn: client giữ mốc lớn nhất
đã thấy cho mỗi room và **bỏ qua frame cũ hơn**. Nhờ vậy một `live:state: true` bị trễ
(socket replay sau reconnect) **không thể** hồi sinh phòng đã kết thúc.

### 2.3 Phía client

`apps/mobile/lib/core/state/live_presence_state.dart` — một `ChangeNotifier` singleton:

```dart
LivePresence.instance.attach(socket);     // một lần, lúc boot

AnimatedBuilder(
  animation: LivePresence.instance,
  builder: (context, _) => RoomCard(
    room: room,
    live: LivePresence.instance.isRoomLive(room),
  ),
);
```

Các quy tắc:

| Tình huống | Hành vi |
|---|---|
| `live:state isLive:false` | Ẩn phòng ngay trên mọi surface; tới `serverTimeMs` |
| `live:state isLive:true` cũ hơn mốc đã áp | **Bỏ qua** — không hồi sinh |
| `live:state isLive:true` mới hơn | Áp dụng — DJ mở lại phòng thì phòng trở lại |
| `?detail=1` / lobby fetch | `reconcile()` xoá marker cũ, đánh dấu phòng vắng mặt là đã kết thúc |
| Phòng kết thúc khi đang thu nhỏ | `MiniPlayerState` tự `leaveRoom()` — thanh nổi và audio biến mất cùng lúc |

`MiniPlayerState` lắng nghe registry và tự gỡ; `LiveRoomController._handleEnded()` cũng
gọi `miniPlayer.leaveRoom()` để hai đường hội tụ về cùng một trạng thái kết thúc sạch.

### 2.4 Backend

`backend/src/realtime/liveLifecycle.ts` (mới) — nơi duy nhất phát trạng thái:

- `emitLiveStarted({roomId, djId, dj, title})`
- `emitLiveEnded({roomId, djId, reason, endedAtMs, message, stoppedByAdmin})`
- `emitLiveStale({roomId, djId})` — DJ mất socket nhưng phòng chưa chính thức hết
- `rememberRoomEnded` / `isRoomKnownEnded` — cửa sổ 10 phút chống race giữa `UPDATE` và
  lần đọc DTO kế tiếp

`backdateDjHeartbeatOnGone()` giờ phát `live:state` **ngay khi** backdate áp dụng, thay vì
đợi reaper 60 giây. `sweepStaleRooms()` cũng phát đầy đủ.

`RoomDto` có thêm `djOnline` (additive) — client ẩn phòng ngay khi DJ offline mà không phải
chờ server end.

## 3. Cộng đồng (v7.0)

### 3.1 API

`backend/src/services/socialCommunities.ts` + `communitySafety.ts` (mới).

| Endpoint | Mô tả |
|---|---|
| `GET /social/communities` | `q`, `sort` ∈ `hot\|new\|active\|members`, `category`, `cursor` keyset |
| `GET /social/communities/mine` | Nhóm của tôi + `unreadCount` |
| `GET /social/communities/:slug?detail=1` | Members, stats, moderators, admin block |
| `GET /social/communities/:slug/members` | Paged, sort `role\|joined`, roles |
| `POST /social/communities/:slug/members/:userId/role` | Owner đổi role |
| `DELETE /social/communities/:slug/members/:userId` | Kick / tự rời |
| `POST /social/communities/:slug/seen` | Xoá badge chưa đọc |
| `PATCH /social/communities/:slug` | Sửa `rules`, `category`, `avatarUrl`, `pinnedPostId` |
| `GET /feed/community?communitySlug=` | Feed của một nhóm (không còn media-only) |

**Keyset paging**: mỗi cursor mã hoá `base64url({s, k, k2?, id})` với tag sort. Cursor của
`sort=new` đưa sang `sort=hot` bị trả **400**, không trả trang sai. Predicate
`(key, id) < (?, ?)` dùng đúng index nên không trượt và không lặp khi có insert chen giữa.

**Vai trò**: `owner` (đổi role, sửa mọi thứ) và `moderator` (duyệt queue, kick member
thường). Moderator **không** kick được moderator khác — chỉ owner.

**Kiểm duyệt mềm**: từ khoá cấm trong `communitySafety.ts` chỉ **gắn cờ** (post vẫn
publish với `status: 'pending'`, vào `community_moderation_queue`), không chặn cứng — danh
sách từ khoá tiếng Việt luôn có false positive.

**Thông báo**: tối đa 1 `community_post` / (community, member) / 30 phút; Map in-memory là
fast path, bảng `community_notify_state` để sống sót restart.

### 3.2 Mobile

- `social_v390_models.dart` — `Community` có thêm `rules`, `avatarUrl`, `category`,
  `unreadCount`, `trendingScore`, `lastActivityAtMs`; thêm `CommunityMember`,
  `CommunityMemberPage`, `CommunityDetail`.
- `social_v390_api.dart` — `browseCommunities` (search + sort + cursor),
  `communityDetail`, `communityMembers`, `markCommunitySeen`,
  `setCommunityMemberRole`, `removeCommunityMember`, `updateCommunityEntity`.
- `communities_page.dart` — tab sắp xếp (Nổi bật / Mới / Sôi nổi / Đông nhất) +
  tìm kiếm debounce 350ms; đổi sort tự reset cursor.

## 4. Quà tặng (v7.0)

30 quà, trong đó **3 quà mới** được vẽ hoàn toàn bằng Canvas2D vector và encode qua
pipeline YYEVA split-alpha sẵn có (`tools/render_yyeva_gifts.mjs`):

| Code | Tên | Giá | Thời lượng | File 720p |
|---|---|---|---|---|
| `tang_hoa` | Dâng Hoa Nguyệt Quế | 3 099 💎 | 4.5 s | 81 KB |
| `soi_trang` | Soi Trăng Sáng | 3 199 💎 | 6.0 s | 260 KB |
| `co_trang_mua` | Vũ Khúc Cổ Trang | 3 399 💎 | 7.5 s | 558 KB |

Yêu cầu kỹ thuật đã thoả:

- Alpha = 0 chính xác ở frame đầu/cuối (`envelope(t)`) → không ghosting.
- Nền trong suốt thật (file `[RGB | Alpha]` side-by-side, shader `vap_alpha.frag`).
- Toàn bộ nằm trong Livestream Safe Zone (top 12% / bottom 34% / right 12% bị loại trừ).
- Không chữ trong video; banner do Flutter render.

## 5. Bảo mật

### 5.1 Thu hồi phiên (v7.0 — sửa lỗ hổng thật)

Access token là JWT stateless. Trước v7, `DELETE /auth/sessions/:id` chỉ thu hồi refresh
token — access token còn hiệu lực tiếp tục dùng được tới 15 phút. Session screen vì thế
**không thực sự đăng xuất** thiết bị kia.

`middleware/auth.ts` giờ kiểm tra family trong `refresh_tokens` theo claim `sid`:

- Không có `sid` (token cũ trước khi có claim) → bỏ qua, tránh đăng xuất toàn bộ khi deploy.
- Family không tồn tại (đã prune) → bỏ qua, vì vắng mặt không phải bằng chứng thu hồi.
- Family tồn tại **và** `revoked = 1` → **401**.

### 5.2 Năm lớp cách ly quản trị

1. **Zero Client Footprint**: không có thư mục admin, cờ tự đăng nhập QA, định danh quản
   trị viên hay quyền toàn cục nào trong APK/IPA.
2. **Zero Trust Network**: admin portal tách riêng sau Cloudflare Access + TOTP MFA, JWT
   audience riêng (`dnk-admin-portal` ≠ `dnk-mobile-app`).
3. **RLS + RBAC**: `staff_admins` tách khỏi `users`; `ENABLE` + `FORCE ROW LEVEL SECURITY`
   trên mọi bảng nhạy cảm.
4. **Audit bất biến**: `admin_audit_logs` nối chuỗi SHA-256, chặn UPDATE/DELETE bằng
   trigger.
5. **Làm rối & kiểm định**: `--obfuscate --split-debug-info`, quét secret trên
   `libapp.so` + `classes.dex` trước khi phát hành.

## 6. Chịu tải & âm thanh

1. **Phân tầng tự động**: < 350 thính giả dùng WebRTC SFU (< 500 ms); vượt ngưỡng chuyển
   LL-HLS qua CDN cho người nghe thụ động, DJ + 8 ghế giữ WebRTC.
2. **Gộp gói 250 ms**: `LiveRoomActor` gộp mỗi 250 ms; Lane 0 không rơi
   (`seat:*`, `dj:*`, `gift:*`, `moderation:*`, `tier:switch`), Lane 1 tối đa 20 dòng chat,
   Lane 2 gộp tim mỗi 500 ms.
3. **Ghế nguyên tử**: `seat_version` đơn điệu + heartbeat 15 s; sổ cái kép
   (`Diamonds` + `Stars`) với `idempotency_key` và `SUM = 0`.

## 7. Quy trình phát hành

```bash
node tools/build_release_v7.mjs --dry-run   # kiểm tra 5 cổng, không build
node tools/build_release_v7.mjs             # phát hành đầy đủ
```

Năm cổng bắt buộc, dừng ngay nếu đỏ:

1. `/security-audit` (4 kiểm tra: admin footprint, manifest, RLS, Decree 147)
2. Backend test suite
3. Mobile test suite
4. **QA đa vai trò** (`tools/qa_multi_persona_audit.mjs`, 38 kiểm tra / 12 lĩnh vực)
5. Build APK + xác minh chữ ký **v1 + v2 + v3** bằng `apksigner --print-certs`

Sau đó: quét secret trên binary đã biên dịch, đóng gói source zip (đã quét secret), ghi
`RELEASE_NOTES_v7.0.0.md`.

## 8. Kiểm thử

| Bộ | Số lượng | Ghi chú |
|---|---|---|
| Backend (`node --test`) | 430+ | REST + Socket.IO + sổ cái + cộng đồng v7 + live-sync |
| Mobile (`flutter test`) | 717+ | Widget + integration + `live_presence_state_test` |
| QA đa vai trò | 38 | 6 persona: QA-hardcore, User-newbie, User-power, User-3G, Admin-owner, Attacker |
| Security audit | 4 | Chạy tự động trong pipeline phát hành |

### 8.1 QA đa vai trò

`tools/qa_multi_persona_audit.mjs` boot backend thật trên SQLite tạm, rồi đóng vai:

- **QA-hardcore** — hợp đồng API, bất biến, idempotency, atomic money, phân quyền.
- **User-newbie** — người dùng mới có hoàn thành được onboarding, đăng bài, bình luận,
  reaction, follow, DM, vào/rời phòng không?
- **User-power** — combo quà, reaction nhanh, tin dài, phân trang sâu, tranh ghế đồng thời.
- **User-mobile-3G** — mạng chập chờn: reconnect giữa phòng, resync, không double-spend.
- **Admin-owner** — chủ dự án kiểm số: phòng biến mất ngay khi kết thúc, tiền khớp, audit.
- **Attacker** — bypass auth, IDOR, token giả, leo thang quyền, payload quá lớn.

Chạy được cả trên deployment thật: `node tools/qa_multi_persona_audit.mjs --base=https://…`

## 9. Ghi chú vận hành

- Backend chạy trực tiếp TypeScript (Node 24+ type-stripping) — **không có bước build**,
  import phải có đuôi `.ts`.
- Đường dẫn repo có ký tự tiếng Việt: dùng `subst X: <repo>` trước khi chạy Gradle/Flutter,
  và `flutter` cần `FLUTTER_PREBUILT_ENGINE_VERSION` vì checkout cục bộ không có git metadata.
- Keystore nằm **ngoài** repo (`C:/Users/dunuk/DNK/keystore/`); `key.properties` đã
  git-ignore. Không bao giờ commit private key.

## 10. Android 6 trở lên & tối ưu dung lượng (v7.1.0)

### 10.1 Hạ minSdk xuống 23

`minSdk = 23` (Android 6.0 Marshmallow). Ba việc phải làm để điều này thật sự chạy được:

1. **Flutter không được phép nâng lại.** `MinSdkVersionMigration` của Flutter quét file
   Gradle mỗi lần build và viết lại mọi `minSdk = <16..23>` thành
   `flutter.minSdkVersion` (= 24). Giá trị được khai báo qua hằng `dnkMinSdk` nên
   regex đó không khớp.
2. **Năm plugin khai báo minSdk 24.** `shared_preferences`, `image_picker`,
   `video_player`, `audio_session`, `google_sign_in` — manifest merger lấy MAX của
   tất cả thư viện. Đã thêm `tools:overrideLibrary` cho đúng những package đó SAU
   khi xác nhận code của chúng không dùng API > 23 trên đường đi của app này.
3. **Guard runtime đã có sẵn.** Picture-in-Picture (API 24+), foreground-service type
   (API 34), notification channel (API 26+) và POST_NOTIFICATIONS (API 33+) đều đã
   nằm sau `Build.VERSION.SDK_INT` từ trước.

Kết quả: APK cài được trên Android 6 và `aapt2 dump badging` xác nhận `minSdkVersion:'23'`.

### 10.2 Dung lượng: 84.5 MB → 32 MB

| Bước | Tiết kiệm |
|---|---|
| Xoá 32 video không có code nào đọc (26 file `_1080.mp4` + 6 clip legacy) | −17.3 MB |
| Chuyển 26 file WAV sang AAC `.m4a` 72 kbps mono | −6.1 MB |
| ABI split (điện thoại chỉ tải native lib của mình) | −50% với arm64 |

- `_1080.mp4`: `kBundledVapAssetPaths` chỉ trỏ tới file `_720`, không có dòng code
  nào đọc `_1080`. Bản 1080 vẫn được **stream** từ `/gift-assets` cho thiết bị yêu cầu.
- WAV: PCM 16-bit lớn gấp ~7 lần so với nhu cầu của một hiệu ứng 1–3 giây.

Kết quả: universal 61.2 MB, arm64 32.0 MB, armeabi-v7a (máy Android 6 32-bit) 30.1 MB.

### 10.3 Máy yếu: tự chọn mức hiệu ứng quà

`core/platform/device_profile.dart` đọc từ channel native:
- `sdkInt` ≤ 25 (Android 6–7.1) → `GiftDegradationMode.reduced` (scene vector, không decode video)
- renderer phần mềm / emulator → `staticFallback`
- OS "giảm chuyển động" → `reduced`
- còn lại → `full`

Người dùng đổi trong sheet quà thì lựa chọn của họ thắng.

## 11. Tính liền mạch app ↔ API ↔ backend

Lỗi "mở cửa là phải vào được" được xử lý bằng một điểm vào duy nhất:
`AppNav.openLiveRoom(roomId, room:)`.

Trước v7.1, mọi call site gọi `AppNav.push(Routes.liveRoom)` trước, rồi màn hình
phòng mới fetch. Nếu phòng đã kết thúc, người dùng đã ở trong route chết rồi mới
thấy thông báo — đọc như app không kết nối với chính nó.

`openLiveRoom` kiểm tra theo thứ tự chi phí tăng dần:

1. **Registry cục bộ** (`LivePresence`) — bắt mọi `live:state: false` socket đã giao.
2. **DTO đi kèm cú tap** — `status`/`djOnline` là ý kiến của server, không cần request.
   Đây là đường phổ biến (tap card ở lobby) nên **không tốn round-trip nào**.
3. **Chỉ khi chỉ có id** (deep link, push, notification) mới gọi `GET /rooms/:id`.

Nếu phòng đã hết: giữ nguyên người dùng ở chỗ cũ + snackbar, không đẩy route chết.

Đã áp dụng cho: lobby card, follow rail, ranking, live room tile, notifications,
deep link (`dnkradio://live/...`), realtime live alert.
