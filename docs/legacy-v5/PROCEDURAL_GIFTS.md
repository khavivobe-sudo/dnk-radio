# Quà 3D procedural — 10 món, dựng hoàn toàn bằng code

Tài liệu bàn giao cho module `app/lib/features/gift/procedural/`.

> **Về bản đặc tả gốc.** Yêu cầu được viết cho React Native + Three.js
> (`@react-three/fiber`, `drei`, `react-native-fs`). Ứng dụng DNK Radio là
> **Flutter/Dart**, nên không thể dùng các thư viện đó. Toàn bộ ý tưởng được
> giữ nguyên và cài lại trên hạ tầng sẵn có của app: `Renderer3D` (software
> renderer viết tay trong `gift3d/renderer3d.dart`) + `PaintedGiftScene`
> (interface mà host đã dispatch sẵn). Không thêm dependency nào, không tải
> asset nào — đúng tinh thần "procedural, 100% code" của đặc tả.

## 1. Mười món quà

| # | Code | Tên | Dựng bằng | Thời lượng |
|---|------|-----|-----------|-----------|
| 1 | `rongvang_proc` | Kim Long quấn ngọc | chuỗi cầu tạo thân rồng theo đường xoắn ốc, gai sống, sừng, ngọc trai | 12 s |
| 2 | `kimcuong_proc` | Mưa kim cương | lathe brilliant cut + icosahedron rơi + hạt băng | 11 s |
| 3 | `vuongmien_proc` | Vương miện hoàng kim | torus band + filigree + 5 điểm + 5 đá + chuỗi ngọc | 12 s |
| 4 | `bonghong_proc` | Bó hoa hồng | lathe cánh hoa 3 lớp × nhiều đầu hoa + thân tube + lá | 11 s |
| 5 | `phithuyen_proc` | Phi thuyền khởi hành | lathe 2 tầng + 4 vây + chuông động cơ + luồng phụt | 11 s |
| 6 | `gau_proc` | Gấu bông | 8 khối cầu với pattern lông procedural + nơ + tim bay | 11 s |
| 7 | `phoahoa_proc` | Pháo hoa rực trời | 3 quả pháo + tia + tàn rơi, có pháo thêm khi combo | 11 s |
| 8 | `sunglaser_proc` | Súng laser | beveledCube + lathe barrel + cảm biến phát sáng + chùm tia | 11 s |
| 9 | `longchim_proc` | Lồng chim vàng | arcTorus/tube lồng + chim vỗ cánh + cửa mở dần | 12 s |
| 10 | `baotuyet_proc` | Bão tuyết | tinh thể 6 cánh lathe + 2 vòng xoáy ngược chiều + pha lê | 11 s |

Mỗi món có đủ hai trạng thái theo yêu cầu: **idle** (nhịp thở, xoay nhẹ, hạt
trôi) và **receive** (`Beat.enter` → overshoot → settle → perform → dissolve).

## 2. Kiến trúc

```
app/lib/features/gift/procedural/
├── procedural_types.dart      ProceduralSpec, Beat, Combo, adapter PaintedGiftScene
├── particle_pool.dart         ParticlePool — mảng phẳng, cấp phát một lần
├── procedural_kit.dart        sky/haze/stars/spark/halo/palette/material dùng chung
├── scenes_a.dart              dragon, diamond, crown, roses, spaceship
├── scenes_b.dart              teddy, fireworks, laser, cage, snow
└── procedural_registry.dart   10 code + alias effect + fallback cho quà video
```

Bốn quyết định thiết kế, kèm lý do:

**Không có state giữa các frame.** `paint(canvas, size, t, detail, combo)` là
hàm thuần. Nhờ vậy golden test có thể render đúng `t = 0.37` mà không cần chạy
ticker, và hai người xem ở hai thời điểm khác nhau luôn thấy cùng khung hình.
Mọi chuyển động đều tính giải tích từ `t`.

**Combo không làm scene thành có state.** `withCombo(n)` trả về một bản sao bất
biến; gọi với `n` nhỏ hơn hoặc bằng thì trả về chính nó (`identical`), nên một
combo 20 lần không cấp phát 20 object mỗi frame.

**Hạt lưu trong `Float32List`, không phải object.** Hệ hạt ngây thơ tạo một
`_Particle` mỗi hạt mỗi frame — 600 hạt × 60 fps = 36 000 object/giây, và GC
trẻ của Android hiện lên đúng dưới dạng giật khung. Ở đây toàn bộ dữ liệu nằm
trong 5 mảng phẳng, cấp phát một lần, dùng lại suốt phiên.

**Trần cứng 5 000 hạt** (`ParticlePool.maxParticles`), đặt ở tầng pool chứ
không ở từng scene, để không scene mới nào vô tình nâng trần lên.

## 3. Tích hợp

`PaintedGiftAssets` là registry mà host (`gift_effect_host._buildOverlay`) đã
dispatch sẵn. Ba thay đổi, tất cả đều là bổ sung:

1. `sceneFor` / `has` tra thêm map procedural (không ghi đè code nào đã phát hành).
2. `sceneForEffect` nhận thêm alias `procedural_<code>` và dạng snake_case
   (`procedural_bao_tuyet`).
3. `videoFallbackFor(code)` — **điểm quan trọng nhất** — cho sáu quà MP4
   (`aurora`, `crystal`, `ember`, `halo`, `solar`, `void`) một scene procedural
   làm sàn. Trước đây nếu clip không tải/không decode được, người dùng trả 1499
   kim cương và chỉ thấy một tia sáng 2.5 giây. Giờ họ thấy một hiệu ứng toàn
   màn hình.

Fallback **chỉ bật sau khi** việc tải clip thất bại (`allowVideoFallback:
!item.videoPending`), và `ValueKey` đổi khi fallback bật, nên timeline khởi
động lại từ 0 thay vì nhảy vào giữa hiệu ứng.

## 4. Hiệu năng

Đo bằng `flutter test --run-skipped test/procedural_benchmark_test.dart`
(phần cứng: Windows, CPU rasteriser — **không phải** số đo trên điện thoại).

Chi phí ghi lệnh trung bình mỗi frame (ms), tier thấp / cao:

| Quà | low | high | Nút thắt |
|-----|-----|------|----------|
| rongvang | 3.7 | 6.4 | số đoạn thân × độ chia sphere |
| kimcuong | 0.6 | 1.6 | rất nhẹ |
| vuongmien | 2.5 | 8.7 | band torus + 5 điểm |
| bonghong | 1.6 | 4.9 | số đầu hoa × số lớp cánh |
| phithuyen | 1.7 | 2.4 | nhẹ |
| gau | 2.9 | 6.5 | 8 khối cầu |
| phoahoa | 0.2 | 0.5 | hạt, gần như miễn phí |
| sunglaser | 1.5 | 1.6 | nhẹ |
| longchim | 2.5 | 5.6 | thanh lồng (tube) |
| baotuyet | 0.6 | 1.1 | rất nhẹ |

Ba tối ưu đã áp dụng, mỗi cái từ một phép đo chứ không phải phỏng đoán:

- **Tắt `rimGlow` trên mesh lớn.** `_drawSilhouetteGlow` sắp xếp toàn bộ điểm
  chiếu và blur một path lớn **mỗi frame**; trên thân rồng nó tốn ~6 ms và
  **không phụ thuộc tier**, tức là vô hiệu hoá toàn bộ hệ thống tier. Thay bằng
  `Kit.halo` (một gradient) — rẻ hơn hàng chục lần.
- **Giảm mật độ tam giác theo tier** ở 5 scene nặng. Trước đây các scene chỉ
  khác nhau ở số hạt, trong khi hình học mới là 90% chi phí.
- **`Kit.drawPool` bỏ hạt ngay từ vòng lặp** ở tier thấp (bước nhảy 2) thay vì
  rẽ nhánh từng hạt.

Không đoán: `test/procedural_profile_test.dart` tách chi phí thành
`mesh / particles / other` bằng hai cờ debug, và kết quả cho thấy mesh chiếm
~90% ở các scene nặng.

## 5. Kiểm thử

| File | Nội dung | Chạy mặc định |
|------|----------|---------------|
| `test/procedural_gifts_test.dart` | registry, alias, trần hạt, tính tất định, paint mọi tier/mọi mốc/kích thước suy biến, envelope | ✅ 15 test |
| `test/procedural_frames_check.dart` | rasterize thật, đo tỉ lệ pixel sáng / số màu / hash, phát hiện khung trống và scene "đứng hình" | ✅ 2 test |
| `test/procedural_visual_test.dart` | xuất PNG để xem bằng mắt | ⏭ opt-in |
| `test/procedural_benchmark_test.dart` | bảng thời gian mỗi frame | ⏭ opt-in |
| `test/procedural_profile_test.dart` | tách mesh vs hạt | ⏭ opt-in |

`procedural_frames_check` là bài test quan trọng nhất trong nhóm: một scene
chiếu ra NaN hoặc bị cull sạch vẫn "không ném lỗi", nên `returnsNormally`
không đủ. Bài này đọc pixel thật và đòi mỗi khung phải có chủ thể sáng.

**Vì sao benchmark không nằm trong suite mặc định:** `flutter test` chạy song
song nhiều file; cùng một scene dao động 3–11 ms giữa các lần chạy. Một ngưỡng
thời gian ở đó sẽ fail ngẫu nhiên và làm mọi người bỏ qua cảnh báo. Các bảo
đảm *cấu trúc* (trần hạt, mật độ mesh có chặn) được assert trong
`procedural_gifts_test.dart`, nơi kết quả tất định.

## 6. Giới hạn đã biết

- **Đây là software renderer.** Không có depth buffer thật, không có shadow map,
  không có post-process theo từng pixel. Sắp xếp theo painter's algorithm nên
  hai mesh lồng vào nhau có thể sai thứ tự ở góc nhìn hiếm.
- **Không có GPU shader.** Yêu cầu "fallback khi thiếu GLSL 3.0" của đặc tả
  không áp dụng — không có shader nào để thiếu. Mọi thứ chạy giống nhau trên
  mọi thiết bị.
- **Số FPS thật chưa đo trên Snapdragon 6xx.** Số trong bảng là chi phí *ghi
  lệnh*, không phải thời gian khung trên thiết bị. Cần một buổi đo trên máy
  thật trước khi quảng cáo con số 60 FPS.
- **Chưa có LOD theo RAM thiết bị.** Tier hiện chọn theo kích thước màn hình
  (`PaintedDetail.forSize`), giống mọi cảnh khác trong app. Thêm
  `device_info_plus` là việc của một vòng sau, nếu cần.
- **Chưa nối vào danh mục bán.** Mười code mới chưa có trong `GIFT_SEED` của
  backend. Hiện chúng chỉ hiển thị qua `/dev/gift` preview và qua fallback của
  sáu quà video. Muốn bán thì thêm vào seed — không cần build lại app.

## 7. Phần backend trong đặc tả — đã triển khai

Đặc tả có hai phần. Phần A (**thứ tự xử lý giao dịch quà**) đã được cài đặt
trong `backend/src/services/gifts.ts` và thư mục
`backend/src/services/giftPipeline/`. Xem `03-docs/GIFT_PIPELINE.md` để biết
chi tiết đầy đủ; tóm tắt:

| Đặc tả | Triển khai thật |
|---|---|
| Redis `room_users:{roomId}` | `RoomMembers` trong bộ nhớ, ghi từ mọi đường join/leave (REST + socket) |
| Redis `gift:meta:{giftId}` TTL 10 phút | `TtlStore` + khoá cùng tên |
| Redis `idem:{userId}:{key}` | Máy trạng thái PROCESSING → COMMITTED → SUCCESS/FAILED trong `TtlStore` |
| Redis Lua rate limit | `RateLimiter` vòng đệm cố định — đọc và ghi một bước đồng bộ, nên cũng nguyên tử |
| Redis `combo:{eventId}` | `ComboCounter` khoá theo eventId, có `seen` set |
| Redis `room:recent:{roomId}` | `RecentGifts`, mảng sắp xếp, trần 20 |
| Redis Pub/Sub `gift:{roomId}` | `emitRoom(roomId, 'gift:event', …)` — kênh Socket.IO của phòng |
| Postgres `gift_transactions`, `outbox_events` | Có thật, trong `db/migrations.ts` (schema `2026-11-22-016`) |
| Job đối soát 1 phút | `jobs/giftOutbox.ts`, đăng ký ở `app.ts` |

**Không có Redis.** Backend chỉ có bốn dependency (`express`, `pg`,
`socket.io`, `zod`) và chính sách là không thêm cái thứ năm, nên mọi cấu trúc
Redis được thay bằng bộ nhớ trong tiến trình, giữ nguyên tên khoá và ngữ nghĩa.
Điều này **không** làm yếu tính đúng đắn của tiền: thứ chặn việc trừ tiền hai
lần là **unique index** `gift_transactions(sender_id, idempotency_key)` trong
database, không phải bộ nhớ. Bộ nhớ chỉ làm cho lần replay thường gặp rẻ và trả
`409` sạch sẽ khi một request cùng khoá đang chạy.

Hai thay đổi hành vi so với trước, cả hai đều là sửa lỗi:

- **Quà cho người không ở trong phòng bị từ chối (400) trước khi trừ tiền.**
  Trước đây bất kỳ `receiverId` hợp lệ nào cũng nhận được tiền, kể cả người
  không hề ở trong phòng.
- **Người nhận chỉ được cộng 60% khi là chủ phòng (DJ).** Quà giữa hai người
  xem không còn biến thành kênh chuyển tiền giữa hai tài khoản.

Một thay đổi kèm theo: `gift:event` giờ mang thêm `comboCount`, để app biết
đang ở nhịp combo thứ mấy mà leo thang hiệu ứng — chính là đầu vào của
`Combo.energy()` trong module procedural.

