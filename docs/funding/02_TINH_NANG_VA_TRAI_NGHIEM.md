# 02. Tính năng Sản phẩm & Thiết kế Trải nghiệm (UX/UI)

## 1. Thiết kế phục vụ trải nghiệm người dùng
- **Không gian "Ngôi nhà âm thanh ban đêm":** Tông màu tối ấm (`Dark Studio` vàng hổ phách dịu mắt), hạn chế ánh sáng xanh khi nghe tâm sự ban đêm; hỗ trợ chuyển nhanh 5 sắc thái ánh sáng và 8 bảng màu nhấn cho từng khung giờ.
- **Bố cục tập trung đa thiết bị:** Trên Desktop Web sử dụng khung trung tâm gọn gàng không thanh bên rối mắt; trên di động tối ưu thao tác một tay (mở mic, gửi tim, mở ngăn quà dưới ngón cái).
- **Chuyển cảnh mượt, không giật khung hình:** Tách `ValueNotifier` cho thanh mức âm thanh (VU meter), thanh kết nối và ngăn quà tặng (`GiftEffectHost` chạy ở tầng trên cùng), giúp hiệu ứng quà VIP chạy mượt mà không làm dựng hình lại toàn trang.
- **Tiện ích nghe liên tục:** Hỗ trợ trình phát thu nhỏ (**Mini-player**) khi lướt bảng tin hoặc nhắn tin riêng mà vẫn nghe live không gián đoạn.

## 2. Các phân hệ tính năng chính

| Phân hệ | Mô tả tính năng | Giá trị mang lại |
|---|---|---|
| **Phòng Live Radio (`1 DJ + 8 ghế mic`)** | Mở phòng nhanh theo chủ đề (Tâm sự, Acoustic, Bolero, Chill…), ảnh bìa tỉ lệ 2:3 sắc nét, khóa/mở ghế, mời lên mic, tắt tiếng từ xa, hẹn giờ tắt (sleep timer), chỉnh chế độ giọng (`Radio Ấm`, `Podcast Trong`, `Khử ồn Mạnh`, `Hát Live Stereo`). | Tạo sân khấu tương tác thân mật nhưng vẫn kiểm soát được trật tự phòng đông. |
| **Quà tặng & Hiệu ứng VFX** | Danh mục 6 vật phẩm có âm thanh & hoạt họa theo tầng (`Bông Hoa` thả combo, `Xe Đạp`, `Mãi Mãi Bên Nhau`, `Pháo Bông` Sài Gòn đếm ngược 3-2-1, `Bình Yên Đồng Quê`, `Vũ Điệu Sao Băng VIP`), hỗ trợ combo dồn liên hoàn & giảm âm lượng phòng tự động (audio ducking) khi quà phát. | Tăng cảm xúc tri ân giữa thính giả và DJ, thúc đẩy doanh thu tự nhiên. |
| **Cộng đồng & Khoảnh khắc 24h** | Bảng tin trạng thái, ảnh, ghi âm bình luận, khoảnh khắc 24h, xếp hạng bài viết theo mức độ tương tác & chia sẻ, tặng hoa trực tiếp dưới bài viết. | Giữ chân người dùng kể cả ngoài giờ DJ phát sóng. |
| **Gia tộc / Hội nhóm (Clan)** | Lập gia tộc với tên, khẩu hiệu riêng, bộ **30 huy hiệu độc quyền**, phòng chat nội bộ gia tộc, phân quyền Chủ gia tộc & tối đa 10 Quản lý. | Tạo cộng đồng gắn kết dài hạn và cạnh tranh lành mạnh. |
| **Nhắn tin riêng E2EE** | Trao đổi khóa **X25519** ngay trên thiết bị người dùng, giải mã cục bộ bảo vệ nội dung riêng tư 100%, hỗ trợ gửi ảnh/âm thanh đã kiểm duyệt. | Bảo đảm quyền riêng tư tuyệt đối cho các cuộc trò chuyện 1-1. |
| **Hệ thống VIP 10 cấp & Xếp hạng** | Tích điểm khi tặng quà, mở khóa huy hiệu VIP lấp lánh trong khung chat & thông báo toàn phòng live cho quà VIP. | Ghi nhận sự đóng góp của người hâm mộ trung thành. |
