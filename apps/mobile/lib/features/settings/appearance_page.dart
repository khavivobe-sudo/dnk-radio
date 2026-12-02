import 'package:flutter/material.dart';

import '../../core/theme/accent_palette.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/widgets/premium_motion.dart';

/// “Tuỳ biến giao diện” — the room where the house changes its colours.
///
/// Everything here is live: the preview card at the top repaints the moment a
/// palette, bubble style, text size or switch changes, and every choice is
/// written through [AppearanceController] into the app's existing
/// `LocalStore` (shared_preferences) so it comes back on the next launch.
class AppearancePage extends StatefulWidget {
  const AppearancePage({super.key});

  @override
  State<AppearancePage> createState() => _AppearancePageState();
}

class _AppearancePageState extends State<AppearancePage> {
  late final AppearanceController _look;

  @override
  void initState() {
    super.initState();
    _look = AppearanceScope.maybeControllerOf(context) ??
        AppearanceController.instance;
    // Idempotent: reads storage the first time, no-op afterwards.
    _look.restore();
  }

  @override
  Widget build(BuildContext context) {
    final day = DayPhaseScope.paletteOf(context);
    return AnimatedBuilder(
      animation: _look,
      builder: (context, _) {
        final accent = _look.accent;
        final animate = _look.motionEnabled;
        final theme = Theme.of(context);
        return Theme(
          data: theme.copyWith(
            colorScheme: accent.schemeOf(theme.colorScheme),
            splashColor: accent.accent.withValues(alpha: 0.10),
            highlightColor: Colors.transparent,
          ),
          child: Scaffold(
            backgroundColor: day.ink2,
            body: Stack(
              fit: StackFit.expand,
              children: [
                // Nền: aurora động khi bật, gradient tĩnh khi tắt.
                if (_look.auroraEnabled)
                  DnkAurora(
                    colors: [accent.gradient.first, accent.accent, accent.accentDeep],
                    opacity: 0.22,
                    animate: animate,
                  )
                else
                  _StaticBackdrop(accent: accent, base: day.ink2),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        day.ink.withValues(alpha: 0.55),
                        day.ink2.withValues(alpha: 0.86),
                      ],
                    ),
                  ),
                ),
                SafeArea(
                  child: Column(
                    children: [
                      _Header(accent: accent, animate: animate, onReset: _confirmReset),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(
                            DnkSpacing.lg,
                            DnkSpacing.sm,
                            DnkSpacing.lg,
                            DnkSpacing.xxxl,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              DnkRise(
                                animate: animate,
                                child: _LivePreview(
                                  look: _look,
                                  day: day,
                                ),
                              ),
                              const SizedBox(height: DnkSpacing.xl),
                              DnkStagger(
                                animate: animate,
                                step: const Duration(milliseconds: 55),
                                children: [
                                  _Section(
                                    accent: accent,
                                    title: 'Bảng màu nhấn',
                                    subtitle:
                                        'Một sắc riêng cho núm áo, viền thẻ và ánh sáng quanh phòng live.',
                                    child: _PaletteGrid(
                                      palette: accent,
                                      onPick: _look.setAccent,
                                    ),
                                  ),
                                  const SizedBox(height: DnkSpacing.lg),
                                  _Section(
                                    accent: accent,
                                    title: 'Kiểu bong bóng chat',
                                    subtitle: 'Độ cong của lời nói — dịu hay dứt khoát.',
                                    child: _BubbleRow(
                                      day: day,
                                      look: _look,
                                      onPick: _look.setBubbleStyle,
                                    ),
                                  ),
                                  const SizedBox(height: DnkSpacing.lg),
                                  _Section(
                                    accent: accent,
                                    title: 'Cỡ chữ',
                                    subtitle:
                                        'Áp cho chữ trong khung chat và thẻ xem trước, không đổi cỡ menu.',
                                    child: _TextSizeRow(
                                      look: _look,
                                      onPick: _look.setTextSize,
                                    ),
                                  ),
                                  const SizedBox(height: DnkSpacing.lg),
                                  _Section(
                                    accent: accent,
                                    title: 'Hiệu ứng & ánh sáng',
                                    subtitle: 'Tắt khi máy yếu, hoặc khi bạn muốn sự tĩnh lặng.',
                                    child: Column(
                                      children: [
                                        _SwitchRow(
                                          accent: accent,
                                          icon: Icons.animation_rounded,
                                          title: 'Hiệu ứng chuyển động',
                                          subtitle:
                                              'Chuyển cảnh mềm, aurora trôi và bong bóng nảy.',
                                          value: _look.motionEnabled,
                                          onChanged: _look.setMotionEnabled,
                                        ),
                                        const _Hairline(),
                                        _SwitchRow(
                                          accent: accent,
                                          icon: Icons.brightness_5_rounded,
                                          title: 'Nền aurora',
                                          subtitle:
                                              'Lớp sáng chuyển màu phía sau màn hình.',
                                          value: _look.auroraEnabled,
                                          onChanged: _look.setAuroraEnabled,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: DnkSpacing.lg),
                              DnkRise(
                                animate: animate,
                                delay: const Duration(milliseconds: 140),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.check_circle_outline_rounded,
                                      size: 15,
                                      color: accent.accent.withValues(alpha: 0.85),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        'Lựa chọn được lưu lại trên thiết bị này.',
                                        style: TextStyle(
                                          color: DnkColors.textTertiary,
                                          fontSize: 11.5,
                                          height: 1.4,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmReset() async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ResetSheet(accent: _look.accent),
    );
    if (ok == true) {
      await _look.reset();
    }
  }
}

// ---------------------------------------------------------------- backdrop

/// Tĩnh thay cho aurora khi người dùng tắt “Nền aurora”.
class _StaticBackdrop extends StatelessWidget {
  const _StaticBackdrop({required this.accent, required this.base});

  final AccentPalette accent;
  final Color base;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: base,
        gradient: RadialGradient(
          center: const Alignment(0.1, -0.85),
          radius: 1.1,
          colors: [
            accent.accent.withValues(alpha: 0.22),
            accent.accentDeep.withValues(alpha: 0.08),
            base,
          ],
          stops: const [0.0, 0.45, 1.0],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- header

class _Header extends StatelessWidget {
  const _Header({
    required this.accent,
    required this.animate,
    required this.onReset,
  });

  final AccentPalette accent;
  final bool animate;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DnkSpacing.sm,
        DnkSpacing.xs,
        DnkSpacing.lg,
        DnkSpacing.sm,
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
            color: DnkColors.textPrimary,
            tooltip: 'Quay lại',
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tuỳ biến giao diện',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                    color: DnkColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Ngôi nhà mặc sắc bạn chọn',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: DnkColors.textTertiary,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
          ),
          DnkPress(
            onTap: onReset,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(DnkRadius.pill),
                border: Border.all(color: accent.accent.withValues(alpha: 0.45)),
                gradient: accent.linearSoft,
              ),
              child: Row(
                children: [
                  Icon(Icons.restart_alt_rounded, size: 14, color: accent.accentBright),
                  const SizedBox(width: 4),
                  Text(
                    'Mặc định',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: accent.accentBright,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- preview

/// Thẻ xem trước: một phòng live thu nhỏ, cập nhật ngay khi đổi lựa chọn.
class _LivePreview extends StatelessWidget {
  const _LivePreview({required this.look, required this.day});

  final AppearanceController look;
  final DayPalette day;

  @override
  Widget build(BuildContext context) {
    final accent = look.accent;
    final scale = look.textScale;
    final style = look.bubbleStyle;
    final motion = look.motionEnabled;
    final anim = motion ? DnkMotion.base : Duration.zero;

    return DnkGlass(
      radius: 28,
      padding: EdgeInsets.zero,
      tint: day.surface.withValues(alpha: 0.85),
      glow: accent.accent.withValues(alpha: 0.35),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Sân khấu nhỏ
            AnimatedContainer(
              duration: anim,
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
              decoration: BoxDecoration(gradient: accent.linearSoft),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AnimatedContainer(
                        duration: anim,
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: DnkColors.live.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(DnkRadius.pill),
                          border: Border.all(
                            color: DnkColors.live.withValues(alpha: 0.55),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: const BoxDecoration(
                                color: DnkColors.live,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              'LIVE',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.1,
                                color: DnkColors.live.withValues(alpha: 0.95),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      Icon(Icons.headphones_rounded, size: 12, color: accent.accentBright),
                      const SizedBox(width: 4),
                      Text(
                        '1.284 đang nghe',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: accent.accentBright.withValues(alpha: 0.9),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Đêm nhạc của Nguyên',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                      shadows: [
                        Shadow(color: accent.accentDeep.withValues(alpha: 0.6), blurRadius: 12),
                      ],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    style.hint,
                    style: TextStyle(fontSize: 10.5, color: DnkColors.textSecondary),
                  ),
                ],
              ),
            ),
            // Khung chat giả lập
            Container(
              color: day.surface2.withValues(alpha: 0.55),
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Bubble(
                    text: 'Nghe bài này là thấy bình yên.',
                    mine: false,
                    radius: style.bubbleRadius(mine: false),
                    background: day.surface3,
                    textColor: DnkColors.textPrimary,
                    fontSize: 12.5 * scale,
                    animate: motion,
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: _Bubble(
                      text: 'Cho mình xin tên bài với ạ!',
                      mine: true,
                      radius: style.bubbleRadius(),
                      gradient: accent.linear,
                      textColor: DnkColors.textOnGold,
                      fontSize: 12.5 * scale,
                      animate: motion,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _Bubble(
                    text: 'Cảm ơn bạn đã ở lại đêm nay 🌙',
                    mine: false,
                    radius: style.bubbleRadius(mine: false),
                    background: day.surface3,
                    textColor: DnkColors.textPrimary,
                    fontSize: 12.5 * scale,
                    animate: motion,
                  ),
                  const SizedBox(height: 12),
                  // Thanh gửi tin
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(
                            color: day.ink.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(DnkRadius.pill),
                            border: Border.all(
                              color: accent.accent.withValues(alpha: 0.22),
                            ),
                          ),
                          child: Text(
                            'Gửi lời cảm ơn…',
                            style: TextStyle(
                              fontSize: 11.5 * scale,
                              color: DnkColors.textTertiary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      AnimatedContainer(
                        duration: anim,
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          gradient: accent.linear,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: accent.accent.withValues(alpha: 0.45),
                              blurRadius: 14,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.send_rounded,
                          size: 16,
                          color: DnkColors.textOnGold,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.text,
    required this.mine,
    required this.radius,
    required this.textColor,
    required this.fontSize,
    required this.animate,
    this.background,
    this.gradient,
  });

  final String text;
  final bool mine;
  final BorderRadius radius;
  final Color textColor;
  final double fontSize;
  final bool animate;
  final Color? background;
  final LinearGradient? gradient;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: animate ? DnkMotion.base : Duration.zero,
      curve: Curves.easeOutCubic,
      constraints: const BoxConstraints(maxWidth: 260),
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8 + fontSize * 0.14),
      decoration: BoxDecoration(
        color: gradient == null ? background : null,
        gradient: gradient,
        borderRadius: radius,
        border: gradient == null
            ? Border.all(color: DnkColors.borderSoft.withValues(alpha: 0.7))
            : null,
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: fontSize,
          height: 1.35,
          color: textColor,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- sections

class _Section extends StatelessWidget {
  const _Section({
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final AccentPalette accent;
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
      decoration: BoxDecoration(
        color: DnkColors.surface.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(DnkRadius.xl),
        border: Border.all(color: accent.accent.withValues(alpha: 0.16)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 3,
                height: 15,
                decoration: BoxDecoration(
                  gradient: accent.linear,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                    color: DnkColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.45,
              color: DnkColors.textTertiary,
            ),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _Hairline extends StatelessWidget {
  const _Hairline();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Container(height: 1, color: DnkColors.borderSoft.withValues(alpha: 0.8)),
    );
  }
}

// ---------------------------------------------------------------- palettes

class _PaletteGrid extends StatelessWidget {
  const _PaletteGrid({required this.palette, required this.onPick});

  final AccentPalette palette;
  final ValueChanged<AccentPalette> onPick;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 10.0;
        final columns = constraints.maxWidth > 420 ? 4 : 2;
        final width =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final p in AccentPalettes.all)
              SizedBox(
                width: width,
                child: _PaletteTile(
                  palette: p,
                  selected: p.id == palette.id,
                  highlight: palette,
                  onTap: () => onPick(p),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PaletteTile extends StatelessWidget {
  const _PaletteTile({
    required this.palette,
    required this.selected,
    required this.highlight,
    required this.onTap,
  });

  final AccentPalette palette;
  final bool selected;
  final AccentPalette highlight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: 'Bảng màu ${palette.label}',
      child: DnkPress(
        onTap: onTap,
        child: AnimatedContainer(
          duration: DnkMotion.base,
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? palette.accent.withValues(alpha: 0.12)
                : DnkColors.surface2.withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(DnkRadius.md),
            border: Border.all(
              color: selected
                  ? palette.accent.withValues(alpha: 0.85)
                  : DnkColors.borderSoft.withValues(alpha: 0.9),
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Column(
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      gradient: palette.linear,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: palette.accent.withValues(alpha: selected ? 0.55 : 0.22),
                          blurRadius: selected ? 14 : 8,
                          spreadRadius: selected ? 1 : 0,
                        ),
                      ],
                    ),
                  ),
                  if (selected)
                    const Icon(Icons.check_rounded, size: 16, color: Color(0xFF15100A)),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                palette.label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? palette.accentBright : DnkColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- bubbles

class _BubbleRow extends StatelessWidget {
  const _BubbleRow({required this.day, required this.look, required this.onPick});

  final DayPalette day;
  final AppearanceController look;
  final ValueChanged<ChatBubbleStyle> onPick;

  @override
  Widget build(BuildContext context) {
    final accent = look.accent;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final style in ChatBubbleStyle.values) ...[
          Expanded(
            child: DnkPress(
              onTap: () => onPick(style),
              child: Column(
                children: [
                  AnimatedContainer(
                    duration: look.motionEnabled ? DnkMotion.base : Duration.zero,
                    height: 54,
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: DnkColors.ink.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(DnkRadius.md),
                      border: Border.all(
                        color: look.bubbleStyle == style
                            ? accent.accent.withValues(alpha: 0.85)
                            : DnkColors.borderSoft,
                        width: look.bubbleStyle == style ? 1.6 : 1,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          height: 9,
                          margin: EdgeInsets.only(
                            right: style == ChatBubbleStyle.balloon ? 12 : 2,
                          ),
                          decoration: BoxDecoration(
                            color: day.surface3,
                            borderRadius: style.bubbleRadius(mine: false),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Container(
                          height: 9,
                          margin: EdgeInsets.only(
                            left: style == ChatBubbleStyle.balloon ? 12 : 2,
                          ),
                          decoration: BoxDecoration(
                            gradient: accent.linear,
                            borderRadius: style.bubbleRadius(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    style.label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: look.bubbleStyle == style
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: look.bubbleStyle == style
                          ? accent.accentBright
                          : DnkColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (style != ChatBubbleStyle.values.last) const SizedBox(width: 8),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------- text size

class _TextSizeRow extends StatelessWidget {
  const _TextSizeRow({required this.look, required this.onPick});

  final AppearanceController look;
  final ValueChanged<ChatTextSize> onPick;

  @override
  Widget build(BuildContext context) {
    final accent = look.accent;
    return Row(
      children: [
        for (final size in ChatTextSize.values) ...[
          Expanded(
            child: DnkPress(
              onTap: () => onPick(size),
              child: AnimatedContainer(
                duration: look.motionEnabled ? DnkMotion.base : Duration.zero,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: look.textSize == size
                      ? accent.accent.withValues(alpha: 0.14)
                      : DnkColors.surface2.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(DnkRadius.md),
                  border: Border.all(
                    color: look.textSize == size
                        ? accent.accent.withValues(alpha: 0.85)
                        : DnkColors.borderSoft,
                    width: look.textSize == size ? 1.6 : 1,
                  ),
                ),
                child: Column(
                  children: [
                    Text(
                      'Aa',
                      style: TextStyle(
                        fontSize: 15 * size.scale,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                        color: look.textSize == size
                            ? accent.accentBright
                            : DnkColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      size.label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: look.textSize == size
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: look.textSize == size
                            ? accent.accentBright
                            : DnkColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (size != ChatTextSize.values.last) const SizedBox(width: 8),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------- switches

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.accent,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final AccentPalette accent;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent.accent.withValues(alpha: value ? 0.18 : 0.08),
              border: Border.all(color: accent.accent.withValues(alpha: 0.30)),
            ),
            child: Icon(
              icon,
              size: 15,
              color: value ? accent.accentBright : DnkColors.textTertiary,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: DnkColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.35,
                    color: DnkColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            thumbColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? DnkColors.textOnGold
                  : DnkColors.textTertiary,
            ),
            trackColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? accent.accent.withValues(alpha: 0.75)
                  : DnkColors.surface3,
            ),
            trackOutlineColor: WidgetStatePropertyAll(
              accent.accent.withValues(alpha: value ? 0.85 : 0.18),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- reset sheet

class _ResetSheet extends StatelessWidget {
  const _ResetSheet({required this.accent});

  final AccentPalette accent;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
        decoration: BoxDecoration(
          color: DnkColors.surface,
          borderRadius: BorderRadius.circular(DnkRadius.xl),
          border: Border.all(color: accent.accent.withValues(alpha: 0.25)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Trả về giao diện gốc?',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: DnkColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Vàng DNK, bong bóng bo tròn, cỡ chữ vừa, bật hiệu ứng và nền aurora.',
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: DnkColors.textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: DnkPress(
                    onTap: () => Navigator.of(context).pop(false),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(DnkRadius.pill),
                        border: Border.all(color: DnkColors.borderSoft),
                      ),
                      child: Text(
                        'Giữ nguyên',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: DnkColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DnkPress(
                    onTap: () => Navigator.of(context).pop(true),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: accent.linear,
                        borderRadius: BorderRadius.circular(DnkRadius.pill),
                      ),
                      child: const Text(
                        'Đặt lại',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: DnkColors.textOnGold,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
