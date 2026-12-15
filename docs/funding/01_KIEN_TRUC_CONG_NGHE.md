# 01. Kiến trúc Công nghệ & Hạ tầng

## 1. Ngăn xếp công nghệ (Tech Stack)

| Thành phần | Công nghệ sử dụng | Vai trò |
|---|---|---|
| **Ứng dụng di động & Web** | **Flutter / Dart** (`apps/mobile`, SDK `^3.13`) | Một mã nguồn xuất bản cho Android APK (`v8.6.0`) và Flutter Web / PWA (`app.dunukha.store`) |
| **Máy chủ API & Realtime** | **Node.js >= 24, TypeScript (ESM), Express 5, Socket.IO 4.8** | Xử lý REST API (`/api/v1/*`), đồng bộ phòng live, chat, quà tặng, ghế micro, sổ cái |
| **Cơ sở dữ liệu** | **PostgreSQL** (production, TLS) & SQLite (kiểm thử độc lập) | Lưu trữ người dùng, phòng live, sổ cái kép bất biến, tin nhắn E2EE, gia tộc |
| **Hạ tầng âm thanh Live** | **LiveKit Cloud SFU** (`livekit-server-sdk`, `livekit_client`) + **WebRTC Mesh fallback** | Truyền tải âm thanh đa điểm thời gian thực (chỉ micro, 0 AI, 0 video) |
| **Tuyến đầu & Bảo mật Edge** | **Cloudflare Edge Shield / WAF / Turnstile / R2** | Chống DDoS, giấu IP gốc (`ORIGIN_DIRECT_ACCESS_DENIED`), xác thực bot Turnstile, cache tĩnh, lưu trữ media |
| **Vận hành Production** | **Railway** (`dnk-api`) | Tự động build & triển khai từ GitHub (`master`), cô lập biến môi trường bí mật |
| **Cổng quản trị nội bộ** | **Admin Portal tách biệt** (`admin.dunukha.store`) | Quản trị người dùng, kiểm duyệt nội dung, duyệt rút tiền, xác minh hash chain audit |

## 2. Sơ đồ kiến trúc tổng thể

```mermaid
flowchart LR
  Client["Flutter App (Android / iOS PWA) & Web (app.dunukha.store)"]
  Edge["Cloudflare Edge (WAF, Turnstile, Rate Limit, Cache)"]
  API["Railway Backend: Node.js 24 + Express 5 + Socket.IO (/rt)"]
  DB[("PostgreSQL (Ledger + Users + Rooms + Audit)")]
  LiveKit["LiveKit Cloud SFU (Audio-Only WebRTC, Opus DTX/RED)"]
  R2[("Cloudflare R2 Storage")]

  Client -->|"HTTPS / WSS (chat, quà tặng, ghế mic)"| Edge
  Edge -->|"Header bí mật Origin Proof"| API
  API --> DB
  API -->|"Cấp JWT 15p + Sync quyền mic + Webhook"| LiveKit
  Client <-->|"Luồng âm thanh trực tiếp (Opus)"| LiveKit
  Client -->|"Media đã ký & kiểm tra magic-byte"| R2
```

## 3. Điểm mạnh kỹ thuật nổi bật
- **Tách luồng dữ liệu & âm thanh:** Toàn bộ luồng âm thanh đi thẳng qua mạng lưới **LiveKit Cloud SFU** toàn cầu, máy chủ Railway chỉ xử lý tín hiệu nhẹ (token 15 phút, chat, quà tặng), tránh nghẽn cổ chai băng thông.
- **Sổ cái kép bất biến:** Mọi giao dịch Kim Cương/Sao chạy trong database transaction (`FOR UPDATE` / `immediate`), có cột đối soát cân bằng bằng 0 (`SUM = 0`) và trigger/hash-chain chống sửa xóa.
- **Cơ chế dự phòng tự động (Auto-Fallback):** Khi mạng gặp lỗi kết nối LiveKit SFU, client tự động chuyển sang WebRTC Mesh với ICE/TURN cấu hình từ server để giữ phòng không bị câm.
