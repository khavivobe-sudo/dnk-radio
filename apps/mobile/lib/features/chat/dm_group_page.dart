import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/premium_list.dart';
import '../../core/widgets/skeletons.dart';
import '../chat/dm_models.dart';
import '../common/dnk_ui.dart';
import '../common/motion.dart';

/// Create a group conversation: pick members, name the group, done.
///
/// Pops with the freshly created [DmConversation] so the inbox can open it
/// immediately. Backend: `POST /api/v1/conversations/groups`.
class DmGroupPage extends StatefulWidget {
  const DmGroupPage({super.key});

  @override
  State<DmGroupPage> createState() => _DmGroupPageState();
}

class _DmGroupPageState extends State<DmGroupPage> {
  final TextEditingController _name = TextEditingController();
  final Set<String> _selected = <String>{};
  List<DmConversation>? _candidates;
  String? _error;
  bool _loading = true;
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadCandidates());
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// People you can add: everyone you already have a 1:1 conversation with.
  /// (Simple, always populated, and avoids an extra followers endpoint.)
  Future<void> _loadCandidates() async {
    final api = context.api;
    final myId = context.read<AuthState>().user?.id;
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
    // Reuse the inbox API: each direct conversation gives us the other person.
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
      final json = await context.api.raw(
        'POST',
        '/api/v1/conversations/groups',
        body: {
          'title': title,
          'participantIds': _selected.toList(growable: false),
        },
      );
      final raw = json['conversation'];
      final map = raw is Map
          ? raw.map((key, value) => MapEntry('$key', value))
          : <String, dynamic>{};
      final conversation = DmConversation.parse(map);
      if (!mounted) return;
      Navigator.of(context).pop(conversation);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _creating = false);
      showSnack(context, error.friendly, isError: true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _creating = false);
      showSnack(context, 'Không tạo được nhóm: $error', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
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
