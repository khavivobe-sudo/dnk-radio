# Hướng dẫn Bật Đăng nhập Google (Google OAuth2) cho DNK Radio

## Tại sao hiện tại bấm nút Google báo "Chưa được bật"?

Kiểm tra thực tế tại máy chủ `https://backend-production-7a865091.up.railway.app/api/v1/config` trả về:

```json
{ "googleClientId": null, "minAppVersion": "3.5.0" }
```

Đăng nhập Google trên Android (`google_sign_in ^7.2.0` + Android Credential Manager) yêu cầu **3 điều kiện đồng bộ** trong cùng 1 dự án Google Cloud Console:

---

## Quy trình 3 bước bật Đăng nhập Google (mất ~3 phút)

### Bước 1 — Tạo 2 OAuth Client ID trên Google Cloud Console
Vào [Google Cloud Console → APIs & Services → Credentials](https://console.cloud.google.com/apis/credentials):

1. **Tạo Web Application OAuth Client ID** (bắt buộc để Android cấp `idToken` và Backend xác thực chữ ký RS256):
   - Type: `Web application`
   - Name: `DNK Radio Web Backend`
   - Lưu lại **Client ID** dạng `1234567890-xxxx.apps.googleusercontent.com`.
2. **Tạo Android OAuth Client ID** (trong cùng Google Cloud Project):
   - Type: `Android`
   - Package name: **`app.dnkradio`**
   - **SHA-1 certificate fingerprint của file APK hiện tại trên máy bạn** (dán trực tiếp):
     ```text
     EF:DC:B4:4C:6E:A3:F4:39:D8:DE:A8:9A:B3:9E:A1:47:16:36:4C:B9
     ```
   - *(SHA-256 tham khảo: `65:90:98:E9:78:7D:51:0B:48:97:C5:79:C5:CC:2D:F7:3B:A3:82:47:45:DD:FC:56:9E:CB:5F:F9:66:96:66:8E` — khi đưa lên Google Play Store bằng release keystore riêng, nhớ thêm thêm SHA-1 của Play App Signing vào cùng OAuth Client này).*

### Bước 2 — Gắn `GOOGLE_CLIENT_ID` vào Railway Backend
Mở dự án backend trên **Railway → Variables**, thêm biến môi trường:

```env
GOOGLE_CLIENT_ID=<WEB_CLIENT_ID>.apps.googleusercontent.com,<ANDROID_CLIENT_ID>.apps.googleusercontent.com
```

Sau khi Railway restart (~30 giây), gọi `GET https://backend-production-7a865091.up.railway.app/api/v1/config` sẽ thấy `googleClientId` trả về Web Client ID.

> **Tự động kích hoạt không cần build lại APK**: Từ v6.4, ứng dụng tự động tải lại `/api/v1/config` ngay khi người dùng bấm nút **"Tiếp tục với Google"** nếu lúc mở app chưa có Client ID!

### Bước 3 — (Tuỳ chọn) Đóng gói cứng Client ID vào APK mới
```bash
node tools/build_release_hardened.mjs --target=apk --google-client-id=<WEB_CLIENT_ID>.apps.googleusercontent.com
```
