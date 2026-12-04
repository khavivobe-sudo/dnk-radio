import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import 'ig_models.dart';

/// Caption text with tappable `#hashtags`, `@mentions`, and optional leading
/// spans (e.g. an Instagram-style bold username prefix).
class IgCaption extends StatefulWidget {
  const IgCaption({
    super.key,
    required this.text,
    this.style,
    this.maxLines,
    this.hashtagStyle,
    this.mentionStyle,
    this.onHashtag,
    this.onMention,
    this.leadingSpans,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextStyle? hashtagStyle;
  final TextStyle? mentionStyle;
  final ValueChanged<String>? onHashtag;
  final ValueChanged<String>? onMention;
  final List<InlineSpan>? leadingSpans;

  @override
  State<IgCaption> createState() => _IgCaptionState();
}

class _IgCaptionState extends State<IgCaption> {
  final List<TapGestureRecognizer> _recognizers = [];

  static final RegExp _tokenPattern = RegExp(
    r'(#[\p{L}\p{N}_]{1,50})|(@[A-Za-z0-9_.]{1,30})',
    unicode: true,
  );

  @override
  void dispose() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();

    final baseStyle =
        widget.style ??
        const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 13.5,
          height: 1.55,
          color: DnkColors.textPrimary,
        );
    final tagStyle =
        widget.hashtagStyle ??
        baseStyle.copyWith(
          color: DnkColors.goldBright,
          fontWeight: FontWeight.w700,
        );
    final mentionStyle =
        widget.mentionStyle ??
        baseStyle.copyWith(
          color: DnkColors.gold,
          fontWeight: FontWeight.w600,
        );
    final onHashtag = widget.onHashtag;
    final onMention = widget.onMention;

    final spans = <InlineSpan>[
      if (widget.leadingSpans != null) ...widget.leadingSpans!,
    ];
    final matches = _tokenPattern.allMatches(widget.text).toList();
    var cursor = 0;
    for (final match in matches) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: widget.text.substring(cursor, match.start)));
      }
      final raw = match.group(0) ?? '';
      if (raw.startsWith('#')) {
        final tag = raw.substring(1).toLowerCase();
        if (tag.isEmpty || onHashtag == null) {
          spans.add(TextSpan(text: raw, style: tagStyle));
        } else {
          final recognizer = TapGestureRecognizer()
            ..onTap = () => onHashtag(tag);
          _recognizers.add(recognizer);
          spans.add(
            TextSpan(
              text: raw,
              style: tagStyle,
              recognizer: recognizer,
            ),
          );
        }
      } else if (raw.startsWith('@')) {
        final username = raw.substring(1);
        if (username.isEmpty || onMention == null) {
          spans.add(TextSpan(text: raw, style: mentionStyle));
        } else {
          final recognizer = TapGestureRecognizer()
            ..onTap = () => onMention(username);
          _recognizers.add(recognizer);
          spans.add(
            TextSpan(
              text: raw,
              style: mentionStyle,
              recognizer: recognizer,
            ),
          );
        }
      } else {
        spans.add(TextSpan(text: raw));
      }
      cursor = match.end;
    }
    if (cursor < widget.text.length) {
      spans.add(TextSpan(text: widget.text.substring(cursor)));
    }
    return Text.rich(
      TextSpan(style: baseStyle, children: spans),
      maxLines: widget.maxLines,
      overflow: widget.maxLines == null
          ? TextOverflow.clip
          : TextOverflow.ellipsis,
    );
  }
}

/// All distinct hashtags in [content].
List<String> hashtagsIn(String content) => igHashtags(content);
