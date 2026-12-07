# Âm thanh ứng dụng — chuẩn kỹ thuật & số đo thực tế

> Cập nhật: 2026-12-07 (v8.1.2 — gỡ bỏ hoàn toàn `ui_paper.m4a` và `door_open.m4a` để ra/vào phòng Live và mở app hoàn toàn êm ái, không còn tiếng bước chân/lạo xạo).
> Mọi con số trong file này đo trên chính các file đang nằm trong `assets/audio/`
> — không phải số ước lượng. Phổ tần đo bằng FFT trong `tools/gen_gift_stings.mjs`.

## ⛔ ĐÃ XOÁ: `sa_vao_nguy_hiem_intro.wav` (vi phạm bản quyền)

File này **không còn** trong bundle. Lý do: kiểm tra bằng tương quan dạng sóng cho thấy
nó là **bản sao audio cắt từ video TikTok của khách tham chiếu** — tương quan
**1.000000** ở lag 0 với `audio.wav` trích từ clip gốc (tức cùng một dữ liệu số, chỉ
giảm âm lượng). Đây là tài sản của bên thứ ba, không được phép phát hành thương mại.

Nhạc hiệu Hằng Nga giờ **chỉ** dùng `chang_e_moon.wav` — tổng hợp DSP từ đầu
(`04-tools/gen_audio.py`), tương quan ≈ **0.002** với clip → độc lập, sạch.

> Từ v5.1.1 cả 5 file nhạc quà đều do `tools/gen_gift_stings.mjs` sinh bằng
> cộng hưởng sin + noise lọc — không sample, không nguồn ngoài.
> **Không được thêm lại** bất kỳ file nào nguồn gốc từ clip tham chiếu đó.

## Bộ file UI SFX hiện có (`assets/audio/`, 5 file M4A)

| File | Dài | Sample rate | Loudness đích | Vai trò |
|---|---|---|---|---|
| `seat_up.m4a` | 1.10 s | 48 kHz | −18 LUFS | Lên ghế |
| `ui_chime.m4a` | 0.95 s | 48 kHz | −18 LUFS | Chuông chuyển cổng / đổi giao diện trong Cài đặt |
| `ui_tap.m4a` | 0.16 s | 48 kHz | −18 LUFS | Chạm nút |
| `heart.m4a` | 0.34 s | 44.1 kHz | −23 dBFS | Thả tim |
| `gift_pop.m4a` | 0.55 s | 44.1 kHz | −19 dBFS | Quà nhỏ (pop) |

> **v8.1.2 — Đã gỡ bỏ hoàn toàn `ui_paper.m4a` và `door_open.m4a`:**
> - `ui_paper.m4a` ("Lụa/giấy khi vào phòng Live") gây tiếng lạo xạo/bước chân khó chịu mỗi khi vào hoặc mở lại phòng Live từ thanh thu nhỏ. Đã xóa file và gỡ trigger khỏi `AppNav.push(Routes.liveRoom)` + vô hiệu hóa `AmbientSound.playPaper()`.
> - `door_open.m4a` ("Tiếng mở cửa vòm lúc mở app") dài 3.00 s trên `SplashPage` cũng đã bị xóa để việc mở app và ra/vào phòng hoàn toàn im lặng, giữ nguyên WebRTC voice, DJ Soundboard, nhạc phòng và `GiftAudioEngine`.

> **v5.1.1 — sửa "âm thanh đấm vào tai".** Năm file nhạc quà (`heart`,
> `gift_pop`, `chang_e_moon`, `fireworks`, `canhdong_night`) đã được sinh lại
> toàn bộ; hai file `fireworks.wav` và `canhdong_night.wav` là file mới. Trước
> đó `phaohoa` và `canhdong` rơi vào `gift_pop.wav` — một tiếng "pop" 0.9 s phát
> trong cảnh 6–12 s.
>
> Lỗi đo được không phải lỗi âm lượng mà là lỗi **phổ**: `gift_pop` dồn toàn bộ
> năng lượng vào dải 1 kHz (nơi tai người nhạy nhất) và tụt 40 dB ở các dải
> khác; `chang_e_moon` có vực 21 dB giữa 1 kHz và 2 kHz. Tăng/giảm gain không
> chữa được. Bộ sinh mới dùng cộng hưởng sin + noise lọc, và **tự kiểm tra**:
> dải trên 2 kHz không được thấp hơn dải to nhất quá 12 dB, và không dải nào
> được trội quá 15 dB — vi phạm là script thoát với mã lỗi.
>
> Chạy lại toàn bộ (Node, không cần thư viện):
>
> ```powershell
> node tools/gen_gift_stings.mjs --check   # chỉ in phổ, không ghi file
> node tools/gen_gift_stings.mjs           # ghi lại 5 file .wav
> ```

Tổng dung lượng: **3.46 MB**.

> **Hai file nền đã bị gỡ ở v3.12.0.** `amb_night.wav` và `amb_water.wav` không còn
> trong bundle — khách báo tiếng "ếch kêu" khó chịu ở nền đêm. Bảng đo loop bên dưới
> giữ lại như hồ sơ kỹ thuật của bản đã gỡ; nếu sau này thêm lại nền, hãy áp đúng
> tiêu chí nghiệm thu ở đó.

### Sinh lại cả 5 file nhạc quà

Tất cả nằm trong **một** script Node, không cần thư viện và không cần Python:
`tools/gen_gift_stings.mjs`. Nó vừa sinh file vừa tự kiểm tra phổ, nên không
có đường nào để một file "đục" lọt qua mà không báo lỗi.

```powershell
node tools/gen_gift_stings.mjs --check   # chỉ in phổ, không ghi file
node tools/gen_gift_stings.mjs           # ghi lại 5 file .wav
```

`tools/gen_chang_e_moon.py` vẫn còn trong cây như hồ sơ lịch sử nhưng **không
còn là nguồn sinh** của `chang_e_moon.wav`; file đang ship do script Node sinh.

## Chuẩn áp dụng (theo `PROMPT_DNK_AUDIO_VA_QUA.md` §2.1)

| Loại | Loudness | True peak | Fade-in | Fade-out | Định dạng |
|---|---|---|---|---|---|
| Tap/click UI | −18 LUFS | ≤ −2 dBTP | 2–3 ms | 20–40 ms | 48 kHz mono |
| Thông báo/ghế/quà | −18 LUFS | ≤ −2 dBTP | 8–15 ms | 150–250 ms | 48 kHz mono |
| Nhạc hiệu | −16 LUFS | ≤ −2 dBTP | 250 ms | 400–600 ms | 44.1 kHz mono |
| Nhạc nền phòng | −26 … −24 LUFS | ≤ −6 dBTP | 1 s | 1 s | 32 kHz mono |
| Nhạc quà | −16 LUFS | ≤ −1 dBTP | 100–200 ms | 400 ms | 44.1 kHz mono |

Quy tắc cứng:
1. Không file nào bắt đầu/kết thúc khi biên độ > 1 % full-scale (328/32768).
2. Không file nào vượt trần true peak ở bảng trên.
3. Loop phải liền mạch — xem mục "Loop" bên dưới (**định nghĩa đã sửa**).
4. SFX không giành audio focus của luồng live (`focus: none`, `usage: notification`).
5. Nhạc quà phải duck tiếng phòng xuống 0.3 trong 200 ms, khôi phục 1.0 trong 600 ms.
6. `soundEnabled = false` → không phát bất kỳ SFX nào (chặn ở tầng service).

## Về tiêu chí loop — "seam < 100 mẫu" đã được thay bằng định nghĩa đúng

Prompt §2.1 quy tắc 3 đòi `|a[0] − a[-1]| < 100 mẫu`. **Đòi hỏi này vô nghĩa về
mặt vật lý** với file nền yên tĩnh: một ambience 32 kHz có biến thiên nội tại
`|a[i+1] − a[i]|` tới hàng nghìn đơn vị (đo được p99 ≈ 1 200–2 800 mẫu). Một điểm
nối lệch 653 mẫu vì thế **không nghe thấy** — nó nhỏ hơn bước nhảy tự nhiên của
chính file.

Tiêu chí dùng để nghiệm thu (đã ghi trong `audio_fix.py`):

1. **seam ≤ p99(|Δ|) của chính file** (tốt nhất ≤ 50 % p99); và
2. **năng lượng 50 ms đầu vs 50 ms cuối lệch < 1,5 dB** ← đây mới là thứ gây
   tiếng "bơm"/"cụp" khi loop.

Đo được: bản **gốc** `amb_night` tuy seam chỉ 93 mẫu nhưng lệch năng lượng
**+2,87 dB** → có tiếng bơm thật. Bộ vá sửa được năng lượng nhưng làm seam xấu đi
(181). Cách làm trong repo này đạt **cả hai**:

| File | seam (mẫu) | p99 Δ nội tại | seam/p99 | E(50 ms đầu−cuối) | Kết luận |
|---|---|---|---|---|---|
| `amb_night.wav` (gốc) | 93 | 2 778 | 0,033 | **+2,87 dB** | ✗ có bơm |
| `amb_night.wav` (bộ vá) | 181 | 2 121 | 0,085 | −0,85 dB | ✗ seam xấu hơn |
| **`amb_night.wav` (hiện tại)** | **0** | 2 187 | **0,000** | **+0,00 dB** | ✅ |
| `amb_water.wav` (gốc) | 1 294 | 2 794 | 0,463 | +0,39 dB | ✗ seam lớn |
| `amb_water.wav` (bộ vá) | 653 | 1 199 | 0,545 | −0,66 dB | ✗ seam lớn |
| **`amb_water.wav` (hiện tại)** | **1** | 1 281 | **0,001** | **+0,00 dB** | ✅ |

Cách đạt: crossfade phần **ĐẦU** file với vật liệu nằm ngay **sau** điểm loop, sao
cho `out[0] = x[L]` — khi đó mẫu cuối `x[L−1]` và mẫu đầu `x[L]` là hai mẫu liền
nhau trong nguồn, nên bước nhảy wrap-around bằng đúng một delta tự nhiên. Sau đó
chọn `L` tại chỗ có `|x[L] − x[L−1]|` nhỏ nhất và năng lượng 2 đầu cân bằng.

> Bảng trên mô tả `amb_night.wav` / `amb_water.wav` **trước khi bị gỡ** ở v3.12.0.
> Không có file nền nào trong bundle hiện tại, nên "Loop" ở mục 3 của quy tắc cứng
> không áp dụng cho file nào đang ship.

## Tái lập

`04-tools/audio_fix.py` và `01-source/` thuộc cấu trúc bàn giao cũ, không còn trong
cây nguồn hiện tại. Script còn lại và dùng được:

```powershell
$py = "C:\Users\dunuk\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe"

# đo các file SFX đang ship (PASS/FAIL theo chuẩn ở bảng trên)
& $py -I tools/verify_gift_sounds_3d.py

# sinh lại toàn bộ 5 file nhạc quà + tự kiểm tra phổ
node tools/gen_gift_stings.mjs
```

## Lớp code liên quan

- `lib/core/audio/ambient_sound.dart` — 5 SFX (precache, throttle, mute). Không còn
  phần ambience: hai bed đã bị gỡ ở v3.12.0.
- `lib/features/gift/gift_sound_service.dart` — nhạc quà, ducking, dispose.
- Không dùng `AudioPool` của audioplayers cho tim vì cần giới hạn 6 lần/giây;
  dùng pool 3 player xoay vòng thủ công (nhẹ hơn và kiểm soát được throttle).

## Giới hạn cần biết

Bộ file này là **bản sửa kỹ thuật của các file tổng hợp bằng DSP**. Nó sửa được
click, lệch loudness và loop — nhưng **không** biến tiếng synthesizer thành tiếng
thật. Muốn chất lượng thương mại phải thay bằng SFX/nhạc có bản quyền (mục 2.5
của prompt; xem `03-docs/ASSET_SPECS.md`).
