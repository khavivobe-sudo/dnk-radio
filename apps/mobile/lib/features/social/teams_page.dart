import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';
import '../common/dnk_ui.dart';
import 'family_emblems.dart';
import 'family_hub_page.dart';
import 'v6_social_retention_widgets.dart';

/// Mục Gia tộc (Family Hub Directory):
///  * Lập Gia tộc tinh gọn: chỉ gồm Tên Gia tộc + Chọn 1 trong 30 Ấn ký hiệu riêng.
///  * Lời mời Gia tộc đang chờ phản hồi.
///  * Thẻ "Gia tộc của bạn" để vào thẳng nhóm chat / quản lý / thoát hoặc xóa Gia tộc.
///  * Khám phá & tìm kiếm các Gia tộc khác để xem thông tin hoặc gia nhập.
class TeamsPage extends StatefulWidget {
  const TeamsPage({super.key});

  @override
  State<TeamsPage> createState() => _TeamsPageState();
}

class _TeamsPageState extends State<TeamsPage> {
  final TextEditingController _searchCtrl = TextEditingController();

  bool _loading = true;
  Object? _error;
  String? _myTeamId;
  String? _myRole;
  Map<String, dynamic>? _myTeamSnapshot;
  List<Map<String, dynamic>> _teams = const <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _invites = const <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic>? get _myTeam {
    if (_myTeamId == null) return null;
    for (final t in _teams) {
      if ('${t['id'] ?? ''}' == _myTeamId) return t;
    }
    if (_myTeamSnapshot != null && '${_myTeamSnapshot!['id'] ?? ''}' == _myTeamId) {
      return _myTeamSnapshot;
    }
    return null;
  }

  Future<void> _load({String? query}) async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final q = (query ?? _searchCtrl.text).trim();
      final results = await Future.wait<Map<String, dynamic>>([
        context.api.raw(
          'GET',
          '/api/v1/v6/teams',
          query: q.isEmpty ? null : <String, dynamic>{'q': q},
        ),
        context.api
            .raw('GET', '/api/v1/v6/teams/invites/mine')
            .catchError((_) => const <String, dynamic>{'items': <dynamic>[]}),
      ]);
      if (!mounted) return;
      final rawTeams = results[0];
      final rawInvites = results[1];

      final items = (rawTeams['items'] is List)
          ? (rawTeams['items'] as List)
              .whereType<Map<dynamic, dynamic>>()
              .map((m) => m.map((k, v) => MapEntry('$k', v)))
              .toList()
          : const <Map<String, dynamic>>[];

      final invites = (rawInvites['items'] is List)
          ? (rawInvites['items'] as List)
              .whereType<Map<dynamic, dynamic>>()
              .map((m) => m.map((k, v) => MapEntry('$k', v)))
              .toList()
          : const <Map<String, dynamic>>[];

      final rawMyTeam = rawTeams['myTeam'];
      final parsedMyTeam = rawMyTeam is Map<dynamic, dynamic>
          ? rawMyTeam.map((k, v) => MapEntry('$k', v))
          : null;

      setState(() {
        _myTeamId = rawTeams['myTeamId']?.toString();
        _myRole = rawTeams['myRole']?.toString();
        _myTeamSnapshot = parsedMyTeam;
        _teams = items;
        _invites = invites;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e;
      });
    }
  }

  Future<bool> _ensureDecree147Verified() async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: DnkColors.surface,
      builder: (_) => Decree147PhoneOtpSheet(
        onRequestOtp: (phone, birthYear, guardianPhone) async {
          final res = await context.api.requestVietnamPhoneOtp(
            phone: phone,
            birthYear: birthYear,
            guardianPhone: guardianPhone,
          );
          return '${res['challengeId'] ?? ''}';
        },
        onVerifyOtp: (challengeId, code) async {
          await context.api.verifyVietnamPhoneOtp(
            challengeId: challengeId,
            code: code,
          );
        },
      ),
    );
    return ok == true;
  }

  Future<void> _openFamilyHub(
    String teamId, {
    String? name,
    String? emblemId,
  }) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => FamilyHubPage(
          teamId: teamId,
          initialName: name,
          initialEmblemId: emblemId,
        ),
      ),
    );
    if (mounted) {
      await _load();
    }
  }

  Future<void> _createTeamSheet() async {
    if (_myTeamId != null) {
      showSnack(
        context,
        'Bạn đã thuộc một Gia tộc. Hãy thoát hoặc xóa Gia tộc hiện tại trước khi lập mới.',
        isError: true,
      );
      return;
    }

    final nameCtrl = TextEditingController();
    String selectedEmblem = FamilyEmblems.all.first.id;
    bool creating = false;
    Map<String, dynamic>? createdTeam;

    await showModalBottomSheet<void>(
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
                    'Lập Gia tộc mới',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Nhập tên Gia tộc và chọn ấn ký hiệu riêng từ bộ 30 huy hiệu độc bản.',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12,
                      color: DnkColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    key: const ValueKey('family-create-name'),
                    controller: nameCtrl,
                    maxLength: 48,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      labelText: 'Tên Gia tộc',
                      hintText: 'Nhập tên Gia tộc của bạn...',
                    ),
                  ),
                  const SizedBox(height: 10),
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
                    key: const ValueKey('family-create-submit'),
                    onPressed: creating
                        ? null
                        : () async {
                            final name = nameCtrl.text.trim();
                            if (name.length < 2) {
                              showSnack(ctx, 'Tên Gia tộc cần từ 2–48 ký tự', isError: true);
                              return;
                            }
                            setModalState(() => creating = true);
                            try {
                              final res = await context.api.raw(
                                'POST',
                                '/api/v1/v6/teams',
                                body: <String, dynamic>{
                                  'name': name,
                                  'emblemId': selectedEmblem,
                                },
                              );
                              createdTeam = res;
                              if (ctx.mounted) Navigator.of(ctx).pop();
                            } on ApiException catch (e) {
                              setModalState(() => creating = false);
                              if (!ctx.mounted) return;
                              if (e.statusCode == 403 &&
                                  (e.code.contains('PHONE') || e.message.contains('Nghị định 147'))) {
                                Navigator.of(ctx).pop();
                                final verified = await _ensureDecree147Verified();
                                if (verified && mounted) await _createTeamSheet();
                                return;
                              }
                              showSnack(ctx, e.friendly, isError: true);
                            }
                          },
                    icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: Text(creating ? 'Đang tạo Gia tộc...' : 'Tạo Gia tộc'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    nameCtrl.dispose();
    if (createdTeam != null && mounted) {
      showSnack(context, 'Đã lập Gia tộc thành công!');
      final newId = '${createdTeam!['id'] ?? ''}';
      if (newId.isNotEmpty) {
        await _openFamilyHub(
          newId,
          name: '${createdTeam!['name'] ?? ''}',
          emblemId: '${createdTeam!['emblemId'] ?? selectedEmblem}',
        );
      } else {
        await _load();
      }
    }
  }

  Future<void> _join(String teamId, String teamName, String emblemId) async {
    try {
      await context.api.raw('POST', '/api/v1/v6/teams/$teamId/join');
      if (!mounted) return;
      showSnack(context, 'Đã gia nhập Gia tộc $teamName!');
      await _openFamilyHub(teamId, name: teamName, emblemId: emblemId);
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    }
  }

  Future<void> _leaveMyTeam(Map<String, dynamic> team) async {
    final teamId = '${team['id'] ?? ''}';
    final name = '${team['name'] ?? 'Gia tộc'}';
    final ok = await confirmDialog(
      context,
      title: 'Thoát Gia tộc?',
      message: 'Bạn có chắc muốn rời khỏi Gia tộc "$name"?',
      confirmLabel: 'Thoát Gia tộc',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await context.api.raw('POST', '/api/v1/v6/teams/$teamId/leave');
      if (!mounted) return;
      showSnack(context, 'Đã thoát khỏi Gia tộc');
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    }
  }

  Future<void> _deleteMyTeam(Map<String, dynamic> team) async {
    final teamId = '${team['id'] ?? ''}';
    final name = '${team['name'] ?? 'Gia tộc'}';
    final ok = await confirmDialog(
      context,
      title: 'Xóa vĩnh viễn Gia tộc?',
      message: 'Giải tán "$name" sẽ xóa toàn bộ tin nhắn nhóm và danh sách thành viên.',
      confirmLabel: 'Xóa Gia tộc',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await context.api.raw('DELETE', '/api/v1/v6/teams/$teamId');
      if (!mounted) return;
      showSnack(context, 'Đã xóa Gia tộc thành công');
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    }
  }

  Future<void> _respondInvite(Map<String, dynamic> inv, String action) async {
    final inviteId = '${inv['id'] ?? ''}';
    final teamId = '${inv['teamId'] ?? ''}';
    final teamName = '${inv['teamName'] ?? 'Gia tộc'}';
    final emblemId = '${inv['emblemId'] ?? 'phoenix_gold'}';
    try {
      await context.api.raw(
        'POST',
        '/api/v1/v6/teams/invites/$inviteId/respond',
        body: <String, dynamic>{'action': action},
      );
      if (!mounted) return;
      if (action == 'accept') {
        showSnack(context, 'Bạn đã gia nhập Gia tộc $teamName!');
        await _openFamilyHub(teamId, name: teamName, emblemId: emblemId);
      } else {
        showSnack(context, 'Đã từ chối lời mời');
        await _load();
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final myTeam = _myTeam;
    final isOwner = _myRole == 'leader';

    return Scaffold(
      backgroundColor: DnkColors.ink,
      appBar: AppBar(
        backgroundColor: DnkColors.ink,
        title: const Text(
          'Gia tộc',
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          if (_myTeamId == null)
            TextButton.icon(
              key: const ValueKey('family-open-create-btn'),
              onPressed: _createTeamSheet,
              icon: const Icon(Icons.add_circle_outline_rounded, size: 19, color: DnkColors.goldBright),
              label: const Text(
                'Lập Gia tộc',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontWeight: FontWeight.w700,
                  color: DnkColors.goldBright,
                ),
              ),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorPane(error: _error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: () => _load(),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 28),
                    children: [
                      // 1. Pending Family Invites
                      if (_invites.isNotEmpty) ...[
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: Text(
                            'Lời mời tham gia Gia tộc',
                            style: TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: DnkColors.goldBright,
                            ),
                          ),
                        ),
                        for (final inv in _invites) _buildInviteCard(inv),
                        const SizedBox(height: 14),
                      ],

                      // 2. My Family Hero Card
                      if (myTeam != null) ...[
                        _buildMyFamilyCard(myTeam, isOwner: isOwner),
                        const SizedBox(height: 16),
                      ] else if (_myTeamId != null) ...[
                        // User belongs to a team filtered out by search query
                        Container(
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: DnkColors.surface2,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: DnkColors.gold.withValues(alpha: 0.45)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.groups_rounded, color: DnkColors.goldBright),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text(
                                  'Mở nhóm Gia tộc của bạn',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                              ElevatedButton(
                                onPressed: () => _openFamilyHub(_myTeamId!),
                                child: const Text('Vào nhóm'),
                              ),
                            ],
                          ),
                        ),
                      ],

                      // 3. Search Bar
                      TextField(
                        controller: _searchCtrl,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (v) => _load(query: v),
                        decoration: InputDecoration(
                          hintText: 'Tìm kiếm Gia tộc...',
                          hintStyle: const TextStyle(fontSize: 13, color: DnkColors.textTertiary),
                          prefixIcon: const Icon(Icons.search_rounded, size: 19),
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    _load(query: '');
                                  },
                                )
                              : null,
                          isDense: true,
                          filled: true,
                          fillColor: DnkColors.surface2,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(color: DnkColors.borderSoft),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(color: DnkColors.borderSoft),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // 4. All Families Directory
                      Row(
                        children: [
                          const Text(
                            'Khám phá Gia tộc',
                            style: TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: DnkColors.textPrimary,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${_teams.length} Gia tộc',
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 12,
                              color: DnkColors.textTertiary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      if (_teams.isEmpty)
                        EmptyState(
                          icon: Icons.groups_2_rounded,
                          title: 'Chưa có Gia tộc nào',
                          message: 'Nhập tên Gia tộc và chọn ấn ký hiệu riêng để bắt đầu ngôi nhà chung của bạn.',
                          actionLabel: _myTeamId == null ? 'Lập Gia tộc' : null,
                          onAction: _myTeamId == null ? _createTeamSheet : null,
                        )
                      else
                        for (final t in _teams) _buildFamilyRowCard(t),
                    ],
                  ),
                ),
    );
  }

  Widget _buildInviteCard(Map<String, dynamic> inv) {
    final emblemId = '${inv['emblemId'] ?? 'phoenix_gold'}';
    final teamName = '${inv['teamName'] ?? 'Gia tộc'}';
    final inviter = inv['inviter'] is Map ? inv['inviter'] as Map : null;
    final inviterName = '${inviter?['displayName'] ?? inviter?['username'] ?? 'Quản lý'}';
    final count = (inv['memberCount'] as num?)?.toInt() ?? 1;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DnkColors.surface2,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DnkColors.gold.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          FamilyEmblemBadge(emblemId: emblemId, size: 46, showGlow: false),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  teamName,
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
                  '$inviterName mời bạn · $count thành viên',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 11.5,
                    color: DnkColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            onPressed: () => _respondInvite(inv, 'decline'),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: DnkColors.textSecondary,
            ),
            child: const Text('Từ chối'),
          ),
          ElevatedButton(
            onPressed: () => _respondInvite(inv, 'accept'),
            style: ElevatedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: const Text('Tham gia'),
          ),
        ],
      ),
    );
  }

  Widget _buildMyFamilyCard(Map<String, dynamic> team, {required bool isOwner}) {
    final teamId = '${team['id'] ?? ''}';
    final name = '${team['name'] ?? ''}';
    final emblemId = '${team['emblemId'] ?? 'phoenix_gold'}';
    final motto = '${team['motto'] ?? ''}'.trim();
    final count = (team['memberCount'] as num?)?.toInt() ?? 1;
    final emblem = FamilyEmblems.byId(emblemId);

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            emblem.secondary.withValues(alpha: 0.72),
            DnkColors.surface2,
          ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: emblem.primary.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              FamilyEmblemBadge(emblemId: emblemId, size: 58),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: DnkColors.gold.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            isOwner
                                ? 'Gia tộc của bạn · Chủ Gia tộc'
                                : _myRole == 'manager'
                                    ? 'Gia tộc của bạn · Quản lý'
                                    : 'Gia tộc của bạn',
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: DnkColors.goldBright,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$count thành viên · ${emblem.name}',
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 12,
                        color: DnkColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (motto.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '“$motto”',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 12.5,
                fontStyle: FontStyle.italic,
                color: DnkColors.textPrimary,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  key: const ValueKey('family-enter-mine-btn'),
                  onPressed: () => _openFamilyHub(teamId, name: name, emblemId: emblemId),
                  icon: const Icon(Icons.forum_rounded, size: 17),
                  label: const Text('Vào nhóm Gia tộc'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                key: ValueKey(isOwner ? 'family-quick-delete-btn' : 'family-quick-leave-btn'),
                onPressed: () => isOwner ? _deleteMyTeam(team) : _leaveMyTeam(team),
                icon: Icon(
                  isOwner ? Icons.delete_outline_rounded : Icons.logout_rounded,
                  size: 17,
                  color: DnkColors.danger,
                ),
                label: Text(isOwner ? 'Xóa' : 'Thoát'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: DnkColors.danger,
                  side: BorderSide(color: DnkColors.danger.withValues(alpha: 0.55)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFamilyRowCard(Map<String, dynamic> t) {
    final teamId = '${t['id'] ?? ''}';
    final name = '${t['name'] ?? ''}';
    final emblemId = '${t['emblemId'] ?? 'phoenix_gold'}';
    final motto = '${t['motto'] ?? ''}'.trim();
    final count = (t['memberCount'] as num?)?.toInt() ?? 1;
    final isMine = _myTeamId == teamId;

    return Card(
      color: DnkColors.surface2,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isMine ? DnkColors.gold.withValues(alpha: 0.5) : DnkColors.borderSoft,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openFamilyHub(teamId, name: name, emblemId: emblemId),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            children: [
              FamilyEmblemBadge(emblemId: emblemId, size: 46, showGlow: isMine),
              const SizedBox(width: 12),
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
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$count thành viên',
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 11.5,
                        color: DnkColors.goldBright,
                      ),
                    ),
                    if (motto.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        motto,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 11.5,
                          color: DnkColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isMine)
                FilledButton.tonal(
                  onPressed: () => _openFamilyHub(teamId, name: name, emblemId: emblemId),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: const Text('Vào nhóm'),
                )
              else if (_myTeamId == null)
                ElevatedButton(
                  onPressed: () => _join(teamId, name, emblemId),
                  style: ElevatedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: const Text('Gia nhập'),
                )
              else
                OutlinedButton(
                  onPressed: () => _openFamilyHub(teamId, name: name, emblemId: emblemId),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text('Xem'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
