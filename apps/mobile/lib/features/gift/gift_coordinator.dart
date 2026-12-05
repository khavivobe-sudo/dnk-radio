/// GiftCoordinator — single entry for every accepted `gift:received` event.
///
/// Dedupes (socket vs local REST echo), merges combos for the banner stack,
/// feeds the [PriorityVFXQueueManager], the VIP ribbon and the host overlay
/// (flights + audio). Pure Dart + notifiers: fully unit-testable.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/models/models.dart';
import 'gift_combo.dart';
import 'gift_config.dart';
import 'gift_effect_queue.dart';
import 'vfx/vip_timeline.dart';

class VipRibbonData {
  const VipRibbonData({
    required this.eventId,
    required this.text,
    this.durationMs = kVipDurationMs,
  });
  final String eventId;
  final String text;
  final int durationMs;
}

class GiftCoordinator {
  GiftCoordinator({NowMs? now, int maxQueueLength = 12})
      : tracker = ComboTracker(now: now),
        queue = PriorityVFXQueueManager(maxQueueLength: maxQueueLength);

  final ComboTracker tracker;
  final PriorityVFXQueueManager queue;

  /// Banner stack changes (slots list snapshot).
  final ValueNotifier<List<GiftBannerSlot>> slots =
      ValueNotifier<List<GiftBannerSlot>>(const <GiftBannerSlot>[]);

  /// Active VIP ribbon (null when none).
  final ValueNotifier<VipRibbonData?> ribbon = ValueNotifier<VipRibbonData?>(null);

  final StreamController<GiftEvent> _accepted =
      StreamController<GiftEvent>.broadcast(sync: true);

  /// Every event that passed the de-dupe (drives flights + audio in the host).
  Stream<GiftEvent> get accepted => _accepted.stream;

  final List<String> _seenIds = <String>[];
  final List<String> _seenCombo = <String>[];
  Timer? _pruneTimer;
  bool _disposed = false;

  bool _firstSeen(List<String> list, String key) {
    if (list.contains(key)) return false;
    list.add(key);
    if (list.length > 300) list.removeRange(0, 100);
    return true;
  }

  /// Returns false when the event is a duplicate (socket + local echo).
  bool ingest(GiftEvent raw) {
    if (_disposed) return false;
    final gift = resolveGift(raw.gift);
    if (giftById(gift.code) == null) return false; // only the 5 gifts exist
    if (raw.eventId.isNotEmpty && !_firstSeen(_seenIds, raw.eventId)) return false;
    if (raw.comboKey != null && raw.comboCount != null) {
      final ck = '${raw.comboKey}#${raw.comboCount}';
      if (!_firstSeen(_seenCombo, ck)) return false;
    }
    final e = GiftEvent(
      eventId: raw.eventId,
      roomId: raw.roomId,
      gift: gift,
      sender: raw.sender,
      receiver: raw.receiver,
      startsAtMs: raw.startsAtMs,
      count: raw.count,
      durationMs: gift.durationMs,
      comboId: raw.comboId,
      comboSeq: raw.comboSeq,
      comboKey: raw.comboKey,
      comboCount: raw.comboCount,
      paidDiamonds: raw.paidDiamonds,
    );

    tracker.merge(e);
    slots.value = tracker.slots;
    _schedulePrune();

    if (gift.renderType != kRenderComboToast) {
      queue.enqueue(GiftVfxItem(
        eventId: e.eventId.isEmpty ? '${e.comboKey}#${e.comboCount}#${e.sender.id}' : e.eventId,
        giftId: gift.code,
        priority: gift.priority,
        durationMs: gift.durationMs,
        renderType: gift.renderType,
        event: e,
      ));
    }
    if (isVipGift(gift.code)) {
      ribbon.value = VipRibbonData(
        eventId: e.eventId,
        text: '🌟 ${e.sender.displayName} vừa thắp sáng bầu trời bằng '
            'Vũ Điệu Sao Băng tặng cho ${e.receiver.displayName}!',
        durationMs: gift.durationMs,
      );
    }
    _accepted.add(e);
    return true;
  }

  void _schedulePrune() {
    _pruneTimer?.cancel();
    final ms = tracker.nextExpiryInMs();
    if (ms == null) return;
    _pruneTimer = Timer(Duration(milliseconds: ms + 20), () {
      if (_disposed) return;
      tracker.prune();
      slots.value = tracker.slots;
      _schedulePrune();
    });
  }

  void clearRibbon() {
    if (!_disposed) ribbon.value = null;
  }

  /// Room leave: cancels timers, drops queued effects.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _pruneTimer?.cancel();
    queue.clear();
    queue.dispose();
    slots.dispose();
    ribbon.dispose();
    _accepted.close();
  }
}
