import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/delight.dart';
import '../../core/widgets/premium_list.dart';
import '../../core/widgets/skeletons.dart';
import '../common/dnk_ui.dart';
import '../common/motion.dart';
import 'dm_api.dart';
import 'dm_inbox_state.dart';
import 'dm_models.dart';

/// Create or manage a group conversation.
///
/// * When [conversation] is `null`: create a new group (`POST /conversations/groups`)
///   and pop with the freshly created [DmConversation].
/// * When [conversation] is provided: manage the existing group — rename
///   (`PATCH /conversations/:id`), add members (`POST /conversations/:id/members`),
///   remove members or leave (`DELETE /conversations/:id/members/:userId`) —
///   and refresh live on `conversation:update`.
class DmGroupPage extends StatefulWidget {
  const DmGroupPage({super.key, this.conversation});

  final DmConversation? conversation;

  bool get isManageMode => conversation != null;

  @override
  State<DmGroupPage> createState() => _DmGroupPageState();
}

class _DmGroupPageState extends State<DmGroupPage> {
  final TextEditingController _name = TextEditingController();
  final Set<String> _selected = <String>{};

  // Create-mode state
  List<DmConversation>? _candidates;
  String? _error;
  bool _loading = true;
  bool _creating = false;

  // Manage-mode state
  DmConversation? _group;
  bool _savingName = false;
  String? _removingUserId;
  bool _leaving = false;
  StreamSubscription<Map<String, dynamic>>? _updateSub;

  String get _myId => context.read<AuthState>().user?.id ?? '';

  @override
  void initState() {
    super.initState();
    if (widget.isManageMode) {
      _group = widget.conversation;
      _name.text = widget.conversation?.groupTitle ?? widget.conversation?.title ?? '';
      _loading = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _bindLiveUpdates();
        unawaited(_refreshGroup());
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadCandidates());
    }
  }

  @override
  void dispose() {
    unawaited(_updateSub?.cancel());
    _name.dispose();
    super.dispose();
  }

  void _bindLiveUpdates() {
    final groupId = _group?.id ?? widget.conversation?.id;
    if (groupId == null || groupId.isEmpty) return;
    _updateSub = context.sock.onMap('conversation:update').listen((payload) {
      if (!mounted) return;
      final raw = payload['conversation'];
      final map = raw is Map
          ? raw.map((key, value) => MapEntry('$key', value))
          : payload;
      if (map['id'] != groupId) return;
      final updated = DmConversation.parse(map, myId: _myId);
      setState(() {
        _group = updated;
        if (!_savingName && updated.groupTitle != null) {
          _name.text = updated.groupTitle!;
        }
      });
    });
  }

  Future<void> _refreshGroup() async {
    final groupId = _group?.id ?? widget.conversation?.id;
    if (groupId == null || groupId.isEmpty) return;
    try {
      final fresh = await DmApi(context.api).conversation(groupId, myId: _myId);
      if (!mounted) return;
      DmInboxState.instance?.applyConversationUpdate(fresh);
      setState(() {
        _group = fresh;
        if (!_savingName && fresh.groupTitle != null) {
          _name.text = fresh.groupTitle!;
        }
        _error = null;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.friendly);
    } catch (_) {
      // Keep the current group snapshot on transient offline error.
    }
  }

  // ------------------------------------------------------------------ create
  /// People you can add: everyone you already have a 1:1 conversation with.
  Future<void> _loadCandidates() async {
    final api = context.api;
    final myId = _myId;
    try {
      final conversations = await _fetchPeople(api, myId);
      if (!mounted) return;
      setState(() {
        _candidates = conversations;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is ApiException ? error.friendly : '$error';
      });
    }
  }

  Future<List<DmConversation>> _fetchPeople(dynamic api, String? myId) async {
    final json = await api.raw('GET', '/api/v1/conversations');
    final items = json['items'];
    final people = <String, DmConversation>{};
    if (items is List) {
      for (final item in items) {
        if (item is! Map) continue;
        final map = item.map((key, value) => MapEntry('$key', value));
        final conversation = DmConversation.parse(map, myId: myId);
        if (conversation.isGroup) continue;
        final other = conversation.otherUser;
        if (other == null) continue;
        people[other.id] = conversation;
      }
    }
    return people.values.toList(growable: false);
  }

  Future<void> _create() async {
    final title = _name.text.trim();
    if (title.isEmpty) {
      showSnack(context, 'Hãy đặt tên cho nhóm', isError: true);
      return;
    }
    if (_selected.isEmpty) {
      showSnack(context, 'Chọn ít nhất một người để thêm vào nhóm', isError: true);
      return;
    }
    Haptics.impact();
    setState(() => _creating = true);
    try {
      final conversation = await DmApi(context.api).createGroup(
        title: title,
        participantIds: _selected.toList(growable: false),
        myId: _myId,
      );
      if (!mounted) return;
      DmInboxState.instance?.applyConversationUpdate(conversation);
      Navigator.of(context).pop(conversation);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _creating = false);
      showSnack(context, error.friendly, isError: true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _creating = false);
      showSnack(
        context,
        'Không tạo được nhóm: ${ApiException.friendlyMessage(error)}',
        isError: true,
      );
    }
  }

  // ------------------------------------------------------------------ manage
  bool get _canManageGroup {
    final role = _group?.myRole ?? 'member';
    return role == 'owner' || role == 'admin';
  }

  Future<void> _renameGroup() async {
    final group = _group;
    if (group == null || _savingName) return;
    final title = _name.text.trim();
    if (title.isEmpty) {
      showSnack(context, 'Tên nhóm không được để trống.', isError: true);
      return;
    }
    if (title == (group.groupTitle ?? '').trim()) {
      showSnack(context, 'Tên nhóm chưa thay đổi.');
      return;
    }
    FocusScope.of(context).unfocus();
    Haptics.impact();
    setState(() => _savingName = true);
    try {
      final updated = await DmApi(context.api).updateGroup(
        group.id,
        title: title,
        myId: _myId,
      );
      if (!mounted) return;
      DmInboxState.instance?.applyConversationUpdate(updated);
      setState(() {
        _group = updated;
        _savingName = false;
      });
      SuccessBurst.show(context, message: 'Đã đổi tên nhóm');
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _savingName = false);
      showSnack(context, error.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _savingName = false);
      showSnack(context, 'Không đổi được tên nhóm lúc này.', isError: true);
    }
  }

  Future<void> _openAddMembersSheet() async {
    final group = _group;
    if (group == null) return;
    final existingIds = group.participants.map((u) => u.id).toSet();
    final updated = await DnkBottomSheet.show<DmConversation>(
      context,
      child: _AddGroupMembersSheet(
        conversationId: group.id,
        existingMemberIds: existingIds,
        myId: _myId,
      ),
    );
    if (updated != null && mounted) {
      DmInboxState.instance?.applyConversationUpdate(updated);
      setState(() => _group = updated);
      showSnack(context, 'Đã thêm thành viên vào nhóm.');
    }
  }

  Future<void> _removeMember(User member) async {
    final group = _group;
    if (group == null || _removingUserId != null) return;
    final confirmed = await confirmDialog(
      context,
      title: 'Xoá thành viên?',
      message: 'Xoá ${member.displayName} khỏi nhóm "${group.title}"?',
      confirmLabel: 'Xoá',
      destructive: true,
    );
    if (!confirmed || !mounted) return;

    Haptics.impact();
    setState(() => _removingUserId = member.id);
    try {
      final updated = await DmApi(context.api).removeGroupMember(
        group.id,
        member.id,
        myId: _myId,
      );
      if (!mounted) return;
      DmInboxState.instance?.applyConversationUpdate(updated);
      setState(() {
        _group = updated;
        _removingUserId = null;
      });
      showSnack(context, 'Đã xoá ${member.displayName} khỏi nhóm.');
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _removingUserId = null);
      showSnack(context, error.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _removingUserId = null);
      showSnack(context, 'Không xoá được thành viên lúc này.', isError: true);
    }
  }

  Future<void> _leaveGroup() async {
    final group = _group;
    final myId = _myId;
    if (group == null || myId.isEmpty || _leaving) return;
    final confirmed = await confirmDialog(
      context,
      title: 'Rời khỏi nhóm?',
      message:
          'Bạn sẽ không còn nhận tin nhắn mới từ nhóm "${group.title}" trừ khi được thêm lại.',
      confirmLabel: 'Rời nhóm',
      destructive: true,
    );
    if (!confirmed || !mounted) return;

    Haptics.heavy();
    setState(() => _leaving = true);
    try {
      await DmApi(context.api).removeGroupMember(
        group.id,
        myId,
        myId: myId,
      );
      if (!mounted) return;
      DmInboxState.instance?.removeConversation(group.id);
      showSnack(context, 'Bạn đã rời khỏi nhóm.');
      Navigator.of(context).pop(null);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _leaving = false);
      showSnack(context, error.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _leaving = false);
      showSnack(context, 'Không thể rời nhóm lúc này.', isError: true);
    }
  }

  static String _roleLabel(String role) => switch (role) {
    'owner' => 'Trưởng nhóm',
    'admin' => 'Quản trị nhóm',
    _ => 'Thành viên',
  };

  @override
  Widget build(BuildContext context) {
    if (widget.isManageMode) return _buildManageScaffold(context);
    return _buildCreateScaffold(context);
  }

  Widget _buildManageScaffold(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final group = _group!;
    final canManage = _canManageGroup;
    final myId = _myId;
    final participants = group.participants;

    return Scaffold(
      backgroundColor: palette.ink,
      appBar: AppBar(
        title: const Text('Quản lý nhóm'),
        actions: [
          if (canManage)
            IconButton(
              onPressed: _openAddMembersSheet,
              tooltip: 'Thêm thành viên',
              icon: const Icon(
                Icons.person_add_alt_1_rounded,
                color: DnkColors.goldBright,
              ),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        color: DnkColors.gold,
        backgroundColor: DnkColors.surface2,
        onRefresh: _refreshGroup,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: DnkColors.surface2,
                borderRadius: BorderRadius.circular(DnkRadius.lg),
                border: Border.all(color: DnkColors.borderSoft),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: DnkColors.gold.withValues(alpha: 0.14),
                          border: Border.all(
                            color: DnkColors.gold.withValues(alpha: 0.45),
                          ),
                        ),
                        child: const Icon(
                          Icons.groups_rounded,
                          color: DnkColors.goldBright,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              group.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: DnkColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${group.memberCount > 0 ? group.memberCount : participants.length} thành viên · ${_roleLabel(group.myRole)}',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: DnkColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (canManage) ...[
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _name,
                            maxLength: 60,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _renameGroup(),
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 14,
                              color: DnkColors.textPrimary,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Đổi tên nhóm',
                              counterText: '',
                              filled: true,
                              fillColor: palette.surface,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          height: 48,
                          child: ElevatedButton(
                            onPressed: _savingName ? null : _renameGroup,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: DnkColors.gold,
                              foregroundColor: DnkColors.textOnGold,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: _savingName
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: DnkColors.textOnGold,
                                    ),
                                  )
                                : const Text(
                                    'Lưu',
                                    style: TextStyle(fontWeight: FontWeight.w700),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text(
                  'THÀNH VIÊN (${participants.length})',
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                    color: DnkColors.textTertiary,
                  ),
                ),
                const Spacer(),
                if (canManage)
                  TextButton.icon(
                    onPressed: _openAddMembersSheet,
                    icon: const Icon(
                      Icons.person_add_alt_1_rounded,
                      size: 16,
                      color: DnkColors.goldBright,
                    ),
                    label: const Text(
                      'Thêm thành viên',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.goldBright,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            if (_error != null && participants.isEmpty)
              ErrorPane(error: _error!, onRetry: _refreshGroup)
            else
              Container(
                decoration: BoxDecoration(
                  color: DnkColors.surface2,
                  borderRadius: BorderRadius.circular(DnkRadius.md),
                  border: Border.all(color: DnkColors.borderSoft),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < participants.length; i++) ...[
                      if (i > 0) const PremiumDivider(indent: 66),
                      _memberRow(
                        context,
                        participants[i],
                        isSelf: participants[i].id == myId,
                        canRemove: canManage && participants[i].id != myId,
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 22),
            SecondaryButton(
              label: _leaving ? 'Đang rời nhóm…' : 'Rời nhóm',
              icon: Icons.exit_to_app_rounded,
              danger: true,
              onPressed: _leaving ? null : _leaveGroup,
            ),
          ],
        ),
      ),
    );
  }

  Widget _memberRow(
    BuildContext context,
    User member, {
    required bool isSelf,
    required bool canRemove,
  }) {
    final busy = _removingUserId == member.id;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: Row(
        children: [
          ArchThumb(
            imageUrl: member.avatarUrl == null
                ? null
                : context.api.absoluteUrl(member.avatarUrl),
            initials: member.initials,
            size: 40,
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
                        member.displayName,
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
                    if (isSelf) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: DnkColors.gold.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'Bạn',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.goldBright,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '@${member.username}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: DnkColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          if (canRemove)
            busy
                ? const Padding(
                    padding: EdgeInsets.all(8),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: DnkColors.danger,
                      ),
                    ),
                  )
                : IconButton(
                    onPressed: () => _removeMember(member),
                    tooltip: 'Xoá khỏi nhóm',
                    icon: const Icon(
                      Icons.person_remove_outlined,
                      size: 19,
                      color: DnkColors.danger,
                    ),
                  ),
        ],
      ),
    );
  }

  Widget _buildCreateScaffold(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final candidates = _candidates ?? const <DmConversation>[];

    return Scaffold(
      backgroundColor: palette.ink,
      appBar: AppBar(
        title: const Text('Tạo nhóm'),
        actions: [
          TextButton(
            onPressed: _creating ? null : _create,
            child: _creating
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text(
                    'Tạo',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontWeight: FontWeight.w700,
                      color: DnkColors.goldBright,
                    ),
                  ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: TextField(
              controller: _name,
              maxLength: 60,
              textInputAction: TextInputAction.done,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 15,
                color: DnkColors.textPrimary,
              ),
              decoration: InputDecoration(
                labelText: 'Tên nhóm',
                hintText: 'Ví dụ: Hội nghe sóng đêm',
                counterText: '',
                prefixIcon: const Icon(
                  Icons.groups_rounded,
                  color: DnkColors.goldBright,
                  size: 20,
                ),
                filled: true,
                fillColor: palette.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: [
                Text(
                  'Chọn thành viên',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                    color: DnkColors.textTertiary,
                  ),
                ),
                const Spacer(),
                if (_selected.isNotEmpty)
                  Text(
                    '${_selected.length} đã chọn',
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.goldBright,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const SkeletonList(rows: 6, leadingSize: 46)
                : _error != null
                ? ErrorPane(error: _error!, onRetry: _loadCandidates)
                : candidates.isEmpty
                ? _EmptyCandidates(onExplore: () => Navigator.of(context).pop())
                : ListView.separated(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: 30),
                    itemCount: candidates.length,
                    separatorBuilder: (_, _) =>
                        const PremiumDivider(indent: 70),
                    itemBuilder: (context, index) {
                      final conversation = candidates[index];
                      final user = conversation.otherUser;
                      if (user == null) return const SizedBox.shrink();
                      final selected = _selected.contains(user.id);
                      return FadeSlideIn(
                        index: index % 10,
                        child: PressableListRow(
                          onTap: () {
                            Haptics.tap();
                            setState(() {
                              if (selected) {
                                _selected.remove(user.id);
                              } else {
                                _selected.add(user.id);
                              }
                            });
                          },
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                          child: Row(
                            children: [
                              ArchThumb(
                                imageUrl: user.avatarUrl == null
                                    ? null
                                    : context.api.absoluteUrl(user.avatarUrl),
                                initials: user.initials,
                                size: 42,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  user.displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'BeVietnamPro',
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: DnkColors.textPrimary,
                                  ),
                                ),
                              ),
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: selected
                                      ? DnkColors.goldBright
                                      : Colors.transparent,
                                  border: Border.all(
                                    color: selected
                                        ? DnkColors.goldBright
                                        : DnkColors.textTertiary.withValues(
                                            alpha: 0.4,
                                          ),
                                    width: 1.6,
                                  ),
                                ),
                                child: selected
                                    ? Icon(
                                        Icons.check_rounded,
                                        size: 14,
                                        color: palette.ink,
                                      )
                                    : null,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _AddGroupMembersSheet extends StatefulWidget {
  const _AddGroupMembersSheet({
    required this.conversationId,
    required this.existingMemberIds,
    required this.myId,
  });

  final String conversationId;
  final Set<String> existingMemberIds;
  final String myId;

  @override
  State<_AddGroupMembersSheet> createState() => _AddGroupMembersSheetState();
}

class _AddGroupMembersSheetState extends State<_AddGroupMembersSheet> {
  final TextEditingController _search = TextEditingController();
  final Set<String> _picked = <String>{};
  List<User> _contacts = const [];
  List<User> _searchResults = const [];
  bool _loading = true;
  bool _searching = false;
  bool _submitting = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadContacts());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadContacts() async {
    try {
      final list = await DmApi(context.api).conversations(myId: widget.myId);
      final map = <String, User>{};
      for (final c in list) {
        if (c.isGroup) continue;
        final other = c.otherUser;
        if (other == null || widget.existingMemberIds.contains(other.id)) {
          continue;
        }
        map[other.id] = other;
      }
      if (!mounted) return;
      setState(() {
        _contacts = map.values.toList(growable: false);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  void _onSearchChanged(String raw) {
    _debounce?.cancel();
    final q = raw.trim();
    if (q.isEmpty) {
      setState(() {
        _searchResults = const [];
        _searching = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 280), () async {
      if (!mounted) return;
      setState(() => _searching = true);
      try {
        final users = await context.api.searchUsers(q, limit: 20);
        if (!mounted) return;
        setState(() {
          _searchResults = users
              .where(
                (u) =>
                    u.id != widget.myId &&
                    !widget.existingMemberIds.contains(u.id),
              )
              .toList(growable: false);
          _searching = false;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() => _searching = false);
      }
    });
  }

  Future<void> _submit() async {
    if (_submitting || _picked.isEmpty) return;
    Haptics.impact();
    setState(() => _submitting = true);
    try {
      final updated = await DmApi(context.api).addGroupMembers(
        widget.conversationId,
        _picked.toList(growable: false),
        myId: widget.myId,
      );
      if (!mounted) return;
      Navigator.of(context).pop(updated);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showSnack(context, error.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showSnack(context, 'Không thể thêm thành viên lúc này.', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim();
    final candidates = query.isEmpty ? _contacts : _searchResults;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.78,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          DnkSpacing.lg,
          DnkSpacing.sm,
          DnkSpacing.lg,
          DnkSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.person_add_alt_1_rounded,
                  size: 19,
                  color: DnkColors.gold,
                ),
                const SizedBox(width: 9),
                const Expanded(
                  child: Text(
                    'Thêm thành viên',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 19),
                ),
              ],
            ),
            const SizedBox(height: 8),
            DnkTextField(
              controller: _search,
              label: 'Tìm người dùng theo tên hoặc @username',
              icon: Icons.search_rounded,
              onChanged: _onSearchChanged,
            ),
            const SizedBox(height: 10),
            Flexible(
              child: _loading || _searching
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: CircularProgressIndicator(color: DnkColors.gold),
                      ),
                    )
                  : candidates.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          query.isEmpty
                              ? 'Nhập tên hoặc @username để tìm người thêm vào nhóm.'
                              : 'Không tìm thấy người dùng phù hợp.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12,
                            color: DnkColors.textTertiary,
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: candidates.length,
                      separatorBuilder: (_, _) =>
                          const PremiumDivider(indent: 58),
                      itemBuilder: (context, index) {
                        final user = candidates[index];
                        final selected = _picked.contains(user.id);
                        return InkWell(
                          onTap: () {
                            Haptics.tap();
                            setState(() {
                              if (selected) {
                                _picked.remove(user.id);
                              } else {
                                _picked.add(user.id);
                              }
                            });
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                ArchThumb(
                                  imageUrl: user.avatarUrl == null
                                      ? null
                                      : context.api.absoluteUrl(user.avatarUrl),
                                  initials: user.initials,
                                  size: 38,
                                ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        user.displayName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontFamily: 'BeVietnamPro',
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: DnkColors.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        '@${user.username}',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: DnkColors.textTertiary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  selected
                                      ? Icons.check_circle_rounded
                                      : Icons.radio_button_unchecked_rounded,
                                  size: 21,
                                  color: selected
                                      ? DnkColors.goldBright
                                      : DnkColors.textTertiary,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 12),
            PrimaryButton(
              label: _picked.isEmpty
                  ? 'Chọn người để thêm'
                  : 'Thêm ${_picked.length} thành viên',
              loading: _submitting,
              onPressed: _picked.isEmpty ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyCandidates extends StatelessWidget {
  const _EmptyCandidates({required this.onExplore});

  final VoidCallback onExplore;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      children: [
        const SizedBox(height: 50),
        EmptyState(
          icon: Icons.person_add_alt_1_rounded,
          title: 'Chưa có ai để thêm',
          message:
              'Hãy nhắn tin riêng với một vài người trước — sau đó bạn có thể '
              'gộp họ vào một nhóm.',
          actionLabel: 'Đóng',
          onAction: onExplore,
        ),
      ],
    );
  }
}
