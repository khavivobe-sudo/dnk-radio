# Đưa DNK Radio lên public — hướng dẫn đầy đủ

Cập nhật: 2026-12-03

---

## Cách 1 — Cloudflare Tunnel (MIỄN PHÍ, chạy ngay được, KHÔNG cần thẻ)

Đây là cách tôi đã dựng cho bạn. Không cần tài khoản, không cần thẻ tín dụng,
không giới hạn thời gian thử.

### Chạy

```powershell
# 1. Backend phải đang chạy ở cổng 3000
cd D:\dnk-build\work\backend
node src/main.ts

# 2. Terminal khác: mở tunnel
C:\Users\dunuk\cloudflared.exe tunnel --url http://127.0.0.1:3000
```

Output sẽ in ra một dòng:

```
|  https://<tên-ngẫu-nhiên>.trycloudflare.com  |
```

Đó là URL public của bạn. Chia sẻ được cho bất kỳ ai trên Internet.

### Ưu điểm
- Miễn phí hoàn toàn, không cần đăng ký
- HTTPS tự động (Cloudflare cấp certificate)
- WebSocket hoạt động (đã kiểm chứng: socket.IO handshake 200 qua tunnel)

### Hạn chế — QUAN TRỌNG
- **URL đổi mỗi lần khởi động lại tunnel.** Muốn URL cố định phải có tài khoản
  Cloudflare + domain riêng (miễn phí, xem cách 4).
- **Máy tính phải bật.** Tắt máy hoặc ngủ = app chết. Đây là tunnel từ máy bạn,
  không phải hosting.
- Tốc độ phụ thuộc mạng nhà bạn.

---

## Cách 2 — Railway (MIỄN PHÍ có điều kiện, cần thẻ)

Đã có sẵn `backend/Dockerfile` và `backend/railway.json` trong dự án.

### Các bước

1. Đăng ký https://railway.app (đăng nhập bằng GitHub)
2. **Bắt buộc:** xác minh tài khoản bằng thẻ (Railway chống spam). Gói free
   $5 credit/tháng, đủ cho app nhỏ.
3. `New Project` → `Deploy from GitHub repo` → chọn repo chứa `backend/`
4. Railway tự phát hiện `Dockerfile` và build
5. Thêm **PostgreSQL**: `New` → `Database` → `PostgreSQL`
6. Vào service backend → `Variables` → thêm:

```
NODE_ENV=production
DB_DRIVER=postgres
DATABASE_URL=${{Postgres.DATABASE_URL}}
JWT_ACCESS_SECRET=<chuỗi-ngẫu-nhiên-64-ký-tự>
JWT_REFRESH_SECRET=<chuỗi-ngẫu-nhiên-khác-64-ký-tự>
ADMIN_THUYDUY_PASSWORD=<mật-khẩu-mạnh>
ADMIN_CHUBOSUA_PASSWORD=<mật-khẩu-mạnh>
PUBLIC_BASE_URL=https://<tên-app>.up.railway.app
CORS_ORIGIN=*
GIFT_ASSETS_DIR=/app/gift-assets
```

7. `Settings` → `Networking` → `Generate Domain`

Sinh secret mạnh:
```powershell
node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
```

### Ưu điểm
- Chạy 24/7, không phụ thuộc máy bạn
- URL cố định
- HTTPS + WebSocket tự động

### Hạn chế
- Cần thẻ
- Gói free ngủ sau 5 phút không có request (khởi động lại ~10 giây)
- 512 MB RAM — app này chạy được nhưng đừng bật nhiều phòng live cùng lúc

### Lưu ý về SQLite trên Railway
`SQLITE_PATH` phải trỏ vào **volume**, không phải filesystem tạm — nếu không dữ
liệu mất mỗi lần deploy. Trong Railway: `New` → `Volume`, mount vào `/app/data`,
rồi đặt `SQLITE_PATH=/app/data/prod.db`.

Hoặc dùng PostgreSQL (khuyến nghị) — dự án đã hỗ trợ sẵn qua `DB_DRIVER=postgres`.

---

## Cách 3 — Render (MIỄN PHÍ, không cần thẻ cho web service)

1. Đăng ký https://render.com
2. `New` → `Web Service` → kết nối GitHub repo
3. Cấu hình:
   - **Root Directory:** `backend`
   - **Runtime:** `Docker`
   - **Instance Type:** `Free`
4. Thêm biến môi trường giống danh sách Railway ở trên
5. `Create Web Service`

### Ưu điểm
- Không cần thẻ
- URL cố định `https://<tên>.onrender.com`

### Hạn chế
- **Ngủ sau 15 phút không có request**, khởi động lại mất ~50 giây. Người dùng
  đầu tiên sau khi ngủ sẽ chờ.
- 512 MB RAM
- Render free **không có persistent disk** → phải dùng PostgreSQL ngoài
  (Neon/Supabase free) hoặc chấp nhận mất dữ liệu.

---

## Cách 4 — Cloudflare Tunnel + domain riêng (MIỄN PHÍ, URL CỐ ĐỊNH)

Tốt nhất nếu bạn muốn URL đẹp như `app.dnkradio.com` mà không tốn tiền.

1. Mua domain (hoặc dùng domain đã có). `.com` ~250k/năm, `.app` ~300k/năm.
2. Trỏ nameservers về Cloudflare (miễn phí)
3. Cài `cloudflared` và đăng nhập:
```powershell
C:\Users\dunuk\cloudflared.exe tunnel login
```
4. Tạo tunnel:
```powershell
C:\Users\dunuk\cloudflared.exe tunnel create dnk-radio
```
5. Trỏ DNS:
```powershell
C:\Users\dunuk\cloudflared.exe tunnel route dns dnk-radio app.dnkradio.com
```
6. Tạo file `C:\Users\dunuk\.cloudflared\config.yml`:
```yaml
tunnel: dnk-radio
credentials-file: C:\Users\dunuk\.cloudflared\<tunnel-id>.json
ingress:
  - hostname: app.dnkradio.com
    service: http://127.0.0.1:3000
  - service: http_status:404
```
7. Chạy:
```powershell
C:\Users\dunuk\cloudflared.exe tunnel run dnk-radio
```

URL `https://app.dnkradio.com` cố định, HTTPS tự động, WebSocket hoạt động.
Vẫn cần máy bạn bật.

---

## Cách 5 — Fly.io (có free tier, cần thẻ)

```powershell
# Cài flyctl
iwr https://fly.io/install.ps1 -useb | iex

cd D:\dnk-build\work\backend
fly launch          # tự phát hiện Dockerfile
fly postgres create # tạo database
fly secrets set JWT_ACCESS_SECRET=... JWT_REFRESH_SECRET=... ...
fly deploy
```

Free tier: 3 VM nhỏ chia sẻ. Cần thẻ để xác minh.

---

## Bảng so sánh

| | Tunnel (CF) | Railway | Render | CF + domain | Fly.io |
|---|---|---|---|---|---|
| Miễn phí thật | ✅ | $5 credit | ✅ | ✅ (+domain) | ✅ |
| Cần thẻ | ❌ | ✅ | ❌ | ❌ | ✅ |
| URL cố định | ❌ | ✅ | ✅ | ✅ | ✅ |
| Chạy 24/7 | ❌ (máy bạn) | ⚠️ ngủ 5ph | ⚠️ ngủ 15ph | ❌ (máy bạn) | ✅ |
| WebSocket | ✅ | ✅ | ✅ | ✅ | ✅ |
| Database bền | ✅ (local) | ✅ Postgres | ⚠️ cần ngoài | ✅ | ✅ |
| Setup | 1 phút | 15 phút | 10 phút | 30 phút | 20 phút |

---

## Khuyến nghị của tôi

**Để test và cho bạn bè xem ngay:** Cách 1 (Cloudflare Tunnel). Tôi đã dựng sẵn,
chạy được ngay, không cần gì cả.

**Để chạy thật lâu dài:** Cách 4 (Cloudflare Tunnel + domain riêng) nếu muốn
tiết kiệm, hoặc Cách 2 (Railway) nếu muốn quên nó đi và không phụ thuộc máy nhà.

**Đừng chọn:** Render free nếu bạn cần dữ liệu bền — không có disk, mất sạch mỗi
lần deploy.

---

## Checklist trước khi cho người thật dùng

Cho dù chọn cách nào, **bắt buộc** làm những việc này:

- [ ] Đổi `JWT_ACCESS_SECRET` và `JWT_REFRESH_SECRET` sang chuỗi ngẫu nhiên 64 ký tự
- [ ] Đổi mật khẩu `ADMIN_THUYDUY_PASSWORD` và `ADMIN_CHUBOSUA_PASSWORD`
- [ ] Đặt `NODE_ENV=production` (bật kiểm tra bảo mật nghiêm)
- [ ] Đặt `CORS_ORIGIN=https://<domain-thật>` thay vì `*`
- [ ] Đặt `OTP_DEV_MODE=false`
- [ ] **TẮT `ENABLE_DEV_LOGIN`** — để `true` là ai cũng tạo được tài khoản qua API
- [ ] Cấu hình Google OAuth (`tools/setup_google_signin.mjs`)
- [ ] Bật PostgreSQL thay SQLite nếu có nhiều người dùng
- [ ] Kiểm tra `/api/v1/health` trả 200

Tôi đã đặt các giá trị dev thoải mái trong `.env` local — **không dùng nguyên
file đó cho production**.