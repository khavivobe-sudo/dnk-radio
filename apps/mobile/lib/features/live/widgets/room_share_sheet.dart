import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/app_services.dart';
import '../../../core/state/auth_state.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/common.dart';
import '../../chat/dm_api.dart';
import '../../chat/dm_models.dart';
import '../../social/decree147_gate.dart';
import '../live_room_controller.dart';

/// Builds a shareable web URL for a live room (`${baseUrl}/#/live/$roomId`).
String roomShareWebUrl(String baseUrl, String roomId) {
  final clean = baseUrl.endsWith('/')
      ? baseUrl.substring(0, baseUrl.length - 1)
      : baseUrl;
  return '$clean/#/live/$roomId';
}

/// Builds the native app deep link for a live room (`dnkradio://live/$roomId`).
String roomShareDeepLink(String roomId) => 'dnkradio://live/$roomId';

/// Spoon/Hakuna-style room share sheet: copy web URL, copy deep link,
/// invite friends via real DM, or post an invite card to the Social Feed.
Future<void> showRoomShareSheet(
  BuildContext context, {
  required LiveRoomController controller,
}) {
  Haptics.tap();
  return DnkBottomSheet.show<void>(
    context,
    child: _RoomShareSheet(controller: controller),
  );
}

class _RoomShareSheet extends StatefulWidget {
  const _RoomShareSheet({required this.controller});

  final LiveRoomController controller;

  @override
  State<_RoomShareSheet> createState() => _RoomShareSheetState();
}

class _RoomShareSheetState extends State<_RoomShareSheet> {
  List<DmConversation> _conversations = const <DmConversation>[];
  bool _loadingDms = true;
  bool _postingFeed = false;
  final Set<String> _sentConversationIds = <String>{};
  final Set<String> _sendingConversationIds = <String>{};

  LiveRoomController get _c => widget.controller;

  String get _webUrl => roomShareWebUrl(context.api.baseUrl, _c.roomId);
  String get _deepLink => roomShareDeepLink(_c.roomId);

  String get _inviteText =>
      'Đang nghe "${_c.title}" cùng DJ ${_c.djName} trên DNK Radio!\n$_deepLink\n$_webUrl';

  @override
  void initState() {
    super.initState();
    unawaited(_loadConversations());
  }

  Future<void> _loadConversations() async {
    try {
      final myId = context.read<AuthState>().user?.id;
      final list = await DmApi(context.api).conversations(myId: myId);
      if (!mounted) return;
      setState(() {
        _conversations = list.take(8).toList(growable: false);
        _loadingDms = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingDms = false);
    }
  }

  Future<void> _copyWebLink() async {
    await Clipboard.setData(ClipboardData(text: _webUrl));
    if (!mounted) return;
    Haptics.impact();
    Navigator.of(context).pop();
    AppNav.snack('Đã sao chép liên kết phòng Live.');
  }

  Future<void> _copyDeepLink() async {
    await Clipboard.setData(ClipboardData(text: _deepLink));
    if (!mounted) return;
    Haptics.impact();
    Navigator.of(context).pop();
    AppNav.snack('Đã sao chép mã liên kết nhanh.');
  }

  Future<void> _sendToDm(DmConversation conv) async {
    if (_sendingConversationIds.contains(conv.id) ||
        _sentConversationIds.contains(conv.id)) {
      return;
    }
    setState(() => _sendingConversationIds.add(conv.id));
    try {
      await DmApi(context.api).send(conv.id, type: 'text', text: _inviteText);
      if (!mounted) return;
      Haptics.tap();
      setState(() {
        _sendingConversationIds.remove(conv.id);
        _sentConversationIds.add(conv.id);
      });
      showSnack(context, 'Đã gửi lời mời vào phòng cho ${conv.title}.');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _sendingConversationIds.remove(conv.id));
      if (await handleDecree147Error(context, e)) return;
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _sendingConversationIds.remove(conv.id));
      showSnack(context, 'Không gửi được lời mời qua tin nhắn.', isError: true);
    }
  }

  Future<void> _shareToSocialFeed() async {
    if (_postingFeed) return;
    setState(() => _postingFeed = true);
    try {
      await context.api.createPost(content: _inviteText, mood: 'chill');
      if (!mounted) return;
      Haptics.impact();
      Navigator.of(context).pop();
      AppNav.snack('Đã chia sẻ phòng Live lên Bảng tin.');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _postingFeed = false);
      if (await handleDecree147Error(context, e)) return;
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _postingFeed = false);
      showSnack(context, 'Không đăng được lên Bảng tin.', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final webUrl = _webUrl;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.ios_share_rounded, size: 18, color: DnkColors.gold),
                  const SizedBox(width: 8),
                  GoldText('Chia sẻ phòng Live', style: AppTheme.marcellus(13, color: DnkColors.gold)),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: DnkColors.surface2,
                  borderRadius: BorderRadius.circular(DnkRadius.md),
                  border: Border.all(color: DnkColors.gold.withValues(alpha: 0.28)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _c.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'DJ ${_c.djName} · ${_c.viewerCount} đang nghe',
                      style: const TextStyle(fontSize: 11.5, color: DnkColors.textSecondary),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      webUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: DnkColors.goldBright),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _ShareActionPill(
                      icon: Icons.link_rounded,
                      label: 'Chép liên kết',
                      gold: true,
                      onTap: _copyWebLink,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ShareActionPill(
                      icon: Icons.public_rounded,
                      label: _postingFeed ? 'Đang đăng…' : 'Bảng tin',
                      onTap: _postingFeed ? null : _shareToSocialFeed,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ShareActionPill(
                      icon: Icons.qr_code_rounded,
                      label: 'Mã phòng',
                      onTap: _copyDeepLink,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const Text(
                'MỜI BẠN BÈ QUA TIN NHẮN',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                  color: DnkColors.textTertiary,
                ),
              ),
              const SizedBox(height: 8),
              if (_loadingDms)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: DnkColors.gold),
                    ),
                  ),
                )
              else if (_conversations.isEmpty)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: DnkColors.surface2.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(DnkRadius.md),
                    border: Border.all(color: DnkColors.borderSoft),
                  ),
                  child: const Text(
                    'Chưa có cuộc trò chuyện gần đây. Hãy sao chép liên kết để mời bạn bè nhé!',
                    style: TextStyle(fontSize: 12, color: DnkColors.textTertiary),
                  ),
                )
              else
                for (final conv in _conversations)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: DnkAvatar(
                      imageUrl: conv.avatarUrl,
                      initials: conv.initials,
                      size: 36,
                    ),
                    title: Text(
                      conv.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    trailing: _sentConversationIds.contains(conv.id)
                        ? const Text(
                            'Đã gửi',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: DnkColors.success,
                            ),
                          )
                        : TextButton(
                            onPressed: _sendingConversationIds.contains(conv.id)
                                ? null
                                : () => _sendToDm(conv),
                            child: Text(
                              _sendingConversationIds.contains(conv.id) ? 'Đang gửi…' : 'Mời',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: DnkColors.goldBright,
                              ),
                            ),
                          ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShareActionPill extends StatelessWidget {
  const _ShareActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.gold = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool gold;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DnkRadius.md),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
          decoration: BoxDecoration(
            gradient: gold ? DnkColors.goldGradient : null,
            color: gold ? null : DnkColors.surface2,
            borderRadius: BorderRadius.circular(DnkRadius.md),
            border: Border.all(
              color: gold ? Colors.transparent : DnkColors.borderSoft,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 19,
                color: gold ? DnkColors.textOnGold : DnkColors.goldBright,
              ),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: gold ? DnkColors.textOnGold : DnkColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
