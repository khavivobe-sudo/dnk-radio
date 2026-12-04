import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';
import '../chat/dm_api.dart';
import '../chat/dm_models.dart';
import '../common/motion.dart';
import 'community_api.dart';

/// The share sheet every post surface opens.
///
/// Features real Instagram-style Share-to-DM (loads recent 1:1 conversations,
/// lets the user filter and multi-select recipients, and calls
/// `POST /api/v1/posts/:id/share {conversationIds}`) plus link copy and
/// feed/story share channels.
///
/// Returns the new share count when the user actually shared, `null` otherwise.
Future<int?> showShareSheet(
  BuildContext context, {
  required Post post,
  String? shareUrl,
}) async {
  Haptics.tap();
  return DnkBottomSheet.show<int>(
    context,
    child: _ShareSheet(post: post, shareUrl: shareUrl),
  );
}

class _ShareSheet extends StatefulWidget {
  const _ShareSheet({required this.post, this.shareUrl});

  final Post post;
  final String? shareUrl;

  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  final TextEditingController _filterCtrl = TextEditingController();
  List<DmConversation> _conversations = const [];
  final Set<String> _selectedIds = <String>{};
  bool _loadingConvos = true;
  bool _busy = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadConversations());
  }

  @override
  void dispose() {
    _filterCtrl.dispose();
    super.dispose();
  }

  String get _url {
    final explicit = (widget.shareUrl ?? '').trim();
    if (explicit.isNotEmpty) return explicit;
    return 'https://dnkradio.app/post/${widget.post.id}';
  }

  Future<void> _loadConversations() async {
    final myId = context.read<AuthState>().user?.id;
    if (myId == null || myId.isEmpty) {
      if (mounted) setState(() => _loadingConvos = false);
      return;
    }
    try {
      final all = await DmApi(context.api).conversations(myId: myId);
      if (!mounted) return;
      // Backend `/posts/:id/share` fans out into 1:1 direct conversations.
      setState(() {
        _conversations = all
            .where((c) => !c.isGroup)
            .toList(growable: false);
        _loadingConvos = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingConvos = false);
    }
  }

  List<DmConversation> get _filteredConversations {
    final needle = _query.trim().toLowerCase();
    if (needle.isEmpty) return _conversations;
    return _conversations.where((c) {
      final hay = '${c.title} ${c.otherUser?.username ?? ''}'.toLowerCase();
      return hay.contains(needle);
    }).toList(growable: false);
  }

  void _toggleRecipient(String conversationId) {
    Haptics.tap();
    setState(() {
      if (!_selectedIds.remove(conversationId)) {
        _selectedIds.add(conversationId);
      }
    });
  }

  Future<void> _sendToSelectedDms() async {
    if (_busy || _selectedIds.isEmpty) return;
    setState(() => _busy = true);
    try {
      final ids = _selectedIds.toList(growable: false);
      final json = await context.api.sharePostToConversations(
        widget.post.id,
        ids,
      );
      final shareCount = (json['shareCount'] as num?)?.toInt() ?? ids.length;
      if (!mounted) return;
      Haptics.impact();
      showSnack(
        context,
        ids.length == 1
            ? 'Đã gửi bài viết qua tin nhắn'
            : 'Đã gửi bài viết tới ${ids.length} cuộc trò chuyện',
      );
      Navigator.of(context).pop(shareCount);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, error.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, 'Không gửi được bài viết, thử lại nhé.', isError: true);
    }
  }

  Future<void> _share(String channel) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await CommunityApi(
        context.api,
      ).share(widget.post.id, channel: channel);
      await Clipboard.setData(
        ClipboardData(text: result.url.isEmpty ? _url : result.url),
      );
      if (!mounted) return;
      Haptics.impact();
      Navigator.of(context).pop(result.count);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, error.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, 'Không chia sẻ được, thử lại nhé.', isError: true);
    }
  }

  Future<void> _copyOnly() async {
    await Clipboard.setData(ClipboardData(text: _url));
    if (!mounted) return;
    Haptics.impact();
    Navigator.of(context).pop();
    showSnack(context, 'Đã sao chép liên kết bài viết');
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final excerpt = post.content.replaceAll(RegExp(r'\s+'), ' ').trim();
    final filtered = _filteredConversations;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(18, 10, 18, 18 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: DnkColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                const Icon(
                  Icons.send_rounded,
                  size: 17,
                  color: DnkColors.gold,
                ),
                const SizedBox(width: 8),
                const Text(
                  'Chia sẻ bài viết',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: DnkColors.textPrimary,
                  ),
                ),
                const Spacer(),
                if (post.author.displayName.isNotEmpty)
                  Flexible(
                    child: Text(
                      post.author.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 11,
                        color: DnkColors.textTertiary,
                      ),
                    ),
                  ),
              ],
            ),
            if (excerpt.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(DnkRadius.sm),
                  color: DnkColors.surface2,
                  border: Border.all(color: DnkColors.borderSoft),
                ),
                child: Text(
                  excerpt,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: DnkColors.textSecondary,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            // Real Share-to-DM recipient picker
            TextField(
              controller: _filterCtrl,
              onChanged: (v) => setState(() => _query = v),
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 13,
                color: DnkColors.textPrimary,
              ),
              decoration: InputDecoration(
                hintText: 'Tìm cuộc trò chuyện để gửi…',
                hintStyle: const TextStyle(
                  fontSize: 12.5,
                  color: DnkColors.textTertiary,
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  size: 18,
                  color: DnkColors.textTertiary,
                ),
                isDense: true,
                filled: true,
                fillColor: DnkColors.surface2,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(DnkRadius.pill),
                  borderSide: const BorderSide(color: DnkColors.borderSoft),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(DnkRadius.pill),
                  borderSide: const BorderSide(color: DnkColors.borderSoft),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(DnkRadius.pill),
                  borderSide: const BorderSide(color: DnkColors.gold),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (_loadingConvos)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: DnkColors.gold,
                    ),
                  ),
                ),
              )
            else if (filtered.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  _conversations.isEmpty
                      ? 'Chưa có cuộc trò chuyện 1:1 nào gần đây.'
                      : 'Không tìm thấy người nhận khớp "$_query".',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 12,
                    color: DnkColors.textTertiary,
                  ),
                ),
              )
            else
              SizedBox(
                height: 92,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final convo = filtered[index];
                    final selected = _selectedIds.contains(convo.id);
                    return GestureDetector(
                      onTap: _busy ? null : () => _toggleRecipient(convo.id),
                      behavior: HitTestBehavior.opaque,
                      child: SizedBox(
                        width: 68,
                        child: Column(
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(2.5),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: selected
                                          ? DnkColors.goldBright
                                          : DnkColors.borderSoft,
                                      width: selected ? 2.2 : 1,
                                    ),
                                  ),
                                  child: DnkAvatar(
                                    imageUrl: context.api.absoluteUrl(
                                      convo.avatarUrl,
                                    ),
                                    initials: convo.initials,
                                    size: 50,
                                  ),
                                ),
                                if (selected)
                                  Positioned(
                                    right: -1,
                                    bottom: -1,
                                    child: Container(
                                      width: 20,
                                      height: 20,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: DnkColors.goldBright,
                                        border: Border.all(
                                          color: DnkColors.surface,
                                          width: 2,
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.check_rounded,
                                        size: 12,
                                        color: DnkColors.textOnGold,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              convo.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 10.5,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: selected
                                    ? DnkColors.goldBright
                                    : DnkColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            if (_selectedIds.isNotEmpty) ...[
              const SizedBox(height: 10),
              PrimaryButton(
                label: 'Gửi (${_selectedIds.length})',
                icon: Icons.send_rounded,
                loading: _busy,
                onPressed: _busy ? null : _sendToSelectedDms,
              ),
            ],
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _ShareTarget(
                  icon: Icons.link_rounded,
                  label: 'Sao chép',
                  tint: DnkColors.gold,
                  onTap: _busy ? null : _copyOnly,
                ),
                _ShareTarget(
                  icon: Icons.auto_awesome_outlined,
                  label: 'Dòng trôi',
                  tint: DnkColors.lotus,
                  onTap: _busy ? null : () => _share('feed'),
                ),
                _ShareTarget(
                  icon: Icons.circle_outlined,
                  label: 'Tin 24h',
                  tint: DnkColors.moon,
                  onTap: _busy ? null : () => _share('story'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(DnkRadius.sm),
                color: DnkColors.surface2,
                border: Border.all(color: DnkColors.borderSoft),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.tag_rounded,
                    size: 14,
                    color: DnkColors.textTertiary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 11,
                        color: DnkColors.textTertiary,
                      ),
                    ),
                  ),
                  PressableScale(
                    onTap: _copyOnly,
                    scale: 0.92,
                    haptic: false,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      child: Text(
                        'Chép',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: DnkColors.gold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShareTarget extends StatelessWidget {
  const _ShareTarget({
    required this.icon,
    required this.label,
    required this.tint,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final Color tint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap,
      scale: 0.9,
      haptic: false,
      child: Opacity(
        opacity: onTap == null ? 0.5 : 1,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: DnkColors.surface2,
                border: Border.all(color: tint.withValues(alpha: 0.42)),
                boxShadow: [
                  BoxShadow(
                    color: tint.withValues(alpha: 0.10),
                    blurRadius: 12,
                    spreadRadius: 0.5,
                  ),
                ],
              ),
              child: Icon(icon, size: 21, color: tint),
            ),
            const SizedBox(height: 7),
            Text(
              label,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: DnkColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Ai đã thả cảm xúc" sheet, opened from the reaction bar's avatar stack.
Future<void> showReactionSheet(
  BuildContext context, {
  required String postId,
  required int total,
}) async {
  Haptics.tap();
  await DnkBottomSheet.show<void>(
    context,
    child: _ReactionSheetBody(postId: postId, total: total),
  );
}

class _ReactionSheetBody extends StatefulWidget {
  const _ReactionSheetBody({required this.postId, required this.total});

  final String postId;
  final int total;

  @override
  State<_ReactionSheetBody> createState() => _ReactionSheetBodyState();
}

class _ReactionSheetBodyState extends State<_ReactionSheetBody> {
  List<ReactionAvatarRow> _rows = const [];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final state = await CommunityApi(context.api).reactions(widget.postId);
      if (!mounted) return;
      setState(() {
        _rows = [
          for (final avatar in state.avatars)
            ReactionAvatarRow(
              id: avatar.id,
              displayName: avatar.displayName,
              avatarUrl: avatar.avatarUrl,
              glyph: avatar.type.glyph,
              label: avatar.type.label,
            ),
        ];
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
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.favorite_rounded,
                  size: 16,
                  color: DnkColors.heart,
                ),
                const SizedBox(width: 8),
                Text(
                  '${widget.total} cảm xúc',
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: DnkColors.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Center(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: DnkColors.gold,
                    ),
                  ),
                ),
              )
            else if (_error != null || _rows.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Text(
                  'Chưa ai để lại cảm xúc ở đây.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: DnkColors.textTertiary),
                ),
              )
            else
              for (final row in _rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      DnkAvatar(
                        imageUrl: context.api.absoluteUrl(row.avatarUrl),
                        initials: row.displayName.isEmpty
                            ? '?'
                            : row.displayName.characters.take(1).toString(),
                        size: 34,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          row.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        '${row.glyph} ${row.label}',
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10.5,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class ReactionAvatarRow {
  const ReactionAvatarRow({
    required this.id,
    required this.displayName,
    required this.avatarUrl,
    required this.glyph,
    required this.label,
  });

  final String id;
  final String displayName;
  final String? avatarUrl;
  final String glyph;
  final String label;
}
