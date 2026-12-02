# Quy chuẩn Kiến trúc & Asset Pipeline Quà tặng Livestream DNK Radio (YYEVA / Alpha-MP4 / Safe Zone 9:16)

Tài liệu kỹ thuật chính thức cho **Mobile Engineers** và **Motion Designers (After Effects / Blender)** nhằm đảm bảo mọi quà tặng livestream trên DNK Radio đạt độ mượt, trong suốt sắc nét và khả năng chống tràn RAM (OOM) tương đương **TikTok LIVE** và **Bigo Live**.

---

## 1. Kiến trúc Phân tầng Quà tặng (`Virtual Gift Ladder`)

Không sử dụng **GIF** (chỉ 256 màu, viền răng cưa, không âm thanh), **MP4 thông thường** (nền đen che kín phòng Live) hay **Lottie** cho quà 3D/hạt dày đặc. DNK Radio vận hành mô hình **3 Tầng Quà tặng** trên định dạng **Alpha-Separated MP4 (chuẩn YYEVA)** kết hợp dự phòng 60 FPS GPU Vector:

| Phân tầng (`GiftLadderTier`) | Rarity DB | Thời lượng & FPS chuẩn | Kích thước khung vẽ (`Canvas`) | Mục tiêu dung lượng | Kênh phát (`TieredGiftQueueController`) |
|---|---|---|---|---|---|
| **Quà nhỏ (`small`)** | `common` / `rare` | `3.0–4.5s` @ **`24 fps`** | `512×512` hoặc `750×750` (ghép đôi `1024×512` / `1500×750`) | **`< 500 KB`** (trần `< 1 MB`) | **Kênh nhẹ**: Gom thành **Combo Banner trượt ngang (`×2, ×10, ×99`)**; tự lược bỏ (drop) hoạt ảnh phụ nếu phòng ngập burst (`> 6/giây`), không chặn hàng đợi siêu quà. |
| **Quà trung (`medium`)** | `epic` | `5.0–6.0s` @ **`24 fps`** | `750×1334` high (`1500×1334`) / `540×960` mid (`1080×960`) | **`< 1.5 MB`** | **Hàng đợi tuần tự (`Serial Queue`)**: `giftQueue` + cờ `isPlaying`, chỉ 1 Player chạy cùng lúc. |
| **Quà lớn / Siêu quà (`luxury`)** | `legendary` | `6.5–8.5s` @ **`24 fps`** (tránh 60 fps) | `750×1334` high (`1500×1334`) / `540×960` mid (`1080×960`) | **`< 2–3 MB`** (trần kỹ thuật `6 MB`) | **Hàng đợi tuần tự ưu tiên cao nhất**: Chèn `mask_text` / `mask_image` động + gọi `clear()` giải phóng bộ nhớ trước khi `playNext()`. |

---

## 2. Vùng An Toàn Livestream Dọc 9:16 (`LivestreamSafeZone`)

Trên khung dọc `9:16` (`1080×1920` hoặc `750×1334`), **toàn bộ chủ thể chính** (nhân vật, lâu đài, siêu xe, du thuyền, rồng, nhẫn kim cương, dải tên `mask_text` / ảnh đại diện `mask_image`) bắt buộc nằm trọn trong **Vùng An Toàn (`x ∈ [4% .. 88%]`, `y ∈ [12% .. 66%]`)**:

- **Chừa mép trên `12%`** (`~230 px` trên `1080×1920`): Thanh thông tin DJ chủ phòng & số người nghe.
- **Chừa mép dưới `34%`** (`32%–36%`, từ mốc `~1267 px` trở xuống trên `1080×1920`): Khung bình luận, nút tương tác & khay chọn quà.
- **Chừa mép phải `12%`** (`~130 px` trên `1080×1920`): Cột tim bay & nút chức năng bên phải.
- **Hạt/ánh sáng phụ**: Được phép lan mềm ra gần viền nhưng phải giảm alpha mượt về `0`, và **khung hình cuối (`t = 1.0`) phải về trong suốt hoàn toàn `alpha = 0`**.

---

## 3. Lệnh FFmpeg Xuất Chuẩn Alpha-Separated MP4 (`YYEVA Side-by-Side`)

Khi Designer xuất chuỗi ảnh PNG RGBA trong suốt (`frame_%04d.png`) hoặc `.mov` ProRes 4444 giữ kênh Alpha từ **After Effects / Blender** ở tốc độ **`24 fps`**:

### 3.1. Tách RGB (trái) + Alpha Mask xám (phải) cho DNK Radio (`WebRTC-safe detached audio`)
```bash
ffmpeg -y -framerate 24 -i frames/frame_%04d.png \
  -filter_complex \
  "[0:v]format=rgba,scale=750:1334:flags=lanczos,setsar=1,split=2[rgb_in][a_in]; \
   [rgb_in]format=rgb24[rgb]; \
   [a_in]alphaextract,format=rgb24[alp]; \
   [rgb][alp]hstack=inputs=2:shortest=1,scale=trunc(iw/2)*2:trunc(ih/2)*2[out]" \
  -map "[out]" -c:v libx264 -preset medium -crf 24 \
  -pix_fmt yuv420p -movflags +faststart -an \
  output_1080.mp4
```

### 3.2. Biến thể kèm Audio AAC nhúng (nếu xuất cho player độc lập ngoài WebRTC)
```bash
ffmpeg -y -framerate 24 -i frames/frame_%04d.png -i soundtrack.wav \
  -filter_complex \
  "[0:v]format=rgba,scale=750:1334:flags=lanczos,setsar=1,split=2[rgb_in][a_in]; \
   [rgb_in]format=rgb24[rgb]; \
   [a_in]alphaextract,format=rgb24[alp]; \
   [rgb][alp]hstack=inputs=2:shortest=1,scale=trunc(iw/2)*2:trunc(ih/2)*2[out]" \
  -map "[out]" -map 1:a:0 -c:v libx264 -preset medium -crf 24 \
  -pix_fmt yuv420p -c:a aac -b:a 96k -shortest -movflags +faststart \
  output_with_audio.mp4
```

---

## 4. Kịch bản Chuyển động 3 Giai đoạn (`3-Act Motion Choreography`)

Mọi siêu quà trong DNK Radio (`tools/render_yyeva_gifts.mjs`) đều tuân thủ nhịp 3 hồi:
1. **Mở đầu thu hút (`0% → 22%`)**: Hiệu ứng vào cảnh giàu động năng (`easeOutBack` / `easeOutCubic`), dải sáng dẫn mắt vào trung tâm Safe Zone (`46%`, `39%`), phát nốt nhạc mở đầu đồng bộ mốc `startsAtMs`.
2. **Cao trào chính (`22% → 86%`)**: Chủ thể 3D/Vector hiển thị sắc nét nhất trong Safe Zone (xe drift laser, lâu đài pha lê mở cổng, rồng cuộn ngọc, nhẫn xoay bung cánh hoa) cùng lớp **`mask_image` (avatar người tặng)** + **`mask_text` (tên người tặng/nhận)** lơ lửng ngay rìa dưới Safe Zone (`bottom: 34% + 10px`).
3. **Kết thúc tan biến sạch sẽ (`86% → 100%`)**: Toàn bộ chủ thể & hạt giảm opacity mượt về `0.0` trước khung cuối → gọi `onFinished() → clear()` (giải phóng `VideoPlayerController` & surface GPU) → gọi `playNext()`.

---

## 5. Checklist Kiểm thử QA Trước Khi Đẩy Lên Cloudflare R2

- [ ] **Đúng kích thước pixel chẵn & `yuv420p` + `setsar=1` + `24 fps`** (kiểm tra bằng `ffprobe`).
- [ ] **Dung lượng đạt chuẩn tầng**: Small `< 500 KB`, Medium `< 1.5 MB`, Luxury `< 2.5 MB` (chạy `node .agents/skills/build-vap-gift/scripts/validate-gift-assets.mjs`).
- [ ] **Kiểm thử trên cả nền TỐI (`#0B0714`) và nền SÁNG (`#F5F2FF`)**: Không có viền đen (black fringing) hay khung chữ nhật mờ xung quanh chủ thể.
- [ ] **Kiểm thử Vùng An Toàn 9:16**: Chủ thể và `mask_text` không bị che bởi thanh DJ trên (`12%`), khung chat dưới (`34%`) hay cột tim bên phải (`12%`).
- [ ] **Kiểm thử Chống OOM (Spam 30 quà liên tiếp)**: Quà nhỏ gom combo `×30` mượt không tụt FPS; quà lớn phát tuần tự 1-kế-1, RAM ổn định sau `clear()`.

---

## 6. Thay thế tệp thật cho `dnk_universe` (Drop-in Zero-Code-Edit)

Kiến trúc `dnk_universe` (2899 💎, `8.0s @ 24 FPS = 192 frames`) đã được gắn sẵn:
- **`mask_image` (avatar người gửi)**: tâm `(46%, 39%)`, đường kính `144×144 px` trên canvas chuẩn `750×1334`, xuất hiện khung `60–108` (`2.5s–4.5s`).
- **`mask_text` (dải tên người gửi → nhận)**: vùng `y = 740–792 px`, rộng tối đa `580 px`, xuất hiện khung `108–156` (`4.5s–6.5s`).
- **3 chế độ `GiftDegradationMode`**: `Full` (shader YYEVA MP4), `Mượt` (`DnkUniverseVectorScene` 60 FPS + `dnk_universe_badge.png`), `Tĩnh` (`dnk_universe_icon.webp` + combo badge).

Khi có tệp render thật từ **Sora / Runway / Kling / After Effects**, chỉ cần ghi đè đúng tên tệp (không cần sửa 1 dòng code Dart/TypeScript nào — `backend/src/db/seed.ts` tự đọc dung lượng byte thực tế qua `statGiftAssetBytes`):
1. `gift-assets/dnk_universe_1080.mp4` & `apps/mobile/assets/gift-video/dnk_universe_1080.mp4` (Split-Alpha `1500×1334`, `< 3 MB`, `+faststart`, frame 0 & 191 `alpha = 0`).
2. `gift-assets/dnk_universe_720.mp4` & `apps/mobile/assets/gift-video/dnk_universe_720.mp4` (Split-Alpha `1080×960`, `< 1.5 MB`, `+faststart`).
3. `gift-assets/dnk_universe.m4a` & `apps/mobile/assets/audio/dnk_universe.m4a` (`48 kHz` stereo AAC ~128 kbps, `-14 LUFS`, đúng `8.0s`).
4. Chạy `node .agents/skills/build-vap-gift/scripts/validate-gift-assets.mjs` và `node tools/ci.mjs`.
