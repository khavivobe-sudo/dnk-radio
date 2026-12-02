import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../common/motion.dart';
import '../common/ui.dart';
import 'social_v390_api.dart';
import 'social_v390_models.dart';

/// Horizontal rail of trending topics ("Chủ đề thịnh hành").
///
/// Each card is a real topic from `GET /social/trending-topics`: the tag, how many
/// posts carry it, the momentum arrow, and one representative post as a thumbnail.
/// The region note is shown verbatim when the backend reports that geo data does
/// not exist yet — the alternative (silently pretending a region filter works)
/// would be a lie the client cannot detect.
class TrendingTopicsRail extends StatefulWidget {
  const TrendingTopicsRail({
    super.key,
    this.region = 'global',
    this.limit = 12,
    this.onTagTap,
  });

  final String region;
  final int limit;
  final ValueChanged<String>? onTagTap;

  @override
  State<TrendingTopicsRail> createState() => _TrendingTopicsRailState();
}

class _TrendingTopicsRailState extends State<TrendingTopicsRail> {
  TrendingTopicsPayload _payload = TrendingTopicsPayload.empty;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final payload = await SocialV390Api(context.api).trendingTopics(
        region: widget.region,
        limit: widget.limit,
      );
      if (!mounted) return;
      setState(() {
        _payload = payload;
        _loading = false;
      });
    } catch (_) {
      // The rail is additive: a backend without the endpoint simply hides it.
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const _TrendingTopicsSkeleton();
    if (_payload.items.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(DnkSpacing.lg, 0, DnkSpacing.lg, DnkSpacing.sm),
          child: Row(
            children: [
              const Icon(Icons.local_fire_department_rounded, size: 16, color: DnkColors.gold),
              const SizedBox(width: 6),
              const Text(
                'Chủ đề thịnh hành',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: DnkColors.textPrimary,
                ),
              ),
              const Spacer(),
              if (_payload.regionNote != null)
                Flexible(
                  child: Text(
                    _payload.regionNote!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 9.5,
                      fontStyle: FontStyle.italic,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 104,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: DnkSpacing.lg),
            itemCount: _payload.items.length,
            separatorBuilder: (_, _) => const SizedBox(width: DnkSpacing.sm),
            itemBuilder: (context, index) {
              final topic = _payload.items[index];
              return FadeSlideIn(
                key: ValueKey<String>('topic-${topic.tag}'),
                index: index % 8,
                offset: 0.02,
                child: _TopicCard(
                  topic: topic,
                  rank: index + 1,
                  onTap: () => widget.onTagTap?.call(topic.tag),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TopicCard extends StatelessWidget {
  const _TopicCard({required this.topic, required this.rank, this.onTap});

  final TrendingTopic topic;
  final int rank;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final rising = topic.isRising;
    return PressableScale(
      onTap: onTap,
      scale: 0.97,
      child: Container(
        width: 152,
        padding: const EdgeInsets.all(DnkSpacing.sm),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DnkRadius.md),
          color: DnkColors.surface2,
          border: Border.all(
            color: rising ? DnkColors.jade.withValues(alpha: 0.34) : DnkColors.borderSoft,
          ),
          boxShadow: rising
              ? [
                  BoxShadow(
                    color: DnkColors.jade.withValues(alpha: 0.08),
                    blurRadius: 10,
                    spreadRadius: 0.5,
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '$rank',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: DnkColors.gold.withValues(alpha: 0.9),
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    topic.display,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Text(
                  '${formatCount(topic.postCount)} bài',
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 9.5,
                    color: DnkColors.textTertiary,
                  ),
                ),
                if (topic.delta != 0) ...[
                  const SizedBox(width: 4),
                  Icon(
                    rising ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                    size: 9,
                    color: rising ? DnkColors.jade : DnkColors.lotus,
                  ),
                  Text(
                    '${topic.delta > 0 ? '+' : ''}${topic.delta}',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      color: rising ? DnkColors.jade : DnkColors.lotus,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(DnkRadius.sm),
                child: SizedBox(
                  width: double.infinity,
                  child: topic.samplePost != null && topic.samplePost!.imageUrls.isNotEmpty
                      ? RemoteImage(url: topic.samplePost!.imageUrls.first, fit: BoxFit.cover)
                      : Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                DnkColors.gold.withValues(alpha: 0.20),
                                DnkColors.surface3.withValues(alpha: 0.5),
                              ],
                            ),
                          ),
                          padding: const EdgeInsets.all(6),
                          child: Text(
                            topic.samplePost?.content.isNotEmpty == true
                                ? topic.samplePost!.content
                                : 'Chưa có bài nổi bật',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 9,
                              height: 1.35,
                              color: DnkColors.textTertiary,
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrendingTopicsSkeleton extends StatelessWidget {
  const _TrendingTopicsSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(DnkSpacing.lg, 0, DnkSpacing.lg, DnkSpacing.sm),
          child: ShimmerBox(width: 150, height: 14),
        ),
        SizedBox(
          height: 104,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: DnkSpacing.lg),
            itemCount: 4,
            separatorBuilder: (_, _) => const SizedBox(width: DnkSpacing.sm),
            itemBuilder: (_, _) => const ShimmerBox(width: 152, height: 104, radius: 16),
          ),
        ),
      ],
    );
  }
}
