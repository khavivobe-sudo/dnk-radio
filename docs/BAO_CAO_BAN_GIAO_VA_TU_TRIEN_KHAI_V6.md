# Báo Cáo Bàn Giao & Hướng Dẫn Tự Triển Khai DNK Radio v6.0 (`dnk_universe` Flagship Edition)

---

## 1. Sản phẩm bàn giao trong thư mục `releases/`

| Thành phần | Đường dẫn | Thông số & Bảo mật |
|---|---|---|
| **File APK Android (Hardened)** | `releases/DNK-Radio-v6.0.0-b60-release.apk` | **81.33 MB** · SHA-256: `69007d13b5815e8ea7b9e632c2fd57a7a2066a73e9064b55e5437d6bceeba0cf`<br>Biên dịch qua `tools/build_release_hardened.mjs` (`--release --obfuscate --split-debug-info`, R8 minify + resource shrinking, `applicationId: app.dnkradio`, `minSdk: 24`). Quét binary `libapp.so` + `classes*.dex`: **15 × 18 tệp sạch tuyệt đối**.<br>API mặc định đóng gói sẵn: `https://backend-production-7a865091.up.railway.app` · WS: `wss://backend-production-7a865091.up.railway.app/rt` · Edge: `https://edge.dnkradio.app`. |
| **Gói Mã Nguồn Sạch** | `releases/DNK-Radio-Source-v6.0.0.zip` | Đóng gói bởi `tools/package_source.py` và kiểm định bởi `tools/verify_source_zip.py`. Đã loại bỏ hoàn toàn `.env`, `.keystore`, `key.properties`, `local.properties`, `node_modules`, `build`, bí mật quản trị khỏi `apps/mobile/`. |

> **Lưu ý chữ ký APK**: Vì trong workspace chưa có tệp `apps/mobile/android/key.properties` riêng cho Play Store, Gradle ký bản APK hiện tại bằng debug keystore cục bộ (SHA-1: `EF:DC:B4:4C:6E:A3:F4:39:D8:DE:A8:9A:B3:9E:A1:47:16:36:4C:B9`) — cài đặt trực tiếp trên điện thoại Android qua USB/APK rất tiện. Khi phát hành lên Google Play Store, tạo keystore `.jks` + `apps/mobile/android/key.properties` theo hướng dẫn tại Mục 5 bên dưới.

---

## 2. Kết quả Kiểm định Monorepo (`node tools/ci.mjs` — 8/8 Cổng PASS)

| Cổng CI | Kết quả | Chi tiết |
|---|---|---|
| `security: /security-audit` | **PASS** | `4/4 checks green` (Zero admin footprint mobile, Android 14+/iOS manifests, PostgreSQL RLS, Decree 147 & Zero-Trust) |
| `assets: build-vap-gift` | **PASS** | `49/49` tệp quà tặng trong `gift-assets/` đạt chuẩn ngân sách R2/GPU `< 6 MB` |
| `edge: LiveRoomActor + SFU` | **PASS** | `6 pass` |
| `admin-portal: Zero-Trust` | **PASS** | `3 pass` |
| `mobile: dart analyze` | **PASS** | `0 error, 0 warning` |
| `mobile: flutter test` | **PASS** | `700 pass` (cộng thêm `14 skip` là các test golden/benchmark/video-export có `skip: true` sẵn trước đó; `11/11` trong `test/vap_alpha_gifts_test.dart` PASS) |
| `backend: node --test` | **PASS** | `401 pass, 0 fail` (bao gồm `27` quà tặng, `69` gift asset tiers) |
| `debt: check-todo` | **PASS** | `TODO: 2 total, 2 with owner, 0 without` |

---

## 3. Quà tặng Flagship `DNK Universe` (`dnk_universe` — 2899 💎)

### 3.1. Tài nguyên đa phương tiện & dung lượng thực tế
Tất cả tài nguyên thiết kế độc quyền (`DNK`-only, Safe Zone 9:16 với biên trên 12% / dưới 34% / phải 12% / trái 4% sạch 0% lấn viền, frame `0` và frame `191` `alpha = 0`):

- **Video YYEVA High (`750×1334` visible → `1500×1334` Side-by-Side RGB+Alpha, 24 FPS, 8.0s, `+faststart`)**:
  - `gift-assets/dnk_universe_1080.mp4` & `apps/mobile/assets/gift-video/dnk_universe_1080.mp4`: **`1,586,729 bytes` (`1.51 MB`, mục tiêu `< 3 MB`)**
- **Video YYEVA Mid (`540×960` visible → `1080×960` Side-by-Side, 24 FPS, 8.0s, `+faststart`)**:
  - `gift-assets/dnk_universe_720.mp4` & `apps/mobile/assets/gift-video/dnk_universe_720.mp4`: **`735,479 bytes` (`718.2 KB`, mục tiêu `< 1.5 MB`)**
- **SFX 8.0s (AAC `48 kHz` Stereo ~128 kbps, `-14 LUFS`, 4 hồi khớp timeline `0–2 / 2–4.5 / 4.5–6.5 / 6.5–8s`)**:
  - `gift-assets/dnk_universe.m4a` & `apps/mobile/assets/audio/dnk_universe.m4a`: **`131,544 bytes` (`128.5 KB`)**
- **Badge & Icon dự phòng**:
  - `apps/mobile/assets/gift-video/dnk_universe_badge.png`: **`18,618 bytes` (`18.2 KB`, `< 60 KB`)**
  - `gift-assets/dnk_universe_icon.webp` & `apps/mobile/assets/gift-video/dnk_universe_icon.webp`: **`29,548 bytes` (`28.9 KB`, `256×256`, `< 35 KB`)**
- **4 ảnh Concept Art `768×1376` (`gift-assets/concept/`)**:
  - `dnk_universe_scene1_earth.png` (`820,893 B`), `dnk_universe_scene2_swarm.png` (`749,831 B`), `dnk_universe_scene3_logo.png` (`819,136 B`), `dnk_universe_scene4_finale.png` (`755,727 B`).

### 3.2. Cá nhân hóa `mask_image` / `mask_text` & 3 tầng giảm tải
- **`DnkUniverseMaskSpec`** (`apps/mobile/lib/features/gift/gift_safe_zone.dart`) + **`DnkUniverseMaskOverlay`** (`apps/mobile/lib/features/gift/dnk_universe_mask_overlay.dart`):
  - `mask_image` (avatar người gửi): tâm `(46%, 39%)`, đường kính `144×144 px` trên canvas `750×1334`, hiển thị khung `60–108` (`2.5s–4.5s`).
  - `mask_text` (dải tên `Người gửi → Người nhận`): vùng `y = 740–792 px`, tối đa `580 px` (`<= 88%` khung ngang), hiển thị khung `108–156` (`4.5s–6.5s`).
- **3 chế độ `GiftDegradationMode`**:
  1. **Đầy đủ (`Full`)**: Phát `dnk_universe_1080.mp4` / `dnk_universe_720.mp4` qua fragment shader `shaders/vap_alpha.frag` + SFX `audio/dnk_universe.m4a` + `DnkUniverseMaskOverlay`.
  2. **Mượt (`reduced`)**: `DnkUniverseVectorScene` (60 FPS trong suốt, 0 giải mã video) + `dnk_universe_badge.png` + `DnkUniverseMaskOverlay`.
  3. **Tĩnh (`staticFallback`)**: Thẻ Safe Zone + `dnk_universe_icon.webp` + banner người tặng, 0 giải mã video.

### 3.3. Thay tệp video `.mp4` thật sau này (không cần sửa code)
Khi bạn render video thật từ **Sora / Runway / Kling / After Effects**, chỉ cần chép đè đúng 3 tên file sau (giữ đúng chuẩn 24 FPS 8.0s Side-by-Side RGB+Alpha `+faststart`, frame đầu & cuối `alpha = 0`):
- `gift-assets/dnk_universe_1080.mp4` + `apps/mobile/assets/gift-video/dnk_universe_1080.mp4` (`1500×1334`, `< 3 MB`)
- `gift-assets/dnk_universe_720.mp4` + `apps/mobile/assets/gift-video/dnk_universe_720.mp4` (`1080×960`, `< 1.5 MB`)
- `gift-assets/dnk_universe.m4a` + `apps/mobile/assets/audio/dnk_universe.m4a` (`8.0s`, `48 kHz` stereo AAC)

`backend/src/db/seed.ts` tự đọc kích thước thực tế qua `statGiftAssetBytes()`, nên bạn chỉ cần chạy lại `node .agents/skills/build-vap-gift/scripts/validate-gift-assets.mjs` rồi `node tools/build_release_hardened.mjs --target=apk`.

---

## 4. Hướng dẫn Tự Triển Khai 4 Thành Phần Hạ Tầng

### A. Core Backend (`backend/` — Railway / Docker VPS Node 24+)
1. Yêu cầu **Node.js >= 24** hoặc Docker sử dụng `backend/Dockerfile` (`CMD ["node", "src/main.ts"]`, port `8080`).
2. Cấu hình biến môi trường (tham khảo `backend/.env.example`):
   - `NODE_ENV=production`, `PORT=8080`, `HOST=0.0.0.0`, `TRUST_PROXY=true`
   - `PUBLIC_BASE_URL=https://<domain-backend-cua-ban>`
   - `DB_DRIVER=postgres` & `DATABASE_URL=postgresql://...` (Railway tự cấp khi add plugin PostgreSQL)
   - `JWT_ACCESS_SECRET` & `JWT_REFRESH_SECRET` (tối thiểu 32 ký tự ngẫu nhiên từ `openssl rand -base64 48`)
   - `ADMIN_THUYDUY_PASSWORD` & `ADMIN_CHUBOSUA_PASSWORD` (bắt buộc đổi mật khẩu mạnh tối thiểu 8 ký tự trên production)
   - `ADMIN_PORTAL_JWT_SECRET` & `ADMIN_PORTAL_TOTP_SECRET` (nếu dùng chung auth từ Admin Portal)
   - `CORS_ORIGIN=*` (hoặc danh sách origin frontend cách nhau dấu phẩy)
   - Google OAuth: `GOOGLE_CLIENT_ID` & `GOOGLE_SERVER_CLIENT_ID` (xem thêm `docs/GOOGLE_SIGNIN_SETUP.md`).
3. Cài dependency (chỉ cần cho `pg` nếu chạy PostgreSQL) & khởi chạy:
   ```bash
   cd backend
   npm ci
   npm test       # kiểm tra 401+ tests trước khi deploy
   node src/main.ts
   ```

### B. Supabase PostgreSQL + Cloudflare Edge Backend (`apps/edge-backend/`)
1. **Supabase**: Vào SQL Editor trong Supabase Project, chạy toàn bộ file:
   - `apps/edge-backend/supabase/migrations/20261126000001_v6_superapp_schema_and_rls.sql`
   (Tạo bảng, kích hoạt `ENABLE + FORCE ROW LEVEL SECURITY`, trigger `admin_audit_logs` bất biến).
2. **Cloudflare Dashboard / CLI (`apps/edge-backend/wrangler.jsonc`)**:
   - Tạo R2 bucket `dnk-radio-media` (khớp binding `MEDIA_BUCKET` trong `wrangler.jsonc`).
   - Cập nhật `vars` trong `wrangler.jsonc` theo domain CDN R2 / LL-HLS thực tế của bạn (`R2_PUBLIC_CDN_URL`, `LL_HLS_CDN_BASE_URL`).
   - Nạp toàn bộ bí mật cho Worker bằng `npx wrangler secret put <TEN_BIEN>`:
     - `JWT_MOBILE_SECRET`, `JWT_ADMIN_PORTAL_SECRET`
     - `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_DB_REST_SERVICE_KEY`
     - `UPSTASH_REDIS_REST_URL`, `UPSTASH_REDIS_REST_TOKEN`
     - `CF_CALLS_APP_ID`, `CF_CALLS_APP_SECRET`, `CF_TURN_KEY_ID`, `CF_TURN_API_TOKEN`
     - `R2_ACCOUNT_ID`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `R2_BUCKET_NAME`
     - `CF_ACCESS_TEAM_DOMAIN`, `CF_ACCESS_AUD`
     - *(Tuỳ chọn IAP Production)* `APPLE_ISSUER_ID`, `APPLE_BUNDLE_ID`, `GOOGLE_PLAY_PACKAGE_NAME`
3. Deploy Worker + Durable Object (`LiveRoomActor`):
   ```bash
   cd apps/edge-backend
   npm test
   npx wrangler deploy
   ```

### C. Admin Portal Zero-Trust (`apps/admin-portal/`)
1. Deploy thư mục `apps/admin-portal` lên **Cloudflare Pages** (không cần bước build phức tạp; `functions/_middleware.ts` bảo vệ mọi route).
2. Trong **Cloudflare Zero Trust → Access → Applications**, tạo rule bảo vệ domain Admin Portal (chỉ cho phép email đội vận hành + bắt buộc MFA). Cloudflare Access sẽ chèn header `Cf-Access-Jwt-Assertion` tự động.
3. Không đặt `ALLOW_LOCAL_DEV=true` trên môi trường thật.

---

## 5. Hướng Dẫn Build Lại APK Cho Google Play Store & Bật Google Sign-In

1. **Tạo Release Keystore** (chỉ làm 1 lần và giữ bí mật tuyệt đối, KHÔNG đưa vào Git):
   ```bash
   keytool -genkey -v -keystore dnk-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias dnk
   ```
   Tạo file `apps/mobile/android/key.properties` với 4 trường: `storePassword`, `keyPassword`, `keyAlias=dnk`, `storeFile=<đường_dẫn_dnk-release.jks>`.
2. **Bật Đăng nhập Google** (chi tiết trong `docs/GOOGLE_SIGNIN_SETUP.md`):
   - Lấy SHA-1 từ Play App Signing / keystore của bạn -> tạo **Android OAuth Client ID** (`app.dnkradio`) + **Web Application OAuth Client ID** trên Google Cloud Console.
   - Đặt `GOOGLE_CLIENT_ID` + `GOOGLE_SERVER_CLIENT_ID` trên Railway Backend -> APK đang cài tự tải qua `GET /api/v1/config` mà không bắt buộc build lại.
3. **Biên dịch APK / AAB làm rối mã**:
   ```bash
   node tools/build_release_hardened.mjs --target=apk \
     --api=https://<backend-cua-ban> \
     --ws=wss://<backend-cua-ban>/rt \
     --edge=https://<edge-cua-ban> \
     --google-client-id=<WEB_CLIENT_ID>.apps.googleusercontent.com
   ```
   *(Thay `--target=apk` bằng `--target=appbundle` khi xuất file `.aab` nộp Google Play).*

---

## 6. Cách Test Quà `DNK Universe` Ngay Trên Điện Thoại Android

1. Cài file `releases/DNK-Radio-v6.0.0-b60-release.apk` (hoặc `adb install -r releases/DNK-Radio-v6.0.0-b60-release.apk`).
2. Đăng nhập tài khoản test / user -> vào bất kỳ **Phòng Live** -> bấm biểu tượng **Khay Quà tặng (🎁)**.
3. Chọn tab **Siêu quà** hoặc **Vũ trụ** -> thấy **`DNK Universe` (2899 💎)** với huy hiệu `dnk_universe_badge.png`.
4. Kiểm tra đủ **3 chế độ giảm tải** ngay trên thanh trên của khay quà (**`Hiệu ứng: ... · Đổi`**):
   - **`Đầy đủ (GPU YYEVA)` (`Full`)**: Bấm **`Xem thử`** hoặc gửi tặng -> phát video YYEVA trong suốt 8s (`dnk_universe_720.mp4`), hiển thị `mask_image` avatar tại `2.5–4.5s` và dải tên `mask_text` tại `4.5–6.5s` khớp SFX 8s, hoàn toàn không che khung chat 34% dưới.
   - Bấm **`Đổi`** -> **`Mượt` (`reduced`)**: Chạy cảnh vector 60 FPS xoay sóng âm DNK + badge, 0 giải mã video MP4.
   - Bấm **`Đổi`** -> **`Tĩnh` (`staticFallback`)**: Hiển thị thẻ Safe Zone nhẹ với `dnk_universe_icon.webp`, tiết kiệm pin/RAM tối đa.
