# 03. Hạ tầng Âm thanh Trực tuyến (LiveKit Cloud SFU)

## 1. Kiến trúc truyền tải Audio-Only, Zero AI
DNK Radio cấu hình LiveKit Cloud **chỉ phục vụ truyền tải âm thanh thời gian thực**, hoàn toàn không chạy AI STT/TTS hay xử lý video để tối đa độ ổn định và giữ chi phí băng thông ở mức thấp nhất:
- **Quyền token giới hạn chặt:** Server cấp JWT ngắn hạn (**15 phút**), `canPublishSources: [TrackSource.MICROPHONE]`, `canPublishData: false` (chat/quà tiếp tục đi qua Socket.IO DNK), tắt `adaptiveStream` và `dynacast` (tính năng dành cho video).
- **Hai cấu hình Opus thích ứng:**
  - **Thoại / Tâm sự (Speech Mono):** **48 kbps** (hoặc **24 kbps** ở chế độ ổn định mạng yếu), bật **DTX** (Discontinuous Transmission — im lặng gần như 0 kbps) và **RED** (chống rớt gói 20–30%).
  - **Hát Live / Nhạc DJ (Music Stereo):** **128 kbps Stereo** (`presetMusicHighQualityStereo`), tắt chống ồn/AGC để giữ nguyên dải động nhạc cụ, giữ **RED**.

## 2. Cơ chế tăng độ ổn định kết nối (`v8.6.0`)
1. **Tự động gia hạn Token trước khi hết hạn:** Client tự gọi `/api/v1/rtc/livekit/token` làm mới token trước thời điểm hết hạn 2 phút và làm mới khi trạng thái ghế mic (`setSelfSpeaker`) thay đổi; server đồng bộ trực tiếp quyền lên LiveKit (`updateLiveKitParticipantPermission`) khi DJ duyệt/gỡ ghế (`seats.ts`) nên người dùng không bị ngắt kết nối.
2. **Tự động kết nối lại theo bậc lùi (Exponential Backoff):** Khi gặp sự cố mạng (`RoomDisconnectedEvent`), client tự thử lại theo chu kỳ **1s → 2s → 4s → 8s** (tối đa 4 lần) với thông báo trạng thái rõ ràng cho người nghe.
3. **Fallback sang WebRTC Mesh:** Nếu LiveKit SFU trả lỗi khi vào phòng, `LiveRoomController` tự hủy instance cũ và chuyển ngay sang `LiveAudioEngine` (WebRTC Mesh kèm TURN Cloudflare) để phòng không bao giờ bị mất tiếng.
4. **Hỗ trợ Autoplay trên trình duyệt (Safari / iOS / Chrome):** Lắng nghe sự kiện `AudioPlaybackStatusChanged` từ LiveKit SDK và hiển thị nút **"Chạm để bật âm thanh"** nếu trình duyệt tạm chặn phát tự động.
5. **Webhook xác thực chữ ký & Dọn phòng tự động:** Endpoint `POST /api/v1/rtc/livekit/webhook` xác thực chữ ký JWT + SHA-256 của LiveKit qua `WebhookReceiver`, đồng thời gọi `deleteRoom` từ server khi DJ kết thúc phòng (`rooms.ts`).

## 3. Tài nguyên & Khả năng mở rộng
- **Gói LiveKit hiện tại:** Project `DNK radio` (`p_4unk85j6982`), gói **Scale**, tín dụng Startup **\$17,000 USD** (`$10,000` LiveKit Cloud + `$7,000` hệ sinh thái đối tác).
- Với cấu hình Mono 48 kbps có DTX, một DJ nói chuyện liên tục phát một luồng lên SFU; SFU phân phối tới hàng trăm thính giả cùng phòng mà máy của DJ không phải tải nhiều kết nối ngang hàng như mô hình P2P truyền thống.
- Chi phí ước tính mỗi giờ nghe thực tế: `[ĐIỀN dựa trên báo cáo sử dụng LiveKit thực tế sau giai đoạn vận hành]`
