import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import 'ig_api.dart';
import 'ig_events.dart';
import 'ig_grid.dart';

enum IgCollectionMode { saved, archived }

/// “Đã lưu” / “Lưu trữ” collection pages (own profile only).
class IgCollectionPage extends StatefulWidget {
  const IgCollectionPage({super.key, required this.mode});

  final IgCollectionMode mode;

  @override
  State<IgCollectionPage> createState() => _IgCollectionPageState();
}

class _IgCollectionPageState extends State<IgCollectionPage> {
  int _revision = -1;

  @override
  void initState() {
    super.initState();
    IgEvents.instance.addListener(_onEvents);
  }

  @override
  void dispose() {
    IgEvents.instance.removeListener(_onEvents);
    super.dispose();
  }

  void _onEvents() {
    if (!mounted) return;
    final revision = widget.mode == IgCollectionMode.saved
        ? IgEvents.instance.savesRevision
        : IgEvents.instance.archiveRevision;
    if (revision != _revision) setState(() => _revision = revision);
  }

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final api = context.api;
    final saved = widget.mode == IgCollectionMode.saved;
    final revision = widget.mode == IgCollectionMode.saved
        ? IgEvents.instance.savesRevision
        : IgEvents.instance.archiveRevision;
    return Scaffold(
      backgroundColor: palette.ink,
      appBar: AppBar(
        backgroundColor: palette.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Row(
          children: [
            Icon(
              saved ? Icons.bookmark_rounded : Icons.inventory_2_outlined,
              size: 18,
              color: DnkColors.goldBright,
            ),
            const SizedBox(width: 8),
            Text(
              saved ? 'Đã lưu' : 'Lưu trữ',
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: DnkColors.textPrimary,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Text(
                saved ? 'chỉ mình bạn thấy' : 'riêng tư',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 9.5,
                  color: DnkColors.textTertiary,
                ),
              ),
            ),
          ),
        ],
      ),
      body: IgPostGrid(
        key: ValueKey<String>('${widget.mode.name}-$revision'),
        fetch: (cursor) => saved
            ? IgApi(api).savedPosts(cursor: cursor)
            : IgApi(api).archivedPosts(cursor: cursor),
        header: Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 14),
          child: Text(
            saved
                ? 'Những tờ giấy bạn giữ riêng trong vườn.'
                : 'Những tờ giấy đã rời dòng trôi nhưng vẫn ở đây với bạn.',
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 11.5,
              height: 1.5,
              color: DnkColors.textTertiary,
            ),
          ),
        ),
        emptyTitle: saved ? 'Chưa lưu tờ giấy nào' : 'Lưu trữ đang trống',
        emptyMessage: saved
            ? 'Nhấn giữ một bài viết trên dòng trôi rồi chọn “Lưu bài viết”.'
            : 'Nhấn giữ bài viết của bạn rồi chọn “Lưu trữ bài viết”.',
        archivedContext: !saved,
      ),
    );
  }
}
