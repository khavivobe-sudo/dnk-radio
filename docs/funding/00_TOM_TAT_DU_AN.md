# 00. Tóm tắt Dự án — DNK Radio

## 1. Giới thiệu chung
- **Tên sản phẩm:** DNK Radio (`dunukha.store` / `app.dunukha.store`)
- **Phiên bản kỹ thuật hiện tại:** `v8.6.0`
- **Chủ sáng lập:** Nguyễn Du Nu Kha (`dev@dunukha.store`)
- **Định vị:** Mạng xã hội phát thanh trực tuyến (Live Audio Social), kết hợp phòng trò chuyện nhiều micro, bảng tin cộng đồng, gia tộc/hội nhóm và hệ thống quà tặng tương tác thời gian thực dành cho người dùng Việt Nam.

## 2. Vấn đề thị trường giải quyết
- Các ứng dụng livestream video đòi hỏi băng thông lớn, nóng máy và tạo áp lực ngoại hình cho người chia sẻ (tâm sự đêm khuya, hát acoustic, radio chữa lành).
- Người dùng muốn kết nối bằng giọng nói tự nhiên, độ trễ thấp trên cả mạng 4G yếu, máy Android tầm trung lẫn trình duyệt Web/iOS mà không cần cài đặt nặng nề.

## 3. Giải pháp của DNK Radio
- **Âm thanh là trọng tâm (Audio-Only):** Loại bỏ luồng video tốn băng thông, dùng hạ tầng **LiveKit Cloud SFU** với mã hóa **Opus DTX + RED** giúp giọng nói trong, ổn định khi mất gói 20–30% và gần như 0 kbps lúc im lặng.
- **Đa nền tảng từ một mã nguồn:** Ứng dụng **Flutter** chạy đồng bộ trên Android (APK), Web Desktop/Mobile (`app.dunukha.store`) và PWA trên iOS Safari.
- **Hệ sinh thái gắn kết:** Quà tặng hiệu ứng toàn màn hình đồng bộ theo thời gian thực, VIP 10 cấp, Gia tộc 30 huy hiệu riêng, và nhắn tin riêng mã hóa đầu cuối (E2EE).

## 4. Mô hình doanh thu & kinh tế nội bộ
- Nạp **Kim Cương** qua chuyển khoản ngân hàng Việt Nam (đối soát tự động) và cổng thanh toán ứng dụng.
- Người nghe tặng quà bằng Kim Cương trong phòng Live và bảng tin; DJ/chủ phòng nhận **Sao** để đổi thưởng minh bạch qua sổ cái kép bất biến (`SUM = 0`, chiết khấu phí vận hành nền tảng).
- Số lượng người dùng hoạt động hiện tại: `[ĐIỀN]`
- Doanh thu / GMV thử nghiệm hiện tại: `[ĐIỀN]`

## 5. Đội ngũ & Tài nguyên đã đạt được
- **Nhà sáng lập & Điều hành:** Nguyễn Du Nu Kha — `[ĐIỀN thông tin học vấn/kinh nghiệm]`
- **Thành tựu hạ tầng:** Đã được **LiveKit Startup Program** chấp thuận gói tín dụng **\$17,000 USD** (`$10,000` LiveKit Cloud + `$7,000` hệ sinh thái).

## 6. Nhu cầu hỗ trợ vốn
- **Số vốn / tài trợ đề xuất:** `[ĐIỀN]`
- **Mục tiêu sử dụng:** Mở rộng hạ tầng máy chủ & cơ sở dữ liệu khi lượng phòng đồng thời tăng, hoàn thiện chứng từ pháp lý/tuân thủ NĐ 147 (cổng SMS OTP + KYC khi mở rộng), marketing thu hút DJ và kiểm thử an ninh độc lập.
