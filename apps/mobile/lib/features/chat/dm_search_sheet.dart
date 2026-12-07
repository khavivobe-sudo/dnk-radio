import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/motion_kit.dart';
import 'dm_api.dart';
import 'dm_models.dart';
/// In-conversation message search (v3.5.0 R1).
///
/// Two scopes in one sheet, exactly like Telegram:
///  · default: search inside the conversation you are looking at;
///  · a "Tất cả hội thoại" toggle escalates to `GET /messages/search`, which
///    spans every thread the user belongs to.
///
/// Resolves with the id of the tapped message so the caller can scroll to it.
Future<String?> showDmSearchSheet(
  BuildContext context, {
  required DmApi api,
  required String conversationId,
  String? peerName,
  List<DmMessage> localMessages = const [],
}) {
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.66),
    isScrollControlled: true,
    builder: (_) => _DmSearchSheet(
      api: api,
      conversationId: conversationId,
      peerName: peerName,
      localMessages: localMessages,
    ),
  );
}

class _DmSearchSheet extends StatefulWidget {
  const _DmSearchSheet({
    required this.api,
    required this.conversationId,
    this.peerName,
    this.localMessages = const [],
  });

  final DmApi api;
  final String conversationId;
  final String? peerName;
  final List<DmMessage> localMessages;

  @override
  State<_DmSearchSheet> createState() => _DmSearchSheetState();
}

class _DmSearchSheetState extends State<_DmSearchSheet> {
  final TextEditingController _input = TextEditingController();
  final FocusNode _focus = FocusNode();

  Timer? _debounce;
  bool _loading = false;
  bool _global = false;
  String _lastQuery = '';
  Object? _error;

  /// Hits inside the current conversation.
  List<DmMessage> _local = const [];

  /// Hits across every conversation (only used in global mode).
  List<({DmMessage message, DmConversation conversation})> _everywhere =
      const [];

  int _localTotal = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String raw) {
    _debounce?.cancel();
    // 320 ms matches the existing global search page, so typing feels the same
    // everywhere in the app.
    _debounce = Timer(const Duration(milliseconds: 320), () => _search(raw));
  }

  Future<void> _search(String raw) async {
    final query = raw.trim();
    if (query.length < 2) {
      setState(() {
        _local = const [];
        _everywhere = const [];
        _localTotal = 0;
        _loading = false;
        _error = null;
        _lastQuery = query;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _lastQuery = query;
    });
    try {
      if (_global) {
        final page = await widget.api.searchAllMessages(query);
        if (!mounted || _lastQuery != query) return;
        setState(() {
          _everywhere = page.items;
          _loading = false;
        });
      } else {
        // Search locally decrypted E2EE messages instantaneously on-device
        // (server never holds plaintext for E2EE threads) and merge with server hits.
        final needle = query.toLowerCase();
        final localHits = widget.localMessages
            .where((m) =>
                !m.isDeleted &&
                m.text.isNotEmpty &&
                m.text.toLowerCase().contains(needle))
            .toList(growable: false);
        ({List<DmMessage> items, String? nextCursor, int total})? page;
        try {
          page = await widget.api.searchInConversation(
            widget.conversationId,
            query: query,
          );
        } catch (_) {
          if (localHits.isEmpty) rethrow;
        }
        if (!mounted || _lastQuery != query) return;
        final mergedMap = <String, DmMessage>{
          for (final m in localHits) m.id: m,
          if (page != null)
            for (final m in page.items)
              if (!m.isEncrypted) m.id: m,
        };
        final merged = mergedMap.values.toList()
          ..sort((a, b) {
            final ta = a.createdAt?.millisecondsSinceEpoch ?? 0;
            final tb = b.createdAt?.millisecondsSinceEpoch ?? 0;
            return tb.compareTo(ta);
          });
        setState(() {
          _local = merged;
          _localTotal = merged.length > (page?.total ?? 0)
              ? merged.length
              : (page?.total ?? merged.length);
          _loading = false;
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  void _setScope(bool global) {
    if (_global == global) return;
    setState(() {
      _global = global;
      _local = const [];
      _everywhere = const [];
      _localTotal = 0;
    });
    if (_lastQuery.trim().length >= 2) _search(_lastQuery);
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.78;
    final query = _input.text.trim();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        height: height,
        decoration: const BoxDecoration(
          color: DnkColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
          border: Border(top: BorderSide(color: DnkColors.border)),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: DnkColors.surface2,
                        borderRadius: BorderRadius.circular(DnkRadius.pill),
                        border: Border.all(color: DnkColors.borderSoft),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.search_rounded,
                            size: 18,
                            color: DnkColors.textTertiary,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: TextField(
                              controller: _input,
                              focusNode: _focus,
                              autofocus: true,
                              textInputAction: TextInputAction.search,
                              onChanged: _onChanged,
                              onSubmitted: _search,
                              style: const TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 13.5,
                                color: DnkColors.textPrimary,
                              ),
                              cursorColor: DnkColors.gold,
                              decoration: InputDecoration(
                                hintText: _global
                                    ? 'Tìm trong mọi hội thoại…'
                                    : 'Tìm trong hội thoại này…',
                                hintStyle: const TextStyle(
                                  fontSize: 13,
                                  color: DnkColors.textTertiary,
                                ),
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding:
                                    const EdgeInsets.symmetric(vertical: 11),
                              ),
                            ),
                          ),
                          if (query.isNotEmpty)
                            GestureDetector(
                              onTap: () {
                                _input.clear();
                                _onChanged('');
                                setState(() {});
                              },
                              child: const Icon(
                                Icons.close_rounded,
                                size: 16,
                                color: DnkColors.textTertiary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: 'Đóng',
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  _ScopeChip(
                    label: widget.peerName == null
                        ? 'Hội thoại này'
                        : 'Với ${widget.peerName}',
                    selected: !_global,
                    onTap: () => _setScope(false),
                  ),
                  const SizedBox(width: 8),
                  _ScopeChip(
                    label: 'Tất cả hội thoại',
                    selected: _global,
                    onTap: () => _setScope(true),
                  ),
                  const Spacer(),
                  if (!_loading && !_global && query.length >= 2)
                    Text(
                      '$_localTotal kết quả',
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 10.5,
                        color: DnkColors.textTertiary,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(child: _body(query)),
          ],
        ),
      ),
    );
  }

  Widget _body(String query) {
    if (query.length < 2) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 28),
          child: Text(
            'Nhập ít nhất 2 ký tự để tìm tin nhắn.',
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
    if (_loading) {
      // Search results are message-shaped, so the skeleton is message-shaped.
      return const Padding(
        padding: EdgeInsets.fromLTRB(14, 6, 14, 4),
        child: ShimmerList(count: 5, leading: 36, lines: 2, spacing: 10),
      );
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Không tìm được tin nhắn',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 12.5,
                color: DnkColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => _search(_lastQuery),
              child: const Text('Thử lại'),
            ),
          ],
        ),
      );
    }
    if (_global) {
      if (_everywhere.isEmpty) return _empty(query);
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
        itemCount: _everywhere.length,
        separatorBuilder: (_, _) => const SizedBox(height: 6),
        itemBuilder: (context, index) {
          final hit = _everywhere[index];
          final title = hit.conversation.kind == 'group'
              ? (hit.conversation.groupTitle ?? 'Nhóm')
              : (hit.conversation.otherUser?.displayName ?? 'Hội thoại');
          return _HitTile(
            title: title,
            message: hit.message,
            onTap: () => Navigator.of(context).pop(hit.message.id),
          );
        },
      );
    }
    if (_local.isEmpty) return _empty(query);
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      itemCount: _local.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final message = _local[index];
        return _HitTile(
          title: message.senderName ?? 'Tin nhắn',
          message: message,
          onTap: () => Navigator.of(context).pop(message.id),
        );
      },
    );
  }

  Widget _empty(String query) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Text(
          'Không có tin nhắn nào khớp "$query".',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 12.5,
            color: DnkColors.textTertiary,
          ),
        ),
      ),
    );
  }
}

class _ScopeChip extends StatelessWidget {
  const _ScopeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? DnkColors.gold.withValues(alpha: 0.18)
              : DnkColors.surface2,
          borderRadius: BorderRadius.circular(DnkRadius.pill),
          border: Border.all(
            color: selected ? DnkColors.gold : DnkColors.borderSoft,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: selected ? DnkColors.goldBright : DnkColors.textTertiary,
          ),
        ),
      ),
    );
  }
}

class _HitTile extends StatelessWidget {
  const _HitTile({
    required this.title,
    required this.message,
    required this.onTap,
  });

  final String title;
  final DmMessage message;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final when = message.createdAt;
    final preview = message.text.trim().isEmpty
        ? dmPreview(message)
        : message.text.trim();
    return InkWell(
      borderRadius: BorderRadius.circular(DnkRadius.md),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(11, 9, 11, 10),
        decoration: BoxDecoration(
          color: DnkColors.surface2,
          borderRadius: BorderRadius.circular(DnkRadius.md),
          border: Border.all(color: DnkColors.borderSoft),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.goldBright,
                    ),
                  ),
                ),
                if (when != null)
                  Text(
                    formatClock(when),
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 9.5,
                      color: DnkColors.textTertiary,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              preview,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 12.5,
                height: 1.35,
                color: DnkColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
