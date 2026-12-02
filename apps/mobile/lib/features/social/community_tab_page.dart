import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../chat/dm_entry.dart';
import 'communities_page.dart';
import 'ig_api.dart';
import 'feed_super_widgets.dart';
import 'ig_grid.dart';
import 'stories_rail.dart';
import 'ig_routes.dart';
/// The **Community** tab, laid out the way Instagram's own is.
///
/// ## Why this screen was rebuilt
///
/// The tab used to open the community *directory* — a list of groups with a
/// search field. That is a useful screen, but it is not what people reach for
/// when they tap the middle of the bar: they expect to see what the network is
/// posting. Opening a directory made the app feel like a forum bolted onto a
/// radio app rather than a place where content lives.
///
/// The new shape is the familiar three-part Instagram home:
///
///  1. **Story rail** across the top — live, unread-first, tap to open the
///     full-screen viewer. (Already implemented in [StoriesRail]; this screen
///     only surfaces it.)
///  2. **A segmented header** — *Khám phá* (the Explore grid), *Đang theo dõi*
///     (a feed of people you follow) and *Nhóm* (the community directory, which
///     is where the old screen now lives).
///  3. **Content** — the staggered [IgPostGrid] for Explore/Following, and the
///     full [CommunitiesPage] for the groups segment.
///
/// Keeping the directory one tap away rather than deleting it matters: groups
/// are the feature that makes this different from Instagram, so they stay — just
/// not as the front door.
class CommunityTabPage extends StatefulWidget {
  const CommunityTabPage({super.key});

  @override
  State<CommunityTabPage> createState() => _CommunityTabPageState();
}

enum _Segment { explore, following, groups }

class _CommunityTabPageState extends State<CommunityTabPage>
    with SingleTickerProviderStateMixin {
  _Segment _segment = _Segment.explore;
  int _refreshTick = 0;

  @override
  void initState() {
    super.initState();
  }

  void _select(_Segment segment) {
    if (segment == _segment) {
      // Tapping the active segment refreshes, like pulling down in Instagram.
      setState(() => _refreshTick++);
      Haptics.tap();
      return;
    }
    Haptics.tap();
    setState(() => _segment = segment);
  }

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    return Scaffold(
      backgroundColor: DnkColors.ink,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _header(palette),
            Expanded(
              child: switch (_segment) {
                _Segment.explore => _explore(),
                _Segment.following => _following(),
                _Segment.groups => const CommunitiesPage(embedded: true),
              },
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ header
  Widget _header(DayPalette palette) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Cộng đồng',
              style: TextStyle(
                color: DnkColors.textPrimary,
                fontSize: 26,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
            ),
          ),
          _iconButton(
            palette,
            Icons.search_rounded,
            'Tìm kiếm',
            () => AppNav.push(Routes.search),
          ),
          _iconButton(
            palette,
            Icons.favorite_border_rounded,
            'Hoạt động',
            () => AppNav.push(Routes.activity),
          ),
          _iconButton(
            palette,
            Icons.send_outlined,
            'Tin nhắn',
            () => openDmInbox(context),
          ),
        ],
      ),
    );
  }

  Widget _iconButton(
    DayPalette palette,
    IconData icon,
    String tooltip,
    VoidCallback onTap,
  ) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: () {
          Haptics.tap();
          onTap();
        },
        radius: 24,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, color: DnkColors.textPrimary, size: 25),
        ),
      ),
    );
  }

  // ----------------------------------------------------------------- content
  Widget _explore() {
    // IgPostGrid IS the scroll view for this segment. The story rail and the
    // trending chips ride along as its `header`, which keeps a single scrollable
    // in the tree — nesting scroll views here crashed the tab.
    return IgPostGrid(
      key: ValueKey('explore-$_refreshTick'),
      refreshTick: _refreshTick,
      fetch: (cursor) => IgApi(context.dnk.api).explore(cursor: cursor),
      emptyTitle: 'Chưa có bài nào',
      emptyMessage:
          'Theo dõi vài người hoặc đăng bài đầu tiên để lấp đầy bảng tin này.',
      header: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const StoriesRail(),
          _segments(),
          const SizedBox(height: 4),
          TrendingVibeStrip(onSelectHashtag: (tag) => openHashtag(context, tag)),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _following() {
    return IgPostGrid(
      key: ValueKey('following-$_refreshTick'),
      refreshTick: _refreshTick,
      fetch: (cursor) async {
        final page = await context.dnk.api.feed(
          cursor: cursor,
          limit: 24,
          filter: 'following',
        );
        return (items: page.items, nextCursor: page.nextCursor);
      },
      emptyTitle: 'Bạn chưa theo dõi ai',
      emptyMessage:
          'Khi bạn theo dõi người khác, bài viết của họ sẽ xuất hiện ở đây.',
      header: Column(
        mainAxisSize: MainAxisSize.min,
        children: [_segments(), const SizedBox(height: 6)],
      ),
    );
  }

  Widget _segments() {
    final palette = DayPhaseScope.paletteOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      child: Row(
        children: [
          _segmentPill('Khám phá', _Segment.explore, palette),
          const SizedBox(width: 8),
          _segmentPill('Đang theo dõi', _Segment.following, palette),
          const SizedBox(width: 8),
          _segmentPill('Nhóm', _Segment.groups, palette),
        ],
      ),
    );
  }

  Widget _segmentPill(String label, _Segment value, DayPalette palette) {
    final selected = _segment == value;
    return Expanded(
      child: GestureDetector(
        onTap: () => _select(value),
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected
                ? DnkColors.gold.withValues(alpha: 0.18)
                : DnkColors.surface2.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? DnkColors.gold.withValues(alpha: 0.55)
                  : DnkColors.borderSoft.withValues(alpha: 0.5),
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: selected ? DnkColors.gold : DnkColors.textSecondary,
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
