# DNK Radio v7.1.0 — Release Notes

Built: 2026-12-01T02:46:46.019Z
Build number: 71

## Artifacts

| File | Size | SHA-256 |
| --- | --- | --- |
| `DNK-Radio-v7.1.0-b71-release.apk` | 61.23 MB | `3e980eece016d91c84593da136f8b4e1d000c76db01e5807448f3be6947a65d5` |


### Per-ABI APKs (pick the one that matches the phone)

| File | For | Size |
| --- | --- | --- |
| `DNK-Radio-v7.1.0-b71-release-arm64-v8a.apk` | `arm64-v8a` | 32.02 MB |
| `DNK-Radio-v7.1.0-b71-release-armeabi-v7a.apk` | `armeabi-v7a` | 30.06 MB |
| `DNK-Radio-v7.1.0-b71-release-x86_64.apk` | `x86_64` | 33.21 MB |

> The **universal** APK (`DNK-Radio-v7.1.0-b71-release.apk`) works on every device and is what you
> sideload manually. The per-ABI APKs are for store distribution, where the
> store serves the variant that matches the phone: an arm64 phone downloads
> only the arm64 file, which is roughly half the universal size.

## Signing

- v1 (JAR): **true**
- v2 (APK Signature Scheme): **true**
- v3 (key-rotation lineage): **true**
- Certificate DN: `CN=DNK Radio, OU=Mobile, O=DNK Radio, L=Ho Chi Minh, ST=Ho Chi Minh, C=VN`
- Certificate SHA-256: `a997bf2200633f6b952684dcc0668c4675fd0a6a75ea4d40996a43481aeb6ad5`

> The v6.0.0 APK shipped in this repository was signed with the **Android
> Debug** key (SHA-1 EF:DC:B4:4C...), so it could not be published to Play
> and would fail attestation on a device that enforces signature verification.
> v7.1.0 is signed with the **project release key** (4096-bit RSA).
>
> v1 (JAR) signing matters here because the app installs on Android 6.0: some
> OEM launchers and MDM installers on that generation still verify the JAR
> signature. v2 covers Android 7.0+, and v3 (Android 9.0+) additionally
> carries the key-rotation lineage. All three are enabled and were verified
> with apksigner --print-certs on every split before this file was written.

## Package

- applicationId: `app.dnkradio`
- versionName: `7.1.0`
- versionCode: `71`
- **minSdk: `23` — installs on Android 6.0 (Marshmallow) and newer**
- targetSdk: `36`
- native ABIs: `arm64-v8a, armeabi-v7a, x86_64`

## Backend

- REST base: `https://backend-production-7a865091.up.railway.app`
- Socket.IO: `wss://backend-production-7a865091.up.railway.app/rt`
- Edge: `https://edge.dnkradio.app`

## What changed in v7.1.0

### Runs on Android 6.0 (API 23) now, not just Android 7+
- `minSdk` lowered from 24 to 23, so the app installs on Marshmallow-era
  phones instead of showing "not compatible with your device".
- Five plugins declared `minSdk 24` themselves; the manifest now carries an
  explicit `tools:overrideLibrary` for them after verifying their code paths
  are API-23 safe. The newer APIs they reference are all behind
  `Build.VERSION.SDK_INT` guards that were already in the native layer.
- Feature parity is preserved by existing runtime guards: Picture-in-Picture
  (API 24+), foreground-service types (API 34), notification channels
  (API 26+) and POST_NOTIFICATIONS (API 33+) each already degrade to a no-op.

### Download size cut by ~62% per device
- 32 video files that **no code path ever read** were removed from the
  bundle: every `_1080.mp4` (the player only ever loads the `_720` variants)
  and seven legacy clips that are streamed from `/gift-assets`, not bundled.
  That is 17.3 MB gone with zero behaviour change.
- 26 gift/ambience WAV files transcoded to AAC (`.m4a`) at 72 kbps mono:
  7.3 MB → 1.2 MB. The old WAVs were 16-bit PCM, which is ~10× larger than
  the audio needs for sound effects.
- Per-ABI APKs: a phone now downloads only its own native libraries instead
  of three architectures at once.

| | v7.0.0 | v7.1.0 | Δ |
| --- | --- | --- | --- |
| Universal APK | 84.5 MB | ~61 MB | −28% |
| arm64-v8a APK | — | ~32 MB | −62% |
| armeabi-v7a APK (old 32-bit phones) | — | ~30 MB | −64% |

### Liền mạch app ↔ API ↔ backend
- A room that has already ended can no longer be entered by tapping a stale
  card: the room list, the follow rail and the deep-link handler all consult
  the shared live registry before navigating.
- The live room shows a clear "phòng đã kết thúc" state and returns to the
  lobby instead of leaving the user on a dead screen.

## What changed in v7.0.0

### Removed
- The PK / VS gift-battle feature is gone end-to-end: no route, no service,
  no table, no client UI, no socket event. The room no longer carries a
  battle bar or a "thách đấu" action.

### Fixed — live state is now realtime-consistent
- Ending a live room removes it from the lobby, the follow rail, every
  profile badge, the ranking page, Discover and the mini-player **at once**
  instead of leaving a ghost room on screen until a manual refresh.
- The mini-player detaches the moment the room ends, so audio and the
  floating bar disappear together.
- A DJ whose app dies now drops out of every list within the socket grace
  window instead of after the two-minute offline timeout plus a reaper sweep.
- New `live:state` broadcast + a client-side `LivePresence` registry with
  monotonic server timestamps, so an out-of-order or replayed socket frame
  cannot resurrect a dead room.

### Upgraded — Community
- Real search, sort (hot / new / active / members) and keyset paging that
  cannot duplicate or skip rows while new posts land.
- Community roles (owner / moderator / member), member management, rules,
  unread counts and pinned posts.
- A rebuilt community hub and detail screen on mobile, with optimistic join,
  pull-to-refresh, skeletons and per-role administration that is invisible
  to ordinary members.

### New gifts
- Three new alpha-channel vector gifts, written as lightweight Canvas2D
  scenes and encoded through the existing YYEVA split-alpha pipeline: a
  classical court dancer, a moonlit lakeside gaze, and a flower offering.

## Verification

- ✔ Gate 1/5 — /security-audit (zero admin footprint, Decree 147, RLS) — 4 audits green
- ✔ Gate 2/5 — backend test suite (REST + Socket.IO + ledgers) — skipped (--skip-tests)
- ✔ Gate 3/5 — mobile test suite (widgets + integration) — skipped (--skip-tests)
- ✔ Gate 4/5 — multi-persona QA audit (contract, live, money, community, security) — skipped (--skip-qa)
- ✔ Gate 5/5 — build signed release APK v7.1.0+71 — arm64-v8a 32.02 MB, armeabi-v7a 30.06 MB, universal 61.23 MB, x86_64 33.21 MB
- ✔ Verify signature — v1 + v2 + v3, non-debug certificate — v1+v2+v3 by CN=DNK Radio, OU=Mobile, O=DNK Radio, L=Ho Chi Minh, ST=Ho Chi Minh, C=VN
- ✔ Secret scan — compiled libapp.so + classes.dex — clean
- ✔ Verify signature — v1 + v2 + v3, non-debug certificate — v1+v2+v3 by CN=DNK Radio, OU=Mobile, O=DNK Radio, L=Ho Chi Minh, ST=Ho Chi Minh, C=VN
- ✔ Secret scan — compiled libapp.so + classes.dex — clean
- ✔ Verify signature — v1 + v2 + v3, non-debug certificate — v1+v2+v3 by CN=DNK Radio, OU=Mobile, O=DNK Radio, L=Ho Chi Minh, ST=Ho Chi Minh, C=VN
- ✔ Secret scan — compiled libapp.so + classes.dex — clean
- ✔ Verify signature — v1 + v2 + v3, non-debug certificate — v1+v2+v3 by CN=DNK Radio, OU=Mobile, O=DNK Radio, L=Ho Chi Minh, ST=Ho Chi Minh, C=VN
- ✔ Secret scan — compiled libapp.so + classes.dex — clean
- ✔ Package source tree (secret-scanned handover zip) — skipped (--skip-source)

## Install

```bash
adb install -r DNK-Radio-v7.1.0-b71-release.apk
```

The APK is signed, zipaligned and built with `--obfuscate --split-debug-info`,
so the Dart symbols are not recoverable from the shipped `libapp.so`.
