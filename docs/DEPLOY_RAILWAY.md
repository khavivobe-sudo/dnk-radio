# Deploy Railway — hướng dẫn từng bước + bảo mật

Cập nhật: 2026-12-03

---

## Phần 0 — Những gì tôi đã làm sẵn

Bạn chỉ cần bấm, không cần sửa code:

| Việc | File | Trạng thái |
|---|---|---|
| Dockerfile production (non-root, healthcheck, dumb-init) | `Dockerfile` (repo root) | ✅ |
| Loại secrets khỏi image layer | `.dockerignore` | ✅ |
| Railway config (healthcheck, restart policy) | `railway.json` | ✅ |
| **Security headers** (CSP, HSTS, X-Frame-Options…) | `backend/src/middleware/securityHeaders.ts` | ✅ **mới** |
| Tắt `X-Powered-By` | `backend/src/app.ts` | ✅ |
| Prod guard: JWT secret bắt buộc | `backend/src/config.ts` | ✅ có sẵn |
| Prod guard: chặn `ENABLE_DEV_LOGIN` | `backend/src/config.ts` | ✅ có sẵn |
| Upload sniff magic bytes (chống giả mạo extension) | `backend/src/services/media.ts` | ✅ có sẵn |
| Không có SVG (chống XSS) | — | ✅ có sẵn |
| SQL injection: `orderBy` là hằng số, không phải input | `socialCommunities.ts` | ✅ đã kiểm chứng |
| Weighted rate limit (token bucket cho reads) | `backend/src/lib/tokenBucket.ts` | ✅ |

**Đã kiểm chứng bằng test thật**, không phải tự khai:

```
X-Frame-Options            => OK
X-Content-Type-Options     => OK
Referrer-Policy            => OK
Permissions-Policy         => OK
Content-Security-Policy    => OK
Cross-Origin-Opener-Policy => OK
Cross-Origin-Resource-Policy => OK
X-Powered-By               => removed
```

---

## Phần 1 — Chuẩn bị (10 phút)

### 1.1 Đưa source lên GitHub

Railway deploy từ GitHub repo. Nếu chưa có:

```powershell
cd "G:\My Drive\DNK-Radio\source"

# Tạo repo trên github.com/new trước, rồi:
git remote add origin https://github.com/<tên-bạn>/dnk-radio.git
git branch -M main
git push -u origin main
```

**Kiểm tra trước khi push** — những file này KHÔNG được có trong repo:
```powershell
git status --short | Select-String "\.env|\.jks|key\.properties|node_modules"
```
Nếu thấy `.env` → dừng lại, thêm vào `.gitignore` rồi mới push.

### 1.2 Build web app (Dockerfile cần)

```powershell
cd "G:\My Drive\DNK-Radio\source\apps\mobile"
flutter build web --release --dart-define=BASE_API_URL=same-origin --dart-define=WS_URL=same-origin
```

Kết quả ở `apps/mobile/build/web/` — Dockerfile COPY thư mục này vào image.

**Lưu ý:** `build/` thường bị `.gitignore`. Railway cần nó trong repo, nên phải
force-add:
```powershell
cd "G:\My Drive\DNK-Radio\source"
git add -f apps/mobile/build/web
git commit -m "build: web bundle for deployment"
git push
```

*Cách khác (sạch hơn):* dùng Railway build step. Nhưng container đã có Flutter SDK
sẽ nặng ~2GB, vượt free tier. Build sẵn là lựa chọn đúng.

---

## Phần 2 — Tạo Railway project (5 phút)

### 2.1 Đăng ký & xác minh

1. https://railway.app → `Login with GitHub`
2. Xác minh tài khoản bằng thẻ (Railway chống spam, không trừ tiền nếu dùng free tier)
3. Free: **$5 credit/tháng**, đủ cho app nhỏ

### 2.2 Tạo PostgreSQL

1. `New Project` → `Empty Project`
2. Trong project: `+ New` → `Database` → `Add PostgreSQL`
3. Railway tự tạo `DATABASE_URL`

### 2.3 Deploy backend

1. `+ New` → `GitHub Repo` → chọn repo vừa push
2. Railway đọc `railway.json` + `Dockerfile` ở root → tự build
3. **Không đặt Root Directory** (để trống = repo root, vì Dockerfile cần cả
   `apps/mobile/build/web` và `gift-assets/`)

### 2.4 Thêm biến môi trường

Vào service backend → tab `Variables` → `Raw Editor`, dán:

```env
NODE_ENV=production
PORT=8080
HOST=0.0.0.0

# Database — Railway tự inject, giữ nguyên ${{...}}
DB_DRIVER=postgres
DATABASE_URL=${{Postgres.DATABASE_URL}}

# ===== BẢO MẬT — BẮT BUỘC ĐỔI =====
# Sinh bằng: node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
JWT_ACCESS_SECRET=<DÁN-CHUỖI-64-KÝ-TỰ-Ở-ĐÂY>
JWT_REFRESH_SECRET=<DÁN-CHUỖI-64-KÝ-TỰ-KHÁC-Ở-ĐÂY>

ADMIN_THUYDUY_PASSWORD=<MẬT-KHẨU-MẠNH-TỰ-ĐẶT>
ADMIN_CHUBOSUA_PASSWORD=<MẬT-KHẨU-MẠNH-TỰ-ĐẶT>

# ===== KHÔNG BAO GIỜ BẬT Ở PRODUCTION =====
ENABLE_DEV_LOGIN=false
OTP_DEV_MODE=false

# ===== CORS — đổi sau khi có domain =====
CORS_ORIGIN=https://<tên-app>.up.railway.app

# ===== Static assets =====
SERVE_WEB=true
SERVE_WEB_DIR=/app/web
GIFT_ASSETS_DIR=/app/gift-assets

# ===== Rate limit thực tế (không phải 100000 như dev) =====
RATE_LIMIT_RPM=120
RATE_LIMIT_AUTH_RPM=10
RATE_LIMIT_LOGIN_RPM=30
RATE_LIMIT_WRITE_RPM=60
RATE_LIMIT_CHAT_RPM=120

# ===== Google OAuth (tuỳ chọn) =====
GOOGLE_CLIENT_ID=
GOOGLE_SERVER_CLIENT_ID=
```

### 2.5 Tạo domain

`Settings` → `Networking` → `Generate Domain`

Được URL như `https://dnk-radio-production-xxxx.up.railway.app`.

**Quay lại sửa `CORS_ORIGIN`** thành URL đó, rồi `Redeploy`.

---

## Phần 3 — Kiểm chứng (5 phút)

```powershell
$url = "https://<tên-app>.up.railway.app"

# 1. Health
Invoke-RestMethod "$url/api/v1/health"

# 2. Security headers — PHẢI thấy đủ
$r = Invoke-WebRequest "$url/api/v1/health" -UseBasicParsing
$r.Headers.Keys | Where-Object { $_ -match 'Frame|Content-Type-Options|Referrer|Permissions|Content-Security' }

# 3. X-Powered-By KHÔNG được xuất hiện
$r.Headers['X-Powered-By']   # phải rỗng

# 4. Web app load
Invoke-WebRequest "$url/" -UseBasicParsing | Select-Object StatusCode

# 5. Dev-login phải bị chặn (đây là test bảo mật quan trọng nhất)
try {
  Invoke-RestMethod "$url/api/v1/auth/dev-login" -Method Post -Body '{"email":"hacker@test.com","displayName":"H"}' -ContentType 'application/json'
  Write-Output "NGUY HIỂM: dev-login vẫn mở!"
} catch {
  Write-Output "TỐT: dev-login bị chặn ($($_.Exception.Response.StatusCode.value__))"
}

# 6. Đăng nhập admin
$body = @{ username='chubosua'; password='<mật-khẩu-bạn-đặt>' } | ConvertTo-Json
Invoke-RestMethod "$url/api/v1/auth/admin/login" -Method Post -Body $body -ContentType 'application/json'
```

---

## Phần 4 — Bảo mật: những gì đã bảo vệ và những gì bạn phải tự làm

### 4.1 Đã bảo vệ (code level, đã test)

| Tấn công | Phòng thủ |
|---|---|
| Clickjacking (lừa bấm nút ẩn) | `X-Frame-Options: DENY` + `frame-ancestors 'none'` |
| Chèn script qua upload | Sniff magic bytes, không nhận SVG, `nosniff` |
| MIME confusion | `X-Content-Type-Options: nosniff` |
| Rò rỉ referrer (lộ room id) | `strict-origin-when-cross-origin` |
| Dò version framework | `X-Powered-By` đã xoá |
| Đọc camera/vị trí | `Permissions-Policy` chặn hết trừ micro |
| SQL injection qua sort | `orderBy` là hằng số viết cứng, không nhận input |
| Brute force login | Sliding window 10/phút cho auth |
| Spam/scrape feed | Token bucket theo tài khoản |
| Trừ tiền 2 lần | Idempotency key UNIQUE + double-entry ledger |
| Ghi đè quyền qua API | Auth middleware kiểm `role` phía server, không tin client |
| JWT secret yếu | Server **từ chối khởi động** ở prod nếu thiếu |
| Dev-login lọt lên prod | Server **từ chối khởi động** nếu `ENABLE_DEV_LOGIN=true` |
| Session bị đánh cắp | Revoke được ngay, access token check theo refresh family |

### 4.2 Bạn PHẢI tự làm

| Việc | Tại sao | Cách |
|---|---|---|
| **Đổi 2 JWT secret** | Nếu dùng secret mẫu, ai biết cũng giả được token | `node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"` |
| **Đổi mật khẩu admin** | Mật khẩu mẫu nằm trong tài liệu công khai | Tự đặt, lưu vào password manager |
| **`ENABLE_DEV_LOGIN=false`** | Để `true` = ai cũng tạo tài khoản được, bỏ qua mọi kiểm soát | Đã set trong danh sách trên |
| **`CORS_ORIGIN` = domain thật** | Để `*` cho phép mọi website gọi API thay người dùng | Đổi sau khi có domain |
| **Bật HTTPS** | Railway tự bật, nhưng phải verify | Đã có HSTS header |
| **Backup database** | Railway free không tự backup | Vào PostgreSQL service → `Backups`, hoặc `pg_dump` định kỳ |

### 4.3 Nên làm sau (khi có người dùng thật)

- [ ] **Cloudflare** trước Railway: chặn DDoS, ẩn IP origin
- [ ] **Sentry**: bắt crash và lỗi runtime
- [ ] **Rate limit theo IP** ở tầng Cloudflare (không chỉ theo account)
- [ ] **2FA** cho admin (code đã có `twoFactor.ts`, cần bật)
- [ ] **Audit log** review định kỳ (đã có `services/audit.ts`)
- [ ] Đọc `docs/BAO_CAO_KHAC_PHUC.md` mục 10 — những gì chưa làm được

---

## Phần 5 — Chi phí thật

| | Free tier | Khi đông người |
|---|---|---|
| Railway credit | $5/tháng | ~$5–20/tháng tuỳ RAM |
| PostgreSQL | trong $5 | $5/tháng |
| Domain | 0 | ~250k/năm |
| Cloudflare | 0 | 0 (free plan đủ) |
| **Tổng** | **0đ** | **~150–600k/tháng** |

Free tier ngủ sau 5 phút không request. Người đầu tiên vào sau đó chờ ~10 giây.
Muốn tránh: gói Hobby $5/tháng chạy liên tục.

---

## Phần 6 — Khi có sự cố

```powershell
# Xem log
railway logs

# Restart
railway service restart

# Kiểm tra biến môi trường đã đúng
railway variables
```

Hoặc vào dashboard Railway → service → tab `Logs` / `Deployments`.

**Lỗi thường gặp:**

| Triệu chứng | Nguyên nhân | Sửa |
|---|---|---|
| Build fail "COPY failed: apps/mobile/build/web not found" | Chưa build web hoặc chưa git add -f | Build lại, `git add -f`, push |
| App 502 | Container crash khi boot | Xem log, thường thiếu JWT secret |
| Web load nhưng API fail | `CORS_ORIGIN` sai | Đổi thành domain Railway |
| Mất dữ liệu sau redeploy | Đang dùng SQLite | Đổi sang `DB_DRIVER=postgres` |
| "ENABLE_DEV_LOGIN must be false" | Đặt `true` ở prod | Đặt `false` |