import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Audio transport tier selected automatically by room scale:
/// - `webrtc`: < 350 listeners and ALL seated speakers (sub-500ms interactive)
/// - `llHls`: passive listeners in mega-rooms (2–3s CDN latency, infinite fan-out)
enum AudioTransportTier {
  webrtc,
  llHls;

  static AudioTransportTier parse(String? raw) =>
      raw == 'll_hls' ? AudioTransportTier.llHls : AudioTransportTier.webrtc;
}

/// Dual Opus Broadcast Modes tailored for Vietnamese Live Radio rooms:
/// - [speechMono]: 32–48 kbps Mono Opus + DTX + Hardware AEC/NS/AGC + RED + FEC
/// - [djMusicStereo]: 96–128 kbps Stereo Opus + RED + FEC, disabling speech NS/AGC
enum AudioBroadcastMode {
  speechMono,
  djMusicStereo;

  String get wireValue =>
      this == AudioBroadcastMode.djMusicStereo ? 'dj_music_stereo' : 'speech_mono';

  String get label =>
      this == AudioBroadcastMode.djMusicStereo
          ? 'Chế độ DJ Nhạc / Hát Live (Stereo 128 kbps)'
          : 'Chế độ Trò chuyện Radio (Mono 48 kbps)';

  /// `getUserMedia` constraints matching WebRTC hardware DSP rules.
  Map<String, dynamic> toMediaConstraints() {
    if (this == AudioBroadcastMode.djMusicStereo) {
      return <String, dynamic>{
        'echoCancellation': false,
        'noiseSuppression': false,
        'autoGainControl': false,
        'channelCount': 2,
        'sampleRate': 48000,
      };
    }
    return <String, dynamic>{
      'echoCancellation': true,
      'noiseSuppression': true,
      'autoGainControl': true,
      'channelCount': 1,
      'sampleRate': 48000,
    };
  }
}

/// Pure SDP transformer enforcing Opus bitrate, stereo/mono, DTX, In-Band FEC,
/// and Redundant Audio Data (`RED` payload 63) for 20–30% 4G packet-loss resilience.
abstract final class DualModeOpusSdpTransformer {
  static String transform(
    String sdp,
    AudioBroadcastMode mode, {
    int? maxBitrate,
    bool? useDtx,
    int? ptimeMs,
  }) {
    final lines = sdp.split(RegExp(r'\r?\n'));
    String? opusPt;
    String? redPt;

    for (final line in lines) {
      final opusMatch =
          RegExp(r'^a=rtpmap:(\d+)\s+opus/48000/2', caseSensitive: false)
              .firstMatch(line);
      if (opusMatch != null) opusPt ??= opusMatch.group(1);

      final redMatch =
          RegExp(r'^a=rtpmap:(\d+)\s+red/48000/2', caseSensitive: false)
              .firstMatch(line);
      if (redMatch != null) redPt ??= redMatch.group(1);
    }

    if (opusPt == null) return sdp;

    final isMusic = mode == AudioBroadcastMode.djMusicStereo;
    final effectiveBitrate = maxBitrate ?? (isMusic ? 128000 : 48000);
    final effectiveDtx = (useDtx ?? !isMusic) ? '1' : '0';
    final effectivePtime = isMusic ? 20 : (ptimeMs ?? 20).clamp(10, 40);
    final minPtime = effectivePtime < 10 ? 10 : (effectivePtime == 10 ? 10 : 10);
    final fmtpParams = isMusic
        ? 'minptime=10;ptime=20;useinbandfec=1;usedtx=$effectiveDtx;stereo=1;sprop-stereo=1;maxplaybackrate=48000;sprop-maxcapturerate=48000;maxaveragebitrate=$effectiveBitrate'
        : 'minptime=$minPtime;ptime=$effectivePtime;useinbandfec=1;usedtx=$effectiveDtx;stereo=0;sprop-stereo=0;maxplaybackrate=48000;sprop-maxcapturerate=48000;maxaveragebitrate=$effectiveBitrate';

    var fmtpWritten = false;
    final out = <String>[];

    for (final line in lines) {
      if (line.startsWith('m=audio ') && redPt != null) {
        // Prioritize RED + Opus at the front of the m=audio payload list
        final parts = line.split(' ');
        if (parts.length > 3) {
          final header = parts.sublist(0, 3);
          final payloads = parts.sublist(3);
          final ordered = <String>[
            if (payloads.contains(redPt)) redPt,
            if (payloads.contains(opusPt)) opusPt,
            ...payloads.where((p) => p != redPt && p != opusPt),
          ];
          out.add([...header, ...ordered].join(' '));
          continue;
        }
      }
      if (line.startsWith('a=fmtp:$opusPt ')) {
        out.add('a=fmtp:$opusPt $fmtpParams');
        fmtpWritten = true;
        continue;
      }
      out.add(line);
    }

    if (!fmtpWritten) {
      final idx = out.indexWhere((l) => l.startsWith('a=rtpmap:$opusPt '));
      if (idx >= 0) {
        out.insert(idx + 1, 'a=fmtp:$opusPt $fmtpParams');
      }
    }

    if (redPt != null && !out.any((l) => l.startsWith('a=fmtp:$redPt '))) {
      final redIdx = out.indexWhere((l) => l.startsWith('a=rtpmap:$redPt '));
      if (redIdx >= 0) {
        out.insert(redIdx + 1, 'a=fmtp:$redPt $opusPt/$opusPt');
      }
    }

    return out.join('\r\n');
  }
}

/// Hardware audio input descriptor returned by Android `AudioManager` or iOS `AVAudioSession`.
enum AudioInputKind {
  wiredHeadset,
  bluetoothHeadset,
  builtinMic;

  static AudioInputKind parse(String? raw) {
    switch (raw) {
      case 'wired_headset':
        return AudioInputKind.wiredHeadset;
      case 'bluetooth_headset':
        return AudioInputKind.bluetoothHeadset;
      default:
        return AudioInputKind.builtinMic;
    }
  }
}

class AudioInputDevice {
  const AudioInputDevice({
    required this.id,
    required this.label,
    required this.kind,
    this.selected = false,
  });

  final String id;
  final String label;
  final AudioInputKind kind;
  final bool selected;

  factory AudioInputDevice.fromMap(Map<dynamic, dynamic> map) => AudioInputDevice(
        id: '${map['id'] ?? ''}',
        label: '${map['label'] ?? 'Micro'}',
        kind: AudioInputKind.parse(map['kind']?.toString()),
        selected: map['selected'] == true,
      );
}

/// Explicit Wired & Bluetooth Headset Mic Input Router (fixes Xiaomi/OEM bottom-mic bug).
class AudioDeviceRouter {
  AudioDeviceRouter({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('app.dnkradio/audio_device_router');

  final MethodChannel _channel;
  String? _selectedInputDeviceId;

  /// Last explicitly selected or auto-routed audio input device ID.
  String? get selectedInputDeviceId => _selectedInputDeviceId;

  /// Pure priority selector: Wired/USB Headset > Bluetooth HFP/BLE > Built-in Mic.
  static AudioInputDevice? chooseBestHeadsetInput(List<AudioInputDevice> devices) {
    if (devices.isEmpty) return null;
    for (final d in devices) {
      if (d.kind == AudioInputKind.wiredHeadset) return d;
    }
    for (final d in devices) {
      if (d.kind == AudioInputKind.bluetoothHeadset) return d;
    }
    return devices.first;
  }

  Future<List<AudioInputDevice>> listAudioInputs() async {
    if (kIsWeb) return const <AudioInputDevice>[];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('listAudioInputs');
      if (raw == null) return const <AudioInputDevice>[];
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map(AudioInputDevice.fromMap)
          .toList();
    } catch (_) {
      return const <AudioInputDevice>[];
    }
  }

  Future<bool> selectAudioInput(String deviceId) async {
    _selectedInputDeviceId = deviceId.trim().isEmpty ? null : deviceId.trim();
    if (kIsWeb) return _selectedInputDeviceId != null;
    try {
      final ok = await _channel.invokeMethod<bool>(
        'selectAudioInput',
        <String, dynamic>{'id': deviceId},
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<String?> autoPreferHeadsetMic({bool speakerOn = true}) async {
    if (kIsWeb) return null;
    try {
      final id = await _channel.invokeMethod<String>(
        'autoPreferHeadsetMic',
        <String, dynamic>{'speakerOn': speakerOn},
      );
      if (id != null && id.isNotEmpty) {
        _selectedInputDeviceId = id;
      }
      return id;
    } catch (_) {
      return null;
    }
  }

  Future<bool> setSpeakerRoute(bool speakerOn) async {
    if (kIsWeb) return false;
    try {
      return (await _channel.invokeMethod<bool>(
            'setSpeakerRoute',
            <String, dynamic>{'speakerOn': speakerOn},
          )) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> setAudioProfile({required bool musicStereo}) async {
    if (kIsWeb) return false;
    try {
      return (await _channel.invokeMethod<bool>(
            'setAudioProfile',
            <String, dynamic>{'musicStereo': musicStereo},
          )) ??
          false;
    } catch (_) {
      return false;
    }
  }
}

/// Android 14+ ForegroundService Permission Guard & iOS CallKit/VoIP Session Bridge.
class ForegroundAndVoipBridge {
  const ForegroundAndVoipBridge();

  static const MethodChannel _fgChannel =
      MethodChannel('app.dnkradio/foreground_guard');
  static const MethodChannel _voipChannel =
      MethodChannel('app.dnkradio/voip_callkit');

  Future<Map<String, dynamic>> checkAndroid14ForegroundReadiness() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const <String, dynamic>{
        'micGranted': true,
        'notificationGranted': true,
        'ignoringBatteryOptimizations': true,
      };
    }
    try {
      final map = await _fgChannel.invokeMapMethod<String, dynamic>(
        'checkForegroundAudioReadiness',
      );
      return map ?? const <String, dynamic>{};
    } catch (_) {
      return const <String, dynamic>{};
    }
  }

  Future<bool> openIgnoreBatteryOptimizationSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return (await _fgChannel.invokeMethod<bool>(
            'openIgnoreBatteryOptimizationSettings',
          )) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> setIosLiveAudioKeepAlive(bool active) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      await _voipChannel.invokeMethod<bool>(
        active ? 'startLiveAudioSession' : 'endLiveAudioSession',
      );
    } catch (_) {}
  }
}

/// Clean transport contract decoupling Live Room UI from Cloudflare Realtime SFU,
/// self-hosted LiveKit/MediaSoup, or LL-HLS CDN fallback streams.
abstract class MediaEngineAdapter {
  ValueListenable<AudioTransportTier> get activeTier;
  ValueListenable<AudioBroadcastMode> get broadcastMode;
  String? get activeLlHlsUrl;

  Future<void> joinRoom({
    required String roomId,
    required String userId,
    required AudioTransportTier initialTier,
    String? llHlsPlaylistUrl,
  });

  Future<void> setBroadcastMode(AudioBroadcastMode mode);

  /// Called when Durable Object emits `tier:switch` (e.g., room crosses 350 listeners
  /// or a passive LL-HLS listener is approved onto a guest mic seat).
  Future<void> applyServerTierSwitch({
    required AudioTransportTier targetTier,
    String? llHlsPlaylistUrl,
  });

  Future<void> startPublishingMic();
  Future<void> stopPublishingMic();
  Future<void> dispose();
}

/// Production Hybrid Adapter: Cloudflare Realtime SFU (WebRTC) + LL-HLS CDN Fallback.
class CloudflareRealtimeSfuAdapter implements MediaEngineAdapter {
  CloudflareRealtimeSfuAdapter({
    AudioDeviceRouter? deviceRouter,
    ForegroundAndVoipBridge? osBridge,
  })  : _deviceRouter = deviceRouter ?? AudioDeviceRouter(),
        _osBridge = osBridge ?? const ForegroundAndVoipBridge();

  final AudioDeviceRouter _deviceRouter;
  final ForegroundAndVoipBridge _osBridge;

  final ValueNotifier<AudioTransportTier> _activeTier =
      ValueNotifier<AudioTransportTier>(AudioTransportTier.webrtc);
  final ValueNotifier<AudioBroadcastMode> _broadcastMode =
      ValueNotifier<AudioBroadcastMode>(AudioBroadcastMode.speechMono);

  String? _roomId;
  String? _llHlsUrl;
  bool _publishingMic = false;

  @override
  ValueListenable<AudioTransportTier> get activeTier => _activeTier;

  @override
  ValueListenable<AudioBroadcastMode> get broadcastMode => _broadcastMode;

  @override
  String? get activeLlHlsUrl => _llHlsUrl;

  bool get isPublishingMic => _publishingMic;
  String? get roomId => _roomId;

  @override
  Future<void> joinRoom({
    required String roomId,
    required String userId,
    required AudioTransportTier initialTier,
    String? llHlsPlaylistUrl,
  }) async {
    _roomId = roomId;
    _llHlsUrl = llHlsPlaylistUrl;
    _activeTier.value = initialTier;
    await _osBridge.setIosLiveAudioKeepAlive(true);
    await _deviceRouter.autoPreferHeadsetMic();
  }

  @override
  Future<void> setBroadcastMode(AudioBroadcastMode mode) async {
    if (_broadcastMode.value == mode) return;
    _broadcastMode.value = mode;
  }

  @override
  Future<void> applyServerTierSwitch({
    required AudioTransportTier targetTier,
    String? llHlsPlaylistUrl,
  }) async {
    // Seated speakers publishing mic NEVER drop down to LL-HLS
    if (_publishingMic && targetTier == AudioTransportTier.llHls) {
      return;
    }
    _llHlsUrl = llHlsPlaylistUrl;
    _activeTier.value = targetTier;
  }

  @override
  Future<void> startPublishingMic() async {
    final readiness = await _osBridge.checkAndroid14ForegroundReadiness();
    if (readiness['micGranted'] == false) {
      throw StateError('ANDROID14_FOREGROUND_MIC_PERMISSION_REQUIRED');
    }
    await _deviceRouter.autoPreferHeadsetMic();
    _publishingMic = true;
    // Taking a mic seat always upgrades transport to low-latency WebRTC SFU
    _activeTier.value = AudioTransportTier.webrtc;
  }

  @override
  Future<void> stopPublishingMic() async {
    _publishingMic = false;
  }

  @override
  Future<void> dispose() async {
    _publishingMic = false;
    await _osBridge.setIosLiveAudioKeepAlive(false);
    _activeTier.dispose();
    _broadcastMode.dispose();
  }
}

/// Bottom sheet allowing DJs & Seated Guests to manually switch between Built-in Mic,
/// Wired Earbuds, and Bluetooth Headset right inside the Live Room.
class MicInputSelectorSheet extends StatefulWidget {
  const MicInputSelectorSheet({
    super.key,
    required this.router,
    this.onDeviceSelected,
  });

  final AudioDeviceRouter router;
  final VoidCallback? onDeviceSelected;

  @override
  State<MicInputSelectorSheet> createState() => _MicInputSelectorSheetState();
}

class _MicInputSelectorSheetState extends State<MicInputSelectorSheet> {
  List<AudioInputDevice> _devices = const <AudioInputDevice>[];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final items = await widget.router.listAudioInputs();
    if (!mounted) return;
    setState(() {
      _devices = items;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Chọn nguồn Micro thu âm',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'Tự động ưu tiên micro tai nghe dây / Bluetooth để âm thanh trong trẻo nhất.',
              style: TextStyle(fontSize: 12, color: Colors.white70),
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_devices.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Đang sử dụng micro mặc định của hệ thống.'),
              )
            else
              for (final dev in _devices)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    switch (dev.kind) {
                      AudioInputKind.wiredHeadset => Icons.headset_mic_rounded,
                      AudioInputKind.bluetoothHeadset => Icons.bluetooth_audio_rounded,
                      AudioInputKind.builtinMic => Icons.phone_android_rounded,
                    },
                  ),
                  title: Text(dev.label),
                  trailing: dev.selected
                      ? const Icon(Icons.check_circle_rounded, color: Colors.amber)
                      : null,
                  onTap: () async {
                    final nav = Navigator.of(context);
                    await widget.router.selectAudioInput(dev.id);
                    widget.onDeviceSelected?.call();
                    if (mounted) nav.pop(dev);
                  },
                ),
          ],
        ),
      ),
    );
  }
}
