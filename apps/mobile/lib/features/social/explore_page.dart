import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../common/motion.dart';
import 'ig_api.dart';
import 'ig_grid.dart';

/// Explore: public posts ranked by likes, as a staggered lantern grid.
class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key});

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  int _refreshTick = 0;

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final api = context.api;
    return Scaffold(
      backgroundColor: palette.ink,
      appBar: AppBar(
        backgroundColor: palette.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Khám phá',
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: DnkColors.textPrimary,
          ),
        ),
        actions: [
          IconButton(
            onPressed: () {
              Haptics.tap();
              setState(() => _refreshTick++);
            },
            tooltip: 'Làm mới',
            icon: const Icon(
              Icons.auto_awesome_rounded,
              size: 20,
              color: DnkColors.goldBright,
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: IgPostGrid(
        fetch: (cursor) => IgApi(api).explore(cursor: cursor),
        refreshTick: _refreshTick,
        header: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
          child: Row(
            children: [
              const Icon(
                Icons.explore_outlined,
                size: 15,
                color: DnkColors.gold,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Những tờ giấy được yêu nhiều nhất',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 11,
                    letterSpacing: 0.3,
                    color: DnkColors.textTertiary,
                  ),
                ),
              ),
              const AnimatedGoldHairline(width: 52, thickness: 1.1),
            ],
          ),
        ),
        emptyTitle: 'Chưa có gì để khám phá',
        emptyMessage: 'Khi mọi người đăng bài, nơi này sẽ sáng đèn.',
      ),
    );
  }
}
