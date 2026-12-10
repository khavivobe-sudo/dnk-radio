import 'dart:async';
import 'dart:collection';

import 'package:flutter/material.dart';

import '../../services/audio/media_engine_adapter.dart';

/// Maximum chat lines retained in RAM inside a live room (prevents OOM in mega-rooms).
const int kMaxChatRingBufferLines = 150;

class RoomBatchChatLine {
  const RoomBatchChatLine({
    required this.id,
    required this.userId,
    required this.displayName,
    required this.kind,
    this.text = '',
    this.imageUrl,
    this.crownTier = 0,
    this.vipTier = 0,
    this.teamBadge,
    this.isHostOrSpeaker = false,
    required this.ts,
  });

  final String id;
  final String userId;
  final String displayName;
  final String kind; // 'text' | 'image_webp' | 'voice'
  final String text;
  final String? imageUrl;
  final int crownTier;
  final int vipTier;
  final String? teamBadge;
  final bool isHostOrSpeaker;
  final int ts;

  factory RoomBatchChatLine.fromJson(Map<String, dynamic> j) => RoomBatchChatLine(
        id: '${j['id'] ?? ''}',
        userId: '${j['userId'] ?? ''}',
        displayName: '${j['displayName'] ?? 'Thính giả'}',
        kind: '${j['kind'] ?? 'text'}',
        text: '${j['text'] ?? ''}',
        imageUrl: j['imageUrl']?.toString(),
        crownTier: (j['crownTier'] as num?)?.toInt() ?? 0,
        vipTier: (j['vipTier'] as num?)?.toInt() ?? (j['crownTier'] as num?)?.toInt() ?? 0,
        teamBadge: j['teamBadge']?.toString(),
        isHostOrSpeaker: j['isHostOrSpeaker'] == true,
        ts: (j['ts'] as num?)?.toInt() ?? 0,
      );
}

/// Bounded 150-line circular buffer backed by a narrow [ValueNotifier] so only
/// the `ListView.builder` chat subtree rebuilds on 250ms batch arrivals.
class ChatRingBuffer {
  ChatRingBuffer({this.capacity = kMaxChatRingBufferLines})
      : assert(capacity > 0);

  final int capacity;
  final ListQueue<RoomBatchChatLine> _queue = ListQueue<RoomBatchChatLine>();
  final ValueNotifier<List<RoomBatchChatLine>> listenable =
      ValueNotifier<List<RoomBatchChatLine>>(const <RoomBatchChatLine>[]);

  int get length => _queue.length;

  void appendBatch(Iterable<RoomBatchChatLine> incoming) {
    var changed = false;
    for (final item in incoming) {
      if (_queue.length >= capacity) {
        _queue.removeFirst();
      }
      _queue.addLast(item);
      changed = true;
    }
    if (changed) {
      listenable.value = List<RoomBatchChatLine>.unmodifiable(_queue);
    }
  }

  void clear() {
    _queue.clear();
    listenable.value = const <RoomBatchChatLine>[];
  }

  void dispose() {
    listenable.dispose();
  }
}

class GuestSeatSnapshot {
  const GuestSeatSnapshot({
    required this.index,
    required this.status,
    this.userId,
    this.displayName,
    this.avatarUrl,
    this.micMuted = false,
    this.hostMuted = false,
  });

  final int index;
  final String status; // 'empty' | 'occupied' | 'locked'
  final String? userId;
  final String? displayName;
  final String? avatarUrl;
  final bool micMuted;
  final bool hostMuted;

  factory GuestSeatSnapshot.fromJson(Map<String, dynamic> j) => GuestSeatSnapshot(
        index: (j['index'] as num?)?.toInt() ?? 0,
        status: '${j['status'] ?? 'empty'}',
        userId: j['userId']?.toString(),
        displayName: j['displayName']?.toString(),
        avatarUrl: j['avatarUrl']?.toString(),
        micMuted: j['micMuted'] == true,
        hostMuted: j['hostMuted'] == true,
      );
}

/// Client decoder for Durable Object `250ms` `room:batch` frames.
///
/// Routes high-frequency hearts to [heartDeltaNotifier], chat to [chatBuffer],
/// and enforces monotonic `seatVersion` for the 1 DJ + 4..8 Guest Seats layout.
class MicroBatchRoomDecoder {
  MicroBatchRoomDecoder({
    required this.currentUserId,
    this.mediaEngine,
    int initialSeatCount = 8,
  }) : seatsNotifier = ValueNotifier<List<GuestSeatSnapshot>>(
          List<GuestSeatSnapshot>.generate(
            initialSeatCount.clamp(4, 8),
            (i) => GuestSeatSnapshot(index: i, status: 'empty'),
          ),
        );

  final String currentUserId;
  final MediaEngineAdapter? mediaEngine;

  final ChatRingBuffer chatBuffer = ChatRingBuffer();
  final ValueNotifier<int> heartDeltaNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> heartTotalNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> listenerCountNotifier = ValueNotifier<int>(0);
  final ValueNotifier<List<GuestSeatSnapshot>> seatsNotifier;
  final StreamController<Map<String, dynamic>> giftPlayStream =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<String> soundboardFxStream =
      StreamController<String>.broadcast();
  final StreamController<Map<String, dynamic>> globalAnnouncementStream =
      StreamController<Map<String, dynamic>>.broadcast();

  int _seatVersion = 0;
  int get seatVersion => _seatVersion;

  void syncSeatVersion(int version) {
    if (version > _seatVersion) _seatVersion = version;
  }

  Future<void> ingestBatchFrame(Map<String, dynamic> frame) async {
    if (frame['t'] != 'room:batch') return;

    listenerCountNotifier.value =
        (frame['listenerCount'] as num?)?.toInt() ?? listenerCountNotifier.value;

    // 1. Priority-0 events (never dropped by server)
    final rawPriority = frame['priority'];
    if (rawPriority is List) {
      for (final item in rawPriority.whereType<Map<dynamic, dynamic>>()) {
        final kind = '${item['kind'] ?? ''}';
        final payload = (item['payload'] is Map)
            ? (item['payload'] as Map).map((k, v) => MapEntry('$k', v))
            : const <String, dynamic>{};

        switch (kind) {
          case 'seat:update':
            final incomingVer = (payload['seatVersion'] as num?)?.toInt() ?? 0;
            if (incomingVer > _seatVersion && payload['seat'] is Map) {
              _seatVersion = incomingVer;
              final updatedSeat = GuestSeatSnapshot.fromJson(
                (payload['seat'] as Map).map((k, v) => MapEntry('$k', v)),
              );
              final nextSeats = List<GuestSeatSnapshot>.from(seatsNotifier.value);
              if (updatedSeat.index >= 0 && updatedSeat.index < nextSeats.length) {
                nextSeats[updatedSeat.index] = updatedSeat;
                seatsNotifier.value = List<GuestSeatSnapshot>.unmodifiable(nextSeats);
              }
            }
            break;

          case 'tier:switch':
            if (payload['promotedUserId'] == currentUserId) {
              await mediaEngine?.applyServerTierSwitch(
                targetTier: AudioTransportTier.webrtc,
              );
            } else if (payload['passiveTier'] != null) {
              await mediaEngine?.applyServerTierSwitch(
                targetTier: AudioTransportTier.parse('${payload['passiveTier']}'),
                llHlsPlaylistUrl: payload['llHlsPlaylistUrl']?.toString(),
              );
            }
            break;

          case 'gift:play':
          case 'gift:received':
            if (!giftPlayStream.isClosed) giftPlayStream.add(payload);
            break;

          case 'global:announcement':
            if (!globalAnnouncementStream.isClosed) {
              globalAnnouncementStream.add(payload);
            }
            break;

          case 'soundboard:fx':
            final fx = payload['fxCode']?.toString();
            if (fx != null && fx.isNotEmpty && !soundboardFxStream.isClosed) {
              soundboardFxStream.add(fx);
            }
            break;
        }
      }
    }

    // 2. Chat lines -> Bounded 150-line circular ring buffer
    final rawChat = frame['chat'];
    if (rawChat is List && rawChat.isNotEmpty) {
      chatBuffer.appendBatch(
        rawChat
            .whereType<Map<dynamic, dynamic>>()
            .map((m) => RoomBatchChatLine.fromJson(m.map((k, v) => MapEntry('$k', v)))),
      );
    }

    // 3. 500ms Aggregated Heart Delta
    final rawHearts = frame['hearts'];
    if (rawHearts is Map) {
      final delta = (rawHearts['delta'] as num?)?.toInt() ?? 0;
      final total = (rawHearts['total'] as num?)?.toInt() ?? 0;
      if (delta > 0) {
        heartDeltaNotifier.value = delta;
        heartTotalNotifier.value = total;
      }
    }
  }

  void dispose() {
    chatBuffer.dispose();
    heartDeltaNotifier.dispose();
    heartTotalNotifier.dispose();
    listenerCountNotifier.dispose();
    seatsNotifier.dispose();
    giftPlayStream.close();
    soundboardFxStream.close();
    globalAnnouncementStream.close();
  }
}

/// Sleep Timer ("Hẹn giờ tắt âm thanh khi ngủ") for late-night radio listeners.
class SleepTimerController extends ChangeNotifier {
  SleepTimerController({required this.onExpired});

  final VoidCallback onExpired;
  Timer? _timer;
  int _remainingSeconds = 0;
  bool _disposed = false;

  int get remainingSeconds => _remainingSeconds;
  bool get isActive => _remainingSeconds > 0;

  void startMinutes(int minutes) {
    if (_disposed) return;
    _timer?.cancel();
    _remainingSeconds = (minutes * 60).clamp(0, 8 * 3600);
    if (_remainingSeconds == 0) {
      notifyListeners();
      return;
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_disposed) {
        t.cancel();
        return;
      }
      _remainingSeconds -= 1;
      if (_remainingSeconds <= 0) {
        _remainingSeconds = 0;
        t.cancel();
        onExpired();
      }
      if (!_disposed) notifyListeners();
    });
    notifyListeners();
  }

  void cancel() {
    _timer?.cancel();
    _remainingSeconds = 0;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

/// DJ Soundboard Mixer & Dual-Mode Opus Switcher Sheet inside Live Radio Room.
class DjSoundboardSheet extends StatelessWidget {
  const DjSoundboardSheet({
    super.key,
    required this.currentMode,
    required this.onModeChanged,
    required this.onTriggerFx,
  });

  final AudioBroadcastMode currentMode;
  final ValueChanged<AudioBroadcastMode> onModeChanged;
  final ValueChanged<String> onTriggerFx;

  static const List<(String code, String label, IconData icon)> kSoundboardPads = [
    ('lofi_rain', 'Nhạc nền Lofi Mưa', Icons.nightlight_round),
    ('applause', 'Tiếng vỗ tay', Icons.celebration_rounded),
    ('laughter', 'Tiếng cười vui', Icons.sentiment_very_satisfied_rounded),
    ('spooky_wind', 'Hiệu ứng Kể chuyện ma', Icons.auto_awesome_rounded),
    ('radio_jingle', 'Nhạc hiệu Đài Radio', Icons.radio_rounded),
  ];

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
              'Bàn trộn Âm thanh DJ (Soundboard & Opus)',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            SegmentedButton<AudioBroadcastMode>(
              segments: const [
                ButtonSegment(
                  value: AudioBroadcastMode.speechMono,
                  label: Text('Thoại Mono 48k'),
                  icon: Icon(Icons.record_voice_over_rounded),
                ),
                ButtonSegment(
                  value: AudioBroadcastMode.djMusicStereo,
                  label: Text('Nhạc/Hát Stereo 128k'),
                  icon: Icon(Icons.music_note_rounded),
                ),
              ],
              selected: <AudioBroadcastMode>{currentMode},
              onSelectionChanged: (s) => onModeChanged(s.first),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final pad in kSoundboardPads)
                  ActionChip(
                    avatar: Icon(pad.$3, size: 18),
                    label: Text(pad.$2),
                    onPressed: () => onTriggerFx(pad.$1),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
