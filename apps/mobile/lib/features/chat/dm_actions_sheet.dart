import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/motion_kit.dart';
import '../../core/widgets/premium_list.dart';
import '../common/ui.dart';
import 'dm_api.dart';
import 'dm_models.dart';

/// What the long-press action sheet decided to do with a message.
enum DmMessageAction { react, reply, pin, unpin, copy, forward, edit, unsend }

/// Result of [showDmActionsSheet]; [emoji] is set only for [DmMessageAction.react].
class DmActionSheetResult {
  const DmActionSheetResult(this.action, {this.emoji});

  final DmMessageAction action;
  final String? emoji;
}

/// The DM v2 long-press menu (contract §2.3–§2.6).
///
/// One branded bottom sheet: a six-emoji reaction row, then the contextual
/// actions. Options that the server would reject are simply not shown:
/// `Edit` only for my own text inside the 15-minute window, `Unsend` only for my
/// own message inside 24 hours, and recalled messages offer nothing.
Future<DmActionSheetResult?> showDmActionsSheet(
  BuildContext context, {
  required DmMessage message,
  required String myId,
}) {
  final mine = myId.isNotEmpty && message.senderId == myId;
  // A message still in flight has a local-only id, so the server cannot resolve
  // it for reply / pin / forward / edit / unsend. Only copying makes sense.
  final pending = message.pending;
  final canEdit = !pending && DmMessage.canEdit(message, myId);
  final canUnsend = !pending && DmMessage.canUnsend(message, myId);
  final myEmoji = dmMyReaction(message.reactions);

  return showModalBottomSheet<DmActionSheetResult>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.66),
    isScrollControlled: true,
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
            _SheetHandle(),
            if (pending)
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 2, 20, 12),
                child: Row(
                  children: [
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.6,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          DnkColors.gold,
                        ),
                      ),
                    ),
                    SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'Tin nhắn đang được gửi…',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 12,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (!pending) _ReactionRow(myEmoji: myEmoji),
            if (!pending)
              const Padding(
                padding: EdgeInsets.fromLTRB(18, 4, 18, 2),
                child: GoldHairline(opacity: 0.16),
              ),
            if (!pending)
              _ActionRow(
                icon: Icons.reply_rounded,
                label: 'Trả lời',
                onTap: () =>
                    Navigator.of(ctx)
                        .pop(const DmActionSheetResult(DmMessageAction.reply)),
              ),
            if (!pending && !message.isDeleted)
              _ActionRow(
                icon: message.pinned
                    ? Icons.push_pin_outlined
                    : Icons.push_pin_rounded,
                label: message.pinned ? 'Bỏ ghim tin nhắn' : 'Ghim tin nhắn',
                onTap: () => Navigator.of(ctx).pop(
                  DmActionSheetResult(
                    message.pinned
                        ? DmMessageAction.unpin
                        : DmMessageAction.pin,
                  ),
                ),
              ),
            if (message.isText && !message.isDeleted)
              _ActionRow(
                icon: Icons.copy_rounded,
                label: 'Sao chép',
                onTap: () =>
                    Navigator.of(ctx)
                        .pop(const DmActionSheetResult(DmMessageAction.copy)),
              ),
            if (!pending && !message.isDeleted)
              _ActionRow(
                icon: Icons.forward_rounded,
                label: 'Chuyển tiếp',
                onTap: () => Navigator.of(ctx)
                    .pop(const DmActionSheetResult(DmMessageAction.forward)),
              ),
            if (canEdit)
              _ActionRow(
                icon: Icons.edit_outlined,
                label: 'Chỉnh sửa',
                onTap: () =>
                    Navigator.of(ctx)
                        .pop(const DmActionSheetResult(DmMessageAction.edit)),
              ),
            if (canUnsend)
              _ActionRow(
                icon: Icons.delete_outline_rounded,
                label: 'Thu hồi',
                danger: true,
                onTap: () =>
                    Navigator.of(ctx)
                        .pop(const DmActionSheetResult(DmMessageAction.unsend)),
              ),
            if (!mine && !message.isDeleted && !pending)
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 2, 22, 4),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      size: 12,
                      color: DnkColors.textTertiary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Bạn chỉ có thể sửa hoặc thu hồi tin nhắn của mình.',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10,
                          color: DnkColors.textTertiary.withValues(alpha: 0.85),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    ),
  );
}

class _SheetHandle extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 12),
      child: Container(
        width: 38,
        height: 3.5,
        decoration: BoxDecoration(
          color: DnkColors.border,
          borderRadius: BorderRadius.circular(999),
        ),
      ),
    );
  }
}

/// The six whitelisted reactions, laid out like a small “dock”.
class _ReactionRow extends StatelessWidget {
  const _ReactionRow({this.myEmoji});

  final String? myEmoji;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final emoji in kDmReactionEmojis)
            GestureDetector(
              onTap: () {
                Haptics.tap();
                Navigator.of(
                  context,
                ).pop(DmActionSheetResult(DmMessageAction.react, emoji: emoji));
              },
              child: AnimatedContainer(
                duration: DnkDurations.fast,
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: emoji == myEmoji
                      ? DnkColors.goldGradient
                      : const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [DnkColors.surface3, DnkColors.surface2],
                        ),
                  border: Border.all(
                    color: emoji == myEmoji
                        ? DnkColors.goldBright
                        : DnkColors.borderSoft,
                  ),
                  boxShadow: emoji == myEmoji
                      ? [
                          BoxShadow(
                            color: DnkColors.gold.withValues(alpha: 0.35),
                            blurRadius: 12,
                          ),
                        ]
                      : null,
                ),
                child: Text(emoji, style: const TextStyle(fontSize: 22)),
              ),
            ),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? DnkColors.danger : DnkColors.textPrimary;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          Haptics.tap();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: danger
                      ? DnkColors.danger.withValues(alpha: 0.10)
                      : DnkColors.surface2,
                  border: Border.all(
                    color: danger
                        ? DnkColors.danger.withValues(alpha: 0.32)
                        : DnkColors.borderSoft,
                  ),
                ),
                child: Icon(
                  icon,
                  size: 17,
                  color: danger ? DnkColors.danger : DnkColors.goldBright,
                ),
              ),
              const SizedBox(width: 13),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// “Thu hồi tin nhắn?” — destructive confirm used before `DELETE /messages/:id`.
Future<bool> confirmUnsendMessage(BuildContext context, DmMessage message) {
  return confirmDialog(
    context,
    title: 'Thu hồi tin nhắn?',
    message:
        'Tin nhắn sẽ bị thu hồi với cả hai người. Nội dung và ảnh đính kèm '
        'sẽ không còn hiển thị.',
    confirmLabel: 'Thu hồi',
    cancelLabel: 'Giữ lại',
    destructive: true,
  );
}

/// “Xoá cảm xúc?” helper copy for reaction failures.
String dmReactionError(ApiException error) {
  return dmErrorText(error.code, error.friendly);
}

// ============================================================================
// forward — conversation picker
// ============================================================================

/// Opens the forward picker and resolves with the chosen conversation.
///
/// Uses the existing [DmApi.conversations] listing; the current conversation can
/// be hidden because forwarding into the same thread is rarely useful.
Future<DmConversation?> showDmForwardPicker(
  BuildContext context, {
  required DmApi api,
  String? myId,
  String? excludeConversationId,
}) {
  return showModalBottomSheet<DmConversation>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.66),
    isScrollControlled: true,
    builder: (ctx) => _ForwardPickerSheet(
      api: api,
      myId: myId,
      excludeConversationId: excludeConversationId,
    ),
  );
}

class _ForwardPickerSheet extends StatefulWidget {
  const _ForwardPickerSheet({
    required this.api,
    this.myId,
    this.excludeConversationId,
  });

  final DmApi api;
  final String? myId;
  final String? excludeConversationId;

  @override
  State<_ForwardPickerSheet> createState() => _ForwardPickerSheetState();
}

class _ForwardPickerSheetState extends State<_ForwardPickerSheet> {
  List<DmConversation> _items = const [];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final conversations = await widget.api.conversations(myId: widget.myId);
      if (!mounted) return;
      setState(() {
        _items = conversations
            .where((item) => item.id != widget.excludeConversationId)
            .toList(growable: false);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.62;
    return Container(
      height: height,
      decoration: const BoxDecoration(
        color: DnkColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
        border: Border(top: BorderSide(color: DnkColors.border)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 8, 8),
            child: Row(
              children: [
                const Icon(
                  Icons.forward_rounded,
                  size: 18,
                  color: DnkColors.goldBright,
                ),
                const SizedBox(width: 9),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Chuyển tiếp tới',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: DnkColors.textPrimary,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Chọn một cuộc trò chuyện để gửi tin nhắn này.',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10.5,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: DnkColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: GoldHairline(opacity: 0.16),
          ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      // Skeleton rows instead of a spinner: the result is a list, so showing
      // the list's own shape tells the reader what is coming and removes the
      // "blank panel with a spinning dot" moment.
      return const Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: ShimmerList(count: 4, leading: 40, lines: 1, spacing: 10),
      );
    }
    final error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                size: 30,
                color: DnkColors.textTertiary,
              ),
              const SizedBox(height: 10),
              Text(
                error is ApiExceptionLike
                    ? error.friendly
                    : 'Không tải được danh sách trò chuyện.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 12.5,
                  color: DnkColors.textTertiary,
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: 150,
                child: SecondaryButton(
                  label: 'Thử lại',
                  onPressed: _load,
                  height: 40,
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (_items.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Chưa có cuộc trò chuyện nào khác để chuyển tiếp.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 12.5,
              color: DnkColors.textTertiary,
            ),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 20),
      itemCount: _items.length,
      separatorBuilder: (_, _) => const PremiumDivider(indent: 62),
      itemBuilder: (context, index) {
        final conversation = _items[index];
        final other = conversation.otherUser;
        return Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(DnkRadius.sm),
            onTap: () {
              Haptics.tap();
              Navigator.of(context).pop(conversation);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: Row(
                children: [
                  DnkAvatar(
                    imageUrl: conversation.isGroup
                        ? (conversation.groupAvatarUrl == null
                              ? null
                              : widget.api.api.absoluteUrl(
                                  conversation.groupAvatarUrl,
                                ))
                        : (other?.avatarUrl == null
                              ? null
                              : widget.api.api.absoluteUrl(other!.avatarUrl)),
                    initials: conversation.initials,
                    size: 42,
                    borderColor: DnkColors.borderSoft,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                conversation.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'BeVietnamPro',
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: DnkColors.textPrimary,
                                ),
                              ),
                            ),
                            if (conversation.isGroup) ...[
                              const SizedBox(width: 6),
                              Icon(
                                Icons.groups_rounded,
                                size: 12,
                                color: DnkColors.textTertiary,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          dmPreview(conversation.lastMessage),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 11,
                            color: DnkColors.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: DnkColors.textTertiary,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// ============================================================================
// v3.5.0 — multi-select forward sheet
// ============================================================================

/// Opens a checkbox picker and resolves with **every** chosen conversation.
///
/// The single-target picker above stays the fast path for one message; this
/// sheet is what "chuyển tiếp nhiều nơi" needs: tick several threads, one call
/// to `POST /conversations/:id/messages/forward`.
Future<List<DmConversation>?> showDmForwardMultiPicker(
  BuildContext context, {
  required DmApi api,
  String? myId,
  String? excludeConversationId,
}) {
  return showModalBottomSheet<List<DmConversation>>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.66),
    isScrollControlled: true,
    builder: (ctx) => _ForwardMultiPickerSheet(
      api: api,
      myId: myId,
      excludeConversationId: excludeConversationId,
    ),
  );
}

class _ForwardMultiPickerSheet extends StatefulWidget {
  const _ForwardMultiPickerSheet({
    required this.api,
    this.myId,
    this.excludeConversationId,
  });

  final DmApi api;
  final String? myId;
  final String? excludeConversationId;

  @override
  State<_ForwardMultiPickerSheet> createState() =>
      _ForwardMultiPickerSheetState();
}

class _ForwardMultiPickerSheetState extends State<_ForwardMultiPickerSheet> {
  List<DmConversation> _items = const [];
  final Set<String> _selected = <String>{};
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final conversations = await widget.api.conversations(myId: widget.myId);
      if (!mounted) return;
      setState(() {
        _items = conversations
            .where((item) => item.id != widget.excludeConversationId)
            .toList(growable: false);
        _selected.removeWhere(
          (id) => !_items.any((item) => item.id == id),
        );
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  void _toggle(String conversationId) {
    setState(() {
      if (!_selected.remove(conversationId)) _selected.add(conversationId);
    });
  }

  void _submit() {
    final chosen = _items
        .where((item) => _selected.contains(item.id))
        .toList(growable: false);
    if (chosen.isEmpty) return;
    Haptics.tap();
    Navigator.of(context).pop(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.72;
    return Container(
      height: height,
      decoration: const BoxDecoration(
        color: DnkColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
        border: Border(top: BorderSide(color: DnkColors.border)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 8, 8),
            child: Row(
              children: [
                const Icon(
                  Icons.forward_rounded,
                  size: 18,
                  color: DnkColors.goldBright,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Chuyển tiếp tới nhiều nơi',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: DnkColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _selected.isEmpty
                            ? 'Chọn một hoặc nhiều cuộc trò chuyện.'
                            : 'Đã chọn ${_selected.length} cuộc trò chuyện.',
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10.5,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _selected.isEmpty ? null : _submit,
                  child: Text(
                    'Gửi',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: _selected.isEmpty
                          ? DnkColors.textTertiary
                          : DnkColors.goldBright,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: GoldHairline(opacity: 0.16),
          ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: ShimmerList(count: 4, leading: 40, lines: 1, spacing: 10),
      );
    }
    if (_error != null) {
      return Center(
        child: SizedBox(
          width: 150,
          child: SecondaryButton(label: 'Thử lại', onPressed: _load, height: 40),
        ),
      );
    }
    if (_items.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Chưa có cuộc trò chuyện nào khác để chuyển tiếp.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 12.5,
              color: DnkColors.textTertiary,
            ),
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 20),
      itemCount: _items.length,
      itemBuilder: (context, index) {
        final conversation = _items[index];
        final selected = _selected.contains(conversation.id);
        final other = conversation.otherUser;
        return Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(DnkRadius.sm),
            onTap: () {
              Haptics.tap();
              _toggle(conversation.id);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected
                          ? DnkColors.gold
                          : Colors.transparent,
                      border: Border.all(
                        color: selected
                            ? DnkColors.gold
                            : DnkColors.textTertiary,
                        width: 1.4,
                      ),
                    ),
                    child: selected
                        ? const Icon(
                            Icons.check_rounded,
                            size: 14,
                            color: DnkColors.textOnGold,
                          )
                        : null,
                  ),
                  const SizedBox(width: 11),
                  DnkAvatar(
                    imageUrl: conversation.isGroup
                        ? (conversation.groupAvatarUrl == null
                              ? null
                              : widget.api.api.absoluteUrl(
                                  conversation.groupAvatarUrl,
                                ))
                        : (other?.avatarUrl == null
                              ? null
                              : widget.api.api.absoluteUrl(other!.avatarUrl)),
                    initials: conversation.initials,
                    size: 38,
                    borderColor: DnkColors.borderSoft,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          conversation.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          dmPreview(conversation.lastMessage),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 11,
                            color: DnkColors.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (conversation.isGroup)
                    const Icon(
                      Icons.groups_rounded,
                      size: 14,
                      color: DnkColors.textTertiary,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
