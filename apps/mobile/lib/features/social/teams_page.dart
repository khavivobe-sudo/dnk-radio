import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';
import '../common/dnk_ui.dart';
import 'v6_social_retention_widgets.dart';

/// Gia tộc / Team Hub (Hakuna-inspired Clan system with +5% same-Team Star bonus).
class TeamsPage extends StatefulWidget {
  const TeamsPage({super.key});

  @override
  State<TeamsPage> createState() => _TeamsPageState();
}

class _TeamsPageState extends State<TeamsPage> {
  bool _loading = true;
  Object? _error;
  String? _myTeamId;
  List<Map<String, dynamic>> _teams = const <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await context.api.raw('GET', '/api/v1/v6/teams');
      if (!mounted) return;
      final items = (raw['items'] is List)
          ? (raw['items'] as List)
              .whereType<Map<dynamic, dynamic>>()
              .map((m) => m.map((k, v) => MapEntry('$k', v)))
              .toList()
          : const <Map<String, dynamic>>[];
      setState(() {
        _myTeamId = raw['myTeamId']?.toString();
        _teams = items;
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

  Future<void> _createTeamDialog() async {
    final codeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final badgeCtrl = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DnkColors.surface,
        title: const Text('Lập Gia tộc (Team) mới'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: codeCtrl,
              decoration: const InputDecoration(labelText: 'Mã Gia tộc (VD: DEMKHUYA)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Tên Gia tộc'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: badgeCtrl,
              decoration: const InputDecoration(labelText: 'Huy hiệu cạnh tên (tối đa 8 ký tự)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Huỷ'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Tạo Gia tộc'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await context.api.raw(
        'POST',
        '/api/v1/v6/teams',
        body: <String, dynamic>{
          'code': codeCtrl.text.trim(),
          'name': nameCtrl.text.trim(),
          'badgeLabel': badgeCtrl.text.trim(),
        },
      );
      if (!mounted) return;
      showSnack(context, 'Đã lập Gia tộc thành công (+5% thưởng Sao khi tặng quà cùng Team)!');
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 403) {
        final verified = await _ensureDecree147Verified();
        if (verified && mounted) await _createTeamDialog();
        return;
      }
      showSnack(context, e.friendly, isError: true);
    }
  }

  Future<void> _join(String teamId) async {
    try {
      await context.api.raw('POST', '/api/v1/v6/teams/$teamId/join');
      if (!mounted) return;
      showSnack(context, 'Đã gia nhập Gia tộc!');
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DnkColors.ink,
      appBar: AppBar(
        title: const Text('Gia tộc · Hội Fan Radio'),
        actions: [
          IconButton(
            tooltip: 'Lập Gia tộc mới',
            icon: const Icon(Icons.group_add_rounded),
            onPressed: _createTeamDialog,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorPane(error: _error!, onRetry: _load)
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: DnkColors.surface2,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: DnkColors.gold.withValues(alpha: 0.35)),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.shield_moon_rounded, color: DnkColors.goldBright),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Đặc quyền Gia tộc: Đeo huy hiệu Team cạnh tên trong phòng Live và cộng thêm +5% giá trị Sao thưởng khi tặng quà cho thành viên cùng Gia tộc.',
                              style: TextStyle(fontSize: 12.5, height: 1.45),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (_teams.isEmpty)
                      EmptyState(
                        icon: Icons.groups_2_rounded,
                        title: 'Chưa có Gia tộc nào',
                        message: 'Hãy lập Gia tộc đầu tiên cho hội thính giả thân thiết của bạn.',
                        actionLabel: 'Lập Gia tộc',
                        onAction: _createTeamDialog,
                      )
                    else
                      for (final t in _teams)
                        Card(
                          color: DnkColors.surface2,
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            leading: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                gradient: DnkColors.goldGradient,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${t['badgeLabel'] ?? 'TEAM'}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: DnkColors.textOnGold,
                                ),
                              ),
                            ),
                            title: Text(
                              '${t['name'] ?? ''}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(
                              'Mã: ${t['code']} · ${t['memberCount'] ?? 1} thành viên · +${t['bonusStarPct'] ?? 5}% Sao',
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: _myTeamId == t['id']
                                ? const Chip(label: Text('Đã tham gia'))
                                : ElevatedButton(
                                    onPressed: () => _join('${t['id']}'),
                                    child: const Text('Gia nhập'),
                                  ),
                          ),
                        ),
                  ],
                ),
    );
  }
}
