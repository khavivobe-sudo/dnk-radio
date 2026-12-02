import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import 'ig_models.dart';

/// Caption text with tappable #hashtags.
class IgCaption extends StatefulWidget {
  const IgCaption({
    super.key,
    required this.text,
    this.style,
    this.maxLines,
    this.hashtagStyle,
    this.onHashtag,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextStyle? hashtagStyle;
  final ValueChanged<String>? onHashtag;

  @override
  State<IgCaption> createState() => _IgCaptionState();
}

class _IgCaptionState extends State<IgCaption> {
  final List<TapGestureRecognizer> _recognizers = [];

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
          height: 1.6,
          color: DnkColors.textPrimary,
        );
    final tagStyle =
        widget.hashtagStyle ??
        baseStyle.copyWith(
          color: DnkColors.goldBright,
          fontWeight: FontWeight.w700,
        );
    final onHashtag = widget.onHashtag;

    final spans = <InlineSpan>[];
    final matches = RegExp(
      r'#([\p{L}\p{N}_]{1,50})',
      unicode: true,
    ).allMatches(widget.text).toList();
    var cursor = 0;
    for (final match in matches) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: widget.text.substring(cursor, match.start)));
      }
      final tag = match.group(1)?.toLowerCase() ?? '';
      if (tag.isEmpty || onHashtag == null) {
        spans.add(TextSpan(text: match.group(0)));
      } else {
        final recognizer = TapGestureRecognizer()..onTap = () => onHashtag(tag);
        _recognizers.add(recognizer);
        spans.add(
          TextSpan(
            text: match.group(0),
            style: tagStyle,
            recognizer: recognizer,
          ),
        );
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
