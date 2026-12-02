import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models/models.dart';

/// Industry-standard 9:16 Livestream Safe Zone (TikTok LIVE / Bigo Live / YYEVA).
///
/// Reference on a 1080×1920 vertical canvas:
///  * Top    12% (~230 px) excluded for DJ host header & viewer count pill.
///  * Bottom 34% (~653 px, from ~1267 px down) excluded for live chat stream,
///    interaction bar, and gift tray (spec range: 32%–36%).
///  * Right  12% (~130 px) excluded for floating hearts & right utility rail.
///  * Left    4% (~43 px) subtle breathing margin.
///
/// All primary gift subjects and dynamic `mask_text`/`mask_image` sender banners
/// MUST stay inside [rectFor]. Ambient sparkles may feather softly outward to 0 alpha.
abstract final class LivestreamSafeZone {
  static const double topFraction = 0.12;
  static const double bottomFraction = 0.34;
  static const double rightFraction = 0.12;
  static const double leftFraction = 0.04;
  static const double rightLimitFraction = 1.0 - rightFraction;

  static Rect rectFor(Size screen) {
    final l = screen.width * leftFraction;
    final t = screen.height * topFraction;
    final r = screen.width * (1.0 - rightFraction);
    final b = screen.height * (1.0 - bottomFraction);
    return Rect.fromLTRB(l, t, r, b);
  }

  static Offset centerFor(Size screen) => rectFor(screen).center;

  /// Bottom offset from the bottom of the screen to place a dynamic YYEVA
  /// `mask_text`/`mask_image` banner inside the lower edge of the Safe Zone,
  /// cleanly ABOVE the live chat & gift controls.
  static double bannerBottomInset(Size screen) =>
      screen.height * bottomFraction + 10.0;
}

/// Authoritative YYEVA dynamic personalization mask coordinates & timeline
/// for the flagship `dnk_universe` gift (8.0s @ 24 FPS = 192 frames,
/// authored against the 750×1334 visible YYEVA portrait canvas).
abstract final class DnkUniverseMaskSpec {
  static const String code = 'dnk_universe';
  static const double referenceWidth = 750.0;
  static const double referenceHeight = 1334.0;
  static const int fps = 24;
  static const int totalFrames = 192;
  static const int durationMs = 8000;

  /// `mask_image` (sender avatar) centered at (46%, 39%) with diameter 144px
  /// on 750×1334, active during frames 60..108 (2.5s..4.5s).
  static const double maskImageCenterXFraction = 0.46;
  static const double maskImageCenterYFraction = 0.39;
  static const double maskImageDiameterRefPx = 144.0;
  static const int maskImageStartFrame = 60;
  static const int maskImageEndFrame = 108;
  static const double maskImageStartSec = maskImageStartFrame / fps;
  static const double maskImageEndSec = maskImageEndFrame / fps;

  /// `mask_text` (sender → receiver ribbon) inside y = 740..792px and
  /// maxWidth = 580px on 750×1334, active during frames 108..156 (4.5s..6.5s).
  static const double maskTextTopRefPx = 740.0;
  static const double maskTextBottomRefPx = 792.0;
  static const double maskTextMaxWidthRefPx = 580.0;
  static const int maskTextStartFrame = 108;
  static const int maskTextEndFrame = 156;
  static const double maskTextStartSec = maskTextStartFrame / fps;
  static const double maskTextEndSec = maskTextEndFrame / fps;

  static double maskImageDiameterFor(Size screen) =>
      (maskImageDiameterRefPx / referenceWidth) * screen.width;

  static Offset maskImageCenterFor(Size screen) => Offset(
        screen.width * maskImageCenterXFraction,
        screen.height * maskImageCenterYFraction,
      );

  static Rect maskTextBandFor(Size screen) {
    final top = (maskTextTopRefPx / referenceHeight) * screen.height;
    final bottom = (maskTextBottomRefPx / referenceHeight) * screen.height;
    final maxW = (maskTextMaxWidthRefPx / referenceWidth) * screen.width;
    // Center horizontally around x = 46% (left 4%..88% safe span) while capping width.
    final centerX = screen.width * 0.46;
    final minLeft = screen.width * LivestreamSafeZone.leftFraction;
    final maxRight = screen.width * LivestreamSafeZone.rightLimitFraction;
    final clampedW = math.min(maxW, maxRight - minLeft);
    final left = (centerX - clampedW / 2)
        .clamp(minLeft, math.max(minLeft, maxRight - clampedW))
        .toDouble();
    return Rect.fromLTWH(left, top, clampedW, math.max(24.0, bottom - top));
  }

  static bool isMaskImageActive(double elapsedSec) =>
      elapsedSec >= maskImageStartSec && elapsedSec <= maskImageEndSec;

  static bool isMaskTextActive(double elapsedSec) =>
      elapsedSec >= maskTextStartSec && elapsedSec <= maskTextEndSec;

  /// Smooth 0..1 envelope with soft 0.25s enter/exit fades for clean overlay.
  static double envelope(double elapsedSec, double startSec, double endSec) {
    if (elapsedSec < startSec || elapsedSec > endSec) return 0.0;
    const fade = 0.25;
    if (elapsedSec < startSec + fade) {
      return ((elapsedSec - startSec) / fade).clamp(0.0, 1.0);
    }
    if (elapsedSec > endSec - fade) {
      return ((endSec - elapsedSec) / fade).clamp(0.0, 1.0);
    }
    return 1.0;
  }
}

/// 3-Tier Virtual Gift Ladder (TikTok LIVE / Bigo Live standard).
enum GiftLadderTier {
  /// Quick, high-frequency gifts (1–99 Diamonds, 3–4.5s, 512×512 / 750×750, < 1 MB).
  /// Routed through the Light Channel + Horizontal Combo Banner (`×2, ×10, ×99`);
  /// safely shed/dropped under extreme room flood without blocking luxury gifts.
  small,

  /// Mid-tier Safe-Zone showcase gifts (199–799 Diamonds, 5–6s, 750×1334, < 1–2 MB).
  /// Routed through the Serial Heavy Queue.
  medium,

  /// Full-screen Luxury / VIP Hero gifts (899+ Diamonds, 6.5–15s, 750×1334 / 1080×1920, < 2–3 MB).
  /// Highest priority in the Serial Heavy Queue with dynamic `mask_text`/`mask_image` VIP ribbon.
  luxury;

  static GiftLadderTier ofGift(GiftDef gift) {
    final r = gift.rarity.toLowerCase().trim();
    if (r == 'common' || r == 'rare') return GiftLadderTier.small;
    if (r == 'epic') return GiftLadderTier.medium;
    if (r == 'legendary') return GiftLadderTier.luxury;
    if (gift.diamonds <= 120) return GiftLadderTier.small;
    if (gift.diamonds <= 799) return GiftLadderTier.medium;
    return GiftLadderTier.luxury;
  }

  bool get isSmall => this == GiftLadderTier.small;
  bool get isHeavySerial => this != GiftLadderTier.small;

  String get badgeLabel {
    switch (this) {
      case GiftLadderTier.small:
        return 'QUÀ NHỎ · COMBO';
      case GiftLadderTier.medium:
        return 'QUÀ TRUNG · YYEVA';
      case GiftLadderTier.luxury:
        return 'SIÊU QUÀ VIP';
    }
  }
}

/// Low-end device & accessibility degradation profile.
enum GiftDegradationMode {
  /// Hardware-decoded YYEVA Split-Alpha MP4 via GPU shader (`shaders/vap_alpha.frag`).
  full,

  /// Plays once via lightweight 60fps transparent vector scene (no heavy video decode).
  reduced,

  /// Zero video/heavy animation: static gift icon card + animated sender/combo badge.
  staticFallback;

  String get label {
    switch (this) {
      case GiftDegradationMode.full:
        return 'Đầy đủ (GPU YYEVA)';
      case GiftDegradationMode.reduced:
        return 'Mượt nhẹ (Tiết kiệm pin)';
      case GiftDegradationMode.staticFallback:
        return 'Tĩnh (Siêu nhẹ · Chống lag)';
    }
  }
}

/// Global toggleable degradation preference (runtime low-RAM protection).
final ValueNotifier<GiftDegradationMode> giftDegradationMode =
    ValueNotifier<GiftDegradationMode>(GiftDegradationMode.full);

/// Cheap, offline heuristics for "this phone should not decode video gifts".
///
/// The gift renderer is the single most expensive thing this app does: a
/// full-screen 1080p H.264 decode plus a per-pixel alpha shader. On a 2015-era
/// phone with 1.5–2 GB of RAM that is the difference between "the room plays
/// smoothly" and "the whole UI drops to 12 fps the moment someone sends a gift".
///
/// There is no reliable public API for RAM class, so this uses two signals the
/// app already has for free, both of which are *conservative* — a wrong guess
/// toward `full` only costs some frames, while a wrong guess toward `static`
/// would rob a capable phone of the whole effect:
///
///  1. **Android SDK level.** API 23–25 is Android 6–7.1, a band whose devices
///     were built to 2015-era budgets. Those get `reduced` (vector scenes, no
///     video decode) unless the user explicitly picks something else.
///  2. **Renderer name.** A software renderer (`swiftshader`, `llvmpipe`) means
///     no usable GPU — emulators and a few very cheap SoCs. Those get
///     `staticFallback`: even a vector scene would be painted on the CPU.
///
/// Anything newer or better keeps `full`. The user's manual choice in the gift
/// sheet always wins; this only runs once at boot and never overrides a saved
/// preference.
GiftDegradationMode detectDefaultDegradationMode({
  required int androidSdkInt,
  required bool softwareRenderer,
  required bool reduceMotion,
}) {
  if (softwareRenderer) return GiftDegradationMode.staticFallback;
  // The OS accessibility setting is a stronger signal than hardware: the user has
  // literally asked for less motion.
  if (reduceMotion) return GiftDegradationMode.reduced;
  if (androidSdkInt > 0 && androidSdkInt <= 25) return GiftDegradationMode.reduced;
  return GiftDegradationMode.full;
}

/// Active entry in the Light Channel horizontal Combo Banner stack.
class SmallComboBannerEntry {
  SmallComboBannerEntry({
    required this.comboKey,
    required this.event,
    required this.count,
    required this.updatedAtMs,
    this.pulseGeneration = 1,
  });

  final String comboKey;
  final GiftEvent event;
  int count;
  int updatedAtMs;
  int pulseGeneration;
}

/// Anti-OOM, Two-Channel Tiered Playback Queue Controller.
///
/// Enforces the exact industry Livestream Virtual Gifting memory contract:
///  1. **Light Channel (Small Tier)**:
///     - Never blocks the full-screen Serial Queue.
///     - Coalesces rapid taps by `senderId:giftCode` into up to 2 sliding
///       horizontal Combo Banners (`×1 → ×2 → ×10 → ×99`).
///     - Overload Shedding: when small gift bursts exceed [maxSmallBurstsPerSecond]
///       or degradation is active, redundant small visual animations are dropped
///       while Combo Banner counts stay 100% accurate.
///  2. **Heavy Serial Channel (Medium & Luxury Tier)**:
///     - Uses an explicit `giftQueue` + `isPlaying` lock (`maxConcurrent = 1`).
///     - Luxury gifts sort ahead of Medium gifts (FIFO tie-breaker), capped at [maxHeavyQueue].
///     - Strictly enforces `onFinished() → clear() → playNext()`: every active
///       heavy slot is explicitly cleared and its GPU resources released BEFORE
///       popping the next item from `giftQueue`.
class TieredGiftQueueController extends ChangeNotifier {
  TieredGiftQueueController({
    this.maxHeavyQueue = 25,
    this.maxComboSlots = 2,
    this.comboLinger = const Duration(milliseconds: 3600),
    this.maxSmallBurstsPerSecond = 6,
    this.onBeforePlayNext,
  });

  final int maxHeavyQueue;
  final int maxComboSlots;
  final Duration comboLinger;
  final int maxSmallBurstsPerSecond;

  /// Hook invoked inside `clear()` before `playNext()` so the UI/player can
  /// deterministically release `VideoPlayerController` & bitmap memory.
  final VoidCallback? onBeforePlayNext;

  // ---- Heavy Serial Channel (Medium + Luxury) ----
  final List<GiftEvent> _giftQueue = <GiftEvent>[];
  GiftEvent? _activeHeavy;
  bool _isPlaying = false;
  int _activeHeavyCount = 1;

  // ---- Light Channel (Small Tier + Combo Banners) ----
  final List<SmallComboBannerEntry> _comboBanners = <SmallComboBannerEntry>[];
  final Map<String, Timer> _comboTimers = <String, Timer>{};
  final List<int> _recentSmallTimestamps = <int>[];
  int _droppedSmallAnimations = 0;

  // ---- Observability getters ----
  List<GiftEvent> get giftQueue => List<GiftEvent>.unmodifiable(_giftQueue);
  GiftEvent? get activeHeavy => _activeHeavy;
  int get activeHeavyCount => _activeHeavyCount;
  bool get isPlaying => _isPlaying;
  List<SmallComboBannerEntry> get comboBanners =>
      List<SmallComboBannerEntry>.unmodifiable(_comboBanners);
  int get droppedSmallAnimations => _droppedSmallAnimations;

  /// Enqueues an authoritative [GiftEvent] into the appropriate channel.
  ///
  /// Returns `true` if a small-tier visual mini-animation should also fire,
  /// or `false` if it was coalesced / shed under overload (Combo Banner still updates).
  bool enqueue(GiftEvent event, {int? nowMs}) {
    final tier = GiftLadderTier.ofGift(event.gift);
    if (tier.isSmall) {
      return _acceptSmall(event, nowMs ?? DateTime.now().millisecondsSinceEpoch);
    }
    _acceptHeavy(event);
    return true;
  }

  bool _acceptSmall(GiftEvent event, int nowMs) {
    final comboKey = '${event.sender.id}:${event.gift.code}';
    final existingIdx = _comboBanners.indexWhere((b) => b.comboKey == comboKey);
    if (existingIdx >= 0) {
      final entry = _comboBanners[existingIdx];
      entry.count += event.count;
      entry.updatedAtMs = nowMs;
      entry.pulseGeneration++;
      _armComboExpiry(comboKey);
    } else {
      if (_comboBanners.length >= maxComboSlots) {
        final oldest = _comboBanners.removeAt(0);
        _comboTimers.remove(oldest.comboKey)?.cancel();
      }
      _comboBanners.add(
        SmallComboBannerEntry(
          comboKey: comboKey,
          event: event,
          count: event.count,
          updatedAtMs: nowMs,
        ),
      );
      _armComboExpiry(comboKey);
    }

    // Sliding 1-second flood window for overload shedding of redundant mini visuals
    _recentSmallTimestamps.removeWhere((ts) => nowMs - ts > 1000);
    final overloaded = _recentSmallTimestamps.length >= maxSmallBurstsPerSecond ||
        giftDegradationMode.value == GiftDegradationMode.staticFallback;
    _recentSmallTimestamps.add(nowMs);
    if (overloaded) {
      _droppedSmallAnimations++;
      notifyListeners();
      return false;
    }
    notifyListeners();
    return true;
  }

  void _armComboExpiry(String comboKey) {
    _comboTimers.remove(comboKey)?.cancel();
    _comboTimers[comboKey] = Timer(comboLinger, () {
      _comboTimers.remove(comboKey);
      _comboBanners.removeWhere((b) => b.comboKey == comboKey);
      notifyListeners();
    });
  }

  void _acceptHeavy(GiftEvent event) {
    // Coalesce burst of identical sender + gift while currently playing
    final current = _activeHeavy;
    if (_isPlaying &&
        current != null &&
        current.sender.id == event.sender.id &&
        current.gift.code == event.gift.code) {
      _activeHeavyCount += event.count;
      notifyListeners();
      return;
    }

    _giftQueue.add(event);
    // Luxury gifts take priority over Medium gifts; FIFO by startsAtMs within same tier.
    _giftQueue.sort((a, b) {
      final ta = GiftLadderTier.ofGift(a.gift).index;
      final tb = GiftLadderTier.ofGift(b.gift).index;
      if (ta != tb) return tb.compareTo(ta);
      return a.startsAtMs.compareTo(b.startsAtMs);
    });
    if (_giftQueue.length > maxHeavyQueue) {
      _giftQueue.removeLast();
    }

    if (!_isPlaying) {
      playNext();
    } else {
      notifyListeners();
    }
  }

  /// Strict anti-OOM lifecycle: clears the active player & VRAM handles BEFORE advancing.
  void clear() {
    _activeHeavy = null;
    _activeHeavyCount = 1;
    _isPlaying = false;
    onBeforePlayNext?.call();
    notifyListeners();
  }

  /// Called by the active heavy player when playback completes or errors.
  void onFinished() {
    clear();
    playNext();
  }

  /// Pops the next queued Medium/Luxury gift if no heavy player is running.
  void playNext() {
    if (_isPlaying || _giftQueue.isEmpty) return;
    final next = _giftQueue.removeAt(0);
    _activeHeavy = next;
    _activeHeavyCount = next.count;
    _isPlaying = true;
    notifyListeners();
  }

  /// Purges all queues (e.g., when leaving the live room).
  void clearAll() {
    for (final t in _comboTimers.values) {
      t.cancel();
    }
    _comboTimers.clear();
    _comboBanners.clear();
    _giftQueue.clear();
    _recentSmallTimestamps.clear();
    clear();
  }

  @override
  void dispose() {
    for (final t in _comboTimers.values) {
      t.cancel();
    }
    _comboTimers.clear();
    super.dispose();
  }
}
