import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/premium_list.dart';
import '../../core/widgets/skeletons.dart';
import '../common/dnk_ui.dart';
import '../common/motion.dart';
import '../chat/dm_chat_page.dart';
import '../chat/dm_models.dart';
import '../profile/user_profile_page.dart';

/// A conversation hit from `GET /conversations/search`.
class _MessageHit {
  const _MessageHit({
    required this.conversation,
    required this.messages,
  });

  final DmConversation conversation;
  final List<DmMessage> messages;
}

/// Global search: debounced user + live room + direct-message search with
/// persisted recents.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key, this.initialQuery});

  final String? initialQuery;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _query = TextEditingController();
  final FocusNode _focus = FocusNode();
  Timer? _debounce;

  int _tab = 0;
  bool _loading = false;
  Object? _error;
  List<User> _users = const [];
  List<Room> _rooms = const [];
  List<_MessageHit> _messages = const [];
  List<String> _recent = const [];
  String _lastQuery = '';

  @override
  void initState() {
    super.initState();
    _recent = context.store.recentSearches;
    final initial = widget.initialQuery;
    if (initial != null && initial.trim().isNotEmpty) {
      _query.text = initial.trim();
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _search(initial.trim()),
      );
    } else {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _focus.requestFocus(),
      );
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final q = value.trim();
    if (q.isEmpty) {
      setState(() {
        _users = const [];
        _rooms = const [];
        _messages = const [];
        _loading = false;
        _error = null;
        _lastQuery = '';
      });
      return;
    }
    setState(() {});
    _debounce = Timer(const Duration(milliseconds: 380), () => _search(q));
  }

  Future<void> _search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
      _lastQuery = q;
    });
    try {
      // The message search endpoint requires >= 2 characters; shorter queries
      // simply yield no message hits rather than a 400.
      final messagesFuture = q.length >= 2
          ? _searchMessages(q).catchError((_) => const <_MessageHit>[])
          : Future<List<_MessageHit>>.value(const []);
      final usersFuture = context.api.searchUsers(q, limit: 20);
      final roomsFuture = context.api.rooms(q: q, limit: 20);
      final users = await usersFuture;
      final roomPage = await roomsFuture;
      final messages = await messagesFuture;
      if (!mounted) return;
      setState(() {
        _users = users;
        _rooms = roomPage.items;
        _messages = messages;
        _loading = false;
      });
      unawaited(context.store.addRecentSearch(q));
      if (mounted) setState(() => _recent = context.store.recentSearches);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e;
      });
    }
  }

  /// `GET /conversations/search?q=` → flattened conversation hits.
  Future<List<_MessageHit>> _searchMessages(String q) async {
    try {
      final json = await context.api.raw(
        'GET',
        '/api/v1/conversations/search',
        query: {'q': q},
      );
      final items = json['items'];
      final hits = <_MessageHit>[];
      if (items is List) {
        for (final item in items) {
          if (item is! Map) continue;
          final map = item.map((key, value) => MapEntry('$key', value));
          final rawConversation = map['conversation'];
          if (rawConversation is! Map) continue;
          final conversation = DmConversation.parse(
            rawConversation.map((key, value) => MapEntry('$key', value)),
          );
          final rawMessages = map['messages'];
          final messages = <DmMessage>[
            if (rawMessages is List)
              for (final raw in rawMessages)
                if (DmMessage.tryParse(raw) != null) DmMessage.tryParse(raw)!,
          ];
          if (messages.isEmpty) continue;
          hits.add(_MessageHit(conversation: conversation, messages: messages));
        }
      }
      return hits;
    } catch (_) {
      // Message search is a bonus surface: never fail the whole search page.
      return const [];
    }
  }

  void _applyRecent(String term) {
    _query.text = term;
    _query.selection = TextSelection.collapsed(offset: term.length);
    _focus.unfocus();
    _search(term);
  }

  Future<void> _clearRecent() async {
    await context.store.clearRecentSearches();
    if (!mounted) return;
    setState(() => _recent = const []);
  }

  @override
  Widget build(BuildContext context) {
    final hasQuery = _query.text.trim().isNotEmpty;
    final palette = DayPhaseScope.paletteOf(context);
    return Scaffold(
      backgroundColor: palette.ink,
      appBar: AppBar(
        titleSpacing: 0,
        title: Container(
          height: 42,
          margin: const EdgeInsets.only(right: 12),
          decoration: BoxDecoration(
            color: DnkColors.surface2,
            borderRadius: BorderRadius.circular(DnkRadius.pill),
            border: Border.all(color: DnkColors.borderSoft),
          ),
          child: TextField(
            controller: _query,
            focusNode: _focus,
            onChanged: _onChanged,
            onSubmitted: (v) => _search(v),
            textInputAction: TextInputAction.search,
            style: const TextStyle(fontSize: 14, color: DnkColors.textPrimary),
            cursorColor: DnkColors.gold,
            decoration: InputDecoration(
              hintText: 'Tìm người dùng, phòng Live…',
              hintStyle: const TextStyle(
                fontSize: 13.5,
                color: DnkColors.textTertiary,
              ),
              prefixIcon: const Icon(Icons.search_rounded, size: 19),
              suffixIcon: hasQuery
                  ? IconButton(
                      onPressed: () {
                        _query.clear();
                        _onChanged('');
                        _focus.requestFocus();
                      },
                      icon: const Icon(Icons.close_rounded, size: 17),
                    )
                  : null,
              isDense: true,
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 11),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          const SizedBox(height: 4),
          DnkSegmented(
            labels: ['Người dùng', 'Phòng Live', 'Tin nhắn'],
            index: _tab,
            onChanged: (i) => setState(() => _tab = i),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: hasQuery
                ? ArchRefresh(
                    onRefresh: () => _search(_lastQuery),
                    child: _body(true),
                  )
                : _body(false),
          ),
        ],
      ),
    );
  }

  Widget _body(bool hasQuery) {
    if (!hasQuery) return _recentView();
    if (_loading) return const SkeletonList(rows: 6, leadingSize: 46);
    if (_error != null) {
      return ErrorPane(error: _error!, onRetry: () => _search(_lastQuery));
    }
    if (_tab == 0) {
      if (_users.isEmpty) {
        return EmptyState(
          icon: Icons.person_search_rounded,
          title: 'Không tìm thấy người dùng',
          message:
              'Không có kết quả cho “${_query.text.trim()}”. Thử tên khác hoặc '
              'tìm theo username.',
          actionLabel: 'Xoá từ khoá',
          onAction: _clearQuery,
        );
      }
      return ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: _users.length,
        separatorBuilder: (_, _) => const PremiumDivider(indent: 75),
        itemBuilder: (context, index) {
          final user = _users[index];
          return FadeSlideIn(
            index: index % 10,
            child: UserRow(
              user: user,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => UserProfilePage(userId: user.id),
                ),
              ),
              trailing: const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: DnkColors.textTertiary,
              ),
            ),
          );
        },
      );
    }
    if (_tab == 2) return _messagesView();
    if (_rooms.isEmpty) {
      return EmptyState(
        icon: Icons.podcasts_rounded,
        title: 'Không tìm thấy phòng Live',
        message:
            'Chưa có phòng nào đang phát cho “${_query.text.trim()}”. '
            'Bạn có thể tự mở phòng Live đầu tiên.',
        actionLabel: 'Xoá từ khoá',
        onAction: _clearQuery,
      );
    }
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: _rooms.length,
      separatorBuilder: (_, _) => const PremiumDivider(indent: 83),
      itemBuilder: (context, index) {
        final room = _rooms[index];
        return FadeSlideIn(
          index: index % 10,
          child: RoomListRow(
            room: room,
            onTap: () => AppNav.push(
              Routes.liveRoom,
              args: LiveRoomArgs(roomId: room.id),
            ),
            trailing: const LiveBadge(dense: true),
          ),
        );
      },
    );
  }

  void _clearQuery() {
    Haptics.tap();
    _query.clear();
    _onChanged('');
    _focus.requestFocus();
  }

  /// "Tin nhắn" tab: conversations that contain the query, each with up to 5
  /// matching messages. Tapping a hit opens that conversation.
  Widget _messagesView() {
    if (_lastQuery.trim().length < 2) {
      return EmptyState(
        icon: Icons.manage_search_rounded,
        title: 'Nhập ít nhất 2 ký tự',
        message: 'Tìm trong nội dung tin nhắn bằng cách gõ từ khoá dài hơn.',
      );
    }
    if (_messages.isEmpty) {
      return EmptyState(
        icon: Icons.forum_outlined,
        title: 'Không tìm thấy tin nhắn',
        message: 'Không có tin nhắn nào chứa “${_query.text.trim()}”.',
        actionLabel: 'Xoá từ khoá',
        onAction: _clearQuery,
      );
    }
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: _messages.length,
      itemBuilder: (context, index) {
        final hit = _messages[index];
        final conversation = hit.conversation;
        return FadeSlideIn(
          index: index % 10,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // conversation header
              InkWell(
                onTap: () => _openHit(hit),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                  child: Row(
                    children: [
                      Icon(
                        conversation.isGroup
                            ? Icons.groups_rounded
                            : Icons.person_rounded,
                        size: 15,
                        color: DnkColors.goldBright,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          conversation.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.goldBright,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: DnkColors.textTertiary,
                      ),
                    ],
                  ),
                ),
              ),
              // matching messages
              for (final message in hit.messages)
                InkWell(
                  onTap: () => _openHit(hit),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(28, 5, 16, 5),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 3),
                          child: Icon(
                            Icons.subdirectory_arrow_right_rounded,
                            size: 13,
                            color: DnkColors.textTertiary,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            message.deletedAt != null
                                ? 'Tin nhắn đã thu hồi'
                                : message.text,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 12.5,
                              height: 1.35,
                              color: DnkColors.textSecondary,
                              fontStyle: message.deletedAt != null
                                  ? FontStyle.italic
                                  : FontStyle.normal,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              const PremiumDivider(indent: 16),
            ],
          ),
        );
      },
    );
  }

  void _openHit(_MessageHit hit) {
    Haptics.tap();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DmChatPage(conversation: hit.conversation),
      ),
    );
  }

  Widget _recentView() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(DnkSpacing.lg, 4, DnkSpacing.lg, 30),
      children: [
        Row(
          children: [
            const Text(
              'Tìm kiếm gần đây',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: DnkColors.textSecondary,
              ),
            ),
            const Spacer(),
            if (_recent.isNotEmpty)
              TextButton(
                onPressed: _clearRecent,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text(
                  'Xoá lịch sử',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (_recent.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 40),
            child: EmptyState(
              icon: Icons.search_rounded,
              title: 'Tìm một giọng ca',
              message: 'Tìm theo tên người dùng, tên hiển thị hoặc tên phòng Live đang mở.',
              compact: true,
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final term in _recent)
                FilterPill(
                  label: term,
                  icon: Icons.history_rounded,
                  selected: false,
                  compact: true,
                  onTap: () => _applyRecent(term),
                ),
            ],
          ),
        const SizedBox(height: 30),
        const Center(child: OrnamentDivider(width: 100, opacity: 0.35)),
      ],
    );
  }
}
