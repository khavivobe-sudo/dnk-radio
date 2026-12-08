import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../common/motion.dart';
import 'community_api.dart';
import 'community_models.dart';

/// Light or dark ink, depending on the surface the bar is painted on.
enum ReactionBarTone {
  /// Warm paper surface (feed cards, post detail).
  paper,

  /// Dark glass surface (discover sheet, activity rows).
  night,
}

/// The six-emoji reaction bar: tap = like, long-press = picker.
///
/// Interaction model (identical to the big social apps):
///  * **tap** → toggles `like` (or removes my reaction when I already reacted);
///  * **long-press** → opens a floating picker with all six emoji, each one
///    springing in with a short stagger. Picking one *replaces* the reaction
///    (the server does an upsert, so the total never double counts).
///
/// Everything is optimistic: [onChanged] fires immediately with the predicted
/// state so the parent can repaint, and it fires again with the authoritative
/// server state once the request lands. A failure rolls the bar back.
class ReactionBar extends StatefulWidget {
  const ReactionBar({
    super.key,
    required this.postId,
    this.state = ReactionState.empty,
    this.onChanged,
    this.tone = ReactionBarTone.paper,
    this.showAvatars = true,
    this.onOpenReactions,
    this.compact = false,
  });

  final String postId;
  final ReactionState state;

  /// Fired with the predicted state, then with the server state (or on revert).
  final ValueChanged<ReactionState>? onChanged;

  final ReactionBarTone tone;

  /// Show the stacked mini avatars of the first reactors.
  final bool showAvatars;

  /// Tapping the count opens the full reactor list (post detail uses this).
  final VoidCallback? onOpenReactions;

  /// Tighter paddings, for the feed card.
  final bool compact;

  @override
  State<ReactionBar> createState() => _ReactionBarState();
}

class _ReactionBarState extends State<ReactionBar>
    with SingleTickerProviderStateMixin {
  late ReactionState _state = widget.state;
  late final AnimationController _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  bool _busy = false;

  /// Picker visibility, driven by an `OverlayEntry` so it can float above the
  /// card without clipping (cards use `Clip.antiAlias`).
  OverlayEntry? _picker;
  final LayerLink _link = LayerLink();
  bool _pickerOpen = false;

  @override
  void didUpdateWidget(covariant ReactionBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state && !_busy) {
      setState(() => _state = widget.state);
    }
  }

  @override
  void dispose() {
    _removePicker();
    _pop.dispose();
    super.dispose();
  }

  Color get _ink => widget.tone == ReactionBarTone.paper
      ? const Color(0xFF6C5B45)
      : DnkColors.textSecondary;

  Color get _faint => widget.tone == ReactionBarTone.paper
      ? const Color(0xFF9E8A6C)
      : DnkColors.textTertiary;

  bool get _reduced => MediaQuery.maybeOf(context)?.disableAnimations ?? false;

  // ---------------------------------------------------------------- actions

  void _emit(ReactionState next) {
    setState(() => _state = next);
    widget.onChanged?.call(next);
  }

  Future<void> _tapMain() async {
    if (_busy) return;
    final previous = _state;
    final mine = previous.mine;
    if (mine == ReactionKind.like) {
      await _commit(previous.withoutReaction(), clear: true);
      return;
    }
    await _commit(previous.withReaction(ReactionKind.like), kind: ReactionKind.like);
  }

  Future<void> _pick(ReactionKind kind) async {
    _closePicker();
    if (_busy) return;
    Haptics.impact();
    if (_state.mine == kind) {
      await _commit(_state.withoutReaction(), clear: true);
      return;
    }
    await _commit(_state.withReaction(kind), kind: kind);
  }

  /// Applies [predicted] optimistically, then reconciles with the server.
  Future<void> _commit(
    ReactionState predicted, {
    ReactionKind? kind,
    bool clear = false,
  }) async {
    final previous = _state;
    _busy = true;
    _emit(predicted);
    if (predicted.mine != null && !_reduced) {
      _pop.forward(from: 0);
    }
    Haptics.tap();
    try {
      final api = CommunityApi(context.api);
      final result = clear
          ? await api.unreact(widget.postId)
          : await api.react(widget.postId, kind ?? predicted.mine!);
      if (!mounted) return;
      _emit(result);
    } catch (_) {
      if (!mounted) return;
      _emit(previous);
      showSnack(context, 'Không gửi được cảm xúc, thử lại nhé.', isError: true);
    } finally {
      _busy = false;
    }
  }

  // ---------------------------------------------------------------- picker

  void _togglePicker() {
    if (_pickerOpen) {
      _closePicker();
      return;
    }
    Haptics.impact();
    final overlay = Overlay.of(context, rootOverlay: true);
    final box = context.findRenderObject();
    final width = (box is RenderBox && box.hasSize) ? box.size.width : 320.0;
    _picker = OverlayEntry(
      builder: (ctx) => _ReactionPickerOverlay(
        link: _link,
        maxWidth: math.min(width + 40, 380),
        current: _state.mine,
        onPick: _pick,
        onDismiss: _closePicker,
      ),
    );
    overlay.insert(_picker!);
    setState(() => _pickerOpen = true);
  }

  void _closePicker() {
    _removePicker();
    if (mounted && _pickerOpen) setState(() => _pickerOpen = false);
  }

  void _removePicker() {
    _picker?.remove();
    _picker = null;
    _pickerOpen = false;
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final mine = _state.mine;
    final total = _state.total;
    final active = mine ?? _state.dominant;
    final color = active == null
        ? _ink
        : Color(active.colorValue).withValues(
            alpha: widget.tone == ReactionBarTone.paper ? 1 : 0.95,
          );

    return CompositedTransformTarget(
      link: _link,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _tapMain,
            onLongPress: _togglePicker,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: _EmojiButton(
                active: active,
                mine: mine,
                pop: _pop,
                idleColor: _ink,
                size: widget.compact ? 20 : 22,
                reduced: _reduced,
              ),
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: (total > 0 && widget.onOpenReactions != null)
                ? widget.onOpenReactions
                : _tapMain,
            onLongPress: _togglePicker,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
              child: Text(
                total > 0 ? formatCount(total) : 'Thích',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: widget.compact ? 11.5 : 12,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ),
          if (widget.showAvatars && _state.avatars.isNotEmpty) ...[
            const SizedBox(width: 8),
            _AvatarStack(
              avatars: _state.avatars.take(3).toList(),
              onTap: widget.onOpenReactions,
              ring: widget.tone == ReactionBarTone.paper
                  ? const Color(0xFFF5E9D2)
                  : DnkColors.surface2,
            ),
            if (total > _state.avatars.length)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(
                  '+${total - _state.avatars.length}',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 9.5,
                    color: _faint,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// ===========================================================================
// pieces
// ===========================================================================

/// The emoji (or outline heart when nobody reacted yet) with a scale pop.
class _EmojiButton extends StatelessWidget {
  const _EmojiButton({
    required this.active,
    required this.mine,
    required this.pop,
    required this.idleColor,
    required this.size,
    required this.reduced,
  });

  final ReactionKind? active;
  final ReactionKind? mine;
  final Animation<double> pop;
  final Color idleColor;
  final double size;
  final bool reduced;

  @override
  Widget build(BuildContext context) {
    if (active == null) {
      return Icon(
        Icons.favorite_border_rounded,
        size: size,
        color: idleColor,
      );
    }
    final glyph = Text(
      active!.glyph,
      style: TextStyle(fontSize: size * 0.86, height: 1.0),
    );
    if (reduced) return glyph;
    return AnimatedBuilder(
      animation: pop,
      builder: (context, child) {
        // 1 → 1.32 → 1 with a springy settle.
        final t = pop.value;
        final scale = t == 0 ? 1.0 : 1 + 0.32 * math.sin(math.pi * t);
        return Transform.scale(scale: scale, child: child);
      },
      child: glyph,
    );
  }
}

/// Three overlapping mini avatars + the dominant emoji badge.
class _AvatarStack extends StatelessWidget {
  const _AvatarStack({required this.avatars, this.onTap, required this.ring});

  final List<ReactionAvatar> avatars;
  final VoidCallback? onTap;
  final Color ring;

  @override
  Widget build(BuildContext context) {
    const size = 18.0;
    const step = 12.0;
    final width = step * (avatars.length - 1) + size;
    final stack = SizedBox(
      width: width,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < avatars.length; i++)
            Positioned(
              left: i * step,
              child: Container(
                padding: const EdgeInsets.all(1),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: ring,
                ),
                child: DnkAvatar(
                  imageUrl: context.api.absoluteUrl(avatars[i].avatarUrl),
                  initials: avatars[i].displayName.isEmpty
                      ? '?'
                      : avatars[i].displayName.characters.take(1).toString(),
                  size: size - 2,
                  borderColor: Colors.transparent,
                ),
              ),
            ),
          Positioned(
            right: -2,
            bottom: -2,
            child: Text(
              avatars.first.type.glyph,
              style: const TextStyle(fontSize: 9, height: 1),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return stack;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: stack,
    );
  }
}

/// The floating six-emoji picker, anchored above the bar.
class _ReactionPickerOverlay extends StatefulWidget {
  const _ReactionPickerOverlay({
    required this.link,
    required this.maxWidth,
    required this.current,
    required this.onPick,
    required this.onDismiss,
  });

  final LayerLink link;
  final double maxWidth;
  final ReactionKind? current;
  final ValueChanged<ReactionKind> onPick;
  final VoidCallback onDismiss;

  @override
  State<_ReactionPickerOverlay> createState() => _ReactionPickerOverlayState();
}

class _ReactionPickerOverlayState extends State<_ReactionPickerOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );

  @override
  void initState() {
    super.initState();
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduced) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Barrier: a tap anywhere else closes the picker.
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onDismiss,
            child: const SizedBox.expand(),
          ),
        ),
        CompositedTransformFollower(
          link: widget.link,
          showWhenUnlinked: false,
          targetAnchor: Alignment.topLeft,
          followerAnchor: Alignment.bottomLeft,
          offset: const Offset(0, -8),
          child: ScaleTransition(
            scale: CurvedAnimation(parent: _c, curve: Curves.easeOutBack),
            child: FadeTransition(
              opacity: _c,
              child: _pickerCard(),
            ),
          ),
        ),
      ],
    );
  }

  Widget _pickerCard() {
    return Material(
      color: Colors.transparent,
      child: Container(
        constraints: BoxConstraints(maxWidth: widget.maxWidth),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: DnkColors.surface2,
          border: Border.all(color: DnkColors.gold.withValues(alpha: 0.45)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 22,
              offset: const Offset(0, 10),
            ),
            BoxShadow(
              color: DnkColors.gold.withValues(alpha: 0.16),
              blurRadius: 18,
              spreadRadius: 1,
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < ReactionKind.values.length; i++)
              _PickerEmoji(
                kind: ReactionKind.values[i],
                index: i,
                controller: _c,
                selected: widget.current == ReactionKind.values[i],
                onTap: () => widget.onPick(ReactionKind.values[i]),
              ),
          ],
        ),
      ),
    );
  }
}

class _PickerEmoji extends StatefulWidget {
  const _PickerEmoji({
    required this.kind,
    required this.index,
    required this.controller,
    required this.selected,
    required this.onTap,
  });

  final ReactionKind kind;
  final int index;
  final AnimationController controller;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_PickerEmoji> createState() => _PickerEmojiState();
}

class _PickerEmojiState extends State<_PickerEmoji> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final delay = widget.index * 0.06;
    final anim = CurvedAnimation(
      parent: widget.controller,
      curve: Interval(delay.clamp(0.0, 0.6), 1.0, curve: Curves.easeOutBack),
    );
    return AnimatedBuilder(
      animation: anim,
      builder: (context, child) {
        final t = anim.value.clamp(0.0, 1.2);
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, 14 * (1 - t)),
            child: Transform.scale(
              scale: (_hover ? 1.34 : 1.0) * (0.6 + 0.4 * t),
              child: child,
            ),
          ),
        );
      },
      child: GestureDetector(
        onTapDown: (_) => setState(() => _hover = true),
        onTapUp: (_) => setState(() => _hover = false),
        onTapCancel: () => setState(() => _hover = false),
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: Tooltip(
          message: widget.kind.label,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 2),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.selected
                  ? Color(widget.kind.colorValue).withValues(alpha: 0.18)
                  : Colors.transparent,
            ),
            child: Text(
              widget.kind.glyph,
              style: const TextStyle(fontSize: 23, height: 1),
            ),
          ),
        ),
      ),
    );
  }
}

/// A compact read-only summary pill ("❤️ 12 · 😆 3") used by grids and cards
/// that do not host the interactive bar.
class ReactionSummary extends StatelessWidget {
  const ReactionSummary({
    super.key,
    required this.state,
    this.tone = ReactionBarTone.paper,
    this.onTap,
  });

  final ReactionState state;
  final ReactionBarTone tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (!state.hasAny) return const SizedBox.shrink();
    final kinds = ReactionKind.values
        .where((kind) => state.countOf(kind) > 0)
        .toList()
      ..sort((a, b) => state.countOf(b).compareTo(state.countOf(a)));
    final shown = kinds.take(3).toList();
    final color = tone == ReactionBarTone.paper
        ? const Color(0xFF6C5B45)
        : DnkColors.textSecondary;
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: tone == ReactionBarTone.paper
            ? const Color(0x142B2419)
            : Colors.white.withValues(alpha: 0.06),
        border: Border.all(
          color: tone == ReactionBarTone.paper
              ? const Color(0x332B2419)
              : Colors.white.withValues(alpha: 0.10),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final kind in shown)
            Padding(
              padding: const EdgeInsets.only(right: 1),
              child: Text(
                kind.glyph,
                style: const TextStyle(fontSize: 11, height: 1),
              ),
            ),
          const SizedBox(width: 4),
          Text(
            formatCount(state.total),
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return content;
    return PressableScale(
      onTap: onTap,
      scale: 0.94,
      haptic: false,
      child: content,
    );
  }
}
