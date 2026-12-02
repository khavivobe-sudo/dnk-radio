import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';

/// Live combo banner: consecutive gifts from the same sender fold into a single
/// "COMBO xN" counter, and a server-issued lucky multiplier is surfaced in gold.
///
/// Purely presentational — the authoritative counts/payouts come from the
/// `gift:event` payload, so every viewer sees the same combo on every device.
class GiftComboLayer extends StatefulWidget {
  const GiftComboLayer({super.key, required this.events});

  final Stream<GiftEvent> events;

  @override
  State<GiftComboLayer> createState() => _GiftComboLayerState();
}

class _GiftComboLayerState extends State<GiftComboLayer> {
  StreamSubscription<GiftEvent>? _sub;
  Timer? _hide;

  GiftEvent? _event;
  int _combo = 0;
  DateTime? _lastAt;
  int _pulse = 0;

  @override
  void initState() {
    super.initState();
    _sub = widget.events.listen(_onEvent);
  }

  @override
  void didUpdateWidget(covariant GiftComboLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.events != widget.events) {
      _sub?.cancel();
      _sub = widget.events.listen(_onEvent);
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _hide?.cancel();
    super.dispose();
  }

  void _onEvent(GiftEvent event) {
    final now = DateTime.now();
    final isCombo = _event != null &&
        _event!.sender.id == event.sender.id &&
        _event!.gift.code == event.gift.code &&
        _lastAt != null &&
        now.difference(_lastAt!) < const Duration(seconds: 4);
    setState(() {
      _event = event;
      _combo = isCombo ? _combo + event.count : event.count;
      _lastAt = now;
      _pulse++;
    });
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) {
        setState(() {
          _event = null;
          _combo = 0;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final event = _event;
    if (event == null) return const SizedBox.shrink();
    final lucky = event.isLucky;
    return IgnorePointer(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOutBack,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, animation) => ScaleTransition(
          scale: Tween<double>(begin: 0.82, end: 1).animate(animation),
          alignment: Alignment.centerLeft,
          child: FadeTransition(opacity: animation, child: child),
        ),
        child: Container(
          key: ValueKey('$_pulse-${event.eventId}'),
          constraints: const BoxConstraints(maxWidth: 260),
          padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              colors: lucky
                  ? [const Color(0xFFE0452B), const Color(0xFF8A2318)]
                  : [const Color(0xFF2B1E36).withValues(alpha: 0.96), const Color(0xFF140E1B).withValues(alpha: 0.96)],
            ),
            border: Border.all(
              color: lucky ? const Color(0xFFFFC65A) : DnkColors.gold.withValues(alpha: 0.5),
              width: lucky ? 1.4 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: (lucky ? const Color(0xFFFF7A3D) : DnkColors.gold).withValues(alpha: 0.25),
                blurRadius: 16,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      (lucky ? const Color(0xFFFFD98A) : DnkColors.goldBright).withValues(alpha: 0.75),
                      DnkColors.goldDeep.withValues(alpha: 0.15),
                    ],
                  ),
                  border: Border.all(color: DnkColors.goldBright.withValues(alpha: 0.7)),
                ),
                child: const Icon(Icons.card_giftcard_rounded, size: 19, color: Color(0xFF2A1707)),
              ),
              const SizedBox(width: 9),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      event.sender.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'COMBO x$_combo',
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.2,
                            color: lucky ? const Color(0xFFFFE7A8) : DnkColors.goldBright,
                            shadows: const [Shadow(color: Colors.black45, blurRadius: 4)],
                          ),
                        ),
                        if (lucky) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFE7A8),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              'x${event.bonusMultiplier}',
                              style: const TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 9,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF7A2A12),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      lucky
                          ? '+${event.luckyBonusDiamonds} kim cương may mắn'
                          : '${event.gift.name} · ${event.count} × ${event.gift.diamonds}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 9,
                        color: Colors.white.withValues(alpha: 0.78),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
