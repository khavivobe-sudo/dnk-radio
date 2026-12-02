# VAPX & PAG 3D Alpha-Channel Gift Asset Specification

## 1. Signature Vietnamese 3D & Alpha-Channel Gift Catalog

| Gift Code | Display Name | Diamonds | Renderer | Target Size | Special Runtime Capabilities |
|---|---|---:|---|---|---|
| `cafe_sua_da` | Cà phê Sữa Đá | 10 | `pag` | `< 150 KB` | Corner bounce sticker + rapid combo counter |
| `dia_than_vinyl` | Đĩa Nhạc Vinyl Phát Sáng | 99 | `pag` | `< 500 KB` | 4s glowing vinyl halo around seated speaker avatar |
| `phao_hoa_sai_gon` | Pháo Hoa Đêm Sài Gòn | 499 | `vap` | `~1.5 MB` | Half-screen alpha-channel fireworks + AAC sting + light haptic |
| `sieu_xe_neon` | Siêu Xe Thể Thao Neon | 1999 | `vap` (`vapx`) | `~3.0 MB` | Diagonal 3D supercar drift + VAPX dynamic `[sender_avatar]` & `[sender_name]` |
| `rong_anh_sang` | Rồng Ánh Sáng Radio | 4999 | `vap` | `~4.5 MB` | Full-screen alpha-channel dragon + spatial audio + global cross-room marquee |

## 2. VAP (MP4 Alpha Split) Metadata Contract (`vapc`)

Each VAP MP4 asset stored on Cloudflare R2 (`r2://dnk-gifts/vap/<code>_<tier>.mp4`) packs RGB frames and grayscale Alpha masks in a single H.264 stream decoded by hardware silicon (`MediaCodec` / `VideoToolbox`):

```json
{
  "info": {
    "v": 2,
    "f": 240,
    "w": 720,
    "h": 1280,
    "fps": 30,
    "videoW": 1088,
    "videoH": 1280,
    "aFrame": [720, 0, 360, 640],
    "rgbFrame": [0, 0, 720, 1280],
    "isVapx": 1
  },
  "src": [
    { "srcId": "sender_avatar", "srcType": "img", "srcTag": "[sender_avatar]", "w": 128, "h": 128, "style": "circle" },
    { "srcId": "sender_name", "srcType": "txt", "srcTag": "[sender_name]", "w": 320, "h": 56, "color": "#FFD978", "style": "bold" }
  ]
}
```

## 3. GPU & Cache Lifecycle Rules

1. Preload high-probability catalog gifts onto local disk (`<temp>/dnk_gift_assets/`) with SHA-256 / content-length truncation checks before rendering.
2. `GiftPlaybackQueue` enforces `maxConcurrentHeavyDecoders = 1`. While one `vap` effect is playing, incoming `pag` combo stickers may increment counters, while subsequent `vap` effects wait in priority order (sorted by `diamonds DESC, createdAt ASC`, capped at 25 queued items).
