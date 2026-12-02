# Đường đi của một món quà — từ cú chạm tới overlay

Tài liệu cho `backend/src/services/gifts.ts` và `backend/src/services/giftPipeline/`.

Một lần gửi quà đi qua năm bước. Mỗi bước **rẻ hơn** bước sau và mỗi bước có
thể từ chối mà **không giữ khoá**. Đó chính là lý do thứ tự này tồn tại: hai
khoá `SELECT … FOR UPDATE` và sáu lệnh ghi chỉ xảy ra với request đã biết chắc
là hợp lệ, chưa từng chạy, và còn trong hạn mức.

```
BƯỚC 0  kiểm tra     quà, phòng, người nhận, tự tặng, có mặt trong phòng
BƯỚC 1  idempotency  replay request đã xong; 409 khi một request cùng khoá đang chạy
BƯỚC 2  rate limit   cửa sổ trượt theo người và theo phòng
BƯỚC 3  transaction  khoá ví theo thứ tự, kiểm tra số dư, chuyển tiền,
                     ghi gift_transactions + outbox_events, commit
BƯỚC 4  sau commit   combo, room:recent, publish, đánh dấu outbox PUBLISHED
```

---

## 1. Vì sao không có Redis

Đặc tả gốc viết cho Redis và nêu tên từng khoá. Backend này có bốn runtime
dependency (`express`, `pg`, `socket.io`, `zod`) và một chính sách: không thêm
cái thứ năm. Nên mỗi cấu trúc Redis được cài lại bằng bộ nhớ trong tiến trình
(`giftPipeline/stores.ts`), **giữ nguyên tên khoá**:

| Redis | Ở đây | Ngữ nghĩa |
|---|---|---|
| `SET k v EX ttl` | `ttlStore.set(k, v, ttlMs)` | hết hạn lười, có LRU |
| `SETNX` | `ttlStore.setIfAbsent` | đọc + ghi một bước đồng bộ |
| `SADD` / `SISMEMBER` | `roomMembers.join/isMember` | tập người trong phòng |
| `ZADD` / `ZREVRANGE` | `recentGifts.add/list` | mảng sắp xếp, trần 20 |
| `INCR` + `EXPIRE` | `combos.bump(eventId, bucket)` | đếm combo khoá theo event |
| Pub/Sub `gift:{roomId}` | `emitRoom(roomId, 'gift:event', …)` | kênh Socket.IO của phòng |

**Điều quan trọng:** không có gì trong bộ nhớ là chỗ dựa cho tính đúng đắn
của **tiền**. Thứ chặn việc trừ tiền hai lần là unique index
`gift_transactions(sender_id, idempotency_key)` — nó ở trong database, sống
qua restart, và là thứ duy nhất mà hai tiến trình không thể cùng vượt qua.
Bộ nhớ chỉ làm hai việc: trả lời replay rẻ, và trả `409` sạch sẽ khi một
request cùng khoá còn đang chạy.

Chạy nhiều instance thì mỗi instance có bản sao bộ nhớ riêng. Với `roomUsers`
và `room:recent` điều đó không sao (mỗi socket chỉ gắn với một instance). Với
idempotency thì yếu hơn một chút nhưng vẫn **an toàn**: instance thứ hai
không thấy trạng thái trong bộ nhớ sẽ tra database (`findCommitted`) và trả
đúng câu trả lời của lần chạy đầu.

---

## 2. BƯỚC 0 — kiểm tra trước khi tiêu tiền

`giftPipeline/validation.ts`. Mọi kiểm tra ở đây đều đứng **trước** khoá ví:

| Kiểm tra | Kết quả khi sai |
|---|---|
| `gift:meta:{code}` — quà tồn tại và đang bật | 404 |
| phòng tồn tại và đang live | 404 / 410 |
| không tự tặng quà | 400 |
| người nhận tồn tại và không bị khoá | 404 / 400 |
| người nhận **có mặt trong phòng** | 400 |

Điểm thứ ba và thứ năm là hai lỗi thật đã sửa, không phải tính năng mới:

- Trước đây bất kỳ `receiverId` hợp lệ nào cũng nhận tiền, kể cả người không
  hề ở trong phòng. Giờ họ bị từ chối trước khi có đồng nào rời ví.
- Người nhận chỉ được cộng 60% **khi là chủ phòng**. Quà giữa hai người xem
  không còn là kênh chuyển tiền giữa hai tài khoản.

### "Có mặt trong phòng" nghĩa là gì

Ba nguồn, theo thứ tự tươi và rẻ:

1. **Chủ phòng luôn có mặt** — đây là trường hợp bình thường, kiểm tra trước
   cả ba nguồn.
2. `roomMembers` — tập trong bộ nhớ, được ghi từ **mọi** đường join/leave:
   REST `POST /rooms/:id/join` và socket `room:join`/`room:join`/`disconnecting`
   đều ghi vào cùng một chỗ (`services/rooms.ts`, `realtime/handlers.ts`).
   Đặt ở đó thay vì trong handler socket để đường REST cũng điền được.
3. `presence` — bao phủ người join qua REST mà chưa từng mở socket.
4. Database `seats` — người đang ngồi ghế.

Đặc tả nói "TTL 5 giây với fallback về DB". Ở đây TTL đó là **fallback đọc**:
khi bộ nhớ hoàn toàn không có bản ghi phòng nào (tiến trình vừa khởi động),
câu trả lời lấy từ database chứ không phải từ một tập rỗng — nên một tiến
trình lạnh cư xử y hệt một tiến trình ấm.

---

## 3. BƯỚC 1 — idempotency

`giftPipeline/idempotency.ts`. Một khoá đi qua đúng bốn trạng thái:

```
(không có) --chiếm--> PROCESSING --commit--> COMMITTED --publish--> SUCCESS
                            |                      |
                            +-------lỗi------------+--> FAILED
```

| Trạng thái | Request thứ hai nhận được | Vì sao |
|---|---|---|
| `PROCESSING` | `409` + `Retry-After: 1` | request đầu còn trong transaction; trả lời trước khi biết kết quả là nói dối |
| `COMMITTED` | đọc payload outbox: `PUBLISHED` → replay; `PENDING` → `409` | tiền đã đi nhưng chưa ai được báo |
| `SUCCESS` | **nguyên văn** câu trả lời cũ, 24 giờ | client phải thấy đúng cái nó đã thấy |
| `FAILED` | **cùng lỗi** đó | retry cùng khoá không được ra kết quả khác lần chạy thật |

`PROCESSING` chỉ được đặt **sau khi** đã qua rate limit. Một request bị chặn
vì quá nhanh không để lại gì cho client retry vào.

Mọi nhánh `FAILED` có `status < 500` đều **giải phóng khoá** (`release`), vì
một lỗi hợp lệ (thiếu kim cương, sai người nhận) thì sửa rồi gửi lại cùng khoá
là điều đúng. Lỗi 5xx thì giữ khoá một phút — đó là câu trả lời tử tế hơn.

### Khi không có trạng thái trong bộ nhớ

Tiến trình khởi động lại, hoặc request rơi vào instance khác. `findCommitted`
tra `gift_transactions` theo `(sender_id, idempotency_key)` — unique index bảo
đảm chỉ có tối đa một dòng. Nếu có, đọc payload outbox và trả đúng câu trả lời
đã công bố.

### Khi hai request cùng khoá chạy song song

Cả hai đọc "chưa có" và cùng tiến tới. Một trong hai thắng `INSERT` trong
`gift_transactions`; bên thua nhận `unique_violation` (`23505` trên Postgres,
`UNIQUE constraint failed` trên SQLite). Bên thua **không** trả 500: nó gọi
`replayKnown` và trả câu trả lời của bên thắng. Đây là lý do `isUniqueViolation`
tồn tại trong `gifts.ts`.

---

## 4. BƯỚC 2 — rate limit

`giftPipeline/rateLimit.ts`. Đặc tả làm việc này bằng một script Lua để kiểm
tra và tăng là một bước nguyên tử. `RateLimiter` ở đây là một lời gọi **đồng
bộ** vào vòng đệm cố định (`HitRing` trên `Float64Array`) — nguyên tử vì đúng
lý do đó: không có `await` nào chen vào giữa lúc đọc số lượng và lúc ghi.

| Cửa sổ | Hạn mức | Khoá | Chặn cái gì |
|---|---|---|---|
| theo người | 20 / giây | `rate:user:{userId}` | một client spam |
| full-screen theo phòng | 5 / 10 giây | `rate:fullscreen:{roomId}` | mười người cùng bắn quà legendary trong một giây |

`isFullscreen` suy ra từ `rarity === 'legendary'`, không phải thêm một cột
`is_fullscreen`: mọi quà chiếm toàn màn hình trong app đều thuộc hạng
legendary, và một cột mới cho một giá trị đã ngụ ý là một migration vô ích.

Cửa sổ theo phòng là cửa sổ chặt hơn trên thực tế: mọi quà trong catalogue hiện
tại đều legendary, nên lần gửi thứ sáu trong một phòng bị chặn bởi **hạn mức
phòng** trước khi chạm hạn mức 20/giây của người gửi. Test `gift-pipeline`
kiểm chứng cả hai: end-to-end cho cửa sổ phòng, ở tầng đơn vị cho cửa sổ người.

---

## 5. BƯỚC 3 — transaction tiền

`services/gifts.ts`, trong `db.tx`.

### Khoá ví theo thứ tự tăng dần

```ts
const firstId  = sender.id < receiverId ? sender.id : receiverId;
const secondId = sender.id < receiverId ? receiverId : sender.id;
// khoá firstId rồi secondId
```

Hai người tặng quà cho nhau cùng lúc sẽ khoá cùng hai dòng theo **hai thứ tự
ngược nhau** và deadlock. Một thứ tự toàn phần trên việc lấy khoá khiến điều
đó không thể xảy ra. SQLite vốn đã tuần tự hoá ghi nên chỉ Postgres cần
`FOR UPDATE` — `lockUserSql` lo phần khác biệt driver.

### Trong cùng transaction

1. kiểm tra số dư (402 nếu thiếu, kèm `required` và `balance`)
2. trừ người gửi, cộng XP/level
3. cộng người nhận — **chỉ khi là chủ phòng**, 60% + thưởng may mắn
4. `gift_events` (dòng sự kiện mà lịch sử và leaderboard đọc)
5. `rooms.gift_diamond_total` / `score`
6. sổ cái kép (`recordLedgerTxn`) — bút toán quà + bút toán thưởng riêng
7. VIP points (`awardVipPoints`)
8. `transactions` — hai dòng (gửi/nhận) cho lịch sử ví
9. **`gift_transactions`** — combo_count = 0 tạm, unique index trên
   `(sender_id, idempotency_key)`
10. **`outbox_events`** — PENDING, payload chứa cả `result` hoàn chỉnh

Bước 9 và 10 là của pipeline. `eventId` là **UUID v7** (`lib/ids.ts`): id sắp
theo thời gian, nên `gift_transactions` và `outbox_events` đọc theo dải là một
lần quét index tiến, và job đối soát đi theo đúng thứ tự khoá chính thay vì
phải sort.

### Vì sao combo_count bắt đầu bằng 0

Bộ đếm combo được giải sau khi commit, không nằm trong transaction tiền. Nếu
đặt nó trong transaction thì một lời gọi bộ đếm chậm sẽ giữ khoá dòng — đúng
thứ mà thứ tự năm bước này tồn tại để tránh. Giá trị 0 là chỗ giữ chỗ và
**không bao giờ** tới tay client: nó được vá vào payload trước khi công bố.

---

## 6. BƯỚC 4 — sau commit

1. `idem` → `COMMITTED`, giữ `outbox_event_id`.
2. **Combo**, idempotent theo `eventId`. Bộ đếm khoá theo `(sender, phòng,
   quà)`, có tập `seen` để một event được phát lại không đếm hai lần. Nếu bộ
   đếm hỏng thì lùi về `comboCount = 1` và tăng `dnk_gift_combo_fallback_total`
   — mất một nấc leo thang hiệu ứng thì rẻ hơn nhiều so với bỏ rơi một món quà
   đã trả tiền.
3. Ghi `payload` cuối cùng (đã có `comboCount`) vào outbox, và
   `gift_transactions.combo_count`.
4. **`room:recent:{roomId}` trước khi publish**, để người vào phòng đúng lúc
   đó thấy quà trong ticker chứ không chỉ trong overlay. Ba lần thử, backoff
   mũ, rồi tăng `dnk_gift_recent_write_fail_total`. Danh sách này là tiện ích:
   mất nó không được làm hỏng một món quà đã trừ tiền.
5. **Publish** `gift:event` (kèm `comboCount`).
6. Đánh dấu outbox `PUBLISHED`.
7. `idem` → `SUCCESS` với câu trả lời đầy đủ, TTL 24 giờ.
8. Các hiệu ứng phụ cũ, không đổi: `vip:upgraded`, `gift:combo`, chat message,
   `announceGift`, thông báo (chống spam 10 giây), `room:update`.

Thứ tự 4 → 5 → 6 là có chủ ý. Nếu tiến trình chết giữa 5 và 6, dòng outbox vẫn
`PENDING`, và job đối soát phát lại. Nếu chết sau 5 nhưng trước 6 thì sự kiện
được phát **hai lần** — điều này vô hại vì app khử trùng theo `eventId`. "Ít
nhất một lần" là ngữ nghĩa đúng ở đây; "đúng một lần" sẽ cần người nhận xác
nhận, mà một overlay live thì không có lý do gì phải xác nhận.

---

## 7. Job đối soát

`jobs/giftOutbox.ts`, đăng ký là `gift_outbox`, chạy mỗi 60 giây, timeout 20
giây, tối đa 200 dòng mỗi lượt.

Nó **không bao giờ** trừ tiền lại, chèn lại, hay chạm vào số dư. Nó chỉ đọc
`outbox_events WHERE status='PENDING'` và phát lại. Dòng cũ hơn 2 phút
(`STALE_AFTER_MS`) thì đếm (`dnk_gift_outbox_stale_total`) và **để yên**: phát
lại một món quà mười một phút trước sẽ làm overlay hiện ra từ hư không, rất lâu
sau cái khoảnh khắc nó dành cho. Con số đó là tín hiệu có gì hỏng ở thượng
nguồn.

---

## 8. Metric

| Metric | Nghĩa |
|---|---|
| `dnk_gift_pipeline_total{outcome}` | `committed`, `replay_success`, `replay_inflight`, `replay_committed`, `replay_db`, `replay_failed`, `publish_retry` |
| `dnk_gift_rate_limited_total{scope}` | `user` hoặc `fullscreen` |
| `dnk_gift_combo_fallback_total` | số lần combo phải lùi về 1 |
| `dnk_gift_recent_write_fail_total` | `room:recent` hỏng sau cả ba lần thử |
| `dnk_gift_outbox_republished_total` | dòng outbox được đối soát phát lại |
| `dnk_gift_outbox_stale_total` | dòng PENDING quá cũ, bị bỏ qua |
| `dnk_gift_outbox_pending` | gauge: còn bao nhiêu dòng chờ sau một lượt |
| `dnk_gift_recent_size{room}` | gauge: số mục trong danh sách quà gần đây |

`dnk_gift_sent_total` vẫn do `middleware/observability.ts` đếm trên response,
nên một lần replay (2xx không chuyển tiền) **không** bị đếm hai lần.

---

## 9. Kiểm thử

`backend/test/gift-pipeline.test.ts` — 10 test:

| Test | Bảo đảm điều gì |
|---|---|
| duplicate key replays and charges once | replay trả cùng `eventId`, ví chỉ bị trừ một lần, đúng một dòng `gift_transactions` |
| every committed gift leaves a PUBLISHED outbox row | đúng một dòng, `topic` đúng, payload mang event đã công bố + comboCount + total |
| combo count escalates | 1 → 2 qua hai lần gửi; dòng DB khớp với cái client được báo |
| gift to somebody not in the room | 400, **ví không đổi** |
| self-gifting | 400 |
| unknown gift code | 404, ví không đổi |
| per-room fullscreen window | đúng 5 lọt qua, lần thứ 6 là 429 + `Retry-After` |
| per-user window (đơn vị) | đúng 20 mỗi giây |
| reconciliation | PENDING → PUBLISHED; dòng cũ hơn ngưỡng thì bị đếm và **không** phát lại |
| replay after restart | xoá sạch bộ nhớ, lần gửi lại vẫn trả đúng `eventId` và `comboCount` từ database |

Cộng với 365 test toàn bộ backend: **365 / 365 xanh**.

---

## 10. Giới hạn đã biết

- **Bộ nhớ, không phải Redis.** Chạy nhiều instance thì mỗi instance giữ bản
  sao riêng. An toàn cho tiền (unique index ở DB), nhưng một `idem` đang
  `PROCESSING` trên instance A không làm instance B trả 409 ngay — B sẽ đi tới
  unique index rồi replays từ đó. Chậm hơn, không sai hơn.
- **`room:recent` là danh sách trong bộ nhớ.** Nó không phải nguồn sự thật của
  lịch sử quà; `gift_events` mới là. Nó tồn tại để ticker phòng đọc rẻ.
- **Job đối soát không có khoá phân tán.** Hai instance chạy đồng thời có thể
  cùng phát lại một dòng; app khử trùng theo `eventId`, và `UPDATE … WHERE
  status='PENDING'` khiến dòng chỉ được đánh dấu một lần.
- **Chưa có endpoint đọc `room:recent`.** Cấu trúc đã có và đã được ghi; đường
  đọc (một REST hoặc một sự kiện socket) là việc của vòng sau nếu ticker cần.
- **TTL của `gift:meta` là 10 phút.** Sửa giá có thể mất tới 10 phút mới có
  hiệu lực cho người gửi. Đây là đánh đổi có chủ ý: một combo 20 nhịp đọc map
  một lần thay vì 20 query. `invalidateGiftMeta(code)` có sẵn cho đường admin.
