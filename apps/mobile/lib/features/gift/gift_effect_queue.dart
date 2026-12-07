/// PriorityVFXQueueManager — sequential, never two big VFX at once.
library;

import 'package:flutter/foundation.dart';

import '../../core/models/models.dart';

/// One queued VFX playback.
class GiftVfxItem {
  const GiftVfxItem({
    required this.eventId,
    required this.giftId,
    required this.priority,
    required this.durationMs,
    required this.renderType,
    this.event,
  });

  final String eventId;
  final String giftId;
  final int priority;
  final int durationMs;
  final String renderType;
  final GiftEvent? event;
}

class PriorityVFXQueueManager extends ChangeNotifier {
  PriorityVFXQueueManager({this.maxQueueLength = 12});

  final int maxQueueLength;
  final List<GiftVfxItem> _waiting = <GiftVfxItem>[];
  final List<String> _seen = <String>[];
  GiftVfxItem? _current;
  bool _disposed = false;

  /// Item being played (null when idle). Listen to this to start/stop VFX.
  final ValueNotifier<GiftVfxItem?> current = ValueNotifier<GiftVfxItem?>(null);

  List<GiftVfxItem> get waiting => List.unmodifiable(_waiting);
  int get length => _waiting.length;
  bool get isIdle => _current == null;

  /// Returns false when the item was a duplicate.
  bool enqueue(GiftVfxItem item) {
    if (_disposed) return false;
    if (item.eventId.isNotEmpty) {
      if (_seen.contains(item.eventId)) return false;
      _seen.add(item.eventId);
      if (_seen.length > 256) _seen.removeRange(0, 64);
    }
    // Higher priority goes in front of the first strictly lower one;
    // equal priority keeps FIFO order.
    var at = _waiting.length;
    for (var i = 0; i < _waiting.length; i++) {
      if (_waiting[i].priority < item.priority) {
        at = i;
        break;
      }
    }
    _waiting.insert(at, item);
    // Cap: drop lowest priority (the newest among the lowest).
    while (_waiting.length > maxQueueLength) {
      var drop = _waiting.length - 1; // list is sorted desc, so the tail is lowest
      _waiting.removeAt(drop);
    }
    if (_current == null) _startNext();
    notifyListeners();
    return true;
  }

  /// Called by the host when the current effect finished (or on skip).
  /// When [expectedEventId] is provided, stale completions from an already-ended
  /// item are safely ignored so the next queued gift is never skipped.
  void completeCurrent({String? expectedEventId}) {
    if (_disposed) return;
    if (expectedEventId != null && _current?.eventId != expectedEventId) {
      return;
    }
    _current = null;
    _startNext();
    if (_current == null) current.value = null;
    notifyListeners();
  }

  void _startNext() {
    if (_waiting.isEmpty) return;
    _current = _waiting.removeAt(0);
    current.value = _current;
  }

  /// Drops everything (room leave).
  void clear() {
    _waiting.clear();
    _current = null;
    if (!_disposed) current.value = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    current.dispose();
    super.dispose();
  }
}
