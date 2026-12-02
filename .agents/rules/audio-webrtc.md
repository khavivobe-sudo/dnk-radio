---
trigger: glob
globs:
  - "apps/mobile/**"
description: Enforce Opus Speech/Music Dual-Mode, RED/FEC, MediaEngineAdapter, Headset Mic Routing, Android 14+ ForegroundService, and iOS CallKit/PushKit rules.
---

# Mobile Audio, WebRTC & OS Background Rules

1. **Transport Abstraction (`MediaEngineAdapter`)**: All live room audio interactions must go through `MediaEngineAdapter` so the UI and `LiveRoomController` decouple cleanly from Cloudflare Realtime SFU, P2P WebRTC fallback, and LL-HLS passive listener streams.
2. **Dual Opus Broadcast Modes**:
   - **Speech / Talk Mode (`AudioBroadcastMode.speechMono`)**: Mono `32–48 kbps` Opus (`ptime=20`), enable hardware WebRTC `echoCancellation`, `noiseSuppression`, `autoGainControl`, `usedtx=1`, `useinbandfec=1`, and `RED` (`red/48000/2`).
   - **DJ Music / Singing Mode (`AudioBroadcastMode.djMusicStereo`)**: Stereo `96–128 kbps` Opus (`stereo=1;sprop-stereo=1;maxaveragebitrate=128000`), keep `RED` + `useinbandfec=1`, and explicitly **disable** aggressive speech `noiseSuppression`, `autoGainControl`, and voice isolation so acoustic instruments and Soundboard Lofi mixes are never clipped. Never use proprietary cloud-locked noise filters (`livekit_noise_filter`).
3. **Headset & Bluetooth Mic Input Routing**: Enumerate and route audio inputs explicitly via `AudioManager` on Android (`GET_DEVICES_INPUTS` / `setCommunicationDevice` / Bluetooth SCO) and `AVAudioSession` on iOS (`availableInputs` / `setPreferredInput`). Automatically prefer newly connected wired or Bluetooth headset microphones over the built-in bottom mic, and expose a manual Mic Input Selector in the room UI.
4. **Android 14+ & iOS Background Survival**:
   - Android `AndroidManifest.xml` must declare `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MICROPHONE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `RECORD_AUDIO`, and `POST_NOTIFICATIONS`, verifying permissions while the Activity is foregrounded before starting the service.
   - iOS `Info.plist` must declare `UIBackgroundModes` (`audio`, `voip`) and `NSMicrophoneUsageDescription`, wired to the CallKit/PushKit seat-invitation and background-audio bridge.
5. **60 FPS Frame Budget**: Never call `notifyListeners()` on a screen-wide controller for heart pulses, audio levels, or batch chat ticks. Keep live chat in a bounded `150`-item circular ring buffer (`ChatRingBuffer`) backed by `ValueNotifier` and `ListView.builder`, and run 3D VAP/PAG gifts strictly one-at-a-time through `GiftPlaybackQueue`.
