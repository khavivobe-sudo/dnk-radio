/// LuxuryGiftDrawer — frosted dark glass bottom sheet with 20 official gifts across 4 tiers.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../core/widgets/common.dart';
import 'auto_alpha_icon.dart';
import 'combo_ring_button.dart';
import 'gift_config.dart';
import 'gift_models.dart';

const Color _gold = Color(0xFFFFD34E);
const Color _glass = Color.fromRGBO(15, 17, 26, 0.88);

/// Opens the drawer. Keeps the sheet open for combo taps.
Future<void> showLuxuryGiftDrawer(
  BuildContext context, {
  required List<GiftDef> gifts,
  required List<GiftTarget> targets,
  required ValueListenable<int> balance,
  required Future<GiftSendOutcome> Function(GiftDef gift, GiftTarget target) onSend,
  String? initialTargetId,
  String? excludeUserId,
  bool unlimited = false,
  VoidCallback? onTopUp,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.28),
    builder: (sheetCtx) => LuxuryGiftDrawer(
      gifts: gifts,
      targets: targets,
      balance: balance,
      onSend: onSend,
      initialTargetId: initialTargetId,
      excludeUserId: excludeUserId,
      unlimited: unlimited,
      onTopUp: onTopUp,
      onClose: () => Navigator.of(sheetCtx).maybePop(),
    ),
  );
}

class LuxuryGiftDrawer extends StatefulWidget {
  const LuxuryGiftDrawer({
    super.key,
    required this.gifts,
    required this.targets,
    required this.balance,
    required this.onSend,
    this.initialTargetId,
    this.excludeUserId,
    this.unlimited = false,
    this.onTopUp,
    this.onClose,
  });

  final List<GiftDef> gifts;
  final List<GiftTarget> targets;
  final ValueListenable<int> balance;
  final Future<GiftSendOutcome> Function(GiftDef gift, GiftTarget target) onSend;
  final String? initialTargetId;
  final String? excludeUserId;
  final bool unlimited;
  final VoidCallback? onTopUp;
  final VoidCallback? onClose;

  @override
  State<LuxuryGiftDrawer> createState() => _LuxuryGiftDrawerState();
}

class _LuxuryGiftDrawerState extends State<LuxuryGiftDrawer> with SingleTickerProviderStateMixin {
  late final AnimationController _spin =
      AnimationController(vsync: this, duration: const Duration(seconds: 4));
  late List<GiftDef> _gifts;
  late String _giftId;
  late String _targetId;
  int _selectedTier = 0; // 0 = All, 1..4 = Tiers 1..4
  String? _errorMessage;
  Timer? _errorTimer;

  List<GiftDef> get _visibleGifts => _selectedTier == 0
      ? _gifts
      : _gifts.where((g) => giftTierOf(g.code) == _selectedTier).toList(growable: false);

  List<GiftTarget> get _selectableTargets {
    final excluded = widget.excludeUserId;
    if (excluded == null || excluded.isEmpty) return widget.targets;
    return widget.targets.where((t) => t.id != excluded).toList(growable: false);
  }

  @override
  void initState() {
    super.initState();
    _gifts = _resolve(widget.gifts);
    _giftId = _gifts.first.code;
    final selectable = _selectableTargets;
    final initial = widget.initialTargetId;
    if (initial != null && selectable.any((t) => t.id == initial)) {
      _targetId = initial;
    } else {
      _targetId = selectable.isNotEmpty ? selectable.first.id : '';
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduced) {
      if (_spin.isAnimating) _spin.stop();
    } else if (!_spin.isAnimating) {
      _spin.repeat();
    }
  }

  static List<GiftDef> _resolve(List<GiftDef> raw) {
    final out = <GiftDef>[];
    for (final cfg in kGiftCatalog) {
      final match = raw.where((g) => g.code == cfg.code);
      out.add(match.isEmpty ? cfg : resolveGift(match.first));
    }
    return out;
  }

  GiftDef get _gift => _gifts.firstWhere((g) => g.code == _giftId);

  GiftTarget? get _target {
    final selectable = _selectableTargets;
    for (final t in selectable) {
      if (t.id == _targetId) return t;
    }
    return selectable.isEmpty ? null : selectable.first;
  }

  void _setError(String? message) {
    _errorTimer?.cancel();
    if (!mounted) return;
    setState(() => _errorMessage = message);
    if (message != null) {
      _errorTimer = Timer(const Duration(milliseconds: 3500), () {
        if (mounted) setState(() => _errorMessage = null);
      });
    }
  }

  @override
  void dispose() {
    _errorTimer?.cancel();
    _spin.dispose();
    super.dispose();
  }

  bool _closing = false;

  void _autoDismissIfCinematic(GiftDef gift) {
    if (gift.renderType != kRenderComboToast && widget.onClose != null && !_closing) {
      _closing = true;
      if (_spin.isAnimating) _spin.stop();
      // Defer sheet close by 1 post-frame callback so drawer unmount never
      // competes with Frame 0 of the fullscreen VFX scene on mid-range phones.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onClose?.call();
      });
    }
  }

  Future<bool> _send() async {
    if (_closing) return false;
    final g = _gift;
    final t = _target;
    if (t == null) {
      _setError('Chưa có ai khác trên ghế để nhận quà');
      return false;
    }
    if (_errorMessage != null) _setError(null);
    final out = await widget.onSend(g, t);
    if (!mounted) return out.ok;
    switch (out.status) {
      case GiftSendStatus.ok:
        _autoDismissIfCinematic(g);
        // When dismissing for a cinematic gift, return false so ComboRingButton
        // doesn't kick off a 3.5 s countdown ticker on an unmounting sheet.
        return !_closing;
      case GiftSendStatus.insufficient:
        await _showTopUp();
        return false;
      case GiftSendStatus.failed:
        final msg = (out.message ?? '').trim().isNotEmpty
            ? out.message!.trim()
            : 'Không gửi được quà. Thử lại nhé.';
        _setError(msg);
        return false;
    }
  }

  Future<void> _showTopUp() {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF14111F),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: _gold.withValues(alpha: 0.5)),
        ),
        title: const Text('Số dư xu chưa đủ', style: TextStyle(color: _gold, fontWeight: FontWeight.w800)),
        content: const Text(
          'Nạp thêm xu để tiếp tục gửi quà tặng cho người bạn yêu quý nhé ✨',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Để sau')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _gold, foregroundColor: const Color(0xFF2A1A00)),
            onPressed: () {
              Navigator.of(ctx).pop();
              widget.onTopUp?.call();
            },
            child: const Text('Nạp xu'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    final targets = _selectableTargets;
    final hasTarget = _target != null;
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xF51A152B),
                _glass,
                Color(0xFA0C0D16),
              ],
            ),
            border: Border(top: BorderSide(color: _gold.withValues(alpha: 0.28), width: 1.1)),
          ),
          padding: EdgeInsets.fromLTRB(16, 10, 16, 14 + bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const SizedBox(width: 44),
                  const Spacer(),
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4)),
                  ),
                  const Spacer(),
                  if (widget.onClose != null)
                    SizedBox(
                      width: 44,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: InkWell(
                          key: const ValueKey('gift-close-btn'),
                          borderRadius: BorderRadius.circular(999),
                          onTap: widget.onClose,
                          child: const Padding(
                            padding: EdgeInsets.all(4),
                            child: Icon(Icons.close_rounded, size: 20, color: Colors.white70),
                          ),
                        ),
                      ),
                    )
                  else
                    const SizedBox(width: 44),
                ],
              ),
              const SizedBox(height: 10),
              if (targets.isEmpty)
                Container(
                  key: const ValueKey('gift-no-target-hint'),
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _gold.withValues(alpha: 0.25)),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: _gold,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Chưa có ai khác trên ghế để nhận quà',
                          style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                )
              else
                MicSeatTargetSelector(
                  targets: targets,
                  selectedId: _targetId,
                  onSelected: (id) {
                    if (_errorMessage != null) _setError(null);
                    setState(() => _targetId = id);
                  },
                ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final tab in const [
                    (0, 'Tất cả'),
                    (1, 'Phá băng'),
                    (2, 'Lãng mạn'),
                    (3, 'Hẹn ước'),
                    (4, 'VIP ✦'),
                  ])
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(right: tab.$1 == 4 ? 0 : 5),
                        child: GestureDetector(
                          key: ValueKey('gift-tier-tab-${tab.$1}'),
                          onTap: () => setState(() {
                            _selectedTier = tab.$1;
                            final visible = _visibleGifts;
                            if (visible.isNotEmpty && !visible.any((g) => g.code == _giftId)) {
                              _giftId = visible.first.code;
                            }
                          }),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            height: 28,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _selectedTier == tab.$1
                                  ? _gold
                                  : Colors.white.withValues(alpha: 0.07),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: _selectedTier == tab.$1
                                    ? _gold
                                    : Colors.white.withValues(alpha: 0.14),
                              ),
                            ),
                            child: Text(
                              tab.$2,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: _selectedTier == tab.$1
                                    ? const Color(0xFF231600)
                                    : Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 248),
                child: GridView.builder(
                  shrinkWrap: true,
                  itemCount: _visibleGifts.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    childAspectRatio: 0.78,
                    mainAxisSpacing: 7,
                    crossAxisSpacing: 7,
                  ),
                  itemBuilder: (_, idx) {
                    final g = _visibleGifts[idx];
                    return GiftTile(
                      key: ValueKey('gift-tile-${g.code}'),
                      gift: g,
                      selected: g.code == _giftId,
                      spin: _spin,
                      onTap: () {
                        if (_errorMessage != null) _setError(null);
                        setState(() => _giftId = g.code);
                      },
                    );
                  },
                ),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 10),
                Container(
                  key: const ValueKey('gift-drawer-error'),
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF4A1824).withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFF6B81).withValues(alpha: 0.65)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline_rounded, size: 16, color: Color(0xFFFF9AA2)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _Wallet(balance: widget.balance, unlimited: widget.unlimited)),
                  ComboRingButton(
                    resetToken: '$_giftId|$_targetId',
                    enabled: hasTarget,
                    onSend: _send,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Host + everyone seated, glowing ring on the selected one.
class MicSeatTargetSelector extends StatelessWidget {
  const MicSeatTargetSelector({
    super.key,
    required this.targets,
    required this.selectedId,
    required this.onSelected,
  });

  final List<GiftTarget> targets;
  final String selectedId;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    GiftTarget? host;
    for (final t in targets) {
      if (t.isHost) host = t;
    }
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 58,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: targets.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (_, i) {
                final t = targets[i];
                final sel = t.id == selectedId;
                return GestureDetector(
                  key: ValueKey('gift-target-${t.id}'),
                  onTap: () => onSelected(t.id),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: sel ? _gold : Colors.transparent, width: 2),
                      boxShadow: sel
                          ? [BoxShadow(color: _gold.withValues(alpha: 0.65), blurRadius: 14, spreadRadius: 1)]
                          : const [],
                    ),
                    child: DnkAvatar(imageUrl: t.avatarUrl, initials: t.initials, size: 44),
                  ),
                );
              },
            ),
          ),
        ),
        if (host != null)
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: ActionChip(
              key: const ValueKey('gift-give-host-chip'),
              backgroundColor: _gold.withValues(alpha: 0.16),
              side: BorderSide(color: _gold.withValues(alpha: 0.6)),
              label: const Text('Tặng Host', style: TextStyle(color: _gold, fontWeight: FontWeight.w700, fontSize: 12)),
              onPressed: () => onSelected(host!.id),
            ),
          ),
      ],
    );
  }
}

class GiftTile extends StatelessWidget {
  const GiftTile({
    super.key,
    required this.gift,
    required this.selected,
    required this.spin,
    required this.onTap,
  });

  final GiftDef gift;
  final bool selected;
  final Animation<double> spin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final vip = isVipGift(gift.code);
    Widget body = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      margin: EdgeInsets.all(vip ? 2.5 : 0),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: selected
              ? const [Color(0xFF2D231A), Color(0xFF1A152C), Color(0xFF0E0F1B)]
              : const [Color(0xFF1A182D), Color(0xFF111220), Color(0xFF0B0C16)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: vip
            ? null
            : Border.all(
                color: selected ? _gold : _gold.withValues(alpha: 0.16),
                width: selected ? 1.6 : 0.9,
              ),
        boxShadow: selected
            ? [
                BoxShadow(
                  color: _gold.withValues(alpha: 0.38),
                  blurRadius: 14,
                  spreadRadius: 0.5,
                ),
                BoxShadow(
                  color: const Color(0xFF6AE8FF).withValues(alpha: 0.12),
                  blurRadius: 10,
                ),
              ]
            : const [],
      ),
      padding: const EdgeInsets.fromLTRB(5, 5, 5, 5),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Expanded(
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Container(
                  width: 54,
                  height: 54,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: selected
                          ? const [
                              Color(0x4DFFDC7A),
                              Color(0x286AE8FF),
                              Color(0x000B0C16),
                            ]
                          : const [
                              Color(0x286AE8FF),
                              Color(0x18FFD678),
                              Color(0x000B0C16),
                            ],
                      stops: const [0.0, 0.58, 1.0],
                    ),
                    border: Border.all(
                      color: selected
                          ? _gold.withValues(alpha: 0.55)
                          : Colors.white.withValues(alpha: 0.08),
                      width: selected ? 1.0 : 0.6,
                    ),
                  ),
                  child: AutoAlphaIcon(giftId: gift.code, size: 50),
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          SizedBox(
            height: 26,
            child: Center(
              child: Text(
                gift.name,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? const Color(0xFFFFF7E2) : Colors.white,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CoinGlyph(size: 12),
              const SizedBox(width: 3),
              Text('${gift.price}', style: const TextStyle(color: _gold, fontSize: 11.5, fontWeight: FontWeight.w800)),
            ],
          ),
        ],
      ),
    );

    if (vip) {
      body = Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(painter: _VipBorderPainter(spin)),
            ),
          ),
          body,
          Positioned(
            top: -4,
            right: -2,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                gradient: const LinearGradient(colors: [Color(0xFF8E4DFF), Color(0xFFFFC53D)]),
              ),
              child: const Text('VIP', style: TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w900)),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(painter: _OrbitStarsPainter(spin)),
              ),
            ),
          ),
        ],
      );
    }
    return GestureDetector(
      onTap: onTap,
      child: AnimatedScale(
        scale: selected && vip ? 1.12 : (selected ? 1.04 : 1.0),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutBack,
        child: body,
      ),
    );
  }
}

class _VipBorderPainter extends CustomPainter {
  _VipBorderPainter(this.clock) : super(repaint: clock);
  final Animation<double> clock;
  final Paint _stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    final rect = (Offset.zero & size).deflate(1.5);
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(17));
    _stroke.shader = SweepGradient(
      colors: const [Color(0xFFFFD34E), Color(0xFFFFF4C2), Color(0xFFB07A10), Color(0xFFFFD34E)],
      transform: GradientRotation(t * 2 * math.pi),
    ).createShader(rect);
    canvas.drawRRect(rr, _stroke);
  }

  @override
  bool shouldRepaint(_VipBorderPainter old) => old.clock != clock;
}

class _OrbitStarsPainter extends CustomPainter {
  _OrbitStarsPainter(this.clock) : super(repaint: clock);
  final Animation<double> clock;
  final Paint _core = Paint()..color = const Color(0xFFFFF4C2);
  final Paint _halo = Paint()..color = const Color(0x55FFD34E);

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    final c = size.center(Offset.zero);
    final rx = size.width / 2 - 2;
    final ry = size.height / 2 - 2;
    for (var i = 0; i < 3; i++) {
      final a = (t + i / 3) * 2 * math.pi;
      final o = Offset(c.dx + rx * math.cos(a), c.dy + ry * math.sin(a));
      final r = 2.2 + math.sin(a * 2) * 0.8;
      canvas.drawCircle(o, r * 2.4, _halo);
      canvas.drawCircle(o, r, _core);
    }
  }

  @override
  bool shouldRepaint(_OrbitStarsPainter old) => old.clock != clock;
}

/// Golden coin glyph.
class CoinGlyph extends StatelessWidget {
  const CoinGlyph({super.key, this.size = 14});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFFF2A8), Color(0xFFE8A317)],
          ),
        ),
        child: Text('¢', style: TextStyle(fontSize: size * 0.68, fontWeight: FontWeight.w900, color: const Color(0xFF6B4300), height: 1)),
      );
}

/// Optimistic wallet balance, bottom-left, animated count.
class _Wallet extends StatelessWidget {
  const _Wallet({required this.balance, required this.unlimited});
  final ValueListenable<int> balance;
  final bool unlimited;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: ListenableBuilder(
        listenable: balance,
        builder: (_, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CoinGlyph(size: 20),
            const SizedBox(width: 6),
            unlimited
                ? const Text('∞', style: TextStyle(color: _gold, fontSize: 20, fontWeight: FontWeight.w900))
                : AnimatedCount(value: balance.value),
            const SizedBox(width: 4),
            const Text('xu', style: TextStyle(color: Colors.white54, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class AnimatedCount extends StatefulWidget {
  const AnimatedCount({super.key, required this.value});
  final int value;

  @override
  State<AnimatedCount> createState() => _AnimatedCountState();
}

class _AnimatedCountState extends State<AnimatedCount> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late int _from = widget.value;
  late int _to = widget.value;

  @override
  void didUpdateWidget(AnimatedCount old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      _from = _shown;
      _to = widget.value;
      _c.forward(from: 0);
    }
  }

  int get _shown => (_from + (_to - _from) * Curves.easeOutCubic.transform(_c.value)).round();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Text(
          '$_shown',
          key: const ValueKey('gift-wallet-balance'),
          style: const TextStyle(color: _gold, fontSize: 20, fontWeight: FontWeight.w900),
        ),
      );
}
