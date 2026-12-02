import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api/api_client.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';

/// What the composer should do when the reader picks a mention.
class MentionPick {
  const MentionPick({
    required this.user,
    required this.start,
    required this.end,
  });

  /// The account being mentioned.
  final User user;

  /// Index of the `@` in the text controller.
  final int start;

  /// Index just past the partial username (where the insertion replaces).
  final int end;

  /// `'@username '` — the replacement text, trailing space included so the
  /// writer can keep typing without a second tap.
  String get replacement => '@${user.username} ';
}

/// Detects the mention token the caret is currently inside.
///
/// Returns null when the caret is not in the middle of `@partial`. The rules
/// mirror the server's `MENTION_REGEX` (`mentions.ts`): a `@` that starts the
/// text or follows a non-word character, then 1–20 characters of
/// `[a-zA-Z0-9_.]`. A longer run is treated as "not a mention" so pasting an
/// email address never opens the picker.
MentionPick? mentionAtCaret(String text, int caret) {
  if (caret < 0 || caret > text.length) return null;
  // Walk back from the caret to the nearest `@`, stopping at whitespace.
  var at = -1;
  for (var i = math.min(caret, text.length) - 1; i >= 0; i--) {
    final ch = text[i];
    if (ch == '@') {
      at = i;
      break;
    }
    if (!_isMentionChar(ch)) return null;
    // A mention can never be longer than the server's limit.
    if (caret - i > 21) return null;
  }
  if (at < 0) return null;
  // The `@` must be at the start or preceded by a non-word character.
  if (at > 0 && _isMentionChar(text[at - 1])) return null;
  // The partial must not contain a second `@` (e.g. `@a@b`).
  final partial = text.substring(at + 1, caret);
  if (partial.contains('@')) return null;
  if (partial.length > 20) return null;
  return MentionPick(
    user: const User(id: '', username: '', displayName: ''),
    start: at,
    end: caret,
  );
}

/// The partial username being typed, `''` when the caret sits right after `@`.
String mentionQueryAtCaret(String text, int caret) {
  final pick = mentionAtCaret(text, caret);
  if (pick == null) return '';
  return text.substring(pick.start + 1, pick.end);
}

bool _isMentionChar(String ch) {
  final code = ch.codeUnitAt(0);
  return (code >= 48 && code <= 57) || // 0-9
      (code >= 65 && code <= 90) || // A-Z
      (code >= 97 && code <= 122) || // a-z
      code == 95 || // _
      code == 46; // .
}

/// Autocomplete panel for `@mentions` in any caption/comment field.
///
/// Usage — the widget owns none of the text state, which keeps it reusable by
/// the post composer, the DM composer and the comment sheet:
///
/// ```dart
/// MentionSuggestions(
///   controller: _content,
///   api: context.api,
///   onPicked: (pick) => applyMention(_content, pick),
/// )
/// ```
///
/// It renders an empty box when the caret is not inside a mention, so it can be
/// dropped straight into a `Column` above the field without layout jumps.
///
/// Behaviour:
///  * queries are debounced (~180 ms) and cancelled when the token changes;
///  * `searchUsers` results are filtered to real matches and capped at [maxRows];
///  * keyboard: ↑/↓ move, Enter/Tab accept, Esc dismiss;
///  * tapping a row inserts `@username ` and puts the caret after it;
///  * when the API fails the panel simply stays hidden — a mention picker must
///    never block writing a post.
class MentionSuggestions extends StatefulWidget {
  const MentionSuggestions({
    super.key,
    required this.controller,
    required this.api,
    this.onPicked,
    this.maxRows = 5,
    this.debounce = const Duration(milliseconds: 180),
  });

  final TextEditingController controller;
  final ApiClient api;

  /// Called after a user is chosen and the text has already been replaced.
  final ValueChanged<MentionPick>? onPicked;

  final int maxRows;
  final Duration debounce;

  /// Replaces the active mention token in [controller] with `@username `.
  ///
  /// Exposed statically so a composer can reuse the exact same insertion rule
  /// (and unit-test it) without mounting the widget.
  static bool applyMention(TextEditingController controller, MentionPick pick) {
    final text = controller.text;
    if (pick.start < 0 || pick.end > text.length || pick.start > pick.end) {
      return false;
    }
    final replacement = pick.replacement;
    final next = text.replaceRange(pick.start, pick.end, replacement);
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: pick.start + replacement.length),
    );
    return true;
  }

  @override
  State<MentionSuggestions> createState() => _MentionSuggestionsState();
}

class _MentionSuggestionsState extends State<MentionSuggestions> {
  Timer? _debounce;
  int _request = 0;
  bool _loading = false;
  List<User> _users = const [];
  String _query = '';
  int _highlight = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
    _onTextChanged();
  }

  @override
  void didUpdateWidget(covariant MentionSuggestions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
      _onTextChanged();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    _debounce?.cancel();
    super.dispose();
  }

  void _onTextChanged() {
    final value = widget.controller.value;
    final caret = value.selection.baseOffset;
    if (caret < 0) {
      // No caret (e.g. programmatic set without a selection): stay hidden.
      _hide();
      return;
    }
    final partial = mentionQueryAtCaret(value.text, caret);
    final active = mentionAtCaret(value.text, caret) != null;
    if (!active) {
      _hiddenButMaybeKeepData();
      return;
    }
    if (partial == _query && _users.isNotEmpty) return; // already showing these
    _query = partial;
    _debounce?.cancel();
    _debounce = Timer(widget.debounce, () => _search(partial));
  }

  void _hide() {
    if (_users.isEmpty && !_loading) return;
    setState(() {
      _users = const [];
      _query = '';
      _loading = false;
      _highlight = 0;
    });
  }

  /// Keep the visible list while the token is still active but unchanged.
  void _hiddenButMaybeKeepData() {
    if (_users.isEmpty && !_loading) return;
    setState(() {
      _users = const [];
      _query = '';
      _loading = false;
      _highlight = 0;
    });
  }

  Future<void> _search(String partial) async {
    final request = ++_request;
    if (mounted) setState(() => _loading = true);
    try {
      final users = await widget.api.searchUsers(partial, limit: 8);
      if (!mounted || request != _request) return;
      final needle = partial.toLowerCase().replaceFirst(RegExp(r'^@'), '');
      final filtered = <User>[];
      final seen = <String>{};
      for (final user in users) {
        if (user.username.isEmpty) continue;
        if (!seen.add(user.id)) continue;
        final haystack = '${user.username} ${user.displayName}'.toLowerCase();
        if (needle.isNotEmpty && !haystack.contains(needle)) continue;
        filtered.add(user);
        if (filtered.length >= widget.maxRows) break;
      }
      setState(() {
        _users = filtered;
        _loading = false;
        _highlight = 0;
      });
    } catch (_) {
      // A failed lookup hides the panel; writing must never be blocked by it.
      if (!mounted || request != _request) return;
      setState(() {
        _users = const [];
        _loading = false;
      });
    }
  }

  void _pick(User user) {
    Haptics.tap();
    final value = widget.controller.value;
    final caret = value.selection.baseOffset >= 0
        ? value.selection.baseOffset
        : value.text.length;
    final token = mentionAtCaret(value.text, caret);
    if (token == null) return;
    final pick = MentionPick(user: user, start: token.start, end: token.end);
    if (MentionSuggestions.applyMention(widget.controller, pick)) {
      widget.onPicked?.call(pick);
    }
    setState(() {
      _users = const [];
      _query = '';
      _highlight = 0;
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (_users.isEmpty) return KeyEventResult.ignored;
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      setState(() => _highlight = (_highlight + 1) % _users.length);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      setState(
        () => _highlight = (_highlight - 1 + _users.length) % _users.length,
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.tab) {
      _pick(_users[_highlight.clamp(0, _users.length - 1)]);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      setState(() {
        _users = const [];
        _query = '';
      });
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    if (_users.isEmpty && !_loading) return const SizedBox.shrink();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final shown = _users.isEmpty ? null : _users;
    final panel = Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: DnkColors.surface2,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: DnkColors.gold.withValues(alpha: 0.28),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x55000000),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < _users.length; i++)
            _MentionRow(
              user: _users[i],
              highlighted: i == _highlight,
              onTap: () => _pick(_users[i]),
            ),
          if (shown == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 1.8,
                  color: DnkColors.gold,
                ),
              ),
            ),
        ],
      ),
    );
    final keyed = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: panel,
    );
    if (reduceMotion) return keyed;
    // A short, cheap fade so the panel does not pop; no layout animation (the
    // composer above would otherwise be pushed by an implicit size tween).
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 130),
      curve: Curves.easeOut,
      builder: (context, value, child) => Opacity(opacity: value, child: child),
      child: keyed,
    );
  }
}

class _MentionRow extends StatelessWidget {
  const _MentionRow({
    required this.user,
    required this.highlighted,
    required this.onTap,
  });

  final User user;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(
          color: highlighted
              ? DnkColors.gold.withValues(alpha: 0.10)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            _MentionAvatar(user: user),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '@${user.username}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                  if (user.displayName.trim().isNotEmpty)
                    Text(
                      user.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 10.5,
                        color: DnkColors.textTertiary,
                      ),
                    ),
                ],
              ),
            ),
            if (user.isLive || user.isAdmin)
              Icon(
                user.isAdmin
                    ? Icons.shield_rounded
                    : Icons.graphic_eq_rounded,
                size: 14,
                color: DnkColors.gold.withValues(alpha: 0.7),
              ),
          ],
        ),
      ),
    );
  }
}

/// Tiny avatar: the user's photo when present, otherwise a gold initial disc.
class _MentionAvatar extends StatelessWidget {
  const _MentionAvatar({required this.user});

  final User user;

  @override
  Widget build(BuildContext context) {
    final url = user.avatarUrl;
    if (url != null && url.trim().isNotEmpty) {
      return ClipOval(
        child: Container(
          width: 28,
          height: 28,
          color: DnkColors.surface3,
          child: RemoteAvatar(url: url, size: 28),
        ),
      );
    }
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            DnkColors.gold.withValues(alpha: 0.30),
            DnkColors.surface3,
          ],
        ),
        border: Border.all(color: DnkColors.borderSoft),
      ),
      alignment: Alignment.center,
      child: Text(
        user.initials,
        style: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: DnkColors.goldBright,
        ),
      ),
    );
  }
}

/// Minimal network avatar that never throws (missing plugin in tests → initial).
class RemoteAvatar extends StatelessWidget {
  const RemoteAvatar({super.key, required this.url, this.size = 28});

  final String url;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.network(
      url,
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (context, error, stack) => Container(
        width: size,
        height: size,
        color: DnkColors.surface3,
        alignment: Alignment.center,
        child: const Icon(
          Icons.person_rounded,
          size: 15,
          color: DnkColors.textTertiary,
        ),
      ),
    );
  }
}
