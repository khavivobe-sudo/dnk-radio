import 'dart:async';

import 'package:flutter/foundation.dart';

/// 3D Alpha-Channel Gift Rendering Engine Type:
/// - `pag`: Tencent PAG vector/GPU animation (< 150–500 KB) for stickers, halos, VIP frames
/// - `vap`: Tencent VAP H.264 MP4 RGB+Alpha split video + AAC audio (1.5–6 MB)
enum AlphaGiftRenderer {
  pag,
  vap;

  static AlphaGiftRenderer parse(String? raw) =>
      raw == 'vap' ? AlphaGiftRenderer.vap : AlphaGiftRenderer.pag;
}

class VapPagGiftPlayRequest {
  const VapPagGiftPlayRequest({
    required this.eventId,
    required this.giftCode,
    required this.giftName,
    required this.diamonds,
    required this.renderer,
    required this.durationMs,
    required this.senderId,
    required this.senderDisplayName,
    this.senderAvatarUrl,
    this.vapxPersonalized = false,
    this.globalMarquee = false,
    this.r2AssetUrl,
    this.count = 1,
    required this.enqueuedAtMs,
  });

  final String eventId;
  final String giftCode;
  final String giftName;
  final int diamonds;
  final AlphaGiftRenderer renderer;
  final int durationMs;
  final String senderId;
  final String senderDisplayName;
  final String? senderAvatarUrl;
  final bool vapxPersonalized;
  final bool globalMarquee;
  final String? r2AssetUrl;
  final int count;
  final int enqueuedAtMs;

  int get totalValue => diamonds * count;

  /// Dynamic VAPX slot dictionary injected into the 3D scene (e.g. `sieu_xe_neon`).
  Map<String, String> get vapxSlotPayload => <String, String>{
        if (vapxPersonalized) '[sender_name]': senderDisplayName,
        if (vapxPersonalized && senderAvatarUrl != null)
          '[sender_avatar]': senderAvatarUrl!,
      };
}

/// Sequential GPU-Safe Playback Queue for 3D Alpha-Channel VAP & PAG Gifts.
///
/// Guarantees:
///  1. **Zero GPU OOM on Budget Android**: At most ONE `vap` H.264 hardware decoder
///     runs at any instant (`activeVapGift`). Subsequent `vap` gifts wait in a
///     bounded priority queue (highest `totalValue` first, FIFO tie-breaker).
///  2. **Instant Combo Stickers**: Lightweight `pag` gifts (`cafe_sua_da`,
///     `dia_than_vinyl`) update [activePagSticker] & increment [comboCounter]
///     immediately without stalling behind a 9-second full-screen Dragon VAP clip.
///  3. **Global Marquee Stream**: Mega gifts (`rong_anh_sang`, >= 4999 Diamonds)
///     emit onto [globalMarqueeStream] to attract listeners across rooms.
class VapPagGiftPlaybackQueue {
  VapPagGiftPlaybackQueue({this.maxPendingVap = 25});

  final int maxPendingVap;

  final List<VapPagGiftPlayRequest> _pendingVap = <VapPagGiftPlayRequest>[];
  final ValueNotifier<VapPagGiftPlayRequest?> activeVapGift =
      ValueNotifier<VapPagGiftPlayRequest?>(null);
  final ValueNotifier<VapPagGiftPlayRequest?> activePagSticker =
      ValueNotifier<VapPagGiftPlayRequest?>(null);
  final ValueNotifier<int> comboCounter = ValueNotifier<int>(0);
  final StreamController<VapPagGiftPlayRequest> globalMarqueeStream =
      StreamController<VapPagGiftPlayRequest>.broadcast();

  Timer? _vapCompletionTimer;
  String? _lastPagComboKey;

  int get pendingVapCount => _pendingVap.length;
  bool get isPlayingVap => activeVapGift.value != null;

  void enqueue(VapPagGiftPlayRequest request) {
    if (request.globalMarquee) {
      globalMarqueeStream.add(request);
    }

    if (request.renderer == AlphaGiftRenderer.pag) {
      final comboKey = '${request.senderId}:${request.giftCode}';
      if (_lastPagComboKey == comboKey) {
        comboCounter.value += request.count;
      } else {
        _lastPagComboKey = comboKey;
        comboCounter.value = request.count;
      }
      activePagSticker.value = request;
      return;
    }

    // Heavy VAP MP4 Alpha-Channel Video -> Strict Sequential Hardware Decode Queue
    _pendingVap.add(request);
    _pendingVap.sort((a, b) {
      final byVal = b.totalValue.compareTo(a.totalValue);
      if (byVal != 0) return byVal;
      return a.enqueuedAtMs.compareTo(b.enqueuedAtMs);
    });

    if (_pendingVap.length > maxPendingVap) {
      // Shed lowest-value tail item when flooded
      _pendingVap.removeLast();
    }

    if (activeVapGift.value == null) {
      _pumpNextVap();
    }
  }

  void _pumpNextVap() {
    _vapCompletionTimer?.cancel();
    if (_pendingVap.isEmpty) {
      activeVapGift.value = null;
      return;
    }
    final next = _pendingVap.removeAt(0);
    activeVapGift.value = next;
    _vapCompletionTimer = Timer(
      Duration(milliseconds: next.durationMs.clamp(500, 20000)),
      _pumpNextVap,
    );
  }

  /// Explicit completion hook invoked when native VAP player finishes early or errors.
  void completeCurrentVap() {
    _pumpNextVap();
  }

  void dispose() {
    _vapCompletionTimer?.cancel();
    _pendingVap.clear();
    activeVapGift.dispose();
    activePagSticker.dispose();
    comboCounter.dispose();
    globalMarqueeStream.close();
  }
}
