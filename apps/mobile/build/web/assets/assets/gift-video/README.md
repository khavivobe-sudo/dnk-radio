# Gift render assets — thư mục chờ file video thật

> **TRẠNG THÁI HIỆN TẠI: THƯ MỤC NÀY ĐANG TRỐNG. CHƯA CÓ VIDEO THẬT.**
>
> Máy build hiện tại **không có ffmpeg/ffprobe** và **không có asset bản quyền**,
> nên không thể render ra file MP4/MPEG-4 hợp lệ. Mọi file `.mp4`/`.m4a` được
> nhắc tới dưới đây **chưa tồn tại**. Vì vậy backend đã được thiết kế để
> **fallback về `puppet`** (con rối CustomPainter cũ) khi tải file thất bại —
> đó là hành vi đúng, không phải lỗi.

Thư mục này được phục vụ tại `GET /gift-assets/<tên-file>` bởi `src/app.ts`
(cùng pattern với `/uploads`). Backend đọc thư mục theo thứ tự:

1. biến môi trường `GIFT_ASSETS_DIR` (đường dẫn tuyệt đối, hoặc tương đối theo CWD);
2. mặc định `<cwd>/../app/assets/gift-video` — đúng layout repo khi chạy backend
   từ `01-source/backend`.

Thiếu thư mục hay thiếu file → `404 NOT_FOUND`, app rơi về puppet.

---

## 1. Cần những file gì

Theo hợp đồng dữ liệu ở `src/db/seed.ts` (gift `hangnga`), cần **3 file**:

| Tên file (bắt buộc đúng) | Dùng cho tier | Specs |
|---|---|---|
| `hangnga_1080.mp4` | `high` — RAM ≥ 6 GB, chip ≥ SD778/A14 | 1080×1920, 30 fps CFR, H.264 High, yuv420p, ~3 Mbps, ≤ 3,2 MB |
| `hangnga_720.mp4` | `mid` — RAM 4–6 GB | 720×1280, 30 fps CFR, H.264 High, yuv420p, ~2 Mbps, ≤ 1,8 MB |
| `hangnga.m4a` | dùng chung cho cả 2 tier video | AAC-LC 44,1 kHz **mono** 96 kbps, **−16 LUFS**, TP ≤ −1 dBTP |

`low` tier **không cần file** — nó là `renderer: "puppet"` và dùng code
CustomPainter đã có sẵn trong app.

Tên file được khai báo ở `GIFT_SEED[].assetTiers` trong
`01-source/backend/src/db/seed.ts`. Đổi tên file thì phải sửa cả hai nơi
(seed + file thật), rồi chạy lại `node src/db/seed-cli.ts` (hoặc để server
tự seed lúc boot).

---

## 2. Thông số kỹ thuật đầy đủ (gửi thẳng cho artist/dev)

Trích từ `PROMPT_DNK_AUDIO_VA_QUA.md` §3.7 — đây là tiêu chí nghiệm thu, không
phải gợi ý.

| Hạng mục | Yêu cầu |
|---|---|
| Container | MP4, `-movflags +faststart` (moov atom ở đầu để phát ngay khi tải) |
| Video codec | H.264 **High** profile, `yuv420p`, 30 fps **CFR** (constant frame rate) |
| Độ phân giải | 1080×1920 (high) / 720×1280 (mid) — dọc 9:16 |
| Bitrate | 3 Mbps (high), 2 Mbps (mid); CRF 20–22 nếu encode 1 lần |
| Audio | **File riêng** `.m4a`: AAC-LC 44,1 kHz mono 96 kbps, −16 LUFS, TP ≤ −1 dBTP. **Không** nhúng audio vào MP4. |
| Thời lượng | 10–12 s, dừng ở khung hình đẹp (không cắt giữa động tác) |
| Loop | Không cần loop; kết thúc bằng fade-to-black **300 ms** |
| Chữ / phụ đề | **Không** nhúng chữ vào video — banner người tặng do Flutter render (đổi tên/ngôn ngữ được) |
| Dung lượng | ≤ 3,2 MB (high), ≤ 1,8 MB (mid) |
| Bố cục | Trăng tròn lớn phía sau, Hằng Nga ở 1/3 dưới, lụa bay chéo màn hình, hoa sen dưới chân (§3.2) |
| Màu | Nền tím oải hương → xanh đêm; trăng trắng ngà; điểm nhấn vàng kim; **không** màu bão hoà gắt |
| Chuyển động | Một cú máy liên tục, không cắt cảnh; camera tiến chậm 3–5% |
| Ánh sáng | Key light lạnh từ trăng + rim light ấm từ dưới; halo quanh nhân vật |
| Hậu kỳ | Bloom nhẹ, grain 3–5%, vignette 15% |
| Kiểm tra | Phát trên 3 máy (tier thấp/trung/cao); không vỡ khung, không lệch tiếng |

### Lệnh chuẩn hoá tham khảo (khi có file gốc + có ffmpeg)

```bash
# Video 1080p (high)
ffmpeg -i master.mov -vf "scale=1080:1920:flags=lanczos,fps=30" \
  -c:v libx264 -profile:v high -pix_fmt yuv420p -crf 21 \
  -maxrate 3M -bufsize 6M -an -movflags +faststart hangnga_1080.mp4

# Video 720p (mid)
ffmpeg -i master.mov -vf "scale=720:1280:flags=lanczos,fps=30" \
  -c:v libx264 -profile:v high -pix_fmt yuv420p -crf 22 \
  -maxrate 2M -bufsize 4M -an -movflags +faststart hangnga_720.mp4

# Audio tách rời: 12 s, mono, 96 kbps, chuẩn hoá −16 LUFS / TP −1 dBTP
ffmpeg -i music_master.wav -t 12 -ac 1 -ar 44100 -c:a aac -b:a 96k \
  -af "loudnorm=I=-16:TP=-1.0:LRA=11" hangnga.m4a
```

`-an` ở bước video là **cố ý**: audio phải nằm ở file riêng (dễ ducking âm
thanh phòng và đổi nhạc mà không phải render lại video).

---

## 3. BẢN QUYỀN — đọc trước khi đặt làm (§3.8)

Đây là phần dễ bị bỏ qua nhất nhưng có thể làm app bị gỡ khỏi store.

Asset hiện tại (`assets/gift/chang_e_motion.json`) ghi nguồn là **video TikTok của
một tài khoản cụ thể** (`@co_trang_quan0`, 22,417 s, 12 fps). Nếu phát hành
thương mại với nhân vật/động tác/vũ đạo mô phỏng gần y nguyên clip đó, có 2 rủi ro:

1. **Quyền tác giả** với tác phẩm gốc (hình tượng, bố cục, vũ đạo). TikTok
   **không** cấp license thương mại.
2. **Nhạc trong clip** gần như chắc chắn là nhạc có bản quyền (Content ID) —
   dùng lại sẽ bị gắn cờ hoặc bị gỡ app nếu bị khiếu nại.

### Cách xử lý đúng

- **KHÔNG** dùng clip TikTok gốc, **KHÔNG** cắt/đổi tốc độ/đổi filter rồi coi là
  "của mình".
- Đặt hoạ sĩ/3D artist **vẽ bản gốc** theo brief §3.2 (giữ tinh thần: trăng, lụa,
  hoa sen, tông tím) nhưng **nhân vật, trang phục, bố cục là của bạn**.
- Nhạc: đặt làm mới, hoặc mua license có ghi rõ **"được dùng trong ứng dụng
  thương mại"** (không phải "personal use").
- Lưu **hợp đồng + file gốc + ngày tạo** để chứng minh quyền khi bị báo cáo.

Checklist trước release nằm ở `03-docs/LICENSE_CHECKLIST.md`.

---

## 4. Cách kiểm tra sau khi đã có file thật

```powershell
$env:PATH = "C:\Users\dunuk\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\node\bin;" + $env:PATH
Set-Location "C:\Users\dunuk\Documents\deepseek-harness\default-workspace\dnk-radio\01-source\backend"

# 1. API trả đúng URL + tier (không cần file tồn tại)
node -e "fetch('http://127.0.0.1:8080/api/v1/gifts/catalog').then(r=>r.json()).then(j=>console.log(JSON.stringify(j.items.find(g=>g.code==='hangnga'),null,2)))"

# 2. File tĩnh phục vụ được + đúng content-type
#    (chạy khi server đang bật; 404 = file chưa có, app sẽ fallback puppet)
curl.exe -I http://127.0.0.1:8080/gift-assets/hangnga_1080.mp4

# 3. Test backend
node --test --test-concurrency=1 test/gift-assets.test.ts
```

`test/gift-assets.test.ts` kiểm **hợp đồng API** (schema, tier, renderer,
`startsAtMs`), **không** kiểm nội dung video — vì chưa có video thật để kiểm.
Khi file thật được giao, cần bổ sung bước đo LUFS/peak bằng
`05-qa/audio/measure_audio.py` và kiểm phát thật trên thiết bị (xem §3.9 B1–B9).
