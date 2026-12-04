import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/router/routes.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';
import '../settings/report_page.dart';
import 'ig_api.dart';
import 'ig_events.dart';

/// Author-only dialog to edit a post's caption (`PATCH /api/v1/posts/:id`).
///
/// Returns the updated [Post] from the server, or `null` when cancelled/failed.
Future<Post?> showEditPostDialog(
  BuildContext context, {
  required String postId,
  required String initialText,
}) async {
  final controller = TextEditingController(text: initialText);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: DnkColors.surface2,
      title: const Text(
        'Chỉnh sửa bài viết',
        style: TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: DnkColors.textPrimary,
        ),
      ),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLines: 6,
        minLines: 3,
        maxLength: 1000,
        style: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 14,
          height: 1.5,
          color: DnkColors.textPrimary,
        ),
        cursorColor: DnkColors.gold,
        decoration: const InputDecoration(
          hintText: 'Nhập nội dung mới…',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Huỷ'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Lưu thay đổi'),
        ),
      ],
    ),
  );
  final nextText = controller.text.trim();
  controller.dispose();
  if (confirmed != true || !context.mounted) return null;
  if (nextText == initialText.trim()) return null;

  try {
    final updated = await IgApi(context.api).editPost(postId, nextText);
    if (!context.mounted) return updated;
    Haptics.impact();
    showSnack(context, 'Đã cập nhật bài viết');
    return updated;
  } on ApiException catch (error) {
    if (!context.mounted) return null;
    showSnack(context, error.friendly, isError: true);
    return null;
  } catch (_) {
    if (!context.mounted) return null;
    showSnack(context, 'Không cập nhật được bài viết.', isError: true);
    return null;
  }
}

/// Action menu for any post: save / unsave, author-only edit / archive / delete,
/// copy link, and report. Opens immediately using [savedByMe] / [post.savedByMe]
/// without extra network calls.
Future<void> showIgPostMenu(
  BuildContext context, {
  Post? post,
  String? postId,
  String? authorId,
  String? authorName,
  bool? savedByMe,
  bool archivedContext = false,
  ValueChanged<Post>? onEdited,
  VoidCallback? onDeleted,
  ValueChanged<bool>? onSavedChanged,
}) async {
  Haptics.tap();
  final resolvedPostId = post?.id ?? postId ?? '';
  final resolvedAuthorId = post?.author.id ?? authorId ?? '';
  final resolvedAuthorName = post?.author.displayName ?? authorName;
  if (resolvedPostId.isEmpty) return;

  final api = context.api;
  final me = context.read<AuthState>().user;
  // Author-only destructive/edit powers (strictly no client-side admin bypass).
  final own = me != null && me.id == resolvedAuthorId;
  final saved = savedByMe ?? post?.savedByMe ?? false;

  Future<void> copyLink() async {
    await Clipboard.setData(
      ClipboardData(text: 'https://dnkradio.app/post/$resolvedPostId'),
    );
    if (!context.mounted) return;
    Haptics.impact();
    showSnack(context, 'Đã sao chép liên kết bài viết');
  }

  Future<void> toggleSave() async {
    try {
      if (saved) {
        await IgApi(api).unsave(resolvedPostId);
      } else {
        await IgApi(api).save(resolvedPostId);
      }
      onSavedChanged?.call(!saved);
      IgEvents.instance.savesChanged();
      if (!context.mounted) return;
      showSnack(context, saved ? 'Đã bỏ lưu bài viết' : 'Đã lưu bài viết');
    } on ApiException catch (error) {
      if (!context.mounted) return;
      showSnack(context, error.friendly, isError: true);
    }
  }

  Future<void> editPost() async {
    final updated = await showEditPostDialog(
      context,
      postId: resolvedPostId,
      initialText: post?.content ?? '',
    );
    if (updated != null) {
      onEdited?.call(updated);
    }
  }

  Future<void> archivePost() async {
    final confirmed = await confirmDialog(
      context,
      title: 'Lưu trữ bài viết?',
      message:
          'Bài viết sẽ ẩn khỏi bảng tin và hồ sơ của bạn, nhưng vẫn nằm trong mục Lưu trữ.',
      confirmLabel: 'Lưu trữ',
    );
    if (!confirmed || !context.mounted) return;
    try {
      await IgApi(api).archive(resolvedPostId);
      IgEvents.instance.archiveChanged();
      onDeleted?.call();
      if (!context.mounted) return;
      showSnack(context, 'Đã đưa bài viết vào Lưu trữ');
    } on ApiException catch (error) {
      if (!context.mounted) return;
      showSnack(context, error.friendly, isError: true);
    }
  }

  Future<void> deletePost() async {
    final confirmed = await confirmDialog(
      context,
      title: 'Xoá bài viết?',
      message: 'Bài viết sẽ bị gỡ vĩnh viễn và không thể khôi phục.',
      confirmLabel: 'Xoá',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await api.deletePost(resolvedPostId);
      onDeleted?.call();
      if (!context.mounted) return;
      showSnack(context, 'Đã xoá bài viết');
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
    if (own)
      SheetAction(
        label: 'Chỉnh sửa bài viết',
        icon: Icons.edit_outlined,
        onTap: editPost,
      ),
    if (own && !archivedContext)
      SheetAction(
        label: 'Lưu trữ bài viết',
        icon: Icons.inventory_2_outlined,
        onTap: archivePost,
      ),
    if (own)
      SheetAction(
        label: 'Xoá bài viết',
        icon: Icons.delete_outline_rounded,
        danger: true,
        onTap: deletePost,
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
                  targetId: resolvedPostId,
                  targetLabel: 'Bài viết của ${resolvedAuthorName ?? 'người dùng'}',
                ),
              ),
            ),
          );
        },
      ),
  ];
  await DnkBottomSheet.actions(
    context,
    title: 'Tuỳ chọn bài viết',
    actions: actions,
  );
}
