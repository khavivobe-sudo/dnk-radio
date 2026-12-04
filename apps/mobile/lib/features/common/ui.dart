import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/error_view.dart';

/// Height of the persistent shell bottom navigation bar (owned by
/// `features/shell`). Tab pages reserve this so content clears the bar.
const double kShellNavHeight = 66;

/// Bottom padding a tab page should reserve for the floating shell nav bar.
double shellNavSafeBottom(BuildContext context) =>
    kShellNavHeight + MediaQuery.paddingOf(context).bottom + 22;

/// Remote image with a graceful branded fallback. Always resolves relative
/// upload paths against the API host (`context.api.absoluteUrl`).
class RemoteImage extends StatelessWidget {
  const RemoteImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.radius = BorderRadius.zero,
    this.fallbackIcon = Icons.music_note_rounded,
  });

  final String? url;
  final BoxFit fit;
  final double? width;
  final double? height;
  final BorderRadius radius;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final raw = (url ?? '').trim();
    final absolute = raw.isEmpty ? '' : context.api.absoluteUrl(raw);
    final Widget content = absolute.isEmpty
        ? _ImageFallback(icon: fallbackIcon)
        : CachedNetworkImage(
            imageUrl: absolute,
            fit: fit,
            width: width,
            height: height,
            fadeInDuration: const Duration(milliseconds: 200),
            placeholder: (_, _) => Container(color: DnkColors.surface3),
            errorWidget: (_, _, _) => _ImageFallback(icon: fallbackIcon),
          );
    final wrapped = width != null || height != null
        ? SizedBox(width: width, height: height, child: content)
        : content;
    return ClipRRect(borderRadius: radius, child: wrapped);
  }
}

class _ImageFallback extends StatelessWidget {
  const _ImageFallback({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [DnkColors.surface3, DnkColors.surface2, DnkColors.surface],
        ),
      ),
      child: Center(
        child: Icon(
          icon,
          size: 26,
          color: DnkColors.gold.withValues(alpha: 0.35),
        ),
      ),
    );
  }
}

/// Friendly rendering of any thrown error, with optional retry.
class ErrorPane extends StatelessWidget {
  const ErrorPane({
    super.key,
    required this.error,
    this.onRetry,
    this.title,
    this.compact = false,
  });

  final Object error;
  final VoidCallback? onRetry;
  final String? title;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    // Delegates to the v3.6 friendly error state, which classifies the failure
    // (offline / server maintenance / not found / rate limited), draws a painted
    // glyph and picks the right action label. Routing every existing `ErrorPane`
    // call site through it upgrades ~10 screens at once instead of editing each
    // and guarantees they all speak with one voice.
    return ErrorStateView(
      error: error,
      onRetry: onRetry,
      onHome: onRetry == null ? null : () => Navigator.of(context).maybePop(),
      compact: compact,
      title: title,
    );
  }
}

/// Hairline divider with a gold glow falloff (brand micro-detail).
class GoldHairline extends StatelessWidget {
  const GoldHairline({
    super.key,
    this.opacity = 0.28,
    this.height = 1,
    this.margin = EdgeInsets.zero,
  });

  final double opacity;
  final double height;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      margin: margin,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            DnkColors.gold.withValues(alpha: 0),
            DnkColors.gold.withValues(alpha: opacity),
            DnkColors.gold.withValues(alpha: 0),
          ],
        ),
      ),
    );
  }
}

/// Mood chip shown on feed posts.
class MoodChip extends StatelessWidget {
  const MoodChip({super.key, required this.mood, this.compact = false});

  final String mood;
  final bool compact;

  static const Map<String, ({String emoji, String label})> _moods = {
    'happy': (emoji: '😊', label: 'Vui vẻ'),
    'sad': (emoji: '😢', label: 'Buồn'),
    'chill': (emoji: '🌙', label: 'Chill'),
    'love': (emoji: '💗', label: 'Yêu đời'),
    'angry': (emoji: '😤', label: 'Bực bội'),
    'neutral': (emoji: '✨', label: 'Bình yên'),
  };

  static ({String emoji, String label}) resolve(String mood) =>
      _moods[mood] ?? _moods['neutral']!;

  @override
  Widget build(BuildContext context) {
    final m = resolve(mood);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 9,
        vertical: compact ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: DnkColors.surface3,
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(m.emoji, style: TextStyle(fontSize: compact ? 10 : 11.5)),
          const SizedBox(width: 4),
          Text(
            m.label,
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: compact ? 10 : 11,
              fontWeight: FontWeight.w600,
              color: DnkColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Small selectable filter pill (feed filters, topic chips, search tabs).
class FilterPill extends StatelessWidget {
  const FilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.compact = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        onTap: onTap,
        child: AnimatedContainer(
          duration: DnkDurations.fast,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 15,
            vertical: compact ? 6 : 8,
          ),
          decoration: BoxDecoration(
            gradient: selected ? DnkColors.goldGradient : null,
            color: selected ? DnkColors.gold : DnkColors.surface2,
            borderRadius: BorderRadius.circular(DnkRadius.pill),
            border: Border.all(
              color: selected
                  ? DnkColors.goldBright.withValues(alpha: 0.55)
                  : DnkColors.borderSoft,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: DnkColors.gold.withValues(alpha: 0.18),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: compact ? 13 : 15,
                  color: selected
                      ? DnkColors.textOnGold
                      : DnkColors.textTertiary,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: compact ? 12 : 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? DnkColors.textOnGold
                      : DnkColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Equal-width segmented control (rankings, admin report tabs).
class DnkSegmented extends StatelessWidget {
  const DnkSegmented({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.margin = const EdgeInsets.symmetric(horizontal: DnkSpacing.lg),
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      height: 42,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: DnkColors.surface2,
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        border: Border.all(color: DnkColors.borderSoft),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () {
                  Haptics.tap();
                  onChanged(i);
                },
                child: AnimatedContainer(
                  duration: DnkDurations.fast,
                  curve: Curves.easeOut,
                  decoration: BoxDecoration(
                    gradient: i == index ? DnkColors.goldGradient : null,
                    color: i == index ? null : Colors.transparent,
                    borderRadius: BorderRadius.circular(DnkRadius.pill),
                    boxShadow: i == index
                        ? [
                            BoxShadow(
                              color: DnkColors.gold.withValues(alpha: 0.22),
                              blurRadius: 10,
                            ),
                          ]
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    labels[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12.5,
                      fontWeight: i == index
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: i == index
                          ? DnkColors.textOnGold
                          : DnkColors.textTertiary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Section label used inside forms / admin cards.
class FieldLabel extends StatelessWidget {
  const FieldLabel(
    this.label, {
    super.key,
    this.required = false,
    this.trailing,
  });

  final String label;
  final bool required;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: DnkColors.textSecondary,
            ),
          ),
          if (required)
            const Text(
              ' *',
              style: TextStyle(
                color: DnkColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}
