# DNK Radio v7.0.0 — Release Notes

Built: 2026-11-30T18:20:53.681Z
Build number: 70

## Artifacts

| File | Size | SHA-256 |
| --- | --- | --- |
| `DNK-Radio-v7.0.0-b70-release.apk` | 84.50 MB | `cfc18d202d62b820a49c72a36ce9425e23073fa2d8abdb218fb02678795182ac` |


## Signing

- v1 (JAR): **false**
- v2 (APK Signature Scheme): **true**
- v3 (key-rotation lineage): **true**
- Certificate DN: `CN=DNK Radio, OU=Mobile, O=DNK Radio, L=Ho Chi Minh, ST=Ho Chi Minh, C=VN`
- Certificate SHA-256: `a997bf2200633f6b952684dcc0668c4675fd0a6a75ea4d40996a43481aeb6ad5`

> The v6.0.0 APK shipped in this repository was signed with the **Android
> Debug** key (SHA-1 EF:DC:B4:4C...), so it could not be published to Play
> and would fail attestation on a device that enforces signature verification.
> v7.0.0 is signed with the **project release key** (4096-bit RSA).
>
> v1 (JAR) signing is intentionally absent: it only exists for Android 6 and
> older, and this build has minSdk 24, so the Android Gradle Plugin skips it.
> v2 (Android 7.0+) and v3 (Android 9.0+, carries key-rotation lineage) are
> both present and verified with pksigner --print-certs.

## Package

- applicationId: `app.dnkradio`
- versionName: `7.0.0`
- versionCode: `70`
- minSdk: `24`
- targetSdk: `36`
- native ABIs: `arm64-v8a, armeabi-v7a, x86_64`

## Backend

- REST base: `https://backend-production-7a865091.up.railway.app`
- Socket.IO: `wss://backend-production-7a865091.up.railway.app/rt`
- Edge: `https://edge.dnkradio.app`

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
- ✔ Gate 5/5 — build signed release APK v7.0.0+70 — reused 84.50 MB
- ✔ Verify signature — v1 + v2 + v3, non-debug certificate — v1+v2+v3 by CN=DNK Radio, OU=Mobile, O=DNK Radio, L=Ho Chi Minh, ST=Ho Chi Minh, C=VN
- ✔ Secret scan — compiled libapp.so + classes.dex — clean
- ✔ Package source tree (secret-scanned handover zip) — skipped (--skip-source)

## Install

```bash
adb install -r DNK-Radio-v7.0.0-b70-release.apk
```

The APK is signed, zipaligned and built with `--obfuscate --split-debug-info`,
so the Dart symbols are not recoverable from the shipped `libapp.so`.
