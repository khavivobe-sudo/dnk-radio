import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/router/routes.dart';
import '../../core/state/auth_state.dart';
import '../../core/widgets/common.dart';
import '../settings/report_page.dart';
import 'ig_api.dart';
import 'ig_events.dart';

/// Long-press menu for any post: save / unsave, archive (own posts), copy link
/// and report. Backed by the Instagram-layer endpoints.
Future<void> showIgPostMenu(
  BuildContext context, {
  required String postId,
  required String authorId,
  String? authorName,
  bool archivedContext = false,
}) async {
  Haptics.tap();
  final api = context.api;
  final me = context.read<AuthState>().user;
  final own = me != null && (me.id == authorId || me.isAdmin);
  var saved = false;
  try {
    saved = await IgApi(api).isPostSaved(postId);
  } catch (_) {
    saved = false;
  }
  if (!context.mounted) return;

  Future<void> copyLink() async {
    await Clipboard.setData(
      ClipboardData(text: 'https://dnkradio.app/post/$postId'),
    );
    if (!context.mounted) return;
    Haptics.impact();
    showSnack(context, 'Đã sao chép liên kết bài viết');
  }

  Future<void> toggleSave() async {
    try {
      if (saved) {
        await IgApi(api).unsave(postId);
      } else {
        await IgApi(api).save(postId);
      }
      IgEvents.instance.savesChanged();
      if (!context.mounted) return;
      showSnack(context, saved ? 'Đã bỏ lưu bài viết' : 'Đã lưu bài viết');
    } on ApiException catch (error) {
      if (!context.mounted) return;
      showSnack(context, error.friendly, isError: true);
    }
  }

  Future<void> archivePost() async {
    final confirmed = await confirmDialog(
      context,
      title: 'Lưu trữ bài viết?',
      message: 'Tờ giấy sẽ rời dòng trôi và hồ sơ của bạn, nhưng vẫn nằm trong mục Lưu trữ.',
      confirmLabel: 'Lưu trữ',
    );
    if (!confirmed || !context.mounted) return;
    try {
      await IgApi(api).archive(postId);
      IgEvents.instance.archiveChanged();
      if (!context.mounted) return;
      showSnack(context, 'Đã đưa bài viết vào Lưu trữ');
    } on ApiException catch (error) {
      if (!context.mounted) return;
      showSnack(context, error.friendly, isError: true);
    }
  }

  final actions = <SheetAction>[
    SheetAction(
      label: saved ? 'Bỏ lưu bài viết' : 'Lưu bài viết',
      icon: saved
          ? Icons.bookmark_remove_outlined
          : Icons.bookmark_add_outlined,
      onTap: toggleSave,
    ),
    if (own && !archivedContext)
      SheetAction(
        label: 'Lưu trữ bài viết',
        icon: Icons.inventory_2_outlined,
        onTap: archivePost,
      ),
    SheetAction(
      label: 'Sao chép liên kết',
      icon: Icons.link_rounded,
      onTap: copyLink,
    ),
    if (!own)
      SheetAction(
        label: 'Báo cáo bài viết',
        icon: Icons.flag_outlined,
        danger: true,
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ReportPage(
                args: ReportArgs(
                  targetType: 'post',
                  targetId: postId,
                  targetLabel: 'Bài viết của ${authorName ?? 'người dùng'}',
                ),
              ),
            ),
          );
        },
      ),
  ];
  await DnkBottomSheet.actions(
    context,
    title: 'Tuỳ chọn tờ giấy',
    actions: actions,
  );
}
