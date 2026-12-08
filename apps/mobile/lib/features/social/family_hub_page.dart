import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/router/routes.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../common/dnk_ui.dart';
import '../vip/vip_badge.dart';
import 'family_emblems.dart';

/// Shared 30-emblem luxury selector grid used when creating or editing a Gia tộc.
class FamilyEmblemPickerGrid extends StatelessWidget {
  const FamilyEmblemPickerGrid({
    super.key,
    required this.selectedId,
    required this.onSelect,
  });

  final String selectedId;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final current = FamilyEmblems.byId(selectedId);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: DnkColors.surface2,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: current.primary.withValues(alpha: 0.45),
            ),
          ),
          child: Row(
            children: [
              FamilyEmblemBadge(emblemId: current.id, size: 54),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      current.name,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Ấn ký hiệu ${current.motifIndex + 1}/30 · Biểu tượng độc bản của Gia tộc',
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 11.5,
                        color: DnkColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 5,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 0.92,
          ),
          itemCount: FamilyEmblems.all.length,
          itemBuilder: (_, idx) {
            final spec = FamilyEmblems.all[idx];
            final selected = spec.id == selectedId;
            return InkWell(
              key: ValueKey('family-emblem-${spec.id}'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => onSelect(spec.id),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: selected
                      ? spec.primary.withValues(alpha: 0.16)
                      : DnkColors.surface2,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selected ? spec.primary : DnkColors.borderSoft,
                    width: selected ? 1.8 : 1.0,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FamilyEmblemBadge(
                      emblemId: spec.id,
                      size: 38,
                      showGlow: selected,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${idx + 1}',
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 9.5,
                        fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                        color: selected ? spec.highlight : DnkColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Dedicated Facebook-Group-style Gia tộc (Family) Hub:
///  * Tab 1 (`Trò chuyện`): members-only realtime group chat.
///  * Tab 2 (`Thành viên`): member roster, invite search, promote/demote managers (max 10), kick.
///  * Tab 3 (`Thông tin`): emblem, name, member count, signature motto (Owner-only edit), Leave / Delete.
class FamilyHubPage extends StatefulWidget {
  const FamilyHubPage({
    super.key,
    required this.teamId,
    this.initialName,
    this.initialEmblemId,
  });

  final String teamId;
  final String? initialName;
  final String? initialEmblemId;

  @override
  State<FamilyHubPage> createState() => _FamilyHubPageState();
}

class _FamilyHubPageState extends State<FamilyHubPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  final TextEditingController _msgCtrl = TextEditingController();
  final ScrollController _chatScroll = ScrollController();

  bool _loading = true;
  Object? _error;
  bool _loadingMsgs = false;
  bool _sending = false;
  bool _busyAction = false;
  bool _joinedSocket = false;

  Map<String, dynamic>? _detail;
  List<Map<String, dynamic>> _messages = const <Map<String, dynamic>>[];

  final List<StreamSubscription<dynamic>> _subs = <StreamSubscription<dynamic>>[];

  String get _myUserId => context.read<AuthState>().user?.id ?? '';

  bool get _isMember => _detail?['isMember'] == true;
  bool get _canEditInfo => _detail?['canEditInfo'] == true;
  bool get _canManageMembers => _detail?['canManageMembers'] == true;
  bool get _canPromoteManagers => _detail?['canPromoteManagers'] == true;
  bool get _canDeleteFamily => _detail?['canDeleteFamily'] == true;
  String get _myRole => '${_detail?['myRole'] ?? ''}';
  int get _memberCount => (_detail?['memberCount'] as num?)?.toInt() ?? 0;
  int get _managerCount => (_detail?['managerCount'] as num?)?.toInt() ?? 0;
  int get _maxManagers => (_detail?['maxManagers'] as num?)?.toInt() ?? 10;

  List<Map<String, dynamic>> get _members {
    final raw = _detail?['members'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map((m) => m.map((k, v) => MapEntry('$k', v)))
        .toList();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _wireSockets();
      _loadDetail(loadMessages: true);
    });
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    if (_joinedSocket) {
      try {
        context.sock.emit('team:leave', {'teamId': widget.teamId});
      } catch (_) {}
    }
    _tabs.dispose();
    _msgCtrl.dispose();
    _chatScroll.dispose();
    super.dispose();
  }

  void _wireSockets() {
    final sock = context.sock;
    _subs.add(
      sock.authenticated.listen((_) {
        if (!mounted || !_isMember) return;
        _joinSocketChannel();
      }),
    );
    _subs.add(
      sock.onMap('team:message').listen((msg) {
        if (!mounted || '${msg['teamId'] ?? ''}' != widget.teamId) return;
        final id = '${msg['id'] ?? ''}';
        if (id.isNotEmpty && _messages.any((m) => '${m['id'] ?? ''}' == id)) {
          return;
        }
        setState(() {
          _messages = <Map<String, dynamic>>[msg, ..._messages];
        });
      }),
    );
    _subs.add(
      sock.onMap('team:updated').listen((data) {
        if (!mounted || '${data['id'] ?? ''}' != widget.teamId) return;
        if (_detail == null) return;
        setState(() {
          _detail = <String, dynamic>{
            ..._detail!,
            if (data['name'] != null) 'name': data['name'],
            if (data['emblemId'] != null) 'emblemId': data['emblemId'],
            if (data['motto'] != null) 'motto': data['motto'],
          };
        });
      }),
    );
    for (final ev in const [
      'team:member_joined',
      'team:member_left',
      'team:member_updated',
    ]) {
      _subs.add(
        sock.onMap(ev).listen((data) {
          if (!mounted || '${data['teamId'] ?? ''}' != widget.teamId) return;
          _loadDetail(loadMessages: false, silent: true);
        }),
      );
    }
    _subs.add(
      sock.onMap('team:member_kicked').listen((data) {
        if (!mounted || '${data['teamId'] ?? ''}' != widget.teamId) return;
        final kickedId = '${data['userId'] ?? ''}';
        if (kickedId == _myUserId) {
          _joinedSocket = false;
          showSnack(context, 'Bạn đã bị mời rời khỏi Gia tộc này', isError: true);
          _loadDetail(loadMessages: false, silent: true);
        } else {
          _loadDetail(loadMessages: false, silent: true);
        }
      }),
    );
    _subs.add(
      sock.onMap('team:deleted').listen((data) {
        if (!mounted || '${data['teamId'] ?? ''}' != widget.teamId) return;
        _joinedSocket = false;
        showSnack(context, 'Gia tộc đã được Chủ Gia tộc giải tán');
        Navigator.of(context).pop(true);
      }),
    );
  }

  void _joinSocketChannel() {
    _joinedSocket = true;
    context.sock.emitReliable('team:join', {'teamId': widget.teamId});
  }

  Future<void> _loadDetail({bool loadMessages = false, bool silent = false}) async {
    if (!mounted) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final raw = await context.api.raw('GET', '/api/v1/v6/teams/${widget.teamId}');
      if (!mounted) return;
      final isMemberNow = raw['isMember'] == true;
      setState(() {
        _detail = raw;
        _loading = false;
        _error = null;
        if (!isMemberNow) {
          _messages = const <Map<String, dynamic>>[];
        }
      });
      if (isMemberNow) {
        _joinSocketChannel();
        if (loadMessages) {
          await _loadMessages();
        }
      }
    } catch (e) {
      if (!mounted) return;
      if (!silent) {
        setState(() {
          _loading = false;
          _error = e;
        });
      }
    }
  }

  Future<void> _loadMessages() async {
    if (!mounted || !_isMember) return;
    setState(() => _loadingMsgs = true);
    try {
      final raw = await context.api.raw(
        'GET',
        '/api/v1/v6/teams/${widget.teamId}/messages',
        query: const <String, dynamic>{'limit': 50},
      );
      if (!mounted) return;
      final list = (raw['items'] is List)
          ? (raw['items'] as List)
              .whereType<Map<dynamic, dynamic>>()
              .map((m) => m.map((k, v) => MapEntry('$k', v)))
              .toList()
          : const <Map<String, dynamic>>[];
      setState(() {
        _messages = list;
        _loadingMsgs = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMsgs = false);
    }
  }

  Future<void> _sendMessage() async {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty || _sending || !_isMember) return;
    setState(() => _sending = true);
    try {
      final sent = await context.api.raw(
        'POST',
        '/api/v1/v6/teams/${widget.teamId}/messages',
        body: <String, dynamic>{'content': text},
      );
      if (!mounted) return;
      _msgCtrl.clear();
      final sentId = '${sent['id'] ?? ''}';
      if (sentId.isNotEmpty && !_messages.any((m) => '${m['id'] ?? ''}' == sentId)) {
        setState(() {
          _messages = <Map<String, dynamic>>[sent, ..._messages];
        });
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _joinFamily() async {
    if (_busyAction) return;
    setState(() => _busyAction = true);
    try {
      await context.api.raw('POST', '/api/v1/v6/teams/${widget.teamId}/join');
      if (!mounted) return;
      showSnack(context, 'Chào mừng bạn đã gia nhập Gia tộc!');
      await _loadDetail(loadMessages: true, silent: true);
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _leaveFamily() async {
    final ok = await confirmDialog(
      context,
      title: 'Thoát Gia tộc?',
      message: 'Bạn sẽ không còn xem được phòng chat và danh sách thành viên của Gia tộc này.',
      confirmLabel: 'Thoát Gia tộc',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busyAction = true);
    try {
      await context.api.raw('POST', '/api/v1/v6/teams/${widget.teamId}/leave');
      if (!mounted) return;
      _joinedSocket = false;
      showSnack(context, 'Bạn đã thoát khỏi Gia tộc');
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _deleteFamily() async {
    final name = '${_detail?['name'] ?? 'Gia tộc'}';
    final ok = await confirmDialog(
      context,
      title: 'Xóa vĩnh viễn Gia tộc?',
      message: 'Giải tán "$name" sẽ xóa toàn bộ tin nhắn nhóm và gỡ tất cả thành viên. Hành động này không thể hoàn tác.',
      confirmLabel: 'Xóa Gia tộc',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busyAction = true);
    try {
      await context.api.raw('DELETE', '/api/v1/v6/teams/${widget.teamId}');
      if (!mounted) return;
      _joinedSocket = false;
      showSnack(context, 'Đã xóa Gia tộc thành công');
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _setRole(String userId, String displayName, String role) async {
    try {
      await context.api.raw(
        'POST',
        '/api/v1/v6/teams/${widget.teamId}/members/$userId/role',
        body: <String, dynamic>{'role': role},
      );
      if (!mounted) return;
      showSnack(
        context,
        role == 'manager'
            ? 'Đã phong $displayName làm Quản lý Gia tộc'
            : 'Đã gỡ chức Quản lý của $displayName',
      );
      await _loadDetail(loadMessages: false, silent: true);
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    }
  }

  Future<void> _kickMember(String userId, String displayName) async {
    final ok = await confirmDialog(
      context,
      title: 'Mời $displayName rời Gia tộc?',
      message: '$displayName sẽ bị gỡ khỏi Gia tộc và không thể xem trò chuyện nhóm nữa.',
      confirmLabel: 'Mời rời',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await context.api.raw(
        'DELETE',
        '/api/v1/v6/teams/${widget.teamId}/members/$userId',
      );
      if (!mounted) return;
      showSnack(context, 'Đã gỡ $displayName khỏi Gia tộc');
      await _loadDetail(loadMessages: false, silent: true);
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    }
  }

  Future<void> _openEditInfoSheet() async {
    if (!_canEditInfo || _detail == null) return;
    final nameCtrl = TextEditingController(text: '${_detail?['name'] ?? ''}');
    final mottoCtrl = TextEditingController(text: '${_detail?['motto'] ?? ''}');
    String selectedEmblem = '${_detail?['emblemId'] ?? FamilyEmblems.all.first.id}';
    bool saving = false;

    final updated = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: DnkColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              14,
              16,
              MediaQuery.of(ctx).viewInsets.bottom + 18,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: DnkColors.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Chỉnh sửa thông tin Gia tộc',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Chỉ Chủ Gia tộc mới có quyền thay đổi tên, câu nói đặc trưng và ấn ký hiệu.',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12,
                      color: DnkColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: nameCtrl,
                    maxLength: 48,
                    decoration: const InputDecoration(
                      labelText: 'Tên Gia tộc',
                      hintText: 'Nhập tên Gia tộc...',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: mottoCtrl,
                    maxLength: 200,
                    maxLines: 3,
                    minLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Câu nói đặc trưng của Gia tộc',
                      hintText: 'VD: Một lần vào nhà, trọn đời bên nhau...',
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Chọn ấn ký hiệu riêng (30 mẫu)',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.goldBright,
                    ),
                  ),
                  const SizedBox(height: 8),
                  FamilyEmblemPickerGrid(
                    selectedId: selectedEmblem,
                    onSelect: (id) => setModalState(() => selectedEmblem = id),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: saving
                        ? null
                        : () async {
                            final name = nameCtrl.text.trim();
                            if (name.length < 2) {
                              showSnack(ctx, 'Tên Gia tộc cần ít nhất 2 ký tự', isError: true);
                              return;
                            }
                            setModalState(() => saving = true);
                            try {
                              await context.api.raw(
                                'PATCH',
                                '/api/v1/v6/teams/${widget.teamId}',
                                body: <String, dynamic>{
                                  'name': name,
                                  'motto': mottoCtrl.text.trim(),
                                  'emblemId': selectedEmblem,
                                },
                              );
                              if (ctx.mounted) Navigator.of(ctx).pop(true);
                            } on ApiException catch (e) {
                              setModalState(() => saving = false);
                              if (ctx.mounted) showSnack(ctx, e.friendly, isError: true);
                            }
                          },
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(saving ? 'Đang lưu...' : 'Lưu thông tin Gia tộc'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    nameCtrl.dispose();
    mottoCtrl.dispose();
    if (updated == true && mounted) {
      showSnack(context, 'Đã cập nhật thông tin Gia tộc');
      await _loadDetail(loadMessages: false, silent: true);
    }
  }

  Future<void> _openInviteSheet() async {
    if (!_canManageMembers) return;
    final searchCtrl = TextEditingController();
    List<User> results = const <User>[];
    bool searching = false;
    final invitedIds = <String>{};
    final existingMemberIds = _members.map((m) => '${m['userId'] ?? ''}').toSet();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: DnkColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> runSearch(String q) async {
            final clean = q.trim();
            if (clean.isEmpty) {
              setModalState(() {
                results = const <User>[];
                searching = false;
              });
              return;
            }
            setModalState(() => searching = true);
            try {
              final users = await context.api.searchUsers(clean, limit: 15);
              if (!ctx.mounted) return;
              setModalState(() {
                results = users;
                searching = false;
              });
            } catch (_) {
              if (!ctx.mounted) return;
              setModalState(() => searching = false);
            }
          }

          Future<void> inviteUser({String? userId, String? username, required String label}) async {
            try {
              await context.api.raw(
                'POST',
                '/api/v1/v6/teams/${widget.teamId}/invites',
                body: <String, dynamic>{
                  'userId': ?userId,
                  'username': ?username,
                },
              );
              if (!ctx.mounted) return;
              setModalState(() {
                if (userId != null) invitedIds.add(userId);
              });
              showSnack(ctx, 'Đã gửi lời mời Gia tộc tới $label');
            } on ApiException catch (e) {
              if (!ctx.mounted) return;
              showSnack(ctx, e.friendly, isError: true);
            }
          }

          return SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                14,
                16,
                MediaQuery.of(ctx).viewInsets.bottom + 18,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.76,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: DnkColors.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Mời tham gia Gia tộc',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Tìm theo tên hiển thị hoặc nhập @username để gửi lời mời trực tiếp.',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 12,
                        color: DnkColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: searchCtrl,
                            textInputAction: TextInputAction.search,
                            onChanged: (v) {
                              if (v.trim().length >= 2) runSearch(v);
                            },
                            onSubmitted: runSearch,
                            decoration: InputDecoration(
                              hintText: 'Tìm tên hoặc @username...',
                              prefixIcon: const Icon(Icons.search_rounded, size: 19),
                              isDense: true,
                              filled: true,
                              fillColor: DnkColors.surface2,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(color: DnkColors.borderSoft),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () {
                            final raw = searchCtrl.text.trim();
                            if (raw.isEmpty) return;
                            if (results.isEmpty) {
                              inviteUser(username: raw.replaceFirst('@', ''), label: raw);
                            } else {
                              runSearch(raw);
                            }
                          },
                          child: const Text('Tìm'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (searching)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 20),
                        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                      )
                    else if (results.isEmpty && searchCtrl.text.trim().isNotEmpty)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const CircleAvatar(
                          backgroundColor: DnkColors.surface2,
                          child: Icon(Icons.person_add_alt_1_rounded, color: DnkColors.goldBright),
                        ),
                        title: Text(
                          'Mời trực tiếp @${searchCtrl.text.trim().replaceFirst('@', '')}',
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                        ),
                        trailing: ElevatedButton(
                          onPressed: () => inviteUser(
                            username: searchCtrl.text.trim().replaceFirst('@', ''),
                            label: searchCtrl.text.trim(),
                          ),
                          child: const Text('Gửi mời'),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: results.length,
                          separatorBuilder: (_, _) => const Divider(height: 1, color: DnkColors.borderSoft),
                          itemBuilder: (_, idx) {
                            final u = results[idx];
                            final alreadyIn = existingMemberIds.contains(u.id);
                            final invited = invitedIds.contains(u.id);
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(vertical: 2),
                              leading: DnkAvatar(
                                imageUrl: context.api.absoluteUrl(u.avatarUrl),
                                initials: u.initials,
                                size: 40,
                              ),
                              title: Text(
                                u.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'BeVietnamPro',
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                '@${u.username}',
                                style: const TextStyle(
                                  fontFamily: 'BeVietnamPro',
                                  fontSize: 11.5,
                                  color: DnkColors.textTertiary,
                                ),
                              ),
                              trailing: alreadyIn
                                  ? const Text(
                                      'Đã ở trong tộc',
                                      style: TextStyle(fontSize: 11.5, color: DnkColors.textTertiary),
                                    )
                                  : invited
                                      ? const Chip(
                                          label: Text('Đã mời', style: TextStyle(fontSize: 11)),
                                          visualDensity: VisualDensity.compact,
                                        )
                                      : ElevatedButton(
                                          onPressed: () => inviteUser(
                                            userId: u.id,
                                            label: u.displayName,
                                          ),
                                          child: const Text('Mời'),
                                        ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    searchCtrl.dispose();
  }

  void _openUserProfile(String userId) {
    if (userId.isEmpty) return;
    Navigator.of(context).pushNamed(Routes.userProfile, arguments: userId);
  }

  @override
  Widget build(BuildContext context) {
    final name = '${_detail?['name'] ?? widget.initialName ?? 'Gia tộc'}';
    final emblemId = '${_detail?['emblemId'] ?? widget.initialEmblemId ?? 'phoenix_gold'}';
    final motto = '${_detail?['motto'] ?? ''}'.trim();

    return Scaffold(
      backgroundColor: DnkColors.ink,
      appBar: AppBar(
        backgroundColor: DnkColors.ink,
        titleSpacing: 0,
        title: Row(
          children: [
            FamilyEmblemBadge(emblemId: emblemId, size: 34, showGlow: false),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                  Text(
                    _detail == null
                        ? 'Đang tải...'
                        : '$_memberCount thành viên · $_managerCount/$_maxManagers Quản lý',
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 11,
                      color: DnkColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (_canManageMembers)
            IconButton(
              tooltip: 'Mời tham gia Gia tộc',
              icon: const Icon(Icons.person_add_alt_1_rounded, color: DnkColors.goldBright),
              onPressed: _openInviteSheet,
            ),
          if (_canEditInfo)
            IconButton(
              tooltip: 'Chỉnh sửa thông tin Gia tộc',
              icon: const Icon(Icons.edit_rounded, color: DnkColors.goldBright),
              onPressed: _openEditInfoSheet,
            ),
        ],
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: DnkColors.goldBright,
          labelColor: DnkColors.goldBright,
          unselectedLabelColor: DnkColors.textSecondary,
          labelStyle: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
          tabs: [
            const Tab(text: 'Trò chuyện'),
            Tab(text: 'Thành viên (${_detail != null ? _memberCount : '...'})'),
            const Tab(text: 'Thông tin'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorPane(error: _error!, onRetry: () => _loadDetail(loadMessages: true))
              : TabBarView(
                  controller: _tabs,
                  children: [
                    _buildChatTab(),
                    _buildMembersTab(),
                    _buildInfoTab(name: name, emblemId: emblemId, motto: motto),
                  ],
                ),
    );
  }

  // ------------------------------------------------------------------ Tab 1: Chat
  Widget _buildChatTab() {
    if (!_isMember) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline_rounded, size: 48, color: DnkColors.goldBright),
              const SizedBox(height: 12),
              const Text(
                'Kênh trò chuyện riêng của Gia tộc',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: DnkColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Chỉ các thành viên trong Gia tộc mới nhìn thấy và trò chuyện tại đây.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 13,
                  color: DnkColors.textSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _busyAction ? null : _joinFamily,
                icon: const Icon(Icons.group_add_rounded, size: 18),
                label: const Text('Gia nhập Gia tộc ngay'),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Expanded(
          child: _loadingMsgs && _messages.isEmpty
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : _messages.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Chưa có tin nhắn nào.\nHãy gửi lời chào đầu tiên đến cả Gia tộc!',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 13.5,
                            color: DnkColors.textSecondary,
                            height: 1.5,
                          ),
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _chatScroll,
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                      itemCount: _messages.length,
                      itemBuilder: (_, idx) => _buildMessageRow(_messages[idx]),
                    ),
        ),
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            decoration: const BoxDecoration(
              color: DnkColors.surface,
              border: Border(top: BorderSide(color: DnkColors.borderSoft)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('family-chat-input'),
                    controller: _msgCtrl,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _sendMessage(),
                    maxLength: 1000,
                    maxLines: 3,
                    minLines: 1,
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: 'Nhắn tin tới các thành viên Gia tộc...',
                      hintStyle: const TextStyle(fontSize: 13, color: DnkColors.textTertiary),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      filled: true,
                      fillColor: DnkColors.surface2,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: const BorderSide(color: DnkColors.borderSoft),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: const BorderSide(color: DnkColors.borderSoft),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  key: const ValueKey('family-chat-send'),
                  onPressed: _sending ? null : _sendMessage,
                  style: IconButton.styleFrom(
                    backgroundColor: DnkColors.gold,
                    foregroundColor: DnkColors.textOnGold,
                  ),
                  icon: _sending
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded, size: 19),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMessageRow(Map<String, dynamic> msg) {
    final type = '${msg['type'] ?? 'text'}';
    final content = '${msg['content'] ?? ''}';
    final createdAt = (msg['createdAt'] as num?)?.toInt();

    if (type == 'system') {
      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: DnkColors.surface2.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: DnkColors.borderSoft),
          ),
          child: Text(
            content,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 11.5,
              color: DnkColors.textSecondary,
            ),
          ),
        ),
      );
    }

    final senderId = '${msg['senderId'] ?? ''}';
    final isMe = senderId == _myUserId;
    final sender = msg['sender'] is Map ? Map<String, dynamic>.from(msg['sender'] as Map) : const <String, dynamic>{};
    final displayName = '${sender['displayName'] ?? sender['username'] ?? 'Thành viên'}';
    final avatarUrl = sender['avatarUrl']?.toString();
    final vipTier = (sender['vipTier'] as num?)?.toInt() ?? 0;
    final senderRole = '${msg['senderRole'] ?? ''}';
    final initials = displayName.isNotEmpty ? displayName[0].toUpperCase() : '?';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          if (!isMe) ...[
            GestureDetector(
              onTap: () => _openUserProfile(senderId),
              child: VipAvatarRing(
                level: vipTier,
                child: DnkAvatar(
                  imageUrl: context.api.absoluteUrl(avatarUrl),
                  initials: initials,
                  size: 34,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                if (!isMe)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Wrap(
                      spacing: 5,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          displayName,
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                        if (senderRole == 'leader' || senderRole == 'manager')
                          _RolePill(role: senderRole),
                        if (vipTier > 0) VipBadge(level: vipTier, compact: true),
                      ],
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isMe ? DnkColors.gold.withValues(alpha: 0.22) : DnkColors.surface2,
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(14),
                      topRight: const Radius.circular(14),
                      bottomLeft: Radius.circular(isMe ? 14 : 4),
                      bottomRight: Radius.circular(isMe ? 4 : 14),
                    ),
                    border: Border.all(
                      color: isMe
                          ? DnkColors.gold.withValues(alpha: 0.45)
                          : DnkColors.borderSoft,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        content,
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 13.5,
                          height: 1.4,
                          color: DnkColors.textPrimary,
                        ),
                      ),
                      if (createdAt != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          timeAgo(DateTime.fromMillisecondsSinceEpoch(createdAt)),
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 10,
                            color: DnkColors.textTertiary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ Tab 2: Members
  Widget _buildMembersTab() {
    final members = _members;
    return RefreshIndicator(
      onRefresh: () => _loadDetail(loadMessages: false, silent: true),
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: DnkColors.surface2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: DnkColors.borderSoft),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$_memberCount thành viên',
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: DnkColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Ban Quản lý: $_managerCount / $_maxManagers người',
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 12,
                          color: DnkColors.goldBright,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_canManageMembers)
                  ElevatedButton.icon(
                    key: const ValueKey('family-invite-btn'),
                    onPressed: _openInviteSheet,
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
                    label: const Text('Mời'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          for (final m in members) _buildMemberTile(m),
        ],
      ),
    );
  }

  Widget _buildMemberTile(Map<String, dynamic> m) {
    final uid = '${m['userId'] ?? ''}';
    final displayName = '${m['displayName'] ?? m['username'] ?? 'Thành viên'}';
    final username = '${m['username'] ?? ''}';
    final avatarUrl = m['avatarUrl']?.toString();
    final vipTier = (m['vipTier'] as num?)?.toInt() ?? 0;
    final role = '${m['role'] ?? 'member'}';
    final online = m['online'] == true;
    final rawLastSeen = m['lastSeenAt'];
    DateTime? lastSeenAt;
    if (rawLastSeen is String && rawLastSeen.trim().isNotEmpty) {
      lastSeenAt = DateTime.tryParse(rawLastSeen.trim());
    } else if (rawLastSeen is num && rawLastSeen.toInt() > 0) {
      lastSeenAt = DateTime.fromMillisecondsSinceEpoch(rawLastSeen.toInt());
    }
    final activityLabel = formatExactLastActive(lastSeenAt, isOnline: online);
    final isSelf = uid == _myUserId;

    final canPromote = _canPromoteManagers && !isSelf && role == 'member';
    final canDemote = _canPromoteManagers && !isSelf && role == 'manager';
    final canKick = !isSelf &&
        role != 'leader' &&
        (_canPromoteManagers || (_myRole == 'manager' && role == 'member'));

    return Card(
      color: DnkColors.surface2,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: DnkColors.borderSoft),
      ),
      child: ListTile(
        onTap: () => _openUserProfile(uid),
        leading: Stack(
          clipBehavior: Clip.none,
          children: [
            VipAvatarRing(
              level: vipTier,
              child: DnkAvatar(
                imageUrl: context.api.absoluteUrl(avatarUrl),
                initials: displayName.isNotEmpty ? displayName[0].toUpperCase() : '?',
                size: 42,
              ),
            ),
            if (online)
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    color: DnkColors.success,
                    shape: BoxShape.circle,
                    border: Border.all(color: DnkColors.surface2, width: 2),
                  ),
                ),
              ),
          ],
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(
                displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: DnkColors.textPrimary,
                ),
              ),
            ),
            if (vipTier > 0) ...[
              const SizedBox(width: 6),
              VipBadge(level: vipTier, compact: true),
            ],
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  _RolePill(role: role),
                  if (username.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        '@$username',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 11.5,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (activityLabel.isNotEmpty) ...[
                const SizedBox(height: 3),
                Row(
                  children: [
                    if (online)
                      Container(
                        width: 6,
                        height: 6,
                        margin: const EdgeInsets.only(right: 5),
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: DnkColors.jade,
                        ),
                      )
                    else
                      const Padding(
                        padding: EdgeInsets.only(right: 4),
                        child: Icon(
                          Icons.schedule_rounded,
                          size: 11,
                          color: DnkColors.textTertiary,
                        ),
                      ),
                    Flexible(
                      child: Text(
                        activityLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10.8,
                          fontWeight: online ? FontWeight.w600 : FontWeight.w500,
                          color: online ? DnkColors.jade : DnkColors.textTertiary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        trailing: (canPromote || canDemote || canKick)
            ? PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert_rounded, color: DnkColors.textSecondary),
                color: DnkColors.surface3,
                onSelected: (action) {
                  if (action == 'promote') {
                    if (_managerCount >= _maxManagers) {
                      showSnack(
                        context,
                        'Gia tộc đã đủ tối đa $_maxManagers Quản lý',
                        isError: true,
                      );
                      return;
                    }
                    _setRole(uid, displayName, 'manager');
                  } else if (action == 'demote') {
                    _setRole(uid, displayName, 'member');
                  } else if (action == 'kick') {
                    _kickMember(uid, displayName);
                  }
                },
                itemBuilder: (_) => [
                  if (canPromote)
                    PopupMenuItem<String>(
                      value: 'promote',
                      child: Row(
                        children: [
                          const Icon(Icons.shield_rounded, size: 18, color: DnkColors.jade),
                          const SizedBox(width: 8),
                          Text('Phong Quản lý ($_managerCount/$_maxManagers)'),
                        ],
                      ),
                    ),
                  if (canDemote)
                    const PopupMenuItem<String>(
                      value: 'demote',
                      child: Row(
                        children: [
                          Icon(Icons.remove_moderator_rounded, size: 18, color: DnkColors.warning),
                          SizedBox(width: 8),
                          Text('Gỡ chức Quản lý'),
                        ],
                      ),
                    ),
                  if (canKick)
                    const PopupMenuItem<String>(
                      value: 'kick',
                      child: Row(
                        children: [
                          Icon(Icons.person_remove_rounded, size: 18, color: DnkColors.danger),
                          SizedBox(width: 8),
                          Text('Mời rời Gia tộc', style: TextStyle(color: DnkColors.danger)),
                        ],
                      ),
                    ),
                ],
              )
            : null,
      ),
    );
  }

  // ------------------------------------------------------------------ Tab 3: Info
  Widget _buildInfoTab({
    required String name,
    required String emblemId,
    required String motto,
  }) {
    final emblem = FamilyEmblems.byId(emblemId);
    final founder = _members.cast<Map<String, dynamic>?>().firstWhere(
          (m) => m?['role'] == 'leader' || m?['userId'] == _detail?['founderId'],
          orElse: () => null,
        );
    final createdAtMs = (_detail?['createdAt'] as num?)?.toInt();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Hero Banner Card (Facebook Group style)
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                emblem.secondary.withValues(alpha: 0.65),
                DnkColors.surface2,
              ],
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: emblem.primary.withValues(alpha: 0.45)),
          ),
          child: Column(
            children: [
              FamilyEmblemBadge(emblemId: emblem.id, size: 80),
              const SizedBox(height: 12),
              Text(
                name,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: DnkColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Ấn ký hiệu: ${emblem.name}',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: emblem.highlight,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _StatPill(label: 'Thành viên', value: '$_memberCount'),
                  _StatPill(label: 'Quản lý', value: '$_managerCount/$_maxManagers'),
                  if (createdAtMs != null)
                    _StatPill(
                      label: 'Thành lập',
                      value: timeAgo(DateTime.fromMillisecondsSinceEpoch(createdAtMs)),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Signature Motto Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: DnkColors.surface2,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: DnkColors.borderSoft),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.format_quote_rounded, color: DnkColors.goldBright, size: 20),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Câu nói đặc trưng của Gia tộc',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.goldBright,
                      ),
                    ),
                  ),
                  if (_canEditInfo)
                    TextButton.icon(
                      key: const ValueKey('family-edit-info-btn'),
                      onPressed: _openEditInfoSheet,
                      icon: const Icon(Icons.edit_rounded, size: 15),
                      label: const Text('Sửa'),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: DnkColors.goldBright,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                motto.isNotEmpty
                    ? '“$motto”'
                    : _canEditInfo
                        ? 'Chưa có câu nói đặc trưng — Chủ Gia tộc có thể nhấn Sửa để thêm.'
                        : 'Chưa thiết lập câu nói đặc trưng.',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 14,
                  height: 1.5,
                  fontStyle: motto.isEmpty ? FontStyle.italic : FontStyle.normal,
                  color: motto.isEmpty ? DnkColors.textTertiary : DnkColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Founder Card
        if (founder != null)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: DnkColors.surface2,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: DnkColors.borderSoft),
            ),
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              onTap: () => _openUserProfile('${founder['userId'] ?? ''}'),
              leading: DnkAvatar(
                imageUrl: context.api.absoluteUrl(founder['avatarUrl']?.toString()),
                initials: '${founder['displayName'] ?? 'C'}'.isNotEmpty
                    ? '${founder['displayName'] ?? 'C'}'[0].toUpperCase()
                    : 'C',
                size: 42,
              ),
              title: Text(
                '${founder['displayName'] ?? founder['username'] ?? ''}',
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: DnkColors.textPrimary,
                ),
              ),
              subtitle: const Text(
                'Chủ Gia tộc · Quyền chỉnh sửa thông tin, phong Quản lý (tối đa 10) & giải tán',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 11.5,
                  color: DnkColors.textSecondary,
                ),
              ),
              trailing: const _RolePill(role: 'leader'),
            ),
          ),
        const SizedBox(height: 20),

        // Action Buttons (Edit / Join / Leave / Delete)
        if (_canEditInfo) ...[
          OutlinedButton.icon(
            onPressed: _openEditInfoSheet,
            icon: const Icon(Icons.edit_note_rounded, color: DnkColors.goldBright),
            label: const Text('Chỉnh sửa tên, ấn ký hiệu & câu nói đặc trưng'),
            style: OutlinedButton.styleFrom(
              foregroundColor: DnkColors.goldBright,
              side: BorderSide(color: DnkColors.gold.withValues(alpha: 0.6)),
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
          ),
          const SizedBox(height: 10),
        ],

        if (_canDeleteFamily)
          ElevatedButton.icon(
            key: const ValueKey('family-delete-btn'),
            onPressed: _busyAction ? null : _deleteFamily,
            icon: const Icon(Icons.delete_forever_rounded),
            label: const Text('Xóa Gia tộc'),
            style: ElevatedButton.styleFrom(
              backgroundColor: DnkColors.danger,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
          )
        else if (_isMember)
          OutlinedButton.icon(
            key: const ValueKey('family-leave-btn'),
            onPressed: _busyAction ? null : _leaveFamily,
            icon: const Icon(Icons.logout_rounded, color: DnkColors.danger),
            label: const Text('Thoát Gia tộc'),
            style: OutlinedButton.styleFrom(
              foregroundColor: DnkColors.danger,
              side: BorderSide(color: DnkColors.danger.withValues(alpha: 0.65)),
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
          )
        else
          ElevatedButton.icon(
            key: const ValueKey('family-join-btn'),
            onPressed: _busyAction ? null : _joinFamily,
            icon: const Icon(Icons.group_add_rounded),
            label: const Text('Gia nhập Gia tộc'),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
          ),
      ],
    );
  }
}

class _RolePill extends StatelessWidget {
  const _RolePill({required this.role});

  final String role;

  @override
  Widget build(BuildContext context) {
    final bool isOwner = role == 'leader';
    final bool isManager = role == 'manager';
    final Color color = isOwner
        ? DnkColors.goldBright
        : isManager
            ? DnkColors.jade
            : DnkColors.textTertiary;
    final String label = isOwner
        ? 'Chủ Gia tộc'
        : isManager
            ? 'Quản lý'
            : 'Thành viên';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: DnkColors.textPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 11,
            color: DnkColors.textSecondary,
          ),
        ),
      ],
    );
  }
}
