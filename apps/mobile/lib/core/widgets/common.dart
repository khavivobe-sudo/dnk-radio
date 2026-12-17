import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../app_services.dart';
import '../platform/web_platform_bridge.dart';
import '../theme/app_colors.dart';
import '../utils/formatters.dart';
import 'brand.dart';
import 'motion_kit.dart';

// ============================================================================ buttons
/// Gold gradient primary action button with an inline loading state.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.loading = false,
    this.icon,
    this.expand = true,
    this.height = 52,
    this.trailing,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;
  final bool expand;
  final double height;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    return SizedBox(
      width: expand ? double.infinity : null,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DnkRadius.md + 2),
          gradient: enabled ? DnkColors.goldSheen : null,
          color: enabled ? null : DnkColors.surface3,
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: DnkColors.gold.withValues(alpha: 0.28),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(DnkRadius.md + 2),
            onTap: enabled ? onPressed : null,
            child: Center(
              child: loading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        valueColor: AlwaysStoppedAnimation<Color>(DnkColors.textOnGold),
                      ),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (icon != null) ...[
                          Icon(icon, size: 19, color: DnkColors.textOnGold),
                          const SizedBox(width: 8),
                        ],
                        Text(
                          label,
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.textOnGold,
                            letterSpacing: 0.2,
                          ),
                        ),
                        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Outlined / glass secondary action.
class SecondaryButton extends StatelessWidget {
  const SecondaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.expand = true,
    this.height = 48,
    this.danger = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool expand;
  final double height;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? DnkColors.danger : DnkColors.gold;
    return SizedBox(
      width: expand ? double.infinity : null,
      height: height,
      child: Material(
        color: danger ? DnkColors.danger.withValues(alpha: 0.08) : DnkColors.surface2,
        borderRadius: BorderRadius.circular(DnkRadius.md + 2),
        child: InkWell(
          borderRadius: BorderRadius.circular(DnkRadius.md + 2),
          onTap: onPressed,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DnkRadius.md + 2),
              border: Border.all(color: color.withValues(alpha: 0.42)),
            ),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18, color: color),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================================ surfaces
/// Frosted card with a hairline gold-ish border and optional sheen.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(DnkSpacing.lg),
    this.radius,
    this.onTap,
    this.color,
    this.border,
    this.sheen = true,
    this.margin,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final BorderRadius? radius;
  final VoidCallback? onTap;
  final Color? color;
  final Border? border;
  final bool sheen;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final r = radius ?? BorderRadius.circular(DnkRadius.md);
    final content = Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? DnkColors.surface2,
        borderRadius: r,
        border: border ?? Border.all(color: DnkColors.borderSoft),
        gradient: sheen && color == null
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0x14FFFFFF), Color(0x00FFFFFF)],
              )
            : null,
      ),
      child: child,
    );
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(borderRadius: r, onTap: onTap, child: content),
    );
  }
}

/// Arch-shaped clipping panel (rounded head, straight base) — the brand motif.
class ArchedPanel extends StatelessWidget {
  const ArchedPanel({
    super.key,
    required this.child,
    this.archRadius = 120,
    this.bottomRadius = 18,
    this.border,
    this.gradient,
    this.color,
  });

  final Widget child;
  final double archRadius;
  final double bottomRadius;
  final Border? border;
  final Gradient? gradient;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.only(
      topLeft: Radius.circular(archRadius),
      topRight: Radius.circular(archRadius),
      bottomLeft: Radius.circular(bottomRadius),
      bottomRight: Radius.circular(bottomRadius),
    );
    return Container(
      decoration: BoxDecoration(
        color: color ?? DnkColors.surface2,
        gradient: gradient,
        borderRadius: shape,
        border: border,
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

// ============================================================================ avatar
/// Circular avatar with graceful fallbacks, live ring and (optional) gold frame.
class DnkAvatar extends StatelessWidget {
  const DnkAvatar({
    super.key,
    this.imageUrl,
    this.initials = '?',
    this.size = 44,
    this.live = false,
    this.ring = false,
    this.onTap,
    this.badge,
    this.heroTag,
    this.borderColor,
  });

  final String? imageUrl;
  final String initials;
  final double size;
  final bool live;
  final bool ring;
  final VoidCallback? onTap;
  final String? badge;
  final Object? heroTag;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final url = (imageUrl ?? '').trim();
    final circle = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: live
              ? DnkColors.live
              : (borderColor ?? (ring ? DnkColors.gold : DnkColors.borderSoft)),
          width: live ? 2 : (ring ? 1.8 : 1),
        ),
        boxShadow: live
            ? [
                BoxShadow(
                  color: DnkColors.live.withValues(alpha: 0.35),
                  blurRadius: size * 0.28,
                  spreadRadius: 1,
                ),
              ]
            : null,
        gradient: url.isEmpty
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [DnkColors.surface3, DnkColors.surface2],
              )
            : null,
      ),
      child: ClipOval(
        child: url.isEmpty
            ? Center(
                child: Text(
                  initials,
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: size * 0.34,
                    fontWeight: FontWeight.w700,
                    color: DnkColors.goldBright,
                  ),
                ),
              )
            : CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                width: size,
                height: size,
                placeholder: (_, _) => Container(color: DnkColors.surface3),
                errorWidget: (_, _, _) => Center(
                  child: Text(
                    initials,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: size * 0.34,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.goldBright,
                    ),
                  ),
                ),
              ),
      ),
    );

    Widget result = circle;
    if (heroTag != null) result = Hero(tag: heroTag!, child: circle);
    if (badge != null) {
      result = Stack(
        clipBehavior: Clip.none,
        children: [
          result,
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              decoration: BoxDecoration(
                color: DnkColors.live,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: DnkColors.ink, width: 1.5),
              ),
              child: Text(
                badge!,
                style: const TextStyle(
                  fontSize: 8.5,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: 0.4,
                ),
              ),
            ),
          ),
        ],
      );
    }
    if (onTap == null) return result;
    return GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: result);
  }
}

// ============================================================================ chips / badges
/// Diamond balance pill — renders `∞` for super admins.
class DiamondChip extends StatelessWidget {
  const DiamondChip({
    super.key,
    required this.amount,
    this.unlimited = false,
    this.onTap,
    this.size = 13.5,
    this.padding = const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
  });

  final int amount;
  final bool unlimited;
  final VoidCallback? onTap;
  final double size;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final child = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: DnkColors.surface2,
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        border: Border.all(color: DnkColors.gold.withValues(alpha: 0.45)),
        boxShadow: [
          BoxShadow(color: DnkColors.gold.withValues(alpha: 0.10), blurRadius: 10),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _DiamondGlyph(size: 14),
          const SizedBox(width: 5),
          Text(
            unlimited ? '∞' : formatCount(amount),
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: size,
              fontWeight: FontWeight.w700,
              color: DnkColors.goldBright,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return child;
    return GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: child);
  }
}

class _DiamondGlyph extends StatelessWidget {
  const _DiamondGlyph({this.size = 14});
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _DiamondPainter()),
    );
  }
}

class _DiamondPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(w * 0.5, 0)
      ..lineTo(w, h * 0.42)
      ..lineTo(w * 0.5, h)
      ..lineTo(0, h * 0.42)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFF3D0), DnkColors.gold, DnkColors.goldDeep],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.5, 0)
        ..lineTo(w, h * 0.42)
        ..lineTo(w * 0.5, h * 0.42)
        ..close(),
      Paint()..color = Colors.white.withValues(alpha: 0.35),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Zero-client-footprint stub: staff roles reside strictly in Admin Portal and
/// never render administrative badges inside the mobile client UI.
class RoleBadge extends StatelessWidget {
  const RoleBadge({super.key, required this.role, this.fontSize = 9.5});

  final String role;
  final double fontSize;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Small level pill (user level / XP tier).
class LevelBadge extends StatelessWidget {
  const LevelBadge({super.key, required this.level});
  final int level;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: DnkColors.surface3,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: DnkColors.border),
      ),
      child: Text(
        'Lv.$level',
        style: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: DnkColors.moon,
        ),
      ),
    );
  }
}

// ============================================================================ structure
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(DnkSpacing.lg, DnkSpacing.xl, DnkSpacing.lg, DnkSpacing.md),
    this.ornament = false,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  final bool ornament;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.textPrimary,
                        letterSpacing: -0.2,
                      ),
                    ),
                    if (ornament) ...[
                      const SizedBox(width: 10),
                      const OrnamentDivider(width: 46, opacity: 0.5),
                    ],
                  ],
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

// ============================================================================ states
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 32, vertical: compact ? 22 : 44),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: compact ? 54 : 70,
              height: compact ? 54 : 70,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    DnkColors.gold.withValues(alpha: 0.14),
                    Colors.transparent,
                  ],
                ),
                border: Border.all(color: DnkColors.borderSoft),
              ),
              child: Icon(icon, size: compact ? 24 : 30, color: DnkColors.gold),
            ),
            SizedBox(height: compact ? 12 : 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: DnkColors.textPrimary,
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, height: 1.5, color: DnkColors.textTertiary),
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 18),
              SizedBox(
                width: 190,
                child: PrimaryButton(label: actionLabel!, onPressed: onAction, height: 44),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry, this.title, this.compact = false});

  final Object error;
  final VoidCallback? onRetry;
  final String? title;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final message = error is ApiExceptionLike ? (error as ApiExceptionLike).friendly : '$error';
    return EmptyState(
      icon: Icons.cloud_off_rounded,
      title: title ?? 'Không tải được dữ liệu',
      message: message,
      actionLabel: onRetry == null ? null : 'Thử lại',
      onAction: onRetry,
      compact: compact,
    );
  }
}


/// Centred loading state.
///
/// v3.6.0 — the bare `CircularProgressIndicator` is gone: a plain spinner is the
/// single most "generic app" element on screen and it broke the arch/gold
/// language everywhere it appeared. It is replaced by the **arch medallion**
/// from `motion_kit.dart`, which keeps the house silhouette while loading.
/// The public signature is unchanged (`label` still optional), so every existing
/// call site keeps compiling untouched.
class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.label});
  final String? label;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ArchRefreshIndicatorVisual(
            spinning: true,
            progress: 1,
            size: 44,
            animate: !reduced,
          ),
          if (label != null) ...[
            const SizedBox(height: 12),
            Text(label!, style: const TextStyle(fontSize: 12.5, color: DnkColors.textTertiary)),
          ],
        ],
      ),
    );
  }
}

/// Shimmer placeholder block for skeleton screens.
class ShimmerBox extends StatefulWidget {
  const ShimmerBox({super.key, this.width, this.height = 16, this.radius = 8});

  final double? width;
  final double height;
  final double radius;

  @override
  State<ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<ShimmerBox> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius),
          gradient: LinearGradient(
            begin: Alignment(-1 + _c.value * 2, 0),
            end: Alignment(_c.value * 2, 0),
            colors: [DnkColors.surface2, DnkColors.surface3, DnkColors.surface2],
          ),
        ),
      ),
    );
  }
}

// ============================================================================ chrome
/// Standard bottom sheet presentation with brand styling.
abstract final class DnkBottomSheet {
  static Future<T?> show<T>(
    BuildContext context, {
    required Widget child,
    bool isScrollControlled = true,
    bool useSafeArea = true,
    bool draggable = true,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
      isDismissible: true,
      enableDrag: draggable,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.62),
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: DnkColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
          border: Border(top: BorderSide(color: DnkColors.border)),
        ),
        child: child,
      ),
    );
  }

  /// A compact action sheet from (label, icon, onTap) tuples.
  static Future<void> actions(
    BuildContext context, {
    String? title,
    required List<SheetAction> actions,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.62),
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: DnkColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
          border: Border(top: BorderSide(color: DnkColors.border)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                ),
              ...actions.map(
                (a) => ListTile(
                  leading: Icon(a.icon, color: a.danger ? DnkColors.danger : DnkColors.gold, size: 21),
                  title: Text(
                    a.label,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      color: a.danger ? DnkColors.danger : DnkColors.textPrimary,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    a.onTap();
                  },
                ),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }
}

class SheetAction {
  const SheetAction({required this.label, required this.icon, required this.onTap, this.danger = false});

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool danger;
}

/// Branded confirm dialog. Returns true only when the primary action is chosen.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Đồng ý',
  String cancelLabel = 'Hủy',
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => AlertDialog(
      backgroundColor: DnkColors.surface2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DnkRadius.lg),
        side: const BorderSide(color: DnkColors.border),
      ),
      title: Text(title),
      content: Text(message),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(cancelLabel, style: const TextStyle(color: DnkColors.textTertiary)),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(
            confirmLabel,
            style: TextStyle(
              color: destructive ? DnkColors.danger : DnkColors.gold,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// A one-line prompt dialog (used for ban reasons, room stop reasons, etc.).
Future<String?> promptDialog(
  BuildContext context, {
  required String title,
  String? hint,
  String? initial,
  String confirmLabel = 'Xác nhận',
  int maxLines = 3,
}) async {
  final controller = TextEditingController(text: initial ?? '');
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: DnkColors.surface2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DnkRadius.lg),
        side: const BorderSide(color: DnkColors.border),
      ),
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLines: maxLines,
        style: const TextStyle(fontSize: 14.5),
        decoration: InputDecoration(hintText: hint),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Hủy', style: TextStyle(color: DnkColors.textTertiary)),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
          child: Text(confirmLabel, style: const TextStyle(color: DnkColors.gold, fontWeight: FontWeight.w700)),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}

/// Floating gold snackbar (errors auto-extend their duration).
void showSnack(BuildContext context, String message, {bool isError = false, VoidCallback? onRetry}) {
  AppNav.snack(message, isError: isError, onRetry: onRetry);
}

/// Sniffs standard image magic bytes (`jpeg`, `png`, `webp`, `gif`) and, on
/// Flutter Web, automatically downscales & transcodes oversized or exotic formats
/// (e.g. 12 MB phone photos, Safari HEIC, AVIF, BMP) into upload-safe JPEG bytes.
Future<({Uint8List bytes, String mimeType})> normalizePickedImageBytes(
  Uint8List rawBytes, {
  String name = '',
  String? hintedMime,
  int maxDimension = 1600,
  double quality = 0.86,
  bool forceJpeg = false,
}) async {
  final sniffed = _sniffImageMime(rawBytes);
  final initialMime = sniffed ?? _mimeFor(name, hintedMime);
  var outBytes = rawBytes;
  var outMime = initialMime;
  if (kIsWeb) {
    var normalized = await WebPlatformBridge.normalizeImageForUpload(
      rawBytes,
      mimeType: initialMime,
      maxDimension: maxDimension,
      quality: quality,
      forceJpeg: forceJpeg,
    );
    if (normalized == null ||
        normalized.bytes.isEmpty ||
        normalized.bytes.length > 5500 * 1024) {
      final retry = await WebPlatformBridge.normalizeImageForUpload(
        rawBytes,
        mimeType: initialMime,
        maxDimension: 1280,
        quality: 0.78,
        forceJpeg: true,
      );
      if (retry != null && retry.bytes.isNotEmpty) {
        normalized = retry;
      }
    }
    if (normalized != null && normalized.bytes.isNotEmpty) {
      outBytes = normalized.bytes;
      outMime = normalized.mimeType;
    }
  }
  outMime = _sniffImageMime(outBytes) ?? outMime;
  if (outBytes.length > 5800 * 1024) {
    throw StateError('Ảnh quá lớn (>6MB) — vui lòng chọn ảnh nhỏ hơn.');
  }
  return (bytes: outBytes, mimeType: outMime);
}

String? _sniffImageMime(Uint8List b) {
  if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
    return 'image/jpeg';
  }
  if (b.length >= 8 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47 &&
      b[4] == 0x0D &&
      b[5] == 0x0A &&
      b[6] == 0x1A &&
      b[7] == 0x0A) {
    return 'image/png';
  }
  if (b.length >= 12 &&
      b[0] == 0x52 &&
      b[1] == 0x49 &&
      b[2] == 0x46 &&
      b[3] == 0x46 &&
      b[8] == 0x57 &&
      b[9] == 0x45 &&
      b[10] == 0x42 &&
      b[11] == 0x50) {
    return 'image/webp';
  }
  if (b.length >= 6 &&
      b[0] == 0x47 &&
      b[1] == 0x49 &&
      b[2] == 0x46 &&
      b[3] == 0x38 &&
      (b[4] == 0x37 || b[4] == 0x39) &&
      b[5] == 0x61) {
    return 'image/gif';
  }
  return null;
}

// ============================================================================ media
/// Safely picks a single image as in-memory bytes without `blob:` URL revocation.
/// On Web, reads `File.arrayBuffer()` synchronously inside `<input onchange>`.
Future<PickedImageData?> pickImageBytesSafely({
  ImageSource source = ImageSource.gallery,
  int maxDimension = 1600,
  double quality = 0.88,
  bool forceJpeg = false,
}) async {
  if (kIsWeb) {
    final picked = await WebPlatformBridge.pickImageBytes(
      maxDimension: maxDimension,
      quality: quality,
    );
    if (picked == null) return null;
    final sniffed = _sniffImageMime(picked.bytes);
    if (!forceJpeg && sniffed != null && picked.bytes.length <= 4500 * 1024) {
      return (bytes: picked.bytes, mimeType: sniffed, name: picked.name);
    }
    final normalized = await normalizePickedImageBytes(
      picked.bytes,
      name: picked.name,
      hintedMime: picked.mimeType,
      maxDimension: maxDimension,
      quality: quality,
      forceJpeg: forceJpeg,
    );
    return (bytes: normalized.bytes, mimeType: normalized.mimeType, name: picked.name);
  }
  final picker = ImagePicker();
  final file = await picker.pickImage(
    source: source,
    maxWidth: maxDimension.toDouble(),
    imageQuality: (quality * 100).round().clamp(30, 100),
    requestFullMetadata: false,
  );
  if (file == null) return null;
  final rawBytes = Uint8List.fromList(await file.readAsBytes());
  final normalized = await normalizePickedImageBytes(
    rawBytes,
    name: file.name,
    hintedMime: file.mimeType,
    maxDimension: maxDimension,
    quality: quality,
    forceJpeg: forceJpeg,
  );
  return (bytes: normalized.bytes, mimeType: normalized.mimeType, name: file.name);
}

/// Safely picks up to [limit] images as normalized in-memory bytes.
Future<List<PickedImageData>> pickMultiImageBytesSafely({
  int maxDimension = 1600,
  double quality = 0.88,
  int limit = 9,
}) async {
  if (kIsWeb) {
    final items = await WebPlatformBridge.pickMultiImageBytes(
      maxDimension: maxDimension,
      quality: quality,
      maxCount: limit,
    );
    final out = <PickedImageData>[];
    for (final picked in items.take(limit)) {
      final sniffed = _sniffImageMime(picked.bytes);
      if (sniffed != null && picked.bytes.length <= 4500 * 1024) {
        out.add((bytes: picked.bytes, mimeType: sniffed, name: picked.name));
      } else {
        final norm = await normalizePickedImageBytes(
          picked.bytes,
          name: picked.name,
          hintedMime: picked.mimeType,
          maxDimension: maxDimension,
          quality: quality,
        );
        out.add((bytes: norm.bytes, mimeType: norm.mimeType, name: picked.name));
      }
    }
    return out;
  }
  final picker = ImagePicker();
  List<XFile> picked = const [];
  try {
    picked = await picker.pickMultiImage(
      maxWidth: maxDimension.toDouble(),
      imageQuality: (quality * 100).round().clamp(30, 100),
      requestFullMetadata: false,
      limit: limit > 1 ? limit : null,
    );
  } catch (_) {
    final single = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: maxDimension.toDouble(),
      imageQuality: (quality * 100).round().clamp(30, 100),
      requestFullMetadata: false,
    );
    if (single != null) picked = [single];
  }
  final out = <PickedImageData>[];
  for (final file in picked.take(limit)) {
    final rawBytes = Uint8List.fromList(await file.readAsBytes());
    final norm = await normalizePickedImageBytes(
      rawBytes,
      name: file.name,
      hintedMime: file.mimeType,
      maxDimension: maxDimension,
      quality: quality,
    );
    out.add((bytes: norm.bytes, mimeType: norm.mimeType, name: file.name));
  }
  return out;
}

/// Picks an image from the gallery/camera, uploads it, and returns the remote
/// descriptor. Shows a blocking progress overlay while uploading.
Future<UploadedMedia?> pickAndUploadImage(
  BuildContext context, {
  required String purpose,
  ImageSource source = ImageSource.gallery,
  double maxWidth = 1600,
}) async {
  try {
    final picked = await pickImageBytesSafely(
      source: kIsWeb ? ImageSource.gallery : source,
      maxDimension: maxWidth.round().clamp(512, 2048),
    );
    if (picked == null || !context.mounted) return null;

    final api = context.api;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: _UploadOverlay()),
    );
    try {
      final media = await api.uploadImage(
        bytes: picked.bytes,
        mimeType: picked.mimeType,
        purpose: purpose,
      );
      if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
      return media;
    } catch (e) {
      if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
      rethrow;
    }
  } catch (e) {
    if (context.mounted) {
      showSnack(
        context,
        'Không tải ảnh lên được: ${ApiException.friendlyMessage(e)}',
        isError: true,
      );
    }
    return null;
  }
}

String _mimeFor(String name, String? hinted) {
  if (hinted != null && hinted.isNotEmpty) return hinted;
  final lower = name.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.gif')) return 'image/gif';
  return 'image/jpeg';
}

class _UploadOverlay extends StatelessWidget {
  const _UploadOverlay();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 20),
      decoration: BoxDecoration(
        color: DnkColors.surface2,
        borderRadius: BorderRadius.circular(DnkRadius.lg),
        border: Border.all(color: DnkColors.border),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2, color: DnkColors.gold),
          ),
          SizedBox(width: 14),
          Text('Đang tải ảnh lên…', style: TextStyle(fontSize: 14, color: DnkColors.textPrimary)),
        ],
      ),
    );
  }
}

/// Standard gold-on-dark text field.
class DnkTextField extends StatelessWidget {
  const DnkTextField({
    super.key,
    this.controller,
    this.label,
    this.hint,
    this.icon,
    this.obscure = false,
    this.maxLines = 1,
    this.maxLength,
    this.keyboardType,
    this.onChanged,
    this.suffix,
    this.enabled = true,
    this.textInputAction,
    this.autofocus = false,
    this.validator,
    this.prefixText,
  });

  final TextEditingController? controller;
  final String? label;
  final String? hint;
  final IconData? icon;
  final bool obscure;
  final int maxLines;
  final int? maxLength;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final Widget? suffix;
  final bool enabled;
  final TextInputAction? textInputAction;
  final bool autofocus;
  final String? Function(String?)? validator;
  final String? prefixText;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      obscureText: obscure,
      maxLines: maxLines,
      maxLength: maxLength,
      keyboardType: keyboardType,
      onChanged: onChanged,
      enabled: enabled,
      autofocus: autofocus,
      textInputAction: textInputAction,
      validator: validator,
      cursorColor: DnkColors.gold,
      style: const TextStyle(fontSize: 14.5, color: DnkColors.textPrimary),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixText: prefixText,
        prefixIcon: icon == null ? null : Icon(icon, size: 20),
        suffixIcon: suffix,
        counterStyle: const TextStyle(fontSize: 11, color: DnkColors.textTertiary),
        prefixStyle: const TextStyle(fontSize: 14.5, color: DnkColors.gold),
      ),
    );
  }
}

/// Thin gold progress bar used under tab bars / upload areas.
class GoldProgressBar extends StatelessWidget {
  const GoldProgressBar({super.key, required this.value, this.height = 4});
  final double value;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: LinearProgressIndicator(
        value: value.clamp(0.0, 1.0),
        minHeight: height,
        backgroundColor: DnkColors.surface3,
        valueColor: const AlwaysStoppedAnimation<Color>(DnkColors.gold),
      ),
    );
  }
}

/// Full-screen interactive zoom viewer for a user's profile avatar (supports pinch-to-zoom,
/// smooth dismiss, and graceful fallback when no custom avatar photo has been set).
Future<void> showAvatarViewer(
  BuildContext context, {
  required String? imageUrl,
  required String displayName,
  required String initials,
}) {
  Haptics.tap();
  final resolved = (imageUrl ?? '').trim();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Đóng ảnh đại diện',
    barrierColor: Colors.black.withValues(alpha: 0.94),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (ctx, _, _) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.of(ctx).pop(),
                  child: const SizedBox.expand(),
                ),
              ),
              Center(
                child: resolved.isEmpty
                    ? Container(
                        width: 220,
                        height: 220,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: DnkColors.goldGradient,
                          border: Border.all(color: DnkColors.goldBright, width: 2.5),
                          boxShadow: [
                            BoxShadow(
                              color: DnkColors.gold.withValues(alpha: 0.35),
                              blurRadius: 32,
                            ),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          initials,
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 64,
                            fontWeight: FontWeight.w800,
                            color: DnkColors.textOnGold,
                          ),
                        ),
                      )
                    : InteractiveViewer(
                        minScale: 0.8,
                        maxScale: 4.5,
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(24),
                            child: CachedNetworkImage(
                              imageUrl: resolved,
                              fit: BoxFit.contain,
                              filterQuality: FilterQuality.high,
                              placeholder: (_, _) => const SizedBox(
                                width: 48,
                                height: 48,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: DnkColors.goldBright,
                                ),
                              ),
                              errorWidget: (_, _, _) => Container(
                                width: 200,
                                height: 200,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: DnkColors.surface2,
                                ),
                                alignment: Alignment.center,
                                child: const Icon(
                                  Icons.broken_image_outlined,
                                  color: DnkColors.textTertiary,
                                  size: 46,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
              Positioned(
                top: 8,
                right: 10,
                child: Material(
                  color: Colors.black.withValues(alpha: 0.55),
                  shape: const CircleBorder(),
                  child: IconButton(
                    key: const ValueKey<String>('avatar-viewer-close'),
                    tooltip: 'Đóng',
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 20,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      displayName,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      resolved.isEmpty
                          ? 'Người dùng chưa đặt ảnh đại diện'
                          : 'Chụm 2 ngón để phóng to · Nhấn nền tối để đóng',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 11.5,
                        color: Colors.white.withValues(alpha: 0.65),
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
    transitionBuilder: (_, anim, _, child) => FadeTransition(
      opacity: anim,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.92, end: 1.0).animate(
          CurvedAnimation(parent: anim, curve: Curves.easeOutCubic),
        ),
        child: child,
      ),
    ),
  );
}
