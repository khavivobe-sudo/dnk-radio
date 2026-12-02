import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import 'gift3d_player.dart';
import 'gift_icons.dart';
import 'gift_safe_zone.dart';
import 'gift_sound_service.dart';
import 'gift_video_effect.dart';
import 'painted/dnk_universe_scene.dart';
import 'painted/painted_gift_scene.dart';
import 'painted/painted_registry.dart';

/// The quantity the user picked, with the authoritative total in diamonds.
///
/// `GiftCatalogSheet.show` returns only the [GiftDef] (the live controller then
/// calls `api.sendGift(roomId, giftCode: def.code, count: 1)`); integrations
/// that want the quantity can use `showSelection` or the optional `onSend`
/// callback, both of which expose this object.
class GiftSelection {
  const GiftSelection({required this.gift, this.count = 1});

  final GiftDef gift;
  final int count;

  int get totalDiamonds => gift.diamonds * count;
}

/// Bottom sheet with the gift catalog:
///
///  * an arched gold “Quà tặng” header + balance pill (`∞` for admins);
///  * the receiver row (“Tặng cho …”);
///  * larger legendary hero cards at the top (Hằng Nga, shimmering);
///  * a 4-column grid of bespoke painted icons with a gold selected glow;
///  * quantity stepper (1 / 5 / 10 / 99), total price, gold “Tặng” button.
///
/// The sheet never talks to the API by itself: it returns the choice so the
/// live controller can send the gift and react to the authoritative
/// `GiftEvent`.
class GiftCatalogSheet {
  const GiftCatalogSheet._();

  /// Opens the sheet. Returns the chosen [GiftDef], or `null` when dismissed.
  ///
  /// [onSend] is optional: when provided the sheet drives a real loading state
  /// and awaits the callback (e.g. `api.sendGift`) instead of popping at once.
  static Future<GiftDef?> show(
    BuildContext context, {
    required List<GiftDef> gifts,
    required int balance,
    required bool unlimited,
    required String receiverName,
    Future<void> Function(GiftSelection selection)? onSend,
  }) async {
    final selection = await showSelection(
      context,
      gifts: gifts,
      balance: balance,
      unlimited: unlimited,
      receiverName: receiverName,
      onSend: onSend,
    );
    return selection?.gift;
  }

  /// Like [show] but returns the picked quantity too.
  static Future<GiftSelection?> showSelection(
    BuildContext context, {
    required List<GiftDef> gifts,
    required int balance,
    required bool unlimited,
    required String receiverName,
    Future<void> Function(GiftSelection selection)? onSend,
  }) {
    return showModalBottomSheet<GiftSelection>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.62),
      builder: (sheetContext) {
        final height = MediaQuery.sizeOf(sheetContext).height * 0.86;
        return SizedBox(
          height: height,
          child: _GiftSheet(
            gifts: gifts,
            balance: balance,
            unlimited: unlimited,
            receiverName: receiverName,
            onSend: onSend,
          ),
        );
      },
    );
  }
}

// =============================================================================
class _GiftSheet extends StatefulWidget {
  const _GiftSheet({
    required this.gifts,
    required this.balance,
    required this.unlimited,
    required this.receiverName,
    this.onSend,
  });

  final List<GiftDef> gifts;
  final int balance;
  final bool unlimited;
  final String receiverName;
  final Future<void> Function(GiftSelection selection)? onSend;

  @override
  State<_GiftSheet> createState() => _GiftSheetState();
}

class _GiftSheetState extends State<_GiftSheet> with SingleTickerProviderStateMixin {
  static const List<int> _quantities = [1, 5, 10, 99];
  static const List<(String, String)> _themeTabs = <(String, String)>[
    ('all', 'Tất cả'),
    ('small', 'Quà nhỏ'),
    ('medium', 'Quà trung'),
    ('supervip', 'Siêu quà'),
    ('romantic', 'Lãng mạn'),
    ('fairy', 'Cổ tích'),
    ('memory', 'Hồi ức'),
    ('cosmos', 'Vũ trụ'),
    ('nature', 'Thiên nhiên'),
    ('fireworks', 'Pháo hoa'),
  ];

  late final AnimationController _shimmer = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  )..repeat();

  GiftDef? _selected;
  int _quantity = 1;
  bool _submitting = false;
  String _activeTheme = 'all';

  @override
  void initState() {
    super.initState();
    _selected = _defaultGift(widget.gifts);
  }

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  static bool _matchesTheme(GiftDef g, String theme) {
    if (theme == 'all') return true;
    final c = g.code.toLowerCase();
    final tier = GiftLadderTier.ofGift(g);
    switch (theme) {
      case 'small':
        return tier == GiftLadderTier.small;
      case 'medium':
        return tier == GiftLadderTier.medium;
      case 'supervip':
        return tier == GiftLadderTier.luxury || kMegaVipGiftCodes.contains(c);
      case 'romantic':
        return c == 'hoahong' ||
            c == 'timbay' ||
            c == 'bongbay_tinhyeu' ||
            c == 'hopnhan_nho' ||
            c == 'capdoi_tinhyeu' ||
            c == 'totinh_langman' ||
            c == 'chuyendoita' ||
            c == 'canhdong';
      case 'fairy':
        return c == 'thienduong_cotich' || c == 'hangnga' || c == 'hangngamua';
      case 'memory':
        return c == 'hoiuc_muathu' || c == 'mua_saobang' || c == 'chuyendoita';
      case 'cosmos':
        return c == 'vutru_nganha' || c == 'rong_anhsang' || c == 'dnk_universe' || c == 'aurora' || c == 'void' || c == 'solar' || c == 'halo';
      case 'nature':
        return c == 'canhdong_gio' || c == 'mua_saobang' || c == 'hoiuc_muathu' || c == 'canhdong' || c == 'crystal';
      case 'fireworks':
        return c == 'phaohoa_ruc_ro' || c == 'phaohoa' || c == 'ember';
      default:
        return true;
    }
  }

  List<GiftDef> get _enabled => widget.gifts
      .where((g) => g.enabled && _matchesTheme(g, _activeTheme))
      .toList(growable: false);

  void _openPreview(GiftDef gift) {
    final scene = PaintedGiftAssets.sceneFor(gift.code) ??
        PaintedGiftAssets.videoFallbackFor(gift.code);
    if (scene == null) return;
    unawaited(playGiftSound(gift.code));
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (dialogCtx) => _TransparentGiftPreviewModal(
        gift: gift,
        scene: scene,
        receiverName: widget.receiverName,
      ),
    ).whenComplete(() => unawaited(stopGiftSound()));
  }

  // 3-Tier Virtual Gift Ladder (Small Combo Grid vs Medium/Luxury YYEVA Cards)
  List<GiftDef> get _legendary => _enabled
      .where((g) => GiftLadderTier.ofGift(g).isHeavySerial)
      .toList(growable: false);

  List<GiftDef> get _standard => _enabled
      .where((g) => GiftLadderTier.ofGift(g).isSmall)
      .toList(growable: false);

  /// Preselects the most expensive gift that the user can afford — the one they
  /// are most likely to want — falling back to the first gift.
  static GiftDef? _defaultGift(List<GiftDef> gifts) {
    if (gifts.isEmpty) return null;
    final sorted = List<GiftDef>.of(gifts)
      ..sort((a, b) => b.diamonds.compareTo(a.diamonds));
    return sorted.first;
  }

  int get _total => (_selected?.diamonds ?? 0) * _quantity;

  bool get _affordable => widget.unlimited || _total <= widget.balance;

  void _select(GiftDef gift) {
    if (_submitting) return;
    setState(() {
      _selected = gift;
      _quantity = 1;
    });
  }

  Future<void> _confirm() async {
    final gift = _selected;
    if (gift == null || _submitting) return;
    if (!_affordable) return;
    final selection = GiftSelection(gift: gift, count: _quantity);
    final onSend = widget.onSend;
    if (onSend == null) {
      Navigator.of(context).pop(selection);
      return;
    }
    setState(() => _submitting = true);
    try {
      await onSend(selection);
      if (!mounted) return;
      Navigator.of(context).pop(selection);
    } catch (error) {
      if (!mounted) return;
      setState(() => _submitting = false);
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            'Không thể gửi quà: $error',
            style: const TextStyle(fontFamily: 'BeVietnamPro', fontSize: 13.5),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.maybeOf(context);
    final bottomInset = media?.padding.bottom ?? 0;
    final enabled = _enabled;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: DnkColors.surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
              border: Border.all(color: DnkColors.gold.withValues(alpha: 0.20), width: 1),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.55),
                  blurRadius: 32,
                  offset: const Offset(0, -8),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
              child: Column(
                children: [
                  _Header(
                    receiverName: widget.receiverName,
                    balance: widget.balance,
                    unlimited: widget.unlimited,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(DnkSpacing.lg, 0, DnkSpacing.lg, 6),
                    child: _DegradationBar(),
                  ),
                  SizedBox(
                    height: 38,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(DnkSpacing.lg, 0, DnkSpacing.lg, 8),
                      itemCount: _themeTabs.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, idx) {
                        final (key, label) = _themeTabs[idx];
                        final active = _activeTheme == key;
                        return GestureDetector(
                          onTap: () => setState(() => _activeTheme = key),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              color: active
                                  ? DnkColors.gold.withValues(alpha: 0.20)
                                  : DnkColors.surface3.withValues(alpha: 0.65),
                              border: Border.all(
                                color: active
                                    ? DnkColors.goldBright.withValues(alpha: 0.8)
                                    : DnkColors.borderSoft,
                                width: active ? 1.2 : 0.9,
                              ),
                            ),
                            child: Text(
                              label,
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 11.5,
                                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                                color: active ? DnkColors.goldBright : DnkColors.textSecondary,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Expanded(
                    child: enabled.isEmpty
                        ? const _EmptyCatalog()
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(DnkSpacing.lg, 4, DnkSpacing.lg, 12),
                            children: [
                              if (_standard.isNotEmpty) ...[
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(2, 2, 2, 8),
                                  child: Row(
                                    children: [
                                      Text(
                                        'QUÀ NHỎ · COMBO NHANH (×10 / ×99)',
                                        style: TextStyle(
                                          fontFamily: 'BeVietnamPro',
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 1.3,
                                          color: DnkColors.goldBright.withValues(alpha: 0.85),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Container(
                                          height: 1,
                                          color: DnkColors.borderSoft.withValues(alpha: 0.8),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                GridView.builder(
                                  padding: EdgeInsets.zero,
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemCount: _standard.length,
                                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 4,
                                    mainAxisSpacing: 8,
                                    crossAxisSpacing: 8,
                                    childAspectRatio: 0.70,
                                  ),
                                  itemBuilder: (context, index) {
                                    final gift = _standard[index];
                                    return _GiftCell(
                                      gift: gift,
                                      selected: _selected?.code == gift.code,
                                      onTap: () => _select(gift),
                                      onPreview: PaintedGiftAssets.videoFallbackFor(gift.code) != null
                                          ? () => _openPreview(gift)
                                          : null,
                                    );
                                  },
                                ),
                                if (_legendary.isNotEmpty) const SizedBox(height: 12),
                              ],
                              if (_legendary.isNotEmpty && _standard.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(2, 2, 2, 8),
                                  child: Row(
                                    children: [
                                      Text(
                                        'QUÀ TRUNG & SIÊU QUÀ YYEVA',
                                        style: TextStyle(
                                          fontFamily: 'BeVietnamPro',
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 1.3,
                                          color: DnkColors.textTertiary,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Container(
                                          height: 1,
                                          color: DnkColors.borderSoft.withValues(alpha: 0.8),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              for (final gift in _legendary)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: _LegendaryCard(
                                    gift: gift,
                                    tier: GiftLadderTier.ofGift(gift),
                                    selected: _selected?.code == gift.code,
                                    shimmer: _shimmer,
                                    isVapAlpha: kBundledVapAssetPaths.containsKey(gift.code),
                                    isMegaVip: kMegaVipGiftCodes.contains(gift.code),
                                    onTap: () => _select(gift),
                                    onPreview: (PaintedGiftAssets.sceneFor(gift.code) ??
                                                PaintedGiftAssets.videoFallbackFor(gift.code)) !=
                                            null
                                        ? () => _openPreview(gift)
                                        : null,
                                  ),
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Container(
          decoration: const BoxDecoration(
            color: DnkColors.surface,
            border: Border(top: BorderSide(color: DnkColors.borderSoft)),
          ),
          padding: EdgeInsets.fromLTRB(16, 10, 16, math.max(12, bottomInset + 8)),
          child: _Footer(
            selected: _selected,
            quantity: _quantity,
            quantities: _quantities,
            total: _total,
            affordable: _affordable,
            unlimited: widget.unlimited,
            submitting: _submitting,
            onQuantity: (q) => setState(() => _quantity = q),
            onConfirm: _confirm,
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// HEADER
// =============================================================================
class _Header extends StatelessWidget {
  const _Header({required this.receiverName, required this.balance, required this.unlimited});

  final String receiverName;
  final int balance;
  final bool unlimited;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 86,
      child: Stack(
        children: [
          // Arched gold hairline.
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _ArchPainter()),
            ),
          ),
          Positioned(
            top: 7,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: DnkColors.border,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            top: 20,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ShaderMask(
                        blendMode: BlendMode.srcIn,
                        shaderCallback: (bounds) => DnkColors.goldGradient.createShader(bounds),
                        child: const Text(
                          'Quà tặng',
                          style: TextStyle(
                            fontFamily: 'Playfair',
                            fontSize: 25,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.8,
                            height: 1.05,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          const Icon(Icons.arrow_forward_rounded, size: 12, color: DnkColors.textTertiary),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'Gửi tặng $receiverName',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 12,
                                color: DnkColors.textSecondary,
                                height: 1.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                _BalancePill(balance: balance, unlimited: unlimited),
                const SizedBox(width: 4),
                _CloseButton(onTap: () => Navigator.of(context).maybePop()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ArchPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..shader = LinearGradient(
        colors: [
          DnkColors.gold.withValues(alpha: 0),
          DnkColors.gold.withValues(alpha: 0.55),
          DnkColors.goldBright.withValues(alpha: 0.75),
          DnkColors.gold.withValues(alpha: 0.55),
          DnkColors.gold.withValues(alpha: 0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    final path = Path()
      ..moveTo(-10, size.height * 0.92)
      ..quadraticBezierTo(size.width * 0.5, size.height * 1.35, size.width + 10, size.height * 0.92);
    canvas.drawPath(path, paint);
    final gem = Path()
      ..moveTo(size.width / 2, size.height * 0.42)
      ..lineTo(size.width / 2 + 3.4, size.height * 0.50)
      ..lineTo(size.width / 2, size.height * 0.58)
      ..lineTo(size.width / 2 - 3.4, size.height * 0.50)
      ..close();
    canvas.drawPath(gem, Paint()..color = DnkColors.goldBright.withValues(alpha: 0.9));
  }

  @override
  bool shouldRepaint(covariant _ArchPainter old) => false;
}

class _BalancePill extends StatelessWidget {
  const _BalancePill({required this.balance, required this.unlimited});

  final int balance;
  final bool unlimited;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        color: DnkColors.gold.withValues(alpha: 0.10),
        border: Border.all(color: DnkColors.gold.withValues(alpha: 0.35), width: 0.9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const GiftIcon(code: 'diamond', size: 13),
          const SizedBox(width: 4),
          Text(
            unlimited ? '∞' : '$balance',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: unlimited ? 16 : 13,
              fontWeight: FontWeight.w800,
              height: 1,
              color: DnkColors.goldBright,
            ),
          ),
        ],
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: DnkColors.surface3.withValues(alpha: 0.8),
          border: Border.all(color: DnkColors.borderSoft),
        ),
        child: const Icon(Icons.close_rounded, size: 16, color: DnkColors.textSecondary),
      ),
    );
  }
}

class _DegradationBar extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<GiftDegradationMode>(
      valueListenable: giftDegradationMode,
      builder: (context, mode, _) {
        final next = GiftDegradationMode
            .values[(mode.index + 1) % GiftDegradationMode.values.length];
        return GestureDetector(
          onTap: () => giftDegradationMode.value = next,
          behavior: HitTestBehavior.opaque,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: DnkColors.surface2.withValues(alpha: 0.85),
              border: Border.all(
                color: mode == GiftDegradationMode.full
                    ? const Color(0x5522D3EE)
                    : DnkColors.gold.withValues(alpha: 0.45),
                width: 0.9,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  mode == GiftDegradationMode.full
                      ? Icons.auto_awesome_rounded
                      : (mode == GiftDegradationMode.reduced
                          ? Icons.bolt_rounded
                          : Icons.battery_saver_rounded),
                  size: 13,
                  color: mode == GiftDegradationMode.full
                      ? const Color(0xFF67E8F9)
                      : DnkColors.goldBright,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Hiệu ứng: ${mode.label}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: DnkColors.textSecondary,
                    ),
                  ),
                ),
                const Text(
                  'Đổi',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: DnkColors.goldBright,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// =============================================================================
// LEGENDARY & MEDIUM YYEVA HERO CARD
// =============================================================================
class _LegendaryCard extends StatelessWidget {
  const _LegendaryCard({
    required this.gift,
    required this.tier,
    required this.selected,
    required this.shimmer,
    required this.onTap,
    this.isVapAlpha = false,
    this.isMegaVip = false,
    this.onPreview,
  });

  final GiftDef gift;
  final GiftLadderTier tier;
  final bool selected;
  final Animation<double> shimmer;
  final VoidCallback onTap;
  final bool isVapAlpha;
  final bool isMegaVip;
  final VoidCallback? onPreview;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        height: 116,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DnkRadius.lg),
          border: Border.all(
            color: selected ? DnkColors.gold : DnkColors.gold.withValues(alpha: 0.28),
            width: selected ? 1.6 : 1,
          ),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF2A1B3E), Color(0xFF1A1226), Color(0xFF120D1C)],
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: DnkColors.gold.withValues(alpha: 0.30),
                    blurRadius: 22,
                    spreadRadius: -2,
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(DnkRadius.lg - 1),
          child: Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: shimmer,
                    builder: (context, _) => CustomPaint(
                      painter: _HeroSheenPainter(shimmer.value),
                    ),
                  ),
                ),
              ),
              // Moon-lit hero art.
              Positioned(
                left: 12,
                top: 12,
                bottom: 12,
                child: AspectRatio(
                  aspectRatio: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      gradient: const RadialGradient(
                        center: Alignment(0.35, -0.3),
                        radius: 1.05,
                        colors: [Color(0x33CFE3F5), Color(0x141A1230), Color(0xFF0D0916)],
                      ),
                      border: Border.all(color: DnkColors.gold.withValues(alpha: 0.22)),
                    ),
                    child: Center(
                      child: _GiftArt(
                        code: gift.code,
                        emoji: gift.emoji,
                        size: 52,
                        glow: true,
                        playing: true,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 118,
                right: 38,
                top: 12,
                bottom: 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Wrap(
                      spacing: 5,
                      runSpacing: 3,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            color: isMegaVip
                                ? const Color(0x44FFBE3B)
                                : DnkColors.gold.withValues(alpha: 0.14),
                            border: Border.all(
                              color: isMegaVip
                                  ? DnkColors.goldBright.withValues(alpha: 0.85)
                                  : DnkColors.gold.withValues(alpha: 0.4),
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            isMegaVip
                                ? 'SIÊU QUÀ VIP'
                                : (tier == GiftLadderTier.medium ? 'QUÀ TRUNG' : 'HUYỀN THOẠI'),
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 8.2,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                              height: 1.2,
                              color: DnkColors.goldBright,
                            ),
                          ),
                        ),
                        if (isVapAlpha)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(4),
                              gradient: const LinearGradient(
                                colors: [Color(0x5522D3EE), Color(0x55C084FC)],
                              ),
                              border: Border.all(
                                color: const Color(0xAA67E8F9),
                                width: 0.7,
                              ),
                            ),
                            child: const Text(
                              'YYEVA 24FPS',
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 8.0,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                                height: 1.2,
                                color: Color(0xFFE0F9FF),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      gift.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const GiftIcon(code: 'diamond', size: 11),
                        const SizedBox(width: 3),
                        Text(
                          '${gift.diamonds}',
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: DnkColors.goldBright,
                            height: 1,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Positioned(
                right: 10,
                top: 10,
                child: _SelectDot(selected: selected),
              ),
              if (onPreview != null)
                Positioned(
                  right: 10,
                  bottom: 10,
                  child: GestureDetector(
                    onTap: onPreview,
                    behavior: HitTestBehavior.opaque,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        color: Colors.white.withValues(alpha: 0.08),
                        border: Border.all(
                          color: DnkColors.gold.withValues(alpha: 0.45),
                          width: 0.9,
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.play_circle_outline_rounded, size: 13, color: DnkColors.goldBright),
                          SizedBox(width: 4),
                          Text(
                            'Xem thử',
                            style: TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: DnkColors.goldBright,
                              height: 1,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroSheenPainter extends CustomPainter {
  const _HeroSheenPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final phase = ((progress - 0.35) / 0.65).clamp(0.0, 1.0);
    if (phase <= 0 || phase >= 1) return;
    final dx = -size.width * 0.5 + size.width * 1.8 * Curves.easeInOut.transform(phase);
    final rect = Rect.fromLTWH(dx, -size.height, size.width * 0.34, size.height * 3);
    canvas.save();
    canvas.translate(rect.center.dx, 0);
    canvas.rotate(-0.3);
    canvas.translate(-rect.center.dx, 0);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          colors: [
            DnkColors.goldBright.withValues(alpha: 0),
            DnkColors.goldBright.withValues(alpha: 0.14),
            DnkColors.goldGlow.withValues(alpha: 0.05),
            DnkColors.goldBright.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HeroSheenPainter old) => old.progress != progress;
}

class _SelectDot extends StatelessWidget {
  const _SelectDot({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? DnkColors.gold : Colors.transparent,
        border: Border.all(
          color: selected ? DnkColors.goldBright : DnkColors.textTertiary.withValues(alpha: 0.6),
          width: 1.2,
        ),
      ),
      child: selected
          ? const Icon(Icons.check_rounded, size: 13, color: DnkColors.textOnGold)
          : null,
    );
  }
}

// =============================================================================
// GRID CELL
// =============================================================================
class _GiftCell extends StatelessWidget {
  const _GiftCell({
    required this.gift,
    required this.selected,
    required this.onTap,
    this.onPreview,
  });

  final GiftDef gift;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onPreview;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onPreview,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DnkRadius.md),
          color: selected ? DnkColors.gold.withValues(alpha: 0.10) : DnkColors.surface2,
          border: Border.all(
            color: selected ? DnkColors.gold : DnkColors.borderSoft,
            width: selected ? 1.4 : 1,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: DnkColors.gold.withValues(alpha: 0.28),
                    blurRadius: 14,
                    spreadRadius: -2,
                  ),
                ]
              : null,
        ),
        child: Stack(
          children: [
            Positioned(
              left: 4,
              top: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  color: const Color(0x33FF4D9E),
                ),
                child: const Text(
                  'COMBO',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 7.2,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    color: Color(0xFFFFB2D6),
                  ),
                ),
              ),
            ),
            if (onPreview != null)
              Positioned(
                right: 3,
                top: 3,
                child: GestureDetector(
                  onTap: onPreview,
                  child: const Icon(
                    Icons.play_circle_outline_rounded,
                    size: 13,
                    color: DnkColors.textTertiary,
                  ),
                ),
              ),
            Center(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(3, 14, 3, 6),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        _GiftArt(
                          code: gift.code,
                          emoji: gift.emoji,
                          size: 30,
                          glow: selected,
                        ),
                        if (selected)
                          Positioned(
                            right: -8,
                            top: -6,
                            child: Container(
                              padding: const EdgeInsets.all(1.5),
                              decoration: const BoxDecoration(
                                color: DnkColors.gold,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.check_rounded, size: 8, color: DnkColors.textOnGold),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      gift.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 9.5,
                        height: 1.18,
                        fontWeight: FontWeight.w600,
                        color: selected ? DnkColors.textPrimary : DnkColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const GiftIcon(code: 'diamond', size: 9),
                        const SizedBox(width: 2),
                        Text(
                          '${gift.diamonds}',
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 10,
                            height: 1,
                            fontWeight: FontWeight.w800,
                            color: selected ? DnkColors.goldBright : DnkColors.gold,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// FOOTER — quantity + total + gold Tặng button
// =============================================================================
class _Footer extends StatelessWidget {
  const _Footer({
    required this.selected,
    required this.quantity,
    required this.quantities,
    required this.total,
    required this.affordable,
    required this.unlimited,
    required this.submitting,
    required this.onQuantity,
    required this.onConfirm,
  });

  final GiftDef? selected;
  final int quantity;
  final List<int> quantities;
  final int total;
  final bool affordable;
  final bool unlimited;
  final bool submitting;
  final ValueChanged<int> onQuantity;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final canTap = selected != null && affordable && !submitting;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Text(
              'SỐ LƯỢNG',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.4,
                color: DnkColors.textTertiary,
              ),
            ),
            const Spacer(),
            _QuantityStepper(
              value: quantity,
              values: quantities,
              onChanged: submitting ? null : onQuantity,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        'Tổng',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 11,
                          color: DnkColors.textTertiary,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(width: 5),
                      const GiftIcon(code: 'diamond', size: 12),
                      const SizedBox(width: 3),
                      Text(
                        unlimited ? '∞' : '$total',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 17,
                          height: 1.1,
                          fontWeight: FontWeight.w800,
                          color: affordable ? DnkColors.goldBright : DnkColors.danger,
                        ),
                      ),
                      if (quantity > 1 && selected != null) ...[
                        const SizedBox(width: 6),
                        Text(
                          '×$quantity',
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.gold,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (!affordable)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        'Không đủ kim cương',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10.5,
                          color: DnkColors.danger.withValues(alpha: 0.9),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            _SendButton(
              enabled: canTap,
              submitting: submitting,
              label: selected == null
                  ? 'Tặng'
                  : (selected!.code.toLowerCase() == 'hangnga' ? 'Tặng Hằng Nga' : 'Tặng'),
              onTap: onConfirm,
            ),
          ],
        ),
      ],
    );
  }
}

class _QuantityStepper extends StatelessWidget {
  const _QuantityStepper({required this.value, required this.values, required this.onChanged});

  final int value;
  final List<int> values;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: DnkColors.surface3,
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final v in values)
            GestureDetector(
              onTap: onChanged == null ? null : () => onChanged!(v),
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(DnkRadius.pill),
                  gradient: v == value ? DnkColors.goldGradient : null,
                ),
                child: Text(
                  '$v',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 11.5,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    color: v == value ? DnkColors.textOnGold : DnkColors.textSecondary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.enabled,
    required this.submitting,
    required this.label,
    required this.onTap,
  });

  final bool enabled;
  final bool submitting;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 48,
        constraints: const BoxConstraints(minWidth: 132),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DnkRadius.pill),
          gradient: enabled ? DnkColors.goldGradient : null,
          color: enabled ? null : DnkColors.surface3,
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: DnkColors.gold.withValues(alpha: 0.35),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: submitting
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: DnkColors.textOnGold,
                ),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.redeem_rounded,
                    size: 17,
                    color: enabled ? DnkColors.textOnGold : DnkColors.textTertiary,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                        color: enabled ? DnkColors.textOnGold : DnkColors.textTertiary,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _EmptyCatalog extends StatelessWidget {
  const _EmptyCatalog();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GiftIcon(code: 'gift', size: 42, emoji: '🎁'),
          const SizedBox(height: 12),
          const Text(
            'Chưa có quà tặng nào',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 13.5,
              color: DnkColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Catalog artwork for one gift: the offline-rendered 3D sprite when the code
/// has one, otherwise the hand-painted [GiftIcon] fallback.
class _GiftArt extends StatelessWidget {
  const _GiftArt({
    required this.code,
    required this.emoji,
    required this.size,
    this.glow = false,
    this.playing = false,
  });

  final String code;
  final String emoji;
  final double size;
  final bool glow;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    if (code == 'dnk_universe') {
      return SizedBox(
        width: size * 1.15,
        height: size * 1.15,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: glow
                ? RadialGradient(
                    colors: [
                      const Color(0xFF00F0FF).withValues(alpha: 0.28),
                      const Color(0xFFF5C451).withValues(alpha: 0.14),
                      const Color(0x00000000),
                    ],
                  )
                : null,
          ),
          child: Center(
            child: Image.asset(
              DnkUniverseVectorScene.badgeAssetPath,
              width: size * 1.10,
              height: size * 1.10,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) =>
                  GiftIcon(code: code, size: size, emoji: emoji, glow: glow),
            ),
          ),
        ),
      );
    }
    final asset = Gift3dAssets.assetFor(code);
    if (asset == null) {
      return GiftIcon(code: code, size: size, emoji: emoji, glow: glow);
    }
    return SizedBox(
      width: size * 1.2,
      height: size * 1.2,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: glow
              ? RadialGradient(
                  colors: [
                    DnkColors.gold.withValues(alpha: 0.30),
                    DnkColors.gold.withValues(alpha: 0.0),
                  ],
                )
              : null,
        ),
        child: Gift3dSprite(
          asset: asset,
          playing: playing,
          fit: BoxFit.contain,
        ),
      ),
    );
  }
}


// =============================================================================
// TRANSPARENT ALPHA LIVE PREVIEW MODAL ("Xem thử") + 9:16 Safe-Zone Guide
// =============================================================================
class _TransparentGiftPreviewModal extends StatefulWidget {
  const _TransparentGiftPreviewModal({
    required this.gift,
    required this.scene,
    required this.receiverName,
  });

  final GiftDef gift;
  final PaintedGiftScene scene;
  final String receiverName;

  @override
  State<_TransparentGiftPreviewModal> createState() =>
      _TransparentGiftPreviewModalState();
}

class _TransparentGiftPreviewModalState
    extends State<_TransparentGiftPreviewModal> {
  bool _showSafeZoneGuides = true;

  @override
  Widget build(BuildContext context) {
    final previewEvent = GiftEvent(
      eventId: 'preview-${widget.gift.code}',
      roomId: 'preview',
      gift: widget.gift,
      sender: const User(id: 'preview-me', username: 'ban', displayName: 'Bạn'),
      receiver: User(id: 'preview-dj', username: 'dj', displayName: widget.receiverName),
      startsAtMs: DateTime.now().millisecondsSinceEpoch,
      count: 1,
      durationMs: widget.scene.durationMs,
    );

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
      backgroundColor: Colors.transparent,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF1E1334), Color(0xFF0D0818)],
            ),
            border: Border.all(
              color: DnkColors.gold.withValues(alpha: 0.45),
              width: 1.2,
            ),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final previewSize = Size(constraints.maxWidth, constraints.maxHeight);
              final safe = LivestreamSafeZone.rectFor(previewSize);
              return Stack(
                fit: StackFit.expand,
                children: [
                  // Subtle Live Room seat circles + bottom chat preview behind effect
                  IgnorePointer(
                    child: Column(
                      children: [
                        SizedBox(height: previewSize.height * 0.14),
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.09),
                            border: Border.all(color: DnkColors.gold.withValues(alpha: 0.30)),
                          ),
                          child: const Icon(Icons.mic_rounded, color: Colors.white38, size: 26),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: List<Widget>.generate(
                            4,
                            (_) => Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: 0.07),
                                border: Border.all(color: Colors.white12),
                              ),
                              child: const Icon(Icons.person_rounded, color: Colors.white24, size: 18),
                            ),
                          ),
                        ),
                        const Spacer(),
                        // Bottom 34% Live Chat + Gift Tray simulation (kept clear!)
                        Container(
                          height: previewSize.height * LivestreamSafeZone.bottomFraction,
                          padding: const EdgeInsets.fromLTRB(14, 10, 52, 14),
                          alignment: Alignment.bottomLeft,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  color: Colors.white.withValues(alpha: 0.08),
                                ),
                                child: const Text(
                                  'Vùng Chat Live (34% dưới — Không bị che)',
                                  style: TextStyle(
                                    fontFamily: 'BeVietnamPro',
                                    fontSize: 10,
                                    color: Colors.white38,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_showSafeZoneGuides)
                    Positioned.fromRect(
                      rect: safe,
                      child: IgnorePointer(
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: const Color(0x8834D399),
                              width: 1.1,
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.topRight,
                          padding: const EdgeInsets.all(5),
                          child: const Text(
                            'SAFE ZONE 9:16',
                            style: TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xAA6EE7B7),
                            ),
                          ),
                        ),
                      ),
                    ),
                  // Live transparent vector animation floating directly on top!
                  IgnorePointer(
                    child: PaintedGiftPlayer(
                      scene: widget.scene,
                      event: previewEvent,
                      durationMs: widget.scene.durationMs,
                      onFinished: () {
                        if (context.mounted) Navigator.of(context).maybePop();
                      },
                    ),
                  ),
                  // Header strip with Safe Zone toggle + close button
                  Positioned(
                    top: 12,
                    left: 14,
                    right: 12,
                    child: Row(
                      children: [
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              color: Colors.black.withValues(alpha: 0.55),
                              border: Border.all(color: DnkColors.gold.withValues(alpha: 0.45)),
                            ),
                            child: Text(
                              'Xem thử · ${widget.gift.name}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: DnkColors.goldBright,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: () => setState(() => _showSafeZoneGuides = !_showSafeZoneGuides),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              color: _showSafeZoneGuides
                                  ? const Color(0x4434D399)
                                  : Colors.black.withValues(alpha: 0.55),
                              border: Border.all(
                                color: _showSafeZoneGuides
                                    ? const Color(0xAA6EE7B7)
                                    : Colors.white24,
                              ),
                            ),
                            child: const Text(
                              'Safe Zone',
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFD1FAE5),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: () => Navigator.of(context).maybePop(),
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.black.withValues(alpha: 0.58),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: const Icon(Icons.close_rounded, color: Colors.white, size: 18),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
