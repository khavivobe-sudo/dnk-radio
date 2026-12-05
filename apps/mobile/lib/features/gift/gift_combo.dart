/// Combo merge logic for the TikTok-style banner stack (pure, clock-injected).
library;

import '../../core/models/models.dart';
import 'gift_config.dart';

typedef NowMs = int Function();

int systemNowMs() => DateTime.now().millisecondsSinceEpoch;

/// One pill in the banner stack.
class GiftBannerSlot {
  GiftBannerSlot({
    required this.comboKey,
    required this.event,
    required this.count,
    required this.lastAtMs,
    required this.expiresAtMs,
  });

  final String comboKey;
  GiftEvent event;
  int count;
  int lastAtMs;
  int expiresAtMs;

  /// Bumped on every merge so the UI can replay the `x{n}` bounce.
  int version = 0;
}

/// Merges gift events by `comboKey` within [windowMs] and caps visible slots.
class ComboTracker {
  ComboTracker({
    NowMs? now,
    this.windowMs = kComboWindowMs,
    this.maxSlots = kMaxConcurrentToastSlots,
  }) : _now = now ?? systemNowMs;

  final NowMs _now;
  final int windowMs;
  final int maxSlots;
  final List<GiftBannerSlot> _slots = <GiftBannerSlot>[];

  List<GiftBannerSlot> get slots => List.unmodifiable(_slots);

  static String keyOf(GiftEvent e) =>
      (e.comboKey != null && e.comboKey!.isNotEmpty)
          ? e.comboKey!
          : '${e.roomId}:${e.sender.id}:${e.receiver.id}:${e.gift.code}';

  /// Slot lifetime: gift duration for the flower, the combo window otherwise.
  int lifetimeMs(GiftEvent e) =>
      e.gift.code == kGiftFlower ? e.gift.durationMs : windowMs;

  /// Applies [e]; returns the slot now showing it.
  GiftBannerSlot merge(GiftEvent e) {
    final now = _now();
    prune();
    final key = keyOf(e);
    final life = lifetimeMs(e);
    for (final s in _slots) {
      if (s.comboKey == key && now - s.lastAtMs <= windowMs) {
        // Server comboCount is authoritative; local increment as fallback.
        s.count = e.comboCount ?? (s.count + e.count);
        s.event = e;
        s.lastAtMs = now;
        s.expiresAtMs = now + life;
        s.version++;
        return s;
      }
    }
    // An expired-but-unpruned slot with the same key must not linger.
    _slots.removeWhere((s) => s.comboKey == key);
    final slot = GiftBannerSlot(
      comboKey: key,
      event: e,
      count: e.comboCount ?? e.count,
      lastAtMs: now,
      expiresAtMs: now + life,
    );
    _slots.add(slot);
    while (_slots.length > maxSlots) {
      // Drop the slot that would expire first.
      var victim = _slots.first;
      for (final s in _slots) {
        if (s.expiresAtMs < victim.expiresAtMs) victim = s;
      }
      if (identical(victim, slot) && _slots.length > 1) {
        victim = _slots.firstWhere((s) => !identical(s, slot));
      }
      _slots.remove(victim);
    }
    return slot;
  }

  /// Removes expired slots; returns true if anything changed.
  bool prune() {
    final now = _now();
    final before = _slots.length;
    _slots.removeWhere((s) => s.expiresAtMs <= now);
    return _slots.length != before;
  }

  /// Ms until the earliest slot expires (null when empty).
  int? nextExpiryInMs() {
    if (_slots.isEmpty) return null;
    final now = _now();
    var best = _slots.first.expiresAtMs;
    for (final s in _slots) {
      if (s.expiresAtMs < best) best = s.expiresAtMs;
    }
    return (best - now).clamp(1, 1 << 30);
  }

  void clear() => _slots.clear();
}
