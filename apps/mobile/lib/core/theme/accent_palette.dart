import 'package:flutter/material.dart';

import '../storage/local_store.dart';
import 'app_colors.dart';

// ============================================================================
// DNK Radio — “Tuỳ biến giao diện”.
//
// The house was gold. Some guests want rose, some want jade, some want the
// old silver moonlight. Each [AccentPalette] carries a name, a three-stop
// gradient and a single accent colour, so every screen that reads it
// (chat bubbles, buttons, aurora haze, live-room rings) drifts together.
//
// [AppearanceController] is the single source of truth: it holds the chosen
// palette, the chat bubble style, the chat text size and the two motion
// switches, persists them through the existing [LocalStore] (shared_preferences
// — no new dependency) and re-reads them the first time the app touches it.
//
// Wiring for later screens (main.dart / app.dart are owned elsewhere):
//
//   AppearanceScope(controller: AppearanceController.instance, child: ...)
//
//   final look = AppearanceScope.controllerOf(context);
//   final accent = look.accent.accent;
//
// If no scope exists, [AppearanceScope.controllerOf] falls back to the
// singleton, so a widget can read the accent even before the tree is wrapped.
// ============================================================================

/// One hand-tuned accent palette (“bảng màu nhấn”).
@immutable
class AccentPalette {
  const AccentPalette({
    required this.id,
    required this.label,
    required this.poetry,
    required this.accent,
    required this.accentBright,
    required this.accentDeep,
    required this.gradient,
  });

  /// Stable storage key — never rename without a migration.
  final String id;

  /// Vietnamese name shown in the picker.
  final String label;

  /// One poetic line under the name.
  final String poetry;

  /// Primary accent (buttons, rings, hairlines).
  final Color accent;

  /// A lighter tint for highlights and glow.
  final Color accentBright;

  /// A deeper shade for the low end of the gradient / pressed states.
  final Color accentDeep;

  /// Exactly three colours, top-left → bottom-right.
  final List<Color> gradient;

  LinearGradient get linear => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: gradient,
      );

  LinearGradient get linearSoft => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          gradient.first.withValues(alpha: 0.30),
          gradient[1].withValues(alpha: 0.16),
          gradient.last.withValues(alpha: 0.30),
        ],
      );

  RadialGradient get glow => RadialGradient(
        colors: [
          accent.withValues(alpha: 0.30),
          accent.withValues(alpha: 0.05),
          Colors.transparent,
        ],
        stops: const [0.0, 0.55, 1.0],
      );

  /// A [ColorScheme] whose primary/secondary follow this palette.
  ColorScheme schemeOf(ColorScheme base) => base.copyWith(
        primary: accent,
        onPrimary: const Color(0xFF15100A),
        secondary: accentBright,
        tertiary: accentDeep,
      );
}

/// The built-in palettes. The first one is the DNK default.
abstract final class AccentPalettes {
  static const AccentPalette gold = AccentPalette(
    id: 'dnk_gold',
    label: 'Vàng DNK',
    poetry: 'Sắc vàng của ngôi nhà, ấm như ánh đèn sân khấu.',
    accent: DnkColors.gold,
    accentBright: DnkColors.goldBright,
    accentDeep: Color(0xFFB08030),
    gradient: [Color(0xFFF7D67A), Color(0xFFE8A85C), Color(0xFFCB7E6A)],
  );

  static const AccentPalette lotus = AccentPalette(
    id: 'lotus_pink',
    label: 'Hồng Sen',
    poetry: 'Cánh sen cuối hồ, mềm và hơi ngại ngùng.',
    accent: Color(0xFFE58BA6),
    accentBright: Color(0xFFF7B9CB),
    accentDeep: Color(0xFFB25E7C),
    gradient: [Color(0xFFF9C6D4), Color(0xFFE58BA6), Color(0xFF9E5877)],
  );

  static const AccentPalette dreamPurple = AccentPalette(
    id: 'dream_purple',
    label: 'Tím Mộng',
    poetry: 'Một lớp khói tím giữa đêm, chậm và sâu.',
    accent: Color(0xFFB79BFF),
    accentBright: Color(0xFFD9CBFF),
    accentDeep: Color(0xFF7B63C9),
    gradient: [Color(0xFFDCD0FF), Color(0xFFB79BFF), Color(0xFF6C56A8)],
  );

  static const AccentPalette jade = AccentPalette(
    id: 'jade_green',
    label: 'Xanh Ngọc',
    poetry: 'Ngọc bích mát, như mặt hồ lúc sáng sớm.',
    accent: Color(0xFF7FD8B6),
    accentBright: Color(0xFFB4EFD8),
    accentDeep: Color(0xFF3F9E80),
    gradient: [Color(0xFFB4EFD8), Color(0xFF7FD8B6), Color(0xFF3B8A72)],
  );

  static const AccentPalette clayOrange = AccentPalette(
    id: 'clay_orange',
    label: 'Cam Đất',
    poetry: 'Đất nung dưới nắng chiều, mộc và thật.',
    accent: Color(0xFFEF9A5E),
    accentBright: Color(0xFFF8C79C),
    accentDeep: Color(0xFFB6653A),
    gradient: [Color(0xFFF8C79C), Color(0xFFEF9A5E), Color(0xFFA4562F)],
  );

  static const AccentPalette moonlight = AccentPalette(
    id: 'moon_silver',
    label: 'Bạc Trăng',
    poetry: 'Ánh trăng lạnh, tĩnh như một câu hát không lời.',
    accent: Color(0xFFC4CEE6),
    accentBright: Color(0xFFE6ECFA),
    accentDeep: Color(0xFF8590AC),
    gradient: [Color(0xFFF2F5FC), Color(0xFFC4CEE6), Color(0xFF7C869F)],
  );

  static const AccentPalette inkBlue = AccentPalette(
    id: 'ink_blue',
    label: 'Mực Biển',
    poetry: 'Xanh mực của đại dương lúc nửa đêm.',
    accent: Color(0xFF7FB6F2),
    accentBright: Color(0xFFB6D8FA),
    accentDeep: Color(0xFF4A7EBF),
    gradient: [Color(0xFFB6D8FA), Color(0xFF7FB6F2), Color(0xFF395F94)],
  );

  static const AccentPalette copperRed = AccentPalette(
    id: 'copper_red',
    label: 'Đồng Đỏ',
    poetry: 'Đồng đỏ trong đèn sân khấu, dứt khoát và sang.',
    accent: Color(0xFFE28A6E),
    accentBright: Color(0xFFF4BBA6),
    accentDeep: Color(0xFFA9573F),
    gradient: [Color(0xFFF4BBA6), Color(0xFFE28A6E), Color(0xFF8F4230)],
  );

  /// All palettes, DNK gold first.
  static const List<AccentPalette> all = <AccentPalette>[
    gold,
    lotus,
    dreamPurple,
    jade,
    clayOrange,
    moonlight,
    inkBlue,
    copperRed,
  ];

  static const AccentPalette fallback = gold;

  /// Looks a palette up by stored id; unknown ids fall back to [fallback].
  static AccentPalette byId(String? id) {
    if (id == null || id.isEmpty) return fallback;
    for (final p in all) {
      if (p.id == id) return p;
    }
    return fallback;
  }
}

/// Kiểu bong bóng chat.
enum ChatBubbleStyle {
  rounded('Bo tròn', 'Góc đều, mềm như mọi bong bóng cũ'),
  softSquare('Vuông mềm', 'Góc gọn, hơi vuông, dễ đọc khi chat nhanh'),
  balloon('Khí cầu', 'Một góc nhọn hướng về phía người gửi');

  const ChatBubbleStyle(this.label, this.hint);

  final String label;
  final String hint;

  static ChatBubbleStyle byId(String? id) {
    for (final s in values) {
      if (s.name == id) return s;
    }
    return ChatBubbleStyle.rounded;
  }

  /// Tailored radius used by the preview and by future chat bubbles.
  BorderRadius bubbleRadius({bool mine = true}) {
    switch (this) {
      case ChatBubbleStyle.rounded:
        return const BorderRadius.all(Radius.circular(16));
      case ChatBubbleStyle.softSquare:
        return const BorderRadius.all(Radius.circular(7));
      case ChatBubbleStyle.balloon:
        return BorderRadius.only(
          topLeft: const Radius.circular(18),
          topRight: const Radius.circular(18),
          bottomLeft: Radius.circular(mine ? 18 : 4),
          bottomRight: Radius.circular(mine ? 4 : 18),
        );
    }
  }
}

/// Cỡ chữ trong khung chat.
enum ChatTextSize {
  small('Nhỏ', 'Gọn gàng, xem được nhiều tin hơn', 0.88),
  medium('Vừa', 'Cân bằng, chuẩn của ngôi nhà', 1.0),
  large('Lớn', 'Dễ đọc từ xa, chữ nổi bật hơn', 1.18);

  const ChatTextSize(this.label, this.hint, this.scale);

  final String label;
  final String hint;

  /// Multiplier applied to chat text (1.0 = house default).
  final double scale;

  static ChatTextSize byId(String? id) {
    for (final s in values) {
      if (s.name == id) return s;
    }
    return ChatTextSize.medium;
  }
}

/// Single source of truth for “Tuỳ biến giao diện”.
///
/// Reads/writes through the app's existing [LocalStore] (shared_preferences),
/// so choices survive a restart with no new dependency.
class AppearanceController extends ChangeNotifier {
  AppearanceController({this._store});

  /// Convenience singleton — already hydrating from storage on first touch.
  static final AppearanceController instance = _bootstrap();

  static AppearanceController _bootstrap() {
    final controller = AppearanceController();
    controller.restore();
    return controller;
  }

  LocalStore? _store;
  bool _restored = false;

  AccentPalette _accent = AccentPalettes.fallback;
  ChatBubbleStyle _bubble = ChatBubbleStyle.rounded;
  ChatTextSize _textSize = ChatTextSize.medium;
  bool _motion = true;
  bool _aurora = true;

  AccentPalette get accent => _accent;
  String get accentId => _accent.id;
  ChatBubbleStyle get bubbleStyle => _bubble;
  ChatTextSize get textSize => _textSize;

  /// Multiplier for chat text in previews and future chat surfaces.
  double get textScale => _textSize.scale;

  /// “Hiệu ứng chuyển động” — when false, pass `animate: false`.
  bool get motionEnabled => _motion;

  /// “Nền aurora” — when false, screens skip [DnkAurora]-style backdrops.
  bool get auroraEnabled => _aurora;

  /// True once storage has been read (defaults until then).
  bool get isRestored => _restored;

  Future<LocalStore?> _ensureStore() async {
    if (_store != null) return _store;
    try {
      _store = await LocalStore.open();
    } catch (_) {
      // No plugin (unit tests / previews) → stay with in-memory defaults.
      return null;
    }
    return _store;
  }

  /// Hydrates from storage. Safe to call repeatedly; the first call wins.
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    final store = await _ensureStore();
    if (store != null) {
      _accent = AccentPalettes.byId(store.accentPaletteId);
      _bubble = ChatBubbleStyle.byId(store.bubbleStyleId);
      _textSize = ChatTextSize.byId(store.chatTextSizeId);
      _motion = store.motionEffectsEnabled;
      _aurora = store.auroraEnabled;
    }
    notifyListeners();
  }

  /// Attaches an already-open store (e.g. the one created in `main()`).
  Future<void> attach(LocalStore store) async {
    _store = store;
    _restored = false;
    await restore();
  }

  Future<void> setAccent(AccentPalette palette) async {
    if (_accent.id == palette.id) return;
    _accent = palette;
    notifyListeners();
    final store = await _ensureStore();
    await store?.setAccentPaletteId(palette.id);
  }

  Future<void> setBubbleStyle(ChatBubbleStyle style) async {
    if (_bubble == style) return;
    _bubble = style;
    notifyListeners();
    final store = await _ensureStore();
    await store?.setBubbleStyleId(style.name);
  }

  Future<void> setTextSize(ChatTextSize size) async {
    if (_textSize == size) return;
    _textSize = size;
    notifyListeners();
    final store = await _ensureStore();
    await store?.setChatTextSizeId(size.name);
  }

  Future<void> setMotionEnabled(bool value) async {
    if (_motion == value) return;
    _motion = value;
    notifyListeners();
    final store = await _ensureStore();
    await store?.setMotionEffectsEnabled(value);
  }

  Future<void> setAuroraEnabled(bool value) async {
    if (_aurora == value) return;
    _aurora = value;
    notifyListeners();
    final store = await _ensureStore();
    await store?.setAuroraEnabled(value);
  }

  /// Back to the house look (gold / bo tròn / vừa / bật / bật).
  Future<void> reset() async {
    _accent = AccentPalettes.fallback;
    _bubble = ChatBubbleStyle.rounded;
    _textSize = ChatTextSize.medium;
    _motion = true;
    _aurora = true;
    notifyListeners();
    final store = await _ensureStore();
    if (store == null) return;
    await store.setAccentPaletteId(_accent.id);
    await store.setBubbleStyleId(_bubble.name);
    await store.setChatTextSizeId(_textSize.name);
    await store.setMotionEffectsEnabled(true);
    await store.setAuroraEnabled(true);
  }
}

/// Makes the live [AppearanceController] available to the whole tree.
///
/// Not wired into `main.dart` yet (owned elsewhere): wrap once near the top and
/// every page can call `AppearanceScope.controllerOf(context)`. Without a scope
/// the singleton is returned, so widgets never crash in isolation.
class AppearanceScope extends InheritedNotifier<AppearanceController> {
  const AppearanceScope({
    super.key,
    required AppearanceController controller,
    required super.child,
  }) : super(notifier: controller);

  static AppearanceController? maybeControllerOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppearanceScope>()?.notifier;

  static AppearanceController controllerOf(BuildContext context) =>
      maybeControllerOf(context) ?? AppearanceController.instance;

  /// Accent without creating an inherited dependency.
  static AccentPalette accentOf(BuildContext context) =>
      controllerOf(context).accent;
}
