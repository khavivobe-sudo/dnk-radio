import 'dart:async';

import 'package:flutter/material.dart';

import 'app_colors.dart';

// ============================================================================
// DNK Radio — the house changes its light with the real clock.
//
// Five lighting moods (“thời khắc”) blend continuously across the day, so the
// app is never quite the same twice: warm copper at dusk, plum-black at
// midnight, silver-violet before dawn, rose-gold at sunrise and a calm slate
// daylight. Every arch, hairline and backdrop reads [DayPalette] instead of
// fixed ink, so the whole product drifts with the sky outside.
// ============================================================================

/// The house's five lighting moods.
enum DayPhase {
  midnight(
    'Nửa đêm',
    'Giờ của những giọng ca còn thức cùng bạn.',
    DnkColors.gold,
  ),
  predawn(
    'Rạng sáng',
    'Không gian lạnh dần, ánh bạc trước bình minh.',
    Color(0xFFB9C7E6),
  ),
  dawn(
    'Bình minh',
    'Ánh hồng đầu tiên chạm vào cửa vòm.',
    Color(0xFFF0B98C),
  ),
  day(
    'Ban ngày',
    'Ngôi nhà sáng trong và tĩnh tại.',
    Color(0xFFE7D6A8),
  ),
  dusk(
    'Hoàng hôn',
    'Ánh đồng ấm quay lại sau một ngày dài.',
    Color(0xFFE8A85C),
  );

  const DayPhase(this.label, this.poetry, this.accentHint);

  /// Vietnamese label shown in settings / debug.
  final String label;

  /// One poetic line shown in the day-phase card.
  final String poetry;

  /// Accent preview colour for the phase chips.
  final Color accentHint;

  bool get isDaylight => this == day || this == dawn;

  /// Phase boundaries: dusk 18–21, midnight 21–3, predawn 3–6, dawn 6–9,
  /// day 9–18.
  static DayPhase forTime(DateTime time) {
    final h = time.hour + time.minute / 60.0;
    if (h >= 18 && h < 21) return DayPhase.dusk;
    if (h >= 21 || h < 3) return DayPhase.midnight;
    if (h < 6) return DayPhase.predawn;
    if (h < 9) return DayPhase.dawn;
    return DayPhase.day;
  }

  /// Short “HH:mm” copy for the current phase window.
  String get window {
    switch (this) {
      case DayPhase.midnight:
        return '21:00 – 03:00';
      case DayPhase.predawn:
        return '03:00 – 06:00';
      case DayPhase.dawn:
        return '06:00 – 09:00';
      case DayPhase.day:
        return '09:00 – 18:00';
      case DayPhase.dusk:
        return '18:00 – 21:00';
    }
  }
}

/// The full runtime palette the house is lit with at a given minute.
///
/// Exposed as a [ThemeExtension] so any widget can read it with
/// `Theme.of(context).extension<DayPalette>()` (or [DayPhaseScope.paletteOf]).
@immutable
class DayPalette extends ThemeExtension<DayPalette> {
  const DayPalette({
    required this.phase,
    required this.ink,
    required this.ink2,
    required this.surface,
    required this.surface2,
    required this.surface3,
    required this.border,
    required this.borderSoft,
    required this.moon,
    required this.accent,
    required this.haze,
    required this.skyTop,
    required this.skyMid,
    required this.skyBottom,
  });

  /// Nearest discrete mood (for labels / debug); the colours themselves are
  /// continuously interpolated.
  final DayPhase phase;

  // ---- ink / surfaces
  final Color ink;
  final Color ink2;
  final Color surface;
  final Color surface2;
  final Color surface3;
  final Color border;
  final Color borderSoft;

  // ---- moonlight / accent / atmospheric glow
  final Color moon;
  final Color accent;
  final Color haze;

  // ---- backdrop gradient
  final Color skyTop;
  final Color skyMid;
  final Color skyBottom;

  LinearGradient get sky => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [skyTop, skyMid, skyBottom],
      );

  /// A soft radial wash of the current ambient colour.
  RadialGradient get hazeGlow => RadialGradient(
        colors: [haze.withValues(alpha: 0.22), haze.withValues(alpha: 0.06), Colors.transparent],
        stops: const [0.0, 0.45, 1.0],
      );

  // ---------------------------------------------------------------- presets
  static const DayPalette midnight = DayPalette(
    phase: DayPhase.midnight,
    ink: DnkColors.ink,
    ink2: DnkColors.ink2,
    surface: DnkColors.surface,
    surface2: DnkColors.surface2,
    surface3: DnkColors.surface3,
    border: DnkColors.border,
    borderSoft: DnkColors.borderSoft,
    moon: DnkColors.moon,
    accent: DnkColors.gold,
    haze: Color(0xFFD4A24C),
    skyTop: Color(0xFF0A0A18),
    skyMid: DnkColors.surface,
    skyBottom: Color(0xFF231A2B),
  );

  static const DayPalette predawn = DayPalette(
    phase: DayPhase.predawn,
    ink: Color(0xFF06070D),
    ink2: Color(0xFF0A0C15),
    surface: Color(0xFF10131F),
    surface2: Color(0xFF161B2B),
    surface3: Color(0xFF1E2538),
    border: Color(0xFF2D3552),
    borderSoft: Color(0xFF202639),
    moon: Color(0xFFD8E6FF),
    accent: Color(0xFFC9A96A),
    haze: Color(0xFF7897D6),
    skyTop: Color(0xFF070A15),
    skyMid: Color(0xFF10131F),
    skyBottom: Color(0xFF232B42),
  );

  static const DayPalette dawn = DayPalette(
    phase: DayPhase.dawn,
    ink: Color(0xFF0B0709),
    ink2: Color(0xFF130D10),
    surface: Color(0xFF1B1316),
    surface2: Color(0xFF23191D),
    surface3: Color(0xFF2D2126),
    border: Color(0xFF433034),
    borderSoft: Color(0xFF2D2226),
    moon: Color(0xFFFFD9C4),
    accent: Color(0xFFE8B56B),
    haze: Color(0xFFF0A487),
    skyTop: Color(0xFF140A11),
    skyMid: Color(0xFF1B1316),
    skyBottom: Color(0xFF332224),
  );

  static const DayPalette day = DayPalette(
    phase: DayPhase.day,
    ink: Color(0xFF0B0B11),
    ink2: Color(0xFF101118),
    surface: Color(0xFF171923),
    surface2: Color(0xFF1E2130),
    surface3: Color(0xFF262B3C),
    border: Color(0xFF39415C),
    borderSoft: Color(0xFF242B3C),
    moon: Color(0xFFE6F1FF),
    accent: Color(0xFFD9AE5C),
    haze: Color(0xFFBFC6D8),
    skyTop: Color(0xFF0D1020),
    skyMid: Color(0xFF171923),
    skyBottom: Color(0xFF2A3044),
  );

  static const DayPalette dusk = DayPalette(
    phase: DayPhase.dusk,
    ink: Color(0xFF0A0708),
    ink2: Color(0xFF120C10),
    surface: Color(0xFF1A1116),
    surface2: Color(0xFF22161F),
    surface3: Color(0xFF2C1E28),
    border: Color(0xFF42303A),
    borderSoft: Color(0xFF2C2128),
    moon: Color(0xFFF3D7C8),
    accent: Color(0xFFE0A85A),
    haze: Color(0xFFE49A5B),
    skyTop: Color(0xFF120A11),
    skyMid: Color(0xFF1A1116),
    skyBottom: Color(0xFF2E1F24),
  );

  static DayPalette forPhase(DayPhase phase) {
    switch (phase) {
      case DayPhase.midnight:
        return midnight;
      case DayPhase.predawn:
        return predawn;
      case DayPhase.dawn:
        return dawn;
      case DayPhase.day:
        return day;
      case DayPhase.dusk:
        return dusk;
    }
  }

  /// Continuous palette for the wall clock: blends the anchor palettes so the
  /// light never “snaps” when a phase boundary passes.
  static DayPalette forTime(DateTime time) {
    final minutes = time.hour * 60.0 + time.minute + time.second / 60.0;
    // Anchor centres (minute-of-day) in chronological order, wrapping at 24h.
    const anchors = <(double, DayPalette)>[
      (0.0, midnight),
      (270.0, predawn), // 04:30
      (450.0, dawn), // 07:30
      (810.0, day), // 13:30
      (1170.0, dusk), // 19:30
      (1440.0, midnight),
    ];
    for (var i = 0; i < anchors.length - 1; i++) {
      final (start, from) = anchors[i];
      final (end, to) = anchors[i + 1];
      if (minutes >= start && minutes < end) {
        final t = (minutes - start) / (end - start);
        return from.lerp(to, Curves.easeInOut.transform(t));
      }
    }
    return midnight;
  }

  // ---------------------------------------------------------------- theme
  @override
  DayPalette copyWith({
    DayPhase? phase,
    Color? ink,
    Color? ink2,
    Color? surface,
    Color? surface2,
    Color? surface3,
    Color? border,
    Color? borderSoft,
    Color? moon,
    Color? accent,
    Color? haze,
    Color? skyTop,
    Color? skyMid,
    Color? skyBottom,
  }) {
    return DayPalette(
      phase: phase ?? this.phase,
      ink: ink ?? this.ink,
      ink2: ink2 ?? this.ink2,
      surface: surface ?? this.surface,
      surface2: surface2 ?? this.surface2,
      surface3: surface3 ?? this.surface3,
      border: border ?? this.border,
      borderSoft: borderSoft ?? this.borderSoft,
      moon: moon ?? this.moon,
      accent: accent ?? this.accent,
      haze: haze ?? this.haze,
      skyTop: skyTop ?? this.skyTop,
      skyMid: skyMid ?? this.skyMid,
      skyBottom: skyBottom ?? this.skyBottom,
    );
  }

  /// Overrides only the accent (and optionally the haze) of this palette.
  ///
  /// Purely additive: it lets the “Tuỳ biến giao diện” accent sit on top of the
  /// time-of-day light without touching the rest of the night sky.
  DayPalette withAccent(Color accent, {Color? haze}) =>
      copyWith(accent: accent, haze: haze);

  /// Blend the palette accent toward [accent] by [amount] (0..1).
  DayPalette blendAccent(Color accent, double amount) {
    final t = amount.clamp(0.0, 1.0);
    return copyWith(
      accent: Color.lerp(this.accent, accent, t) ?? accent,
      haze: Color.lerp(haze, accent, t * 0.35) ?? haze,
    );
  }

  @override
  DayPalette lerp(covariant DayPalette? other, double t) {
    if (other == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t) ?? a;
    return DayPalette(
      phase: t < 0.5 ? phase : other.phase,
      ink: c(ink, other.ink),
      ink2: c(ink2, other.ink2),
      surface: c(surface, other.surface),
      surface2: c(surface2, other.surface2),
      surface3: c(surface3, other.surface3),
      border: c(border, other.border),
      borderSoft: c(borderSoft, other.borderSoft),
      moon: c(moon, other.moon),
      accent: c(accent, other.accent),
      haze: c(haze, other.haze),
      skyTop: c(skyTop, other.skyTop),
      skyMid: c(skyMid, other.skyMid),
      skyBottom: c(skyBottom, other.skyBottom),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is DayPalette &&
        other.phase == phase &&
        other.ink == ink &&
        other.ink2 == ink2 &&
        other.surface == surface &&
        other.surface2 == surface2 &&
        other.surface3 == surface3 &&
        other.border == border &&
        other.borderSoft == borderSoft &&
        other.moon == moon &&
        other.accent == accent &&
        other.haze == haze &&
        other.skyTop == skyTop &&
        other.skyMid == skyMid &&
        other.skyBottom == skyBottom;
  }

  @override
  int get hashCode => Object.hash(
        phase,
        ink,
        ink2,
        surface,
        surface2,
        surface3,
        border,
        borderSoft,
        moon,
        accent,
        haze,
        skyTop,
        skyMid,
        skyBottom,
      );
}

/// Process-wide clock that recomputes the palette every minute.
///
/// A single instance is kept so non-widget code (audio, analytics, debug
/// settings) can read the current mood, while the widget tree listens through
/// [DayPhaseScope].
class DayPhaseState extends ChangeNotifier {
  DayPhaseState._();

  static final DayPhaseState instance = DayPhaseState._();

  static const Duration _tick = Duration(seconds: 60);

  DayPhase? _override;
  DayPalette _palette = DayPalette.midnight;
  Timer? _timer;
  DateTime Function() _clock = DateTime.now;

  DayPhase get phase => _palette.phase;
  DayPalette get palette => _palette;
  DayPhase? get override => _override;
  bool get isOverridden => _override != null;

  /// The wall-clock time the palette is following (or the debug override).
  DateTime get now => _clock();

  /// Starts the once-a-minute ticker (idempotent).
  void start() {
    _recompute(force: true);
    _timer ??= Timer.periodic(_tick, (_) => _recompute());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// Debug override used by settings: `null` follows the real clock.
  void setOverride(DayPhase? phase) {
    if (_override == phase) return;
    _override = phase;
    _recompute(force: true);
  }

  /// Freezes the clock for QA (`null` restores the real one).
  void debugSetClock(DateTime? fixed) {
    _clock = fixed == null ? DateTime.now : () => fixed;
    _recompute(force: true);
  }

  void _recompute({bool force = false}) {
    final time = _clock();
    final effective = _override;
    final palette = effective == null ? DayPalette.forTime(time) : DayPalette.forPhase(effective);
    if (!force && palette == _palette) return;
    _palette = palette;
    notifyListeners();
  }
}

/// Makes the live [DayPalette] available to the whole widget tree.
///
/// Place one high above `MaterialApp`; anything below can read it without
/// importing the clock. Widgets keep working (midnight palette) when no scope
/// exists — unit tests and isolated previews stay deterministic.
class DayPhaseScope extends InheritedNotifier<DayPhaseState> {
  const DayPhaseScope({
    super.key,
    required DayPhaseState state,
    required super.child,
  }) : super(notifier: state);

  static DayPhaseState? maybeStateOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DayPhaseScope>()?.notifier;

  static DayPhaseState stateOf(BuildContext context) =>
      maybeStateOf(context) ?? DayPhaseState.instance;

  /// Current palette, without creating a dependency.
  static DayPalette paletteOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<DayPhaseScope>();
    return scope?.notifier?.palette ?? DayPhaseState.instance.palette;
  }
}
