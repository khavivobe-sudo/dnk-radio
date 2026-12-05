/// LuxuryGiftDrawer — frosted dark glass bottom sheet with the 5 gifts.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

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
  void Function(GiftDef gift)? onShowcase,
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
      onShowcase: onShowcase,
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
    this.onShowcase,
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
  final void Function(GiftDef gift)? onShowcase;

  @override
  State<LuxuryGiftDrawer> createState() => _LuxuryGiftDrawerState();
}

class _LuxuryGiftDrawerState extends State<LuxuryGiftDrawer> with SingleTickerProviderStateMixin {
  late final AnimationController _spin =
      AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();
  late List<GiftDef> _gifts;
  late String _giftId;
  late String _targetId;
  String? _errorMessage;
  Timer? _errorTimer;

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

  void _autoDismissIfCinematic(GiftDef gift) {
    if (gift.renderType != kRenderComboToast && widget.onClose != null) {
      scheduleMicrotask(() {
        if (mounted) widget.onClose?.call();
      });
    }
  }

  void _previewSelected() {
    final cb = widget.onShowcase;
    if (cb == null) return;
    final g = _gift;
    cb(g);
    _autoDismissIfCinematic(g);
  }

  Future<bool> _send() async {
    final g = _gift;
    final t = _target;
    if (t == null) {
      if (widget.onShowcase != null) {
        if (_errorMessage != null) _setError(null);
        widget.onShowcase!(g);
        _autoDismissIfCinematic(g);
        return true;
      }
      _setError('Chưa có ai khác trên ghế để nhận quà');
      return false;
    }
    if (_errorMessage != null) _setError(null);
    final out = await widget.onSend(g, t);
    if (!mounted) return out.ok;
    switch (out.status) {
      case GiftSendStatus.ok:
        _autoDismissIfCinematic(g);
        return true;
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
    final canShowcase = widget.onShowcase != null;
    final hasTarget = _target != null;
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          decoration: BoxDecoration(
            color: _glass,
            border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.12))),
          ),
          padding: EdgeInsets.fromLTRB(16, 10, 16, 14 + bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  if (canShowcase)
                    InkWell(
                      key: const ValueKey('gift-preview-btn'),
                      borderRadius: BorderRadius.circular(999),
                      onTap: _previewSelected,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: _gold.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: _gold.withValues(alpha: 0.45)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.auto_awesome_rounded, size: 13, color: _gold),
                            SizedBox(width: 4),
                            Text(
                              'Xem thử',
                              style: TextStyle(
                                color: _gold,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    const SizedBox(width: 64),
                  const Spacer(),
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4)),
                  ),
                  const Spacer(),
                  if (widget.onClose != null)
                    SizedBox(
                      width: 64,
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
                    const SizedBox(width: 64),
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
                  child: Row(
                    children: [
                      Icon(
                        canShowcase ? Icons.auto_awesome_rounded : Icons.info_outline_rounded,
                        size: 16,
                        color: _gold,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          canShowcase
                              ? 'Đang mở phòng một mình · Bấm Tặng để trình diễn hiệu ứng'
                              : 'Chưa có ai khác trên ghế để nhận quà',
                          style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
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
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: 0.86,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                children: [
                  for (final g in _gifts)
                    GiftTile(
                      key: ValueKey('gift-tile-${g.code}'),
                      gift: g,
                      selected: g.code == _giftId,
                      spin: _spin,
                      onTap: () {
                        if (_errorMessage != null) _setError(null);
                        setState(() => _giftId = g.code);
                      },
                    ),
                ],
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
                    enabled: hasTarget || canShowcase,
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
    Widget body = Container(
      margin: EdgeInsets.all(vip ? 2.5 : 0),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: selected ? 0.12 : 0.06),
        borderRadius: BorderRadius.circular(16),
        border: vip
            ? null
            : Border.all(color: selected ? _gold : Colors.white.withValues(alpha: 0.10), width: selected ? 1.6 : 1),
      ),
      padding: const EdgeInsets.fromLTRB(5, 6, 5, 6),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Expanded(child: Center(child: AutoAlphaIcon(giftId: gift.code, size: 48))),
          const SizedBox(height: 2),
          SizedBox(
            height: 26,
            child: Center(
              child: Text(
                gift.name,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700, height: 1.15),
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
            child: AnimatedBuilder(
              animation: spin,
              builder: (_, _) => CustomPaint(painter: _VipBorderPainter(spin.value)),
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
              child: AnimatedBuilder(
                animation: spin,
                builder: (_, _) => CustomPaint(painter: _OrbitStarsPainter(spin.value)),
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
  _VipBorderPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(1.5);
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(17));
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..shader = SweepGradient(
          colors: const [Color(0xFFFFD34E), Color(0xFFFFF4C2), Color(0xFFB07A10), Color(0xFFFFD34E)],
          transform: GradientRotation(t * 2 * math.pi),
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_VipBorderPainter old) => old.t != t;
}

class _OrbitStarsPainter extends CustomPainter {
  _OrbitStarsPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final rx = size.width / 2 - 2;
    final ry = size.height / 2 - 2;
    final p = Paint()..color = const Color(0xFFFFF4C2);
    for (var i = 0; i < 3; i++) {
      final a = (t + i / 3) * 2 * math.pi;
      final o = Offset(c.dx + rx * math.cos(a), c.dy + ry * math.sin(a));
      final r = 2.2 + math.sin(a * 2) * 0.8;
      canvas.drawCircle(o, r, p);
      canvas.drawCircle(o, r * 2.4, Paint()..color = const Color(0x55FFD34E));
    }
  }

  @override
  bool shouldRepaint(_OrbitStarsPainter old) => old.t != t;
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
