import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../common/motion.dart';
import 'social_v390_api.dart';
import 'social_v390_models.dart';

/// An interactive poll attached to a post card / post detail page.
///
/// Behaviour
/// ---------
///  * Before voting the options are plain selectable rows; after voting (or once
///    the poll closed) each row grows a percentage bar — that is the standard
///    poll idiom and it also stops the result from influencing the choice.
///  * A tap is applied **optimistically** (`PostPoll.withVote` recomputes every
///    percentage the same way the server does) and reconciled with the server
///    response, including a rollback + snackbar on failure. The user never waits
///    for a spinner to see their own vote.
///  * Bars animate with `TweenAnimationBuilder`; `MediaQuery.disableAnimations`
///    collapses both the bar and the selection animation to a single frame.
///  * The widget does not own the canonical state: it reports every change
///    through [onChanged] so the parent card can keep one source of truth.
class PollWidget extends StatefulWidget {
  const PollWidget({
    super.key,
    required this.poll,
    this.onChanged,
    this.compact = false,
    this.showQuestion = true,
    this.vote,
  });

  final PostPoll poll;

  /// Called with the new poll state (optimistic first, then authoritative).
  final ValueChanged<PostPoll>? onChanged;

  /// Tighter paddings for the feed card.
  final bool compact;

  /// `false` when the parent already renders the question.
  final bool showQuestion;

  /// Optional vote override (used by the preview page / tests).
  final Future<PostPoll?> Function(String postId, String optionId)? vote;

  @override
  State<PollWidget> createState() => _PollWidgetState();
}

class _PollWidgetState extends State<PollWidget> {
  late PostPoll _poll = widget.poll;
  bool _voting = false;

  @override
  void didUpdateWidget(covariant PollWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Adopt a newer server state (e.g. a refresh landed) unless it is identical.
    if (oldWidget.poll != widget.poll) {
      _poll = widget.poll;
    }
  }

  PostPoll get _current => _poll;

  void _emit(PostPoll next) {
    setState(() => _poll = next);
    widget.onChanged?.call(next);
  }

  Future<void> _vote(String optionId) async {
    if (_voting || !_current.canVote) return;
    if (_current.myOptionId == optionId) return;
    setState(() => _voting = true);
    Haptics.tap();
    final previous = _current;
    _emit(previous.withVote(optionId));
    try {
      final sender = widget.vote ?? SocialV390Api(context.api).votePoll;
      final confirmed = await sender(_current.postId, optionId);
      if (!mounted) return;
      if (confirmed != null) _emit(confirmed);
    } catch (_) {
      if (!mounted) return;
      // Roll back: the server rejected the vote (closed poll, stale option…).
      _emit(previous);
      showSnack(context, 'Không bình chọn được, vui lòng thử lại', isError: true);
    } finally {
      if (mounted) setState(() => _voting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final pad = widget.compact ? DnkSpacing.sm : DnkSpacing.md;
    final poll = _current;

    return Container(
      padding: EdgeInsets.all(pad),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(
          color: poll.closed
              ? DnkColors.borderSoft
              : DnkColors.gold.withValues(alpha: 0.30),
        ),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            DnkColors.surface2,
            DnkColors.surface.withValues(alpha: 0.92),
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.showQuestion) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  poll.closed
                      ? Icons.how_to_vote_outlined
                      : Icons.poll_outlined,
                  size: widget.compact ? 15 : 17,
                  color: poll.closed ? DnkColors.textTertiary : DnkColors.gold,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    poll.question,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: widget.compact ? 13 : 14.5,
                      height: 1.32,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: widget.compact ? 10 : 12),
          ],
          for (var i = 0; i < poll.options.length; i += 1) ...[
            _PollOptionRow(
              poll: poll,
              option: poll.options[i],
              index: i,
              compact: widget.compact,
              reduce: reduce,
              enabled: poll.canVote && !_voting,
              onTap: _vote,
            ),
            if (i != poll.options.length - 1)
              SizedBox(height: widget.compact ? 7 : 8),
          ],
          SizedBox(height: widget.compact ? 9 : 11),
          Row(
            children: [
              Text(
                poll.totalVotes == 1
                    ? '1 lượt bình chọn'
                    : '${formatCount(poll.totalVotes)} lượt bình chọn',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: widget.compact ? 10 : 11,
                  fontWeight: FontWeight.w500,
                  color: DnkColors.textTertiary,
                ),
              ),
              const Spacer(),
              if (_voting)
                SizedBox(
                  width: widget.compact ? 10 : 12,
                  height: widget.compact ? 10 : 12,
                  child: const CircularProgressIndicator(
                    strokeWidth: 1.6,
                    color: DnkColors.gold,
                  ),
                )
              else if (poll.closed)
                _TrailingLabel(
                  icon: Icons.lock_outline_rounded,
                  text: 'Đã kết thúc',
                  color: DnkColors.textTertiary,
                  compact: widget.compact,
                )
              else if (poll.timeLeftLabel != null)
                _TrailingLabel(
                  icon: Icons.schedule_rounded,
                  text: poll.timeLeftLabel!,
                  color: DnkColors.moonDim,
                  compact: widget.compact,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PollOptionRow extends StatelessWidget {
  const _PollOptionRow({
    required this.poll,
    required this.option,
    required this.index,
    required this.compact,
    required this.reduce,
    required this.enabled,
    required this.onTap,
  });

  final PostPoll poll;
  final PollOption option;
  final int index;
  final bool compact;
  final bool reduce;
  final bool enabled;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final mine = poll.myOptionId == option.id;
    final showResults = poll.showsResults;
    final letter = String.fromCharCode(65 + (index < 26 ? index : 0));

    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 9 : 11,
        vertical: compact ? 8 : 10,
      ),
      child: Row(
        children: [
          _OptionMarker(
            letter: letter,
            mine: mine,
            showResults: showResults,
            compact: compact,
          ),
          SizedBox(width: compact ? 8 : 10),
          Expanded(
            child: Text(
              option.text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: compact ? 12 : 13,
                height: 1.25,
                fontWeight: mine ? FontWeight.w700 : FontWeight.w500,
                color: mine ? DnkColors.textPrimary : DnkColors.moon,
              ),
            ),
          ),
          if (showResults) ...[
            SizedBox(width: compact ? 6 : 8),
            Text(
              '${option.percent}%',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: compact ? 11 : 12,
                fontWeight: FontWeight.w800,
                color: mine ? DnkColors.goldBright : DnkColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );

    final row = AnimatedContainer(
      duration: reduce ? Duration.zero : DnkDurations.fast,
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DnkRadius.sm),
        color: mine
            ? DnkColors.gold.withValues(alpha: 0.13)
            : DnkColors.surface3.withValues(alpha: 0.45),
        border: Border.all(
          color: mine
              ? DnkColors.gold.withValues(alpha: 0.55)
              : DnkColors.borderSoft,
        ),
      ),
      child: Stack(
        children: [
          // The result bar sits *behind* the label so the text stays readable.
          if (showResults)
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(DnkRadius.sm),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: option.fraction),
                    duration: reduce
                        ? Duration.zero
                        : const Duration(milliseconds: 520),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, _) => FractionallySizedBox(
                      widthFactor: value.clamp(0.0, 1.0),
                      heightFactor: 1,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: mine
                                ? [
                                    DnkColors.gold.withValues(alpha: 0.34),
                                    DnkColors.gold.withValues(alpha: 0.16),
                                  ]
                                : [
                                    DnkColors.copper.withValues(alpha: 0.22),
                                    DnkColors.copper.withValues(alpha: 0.08),
                                  ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          content,
        ],
      ),
    );

    if (!enabled && !showResults) return row;
    return PressableScale(
      onTap: enabled ? () => onTap(option.id) : null,
      scale: 0.985,
      haptic: false,
      child: row,
    );
  }
}

class _OptionMarker extends StatelessWidget {
  const _OptionMarker({
    required this.letter,
    required this.mine,
    required this.showResults,
    required this.compact,
  });

  final String letter;
  final bool mine;
  final bool showResults;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 20.0 : 23.0;
    if (mine) {
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: DnkColors.goldGradient,
        ),
        child: Icon(
          Icons.check_rounded,
          size: compact ? 12 : 14,
          color: DnkColors.textOnGold,
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: DnkColors.surface.withValues(alpha: 0.6),
        border: Border.all(
          color: showResults ? DnkColors.border : DnkColors.goldDeep,
        ),
      ),
      child: Text(
        letter,
        style: TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: compact ? 9.5 : 10.5,
          fontWeight: FontWeight.w800,
          color: showResults ? DnkColors.textTertiary : DnkColors.goldBright,
        ),
      ),
    );
  }
}

class _TrailingLabel extends StatelessWidget {
  const _TrailingLabel({
    required this.icon,
    required this.text,
    required this.color,
    required this.compact,
  });

  final IconData icon;
  final String text;
  final Color color;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: compact ? 11 : 12, color: color),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: compact ? 10 : 11,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}

/// Shimmer placeholder matching [PollWidget]'s height.
class PollSkeleton extends StatelessWidget {
  const PollSkeleton({super.key, this.options = 3});

  final int options;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(DnkSpacing.md),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(color: DnkColors.borderSoft),
        color: DnkColors.surface2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ShimmerBox(width: 180, height: 13),
          const SizedBox(height: 12),
          for (var i = 0; i < options; i += 1) ...[
            const ShimmerBox(width: double.infinity, height: 34),
            if (i != options - 1) const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}
