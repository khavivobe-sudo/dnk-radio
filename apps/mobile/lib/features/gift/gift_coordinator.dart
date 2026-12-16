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
    this.senderName,
    this.senderVipTier = 0,
    this.receiverName,
    this.roomId,
    this.roomTitle,
  });
  final String eventId;
  final String text;
  final int durationMs;
  final String? senderName;
  final int senderVipTier;
  final String? receiverName;
  final String? roomId;
  final String? roomTitle;
}

class GiftCoordinator {
  GiftCoordinator({NowMs? now, int maxQueueLength = 12})
      : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch),
        tracker = ComboTracker(now: now),
        queue = PriorityVFXQueueManager(maxQueueLength: maxQueueLength);

  final NowMs _now;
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

  /// Echo-reconciliation TTL for `comboKey#comboCount`.
  ///
  /// REST + socket echoes of the exact same tap arrive within milliseconds
  /// (bounded safely at 2.5 s for slow 3G), whereas a fresh backend combo
  /// window reset (`COMBO_WINDOW_MS = 3500 ms`) cannot legitimately reuse
  /// `comboCount = 1` until >= 3.5 s later (even with network jitter).
  static const int _kComboEchoDedupMs = 2500;

  final List<String> _seenIds = <String>[];
  final Map<String, int> _recentComboPositions = <String, int>{};
  final Map<String, ({int atMs, bool isLocal})> _recentFingerprints =
      <String, ({int atMs, bool isLocal})>{};
  int _vfxSeq = 0;
  Timer? _pruneTimer;
  bool _disposed = false;
  bool get isDisposed => _disposed;

  bool hasSeenEventId(String eventId) =>
      eventId.isNotEmpty && _seenIds.contains(eventId);

  bool _firstSeen(List<String> list, String key) {
    if (list.contains(key)) return false;
    list.add(key);
    if (list.length > 300) list.removeRange(0, 100);
    return true;
  }

  /// Returns false when the event is a duplicate (socket + local REST echo +
  /// Lane-0 batch frame).
  ///
  /// Critical invariant for consecutive gifts:
  /// Backend combo windows reset `comboCount` back to `1` after 3.5 s, so
  /// `comboKey#comboCount` is NOT globally unique across a live session!
  /// Deduping `comboKey#comboCount` with a bounded [_kComboEchoDedupMs] TTL
  /// cleanly collapses REST/socket echoes of the same tap while guaranteeing
  /// consecutive gifts sent across combo resets NEVER silently drop VFX.
  bool ingest(GiftEvent raw) {
    if (_disposed) return false;
    final gift = resolveGift(raw.gift);
    if (giftById(gift.code) == null) return false; // only the 6 official gifts
    if (raw.eventId.isNotEmpty && !_firstSeen(_seenIds, raw.eventId)) return false;

    final nowMs = _now();
    final isLocal = raw.eventId.isEmpty || raw.eventId.startsWith('local-');

    if (raw.comboKey != null && raw.comboCount != null) {
      final ck = '${raw.comboKey}#${raw.comboCount}';
      final prevAt = _recentComboPositions[ck];
      if (prevAt != null && nowMs - prevAt < _kComboEchoDedupMs) {
        return false;
      }
      _recentComboPositions[ck] = nowMs;
      if (_recentComboPositions.length > 96) {
        _recentComboPositions.removeWhere(
          (_, at) => nowMs - at >= _kComboEchoDedupMs,
        );
      }
    } else {
      // Fallback dedup ONLY when a synthetic `local-...` echo collides with a
      // real server event lacking comboKey/comboCount within a 2 s window.
      final fp = '${raw.roomId}|${raw.sender.id}|${raw.receiver.id}|${gift.code}|${raw.count}';
      final prev = _recentFingerprints[fp];
      if (prev != null &&
          nowMs - prev.atMs < 2000 &&
          prev.isLocal != isLocal) {
        _recentFingerprints.remove(fp);
        return false;
      }
      _recentFingerprints[fp] = (atMs: nowMs, isLocal: isLocal);
      if (_recentFingerprints.length > 64) {
        _recentFingerprints.removeWhere((_, v) => nowMs - v.atMs > 5000);
      }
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
        eventId: e.eventId.isEmpty
            ? 'vfx-${++_vfxSeq}-${gift.code}'
            : e.eventId,
        giftId: gift.code,
        priority: gift.priority,
        durationMs: gift.durationMs,
        renderType: gift.renderType,
        event: e,
      ));
    }
    if (isVipGift(gift.code)) {
      final vipText = switch (gift.code) {
        kGiftGalaxyWedding =>
          '👑 ${e.sender.displayName} vừa mở Hôn Lễ Ngân Hà tặng cho ${e.receiver.displayName}!',
        kGiftAuroraSymphony =>
          '🌌 ${e.sender.displayName} vừa tấu Bản Giao Hưởng Cực Quang 1314 tặng cho ${e.receiver.displayName}!',
        _ =>
          '🌟 ${e.sender.displayName} vừa thắp sáng bầu trời bằng Vũ Điệu Sao Băng tặng cho ${e.receiver.displayName}!',
      };
      ribbon.value = VipRibbonData(
        eventId: e.eventId,
        text: vipText,
        durationMs: gift.durationMs,
        senderName: e.sender.displayName,
        senderVipTier: e.sender.vipTier,
        receiverName: e.receiver.displayName,
        roomId: e.roomId,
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
