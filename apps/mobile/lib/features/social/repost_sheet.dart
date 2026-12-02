import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';
import '../common/motion.dart';
import 'social_v390_api.dart';

/// Bottom sheet offering the two real repost actions: a plain "Đăng lại" and a
/// "Trích dẫn" that opens a compose field.
///
/// Returns `true` when something was posted, so the caller can flip its own
/// counter optimistically (the sheet already did the network call).
Future<bool> showRepostSheet(
  BuildContext context, {
  required String postId,
  String? authorName,
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.62),
    builder: (_) => _RepostSheet(postId: postId, authorName: authorName),
  );
  return result ?? false;
}

class _RepostSheet extends StatefulWidget {
  const _RepostSheet({required this.postId, this.authorName});

  final String postId;
  final String? authorName;

  @override
  State<_RepostSheet> createState() => _RepostSheetState();
}

class _RepostSheetState extends State<_RepostSheet> {
  bool _busy = false;
  bool _quoting = false;
  final TextEditingController _quote = TextEditingController();

  @override
  void dispose() {
    _quote.dispose();
    super.dispose();
  }

  SocialV390Api get _api => SocialV390Api(context.api);

  Future<void> _repost({String? quote}) async {
    if (_busy) return;
    setState(() => _busy = true);
    Haptics.tap();
    try {
      final result = await _api.repost(widget.postId, quote: quote);
      if (!mounted) return;
      Navigator.of(context).pop(true);
      showSnack(
        context,
        result?.created == false
            ? 'Bạn đã đăng lại bài này rồi'
            : (quote == null ? 'Đã đăng lại bài viết' : 'Đã đăng bài trích dẫn'),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(
        context,
        error is ApiException ? error.friendly : 'Không đăng lại được bài viết',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.maybeOf(context)?.viewInsets.bottom ?? 0;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: const BoxDecoration(
          color: DnkColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
          border: Border(top: BorderSide(color: DnkColors.border)),
        ),
        padding: const EdgeInsets.fromLTRB(DnkSpacing.lg, DnkSpacing.lg, DnkSpacing.lg, DnkSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.authorName == null
                  ? 'Chia sẻ bài viết'
                  : 'Chia sẻ bài viết của ${widget.authorName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: DnkColors.textPrimary,
              ),
            ),
            const SizedBox(height: DnkSpacing.md),
            if (!_quoting) ...[
              _RepostAction(
                icon: Icons.repeat_rounded,
                title: 'Đăng lại',
                subtitle: 'Chia sẻ nguyên bài viết tới người theo dõi bạn',
                onTap: _busy ? null : () => _repost(),
              ),
              const SizedBox(height: DnkSpacing.sm),
              _RepostAction(
                icon: Icons.format_quote_rounded,
                title: 'Trích dẫn',
                subtitle: 'Đăng lại kèm bình luận của bạn',
                onTap: _busy ? null : () => setState(() => _quoting = true),
              ),
            ] else ...[
              TextField(
                controller: _quote,
                autofocus: true,
                maxLines: 4,
                maxLength: 500,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 13.5,
                  color: DnkColors.textPrimary,
                ),
                decoration: InputDecoration(
                  hintText: 'Bạn nghĩ gì về bài viết này?',
                  hintStyle: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 13.5,
                    color: DnkColors.textTertiary,
                  ),
                  filled: true,
                  fillColor: DnkColors.surface2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(DnkRadius.md),
                    borderSide: const BorderSide(color: DnkColors.borderSoft),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(DnkRadius.md),
                    borderSide: const BorderSide(color: DnkColors.borderSoft),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(DnkRadius.md),
                    borderSide: const BorderSide(color: DnkColors.gold),
                  ),
                ),
              ),
              const SizedBox(height: DnkSpacing.sm),
              Row(
                children: [
                  TextButton(
                    onPressed: _busy ? null : () => setState(() => _quoting = false),
                    child: const Text('Quay lại'),
                  ),
                  const Spacer(),
                  PrimaryButton(
                    label: _busy ? 'Đang đăng…' : 'Đăng trích dẫn',
                    onPressed: _busy ? null : () => _repost(quote: _quote.text),
                  ),
                ],
              ),
            ],
            const SizedBox(height: DnkSpacing.xs),
          ],
        ),
      ),
    );
  }
}

class _RepostAction extends StatelessWidget {
  const _RepostAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap,
      scale: 0.985,
      haptic: false,
      child: Container(
        padding: const EdgeInsets.all(DnkSpacing.md),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DnkRadius.md),
          color: DnkColors.surface2,
          border: Border.all(color: DnkColors.borderSoft),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: DnkColors.gold),
            const SizedBox(width: DnkSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 11,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, size: 18, color: DnkColors.textTertiary),
          ],
        ),
      ),
    );
  }
}
