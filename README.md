# DNK Radio — Bàn giao dự án

Cập nhật: 2026-12-03

Ứng dụng nghe nhạc trực tuyến + phòng live tương tác, gồm backend Node.js,
app Flutter (Android + web), và portal quản trị.

---

## Đang chạy ở đâu

| | |
|---|---|
| **App (bản chạy được ngay)** | https://dnk-api-production.up.railway.app |
| **Mã nguồn** | https://github.com/khavivobe-sudo/dnk-radio |
| **Tài khoản admin** | xem `ADMIN-CREDENTIALS.txt` |
| **APK** | `builds/v7.1.2-2026-12-03/dnk-radio-7.1.2-universal.apk` |

---

## Thư mục này có gì

```
G:\My Drive\DNK-Radio\
├── source\                    Mã nguồn đầy đủ (git repo, 13 commit)
│   ├── backend\               API Node.js + Socket.IO + PostgreSQL
│   ├── apps\mobile\            App Flutter (Android + web)
│   ├── apps\edge-backend\      Cloudflare Worker (chưa dùng)
│   ├── apps\admin-portal\      Portal quản trị
│   ├── web-dist\               Bản build web đã publish (Docker đọc từ đây)
│   ├── gift-assets\            60 video quà MP4 (tách alpha)
│   ├── docs\                   Tài liệu kỹ thuật
│   ├── tools\                  Script tiện ích
│   ├── Dockerfile              Build production
│   └── railway.json            Cấu hình deploy
├── builds\
│   ├── v7.1.0-2026-12-02\      Bản giao ban đầu (3 APK + source zip)
│   └── v7.1.2-2026-12-03\      Bản mới nhất (APK + source zip)
├── gift-renders\               Video quà đã render + preview PNG
├── screenshots\                Ảnh chụp app đang chạy
├── PRODUCTION.md               Runbook vận hành production
└── ADMIN-CREDENTIALS.txt       Mật khẩu admin (KHÔNG commit, KHÔNG chia sẻ)
```

---

## Đọc gì trước

Thứ tự đề nghị cho người mới nhận dự án:

1. **`PRODUCTION.md`** — app đang chạy thế nào, cách cập nhật, giới hạn hiện tại
2. **`docs/BAO_CAO_KHAC_PHUC.md`** — các lỗi đã tìm ra và cách sửa, kèm nguyên nhân gốc
3. **`docs/ARCHITECTURE.md`** — kiến trúc 4 tầng của hệ thống
4. **`docs/DEPLOY_RAILWAY.md`** — deploy lại từ đầu nếu cần

---

## Công nghệ

| Tầng | Công nghệ |
|---|---|
| Backend | Node.js 24+, Express 5, Socket.IO 4, TypeScript (chạy trực tiếp, không build) |
| Database | PostgreSQL (production) / SQLite (test) |
| App | Flutter 3.47, Dart 3.13 |
| Realtime | WebRTC + Socket.IO |
| Deploy | Docker, Railway |

---

## Chạy local

**Quan trọng:** không chạy trực tiếp trên Google Drive. Filesystem cloud không hỗ
trợ `npm install` (atomic rename thất bại, `node_modules` hỏng).

```powershell
# 1. Copy sang ổ local
robocopy "G:\My Drive\DNK-Radio\source" D:\dnk-build\work /E

# 2. Backend
cd D:\dnk-build\work\backend
npm install
npm test                    # 41 file test, chạy mỗi file một process
node src/main.ts            # http://127.0.0.1:3000

# 3. App (web)
cd D:\dnk-build\work\apps\mobile
flutter pub get
flutter build web --release --no-web-resources-cdn
flutter test                # 732 test

# 4. App (Android)
flutter build apk --release
```

---

## Test

| Bộ | Số lượng | Cách chạy |
|---|---|---|
| Backend | 41 file / 436 test | `npm test` (mỗi file một process) |
| Mobile | 732 test, 14 skip | `flutter test` |
| Analyze | 0 error, 0 warning | `flutter analyze` |
| Security audit | 4/4 pass | `node .agents/skills/security-audit/scripts/security-audit.mjs` |

**Lưu ý:** backend phải chạy `test/run-all.mjs` (mỗi file một process riêng), không
dùng `node --test test/*.test.ts`. Lý do: mỗi file khởi động server riêng và ghi
`process.env`, nên chạy chung một process sẽ rò rỉ state giữa các file — test pass
riêng lẻ nhưng fail khi chạy cả bộ.

---

## Bảo mật

Đã cài và kiểm chứng trên production:

- Content-Security-Policy (không dùng `unsafe-inline`, script tách file riêng)
- X-Frame-Options: DENY (chống clickjacking)
- Strict-Transport-Security (bắt buộc HTTPS)
- X-Content-Type-Options: nosniff
- Referrer-Policy: strict-origin-when-cross-origin
- Permissions-Policy: chặn camera/vị trí, chỉ cho micro
- X-Powered-By đã xoá

Server **từ chối khởi động** nếu thiếu JWT secret hoặc bật dev-login ở production.

---

## Giới hạn cần biết

**Railway trial còn ~$4, hết khoảng 21/12/2026.** Hết credit là app dừng.

Muốn chạy tiếp:
- Nâng Hobby $5/tháng (chạy 24/7)
- Hoặc về free tier: ngủ sau 5 phút không request, người đầu tiên chờ ~10 giây

**Có 2 PostgreSQL** trong project Railway, 1 cái thừa — nên xoá bớt.

---

## Việc chưa làm được

| Việc | Lý do |
|---|---|
| Test trên máy thật | Không có thiết bị. Spec cần 5 dòng máy (Pixel/Samsung/Xiaomi/OPPO/iPhone) |
| Google OAuth | Cần Client ID từ Google Cloud Console. Có script `tools/setup_google_signin.mjs` |
| RTC provider (Agora/LiveKit) | Quyết định kiến trúc + chi phí, cần chọn nhà cung cấp |
| Multi-CDN, AWS Hà Nội | Thay đổi hạ tầng, cần tài khoản cloud |
| Sentry / Grafana | Cần tài khoản dịch vụ |

Chi tiết ở `docs/BAO_CAO_KHAC_PHUC.md` mục 10.

---

## Quan trọng — APK phải trỏ đúng server

APK được build với URL server nhúng sẵn lúc compile:

```powershell
flutter build apk --release \
  --dart-define=BASE_API_URL=https://dnk-api-production.up.railway.app \
  --dart-define=WS_URL=wss://dnk-api-production.up.railway.app/rt
```

**Nếu quên hai `--dart-define` này**, APK sẽ dùng mặc định `http://localhost:8080`
— nghĩa là app tìm server trên chính điện thoại, và luôn báo "không kết nối được".
Đây chính là lỗi ở bản APK đầu tiên của bản giao này.

Kiểm tra APK có đúng URL hay không:

```powershell
# mở APK, tìm libapp.so, đọc chuỗi ASCII
# PHẢI thấy railway.app
```

### Đổi server không cần build lại

App có sẵn cài đặt server ẩn: **giữ ngón tay 2.5 giây vào dòng số version**
ở màn hình đăng nhập. Nhập URL mới, lưu lại, không cần cài lại APK.

Hữu ích khi:
- Chuyển từ Railway sang VPS riêng
- Test trên máy chủ LAN
- Railway hết credit, dựng server khác

Cài đặt được lưu vào storage — **lần sau build lại APK vẫn giữ URL cũ đã lưu**
trên máy đó. Nếu app vẫn báo lỗi sau khi cài APK mới, mở cài đặt server này ra
kiểm tra.
