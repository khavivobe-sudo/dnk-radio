# Trạng thái v8.0.0 — báo cáo trung thực

Ngày: 2026-12-01

## Đã hoàn thành và đã kiểm chứng

### 1. Quà tặng video 3D tách nền — 4 quà mới, ĐÃ KIỂM CHỨNG BẰNG MẮT

| Quà | Giá | 1080p | 720p |
|---|---|---|---|
| Hoa Anh Đào Bay (`hoa_anh_dao`) | 3.499 💎 | 292 KB | 167 KB |
| Cầu Vồng Sao (`cau_vong_sao`) | 3.599 💎 | 469 KB | 207 KB |
| Pháo Đăng Trời (`phao_dang`) | 3.699 💎 | 760 KB | 376 KB |
| Đèn Lồng Đêm Trăng (`den_long`) | 3.799 💎 | 690 KB | 380 KB |

Quy trình: vẽ bằng Canvas2D trong Chrome headless → ffmpeg nén H.264 split-alpha
`[RGB | Alpha]` side-by-side, 24 FPS, `yuv420p`, `+faststart`, trong Safe Zone.

**Đã tự xem từng khung hình và sửa 5 lỗi render thật:**
1. `phao_dang` — quầng sáng bán kính 300u phủ kín Safe Zone thành khối cam đặc.
   Sửa: bỏ quầng lớn, halo đèn co còn 1,55×.
2. `cau_vong_sao` — cùng lỗi, một `glow()` khổng lồ thành đĩa xanh phẳng.
   Sửa: bỏ, thêm dải cầu vồng nét đặc bên dưới các điểm sáng.
3. `den_long` — "mây" là 5 elip trắng đục như đĩa bay. Thử 3 cách (gradient
   tròn, gradient elip co giãn, blob chồng) đều để lại viền cứng → **bỏ mây**,
   đèn lồng + trăng đủ sức chở bố cục.
4. `hoa_anh_dao` — `globalCompositeOperation = 'destination-out'` để khoét khía
   cánh hoa, nhưng toán tử đó xoá trên TOÀN canvas nên mỗi cánh khoét thủng các
   cánh đã vẽ. Sửa: vẽ khía vào chính path.
5. `cau_vong_sao` — bố cục dồn lên trên, 60% khung trống. Sửa: hạ cung xuống
   giữa Safe Zone.

Đã wire đầy đủ: seed backend (34 quà), `/config`, `kBundledVapAssetPaths`,
4 icon vector mới trong `gift_icons.dart`, test counts.

### 2. Tab Cộng đồng kiểu Instagram — CODE XONG, CHƯA KIỂM CHỨNG ĐƯỢC

Đã viết `apps/mobile/lib/features/social/community_tab_page.dart`:
- Story rail trên cùng (tái dùng `StoriesRail` đã có)
- 3 segment: Khám phá / Đang theo dõi / Nhóm
- Lưới ảnh so le `IgPostGrid`, double-tap like có sẵn
- Nhóm cộng đồng chuyển vào segment thứ 3 (thêm `embedded` mode cho
  `CommunitiesPage` để không lồng Scaffold)

Backend đã có sẵn toàn bộ API Instagram: `/stories`, `/explore`, `/hashtags`,
`/posts/:id/save`, `/me/saved`, `/me/archive`, `/comments/:id/like`.

**Lỗi chưa giải quyết:** khi tab Cộng đồng render trong Chrome, console báo
`TypeError: Instance of 'minified:tX': type 'minified:tX' is not a subtype of
type 'minified:aD'` và vùng lưới để trống.

Đã loại trừ:
- Không phải lồng scroll view (đã sửa, vẫn lỗi)
- Không phải `TrendingTopicsRail` (đã đổi sang `TrendingVibeStrip`, vẫn lỗi)
- Không phải API (tất cả trả 200)
- Không phải trùng class `Room` (chỉ có 1 định nghĩa)

Chưa xác định được vì bản web release bị minify, còn bản profile/debug không
giữ được thông tin kiểu. Cần một buổi debug riêng với `flutter run -d chrome`
để đọc stack trace đầy đủ.

### 3. Google OAuth — BACKEND ĐÃ HOÀN CHỈNH, THIẾU CLIENT ID

Đã có sẵn và đã kiểm tra code:
- `backend/src/lib/googleIdToken.ts` — verify RS256 qua Google JWKS, kiểm tra
  `iss`, `aud`/`azp`, `exp`, có cache key và refresh khi `kid` lạ
- `backend/src/services/auth.ts::loginWithGoogle` — tạo/liên kết user, phát
  session đầy đủ
- `POST /api/v1/auth/google` route
- `GET /config` trả `googleClientId` để APK đang cài bật được Google login mà
  không cần build lại
- Mobile: `api_client.loginWithGoogle()` + `google_sign_in` plugin đã có

**Việc còn lại (cần bạn):** tạo OAuth Client ID trên Google Cloud Console rồi
đặt vào env:
```
GOOGLE_CLIENT_ID=<web-client-id>,<android-client-id>
GOOGLE_SERVER_CLIENT_ID=<web-client-id>
```
Tôi không thể tạo credential Google Cloud thay bạn.

### 4. Sửa lỗi layout nhìn thấy bằng mắt (từ lần chạy web trước)

- `app_nav_bar.dart` — FAB "go live" đè lên icon tab "Cộng đồng". Nguyên nhân:
  5 tab chia 2|3 nhưng FAB đặt ở `Center` (50%) trong khi khoảng trống thật ở
  40%. Đã tính lại vị trí FAB theo đúng khoảng trống được reserve.
- `garden_scene.dart` — mặt trăng trong header profile đè lên tên hiển thị.
  Nguyên nhân: `moonCenter.y = h * 0.18` tính từ đỉnh scene 318px, rơi đúng
  vùng tên. Đã dồn quỹ đạo trăng vào góc trên-trái.

### 5. Dọn dẹp

- `social_communities` feature flag: mặc định `false` → `true`. Comment cũ ghi
  "endpoints may not be deployed yet" — đã lỗi thời, endpoint đã ship và tab
  Cộng đồng là 1 trong 5 tab chính.

## Test

- Backend: **430/430** pass
- Mobile: **724/724** pass (14 skip)
- `flutter analyze`: sạch