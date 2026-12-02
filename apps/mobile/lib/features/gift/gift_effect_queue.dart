import 'dart:collection';

import 'package:flutter/foundation.dart';

import 'gift_models.dart';

/// Gói B / LUỒNG 3 — the gift effect queue (§3.5 rule 3).
///
/// Only **one** full-screen effect may play at a time: two 1080p videos at once
/// tank the frame rate and heat the phone. Gifts that arrive while something is
/// already on screen wait in a bounded FIFO queue of [maxQueued] and surface as a
/// small banner instead of overlapping video.
///
/// Everything here is synchronous, media-free logic so it can be tested without
/// a video file or a widget tree.
class GiftEffectQueueEntry {
  const GiftEffectQueueEntry({
    required this.transactionId,
    required this.giftCode,
    required this.startsAtMs,
    this.durationMs = kGiftDefaultDurationMs,
    this.count = 1,
    this.senderId = '',
    this.senderName = '',
    this.receiverName = '',
  });

  /// Idempotency key of the gift purchase (`GiftEvent.eventId`). Also accepts a
  /// server `transactionId` — see [giftEntryFromEventJson].
  final String transactionId;
  final String giftCode;
  final int startsAtMs;
  final int durationMs;

  /// Coalesced quantity (`×N`).
  final int count;
  final String senderId;
  final String senderName;
  final String receiverName;

  GiftEffectQueueEntry copyWith({int? count}) => GiftEffectQueueEntry(
    transactionId: transactionId,
    giftCode: giftCode,
    startsAtMs: startsAtMs,
    durationMs: durationMs,
    count: count ?? this.count,
    senderId: senderId,
    senderName: senderName,
    receiverName: receiverName,
  );

  /// Whether this entry carries an id usable for duplicate detection.
  bool get hasId => transactionId.isNotEmpty;
}

/// What [GiftEffectQueue.accept] decided to do with an incoming gift.
enum GiftQueueVerdict {
  /// Nothing is playing: start it now.
  playNow,

  /// The same moment is already on screen / queued: only bump its `×N` counter.
  coalesced,

  /// Already played (duplicate event): ignore entirely.
  duplicate,

  /// Waiting for the current effect to finish.
  queued,

  /// Queue is full: show a banner only, never play.
  overflowed,
}

/// Observable, bounded, duplicate-safe queue of full-screen gift effects.
class GiftEffectQueue extends ChangeNotifier {
  GiftEffectQueue({this.maxQueued = 5, this.maxSeenIds = 256})
    : assert(maxQueued >= 0, 'maxQueued must not be negative');

  /// Contract §3.5: at most 5 gifts may wait behind the current one.
  final int maxQueued;

  /// Cap on the "already played" id set so a long session cannot leak memory.
  final int maxSeenIds;

  final Queue<GiftEffectQueueEntry> _pending = Queue<GiftEffectQueueEntry>();
  final LinkedHashSet<String> _seen = LinkedHashSet<String>();
  GiftEffectQueueEntry? _current;
  bool _disposed = false;

  /// The effect currently on screen, if any.
  GiftEffectQueueEntry? get current => _current;

  /// True while a full-screen effect owns the stage.
  bool get isBusy => _current != null;

  /// Gifts waiting for their turn (oldest first).
  List<GiftEffectQueueEntry> get pending => List.unmodifiable(_pending);

  int get pendingCount => _pending.length;

  bool get isEmpty => _current == null && _pending.isEmpty;

  /// Number of distinct gift transactions seen this session.
  int get seenCount => _seen.length;

  /// True when [transactionId] already played (or is queued/playing).
  bool hasSeen(String transactionId) => _seen.contains(transactionId);

  /// Accepts an event from the room stream.
  ///
  /// * duplicate `transactionId` ⇒ [GiftQueueVerdict.duplicate] (never plays);
  /// * same gift + same sender already on screen ⇒ coalesce into `×N`;
  /// * idle ⇒ [GiftQueueVerdict.playNow] and the entry becomes [current];
  /// * busy ⇒ queue it, up to [maxQueued], else [GiftQueueVerdict.overflowed].
  GiftQueueVerdict accept(GiftEffectQueueEntry entry) {
    if (_disposed) return GiftQueueVerdict.duplicate;

    if (entry.hasId) {
      if (!_seen.add(entry.transactionId)) {
        return GiftQueueVerdict.duplicate;
      }
      _trimSeen();
    }

    final current = _current;
    if (current != null && _sameVisual(current, entry)) {
      _current = current.copyWith(count: current.count + entry.count);
      notifyListeners();
      return GiftQueueVerdict.coalesced;
    }
    for (var index = 0; index < _pending.length; index++) {
      final queued = _pending.elementAt(index);
      if (_sameVisual(queued, entry)) {
        final merged = queued.copyWith(count: queued.count + entry.count);
        final rebuilt = <GiftEffectQueueEntry>[
          for (final item in _pending) item == queued ? merged : item,
        ];
        _pending
          ..clear()
          ..addAll(rebuilt);
        notifyListeners();
        return GiftQueueVerdict.coalesced;
      }
    }

    if (current == null) {
      _current = entry;
      notifyListeners();
      return GiftQueueVerdict.playNow;
    }
    if (_pending.length >= maxQueued) {
      return GiftQueueVerdict.overflowed;
    }
    _pending.add(entry);
    notifyListeners();
    return GiftQueueVerdict.queued;
  }

  /// Marks the current effect as finished and promotes the next queued gift.
  ///
  /// Returns the entry that should start now, or `null` when the stage is clear.
  GiftEffectQueueEntry? finishCurrent() {
    if (_disposed) return null;
    _current = null;
    if (_pending.isEmpty) {
      notifyListeners();
      return null;
    }
    _current = _pending.removeFirst();
    notifyListeners();
    return _current;
  }

  /// Drops the current effect without promoting anything (leaving the room).
  void abandonCurrent() {
    if (_disposed) return;
    _current = null;
    notifyListeners();
  }

  /// Clears everything (leaving the room / disposing the host).
  void clear() {
    if (_disposed) return;
    _pending.clear();
    _current = null;
    notifyListeners();
  }

  /// Forgets the duplicate-detection history (used by tests and on rejoin).
  void resetSeen() => _seen.clear();

  /// Whether two entries are the same on-screen moment (same gift, same sender).
  bool _sameVisual(GiftEffectQueueEntry a, GiftEffectQueueEntry b) =>
      a.giftCode == b.giftCode &&
      a.senderId.isNotEmpty &&
      a.senderId == b.senderId;

  void _trimSeen() {
    while (_seen.length > maxSeenIds) {
      _seen.remove(_seen.first);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _pending.clear();
    _current = null;
    super.dispose();
  }
}

/// Builds a queue entry from a raw `gift:event` JSON map.
///
/// Reads `transactionId` when present and falls back to `eventId` (the field the
/// backend actually emits today), so dedupe works before and after LUỒNG 2.
/// Returns `null` when the payload carries no usable id.
GiftEffectQueueEntry? giftEntryFromEventJson(dynamic raw) {
  if (raw is! Map) return null;
  final json = raw.map((key, value) => MapEntry('$key', value));
  final transactionId =
      _nonEmpty(json['transactionId']) ?? _nonEmpty(json['eventId']);
  if (transactionId == null) return null;
  final gift = json['gift'];
  final giftMap = gift is Map
      ? gift.map((key, value) => MapEntry('$key', value))
      : const <String, dynamic>{};
  final sender = json['sender'];
  final senderMap = sender is Map
      ? sender.map((key, value) => MapEntry('$key', value))
      : const <String, dynamic>{};
  final receiver = json['receiver'];
  final receiverMap = receiver is Map
      ? receiver.map((key, value) => MapEntry('$key', value))
      : const <String, dynamic>{};
  final duration = _int(json['durationMs']);
  return GiftEffectQueueEntry(
    transactionId: transactionId,
    giftCode: _nonEmpty(giftMap['code']) ?? '',
    startsAtMs: _int(json['startsAtMs']),
    durationMs: duration > 0 ? duration : kGiftDefaultDurationMs,
    count: _int(json['count']) > 0 ? _int(json['count']) : 1,
    senderId: _nonEmpty(senderMap['id']) ?? '',
    senderName: _nonEmpty(senderMap['displayName']) ?? '',
    receiverName: _nonEmpty(receiverMap['displayName']) ?? '',
  );
}

String? _nonEmpty(dynamic value) {
  if (value != null && value is! String) {
    final text = '$value'.trim();
    return text.isEmpty ? null : text;
  }
  if (value is! String) return null;
  final text = value.trim();
  return text.isEmpty ? null : text;
}

int _int(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? 0;
  return 0;
}
