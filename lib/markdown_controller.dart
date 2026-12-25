import 'package:material_ui/material_ui.dart';

import 'markdown_syntax.dart';
import 'theme.dart';

/// Style the source only. All offsets, including IME ranges, stay in UTF-16.
class MarkdownController extends TextEditingController {
  static bool desktop(BuildContext context) =>
      switch (Theme.of(context).platform) {
        TargetPlatform.linux ||
        TargetPlatform.windows ||
        TargetPlatform.macOS => true,
        _ => false,
      };

  MarkdownController({super.text});

  bool _highlight = false;
  void highlightSelection(bool enabled) {
    if (_highlight == enabled) return;
    _highlight = enabled;
    notifyListeners();
  }

  final _folds = <TextRange>[];

  void toggleFold(TextRange range) {
    if (!_folds.remove(range)) {
      _folds.removeWhere(
        (fold) => fold.start >= range.start && fold.end <= range.end,
      );
      _folds.add(range);
      _folds.sort((a, b) => a.start.compareTo(b.start));
    }
    notifyListeners();
  }

  @override
  set value(TextEditingValue next) {
    if (_folds.isNotEmpty) {
      final old = text;
      final delta = next.text.length - old.length;
      final updated = <TextRange>[];
      for (final fold in _folds) {
        var range = fold;
        if (next.text != old) {
          if (next.text.endsWith(old.substring(fold.start))) {
            range = TextRange(start: fold.start + delta, end: fold.end + delta);
          } else if (!next.text.startsWith(old.substring(0, fold.end))) {
            continue;
          }
        }
        // Reveal hidden text before the caret or a selection can edit it.
        final selection = next.selection;
        if (selection.end > range.start && selection.start < range.end) {
          continue;
        }
        updated.add(range);
      }
      _folds
        ..clear()
        ..addAll(updated);
    }
    super.value = next;
  }

  // The controller, clipboard, undo history and storage keep the original text.
  // Match UTF-16 offsets even when the body contains surrogate pairs.
  String get _display {
    if (_folds.isEmpty) return text;
    final result = StringBuffer();
    var start = 0;
    for (final fold in _folds) {
      result.write(text.substring(start, fold.start));
      result.write('…');
      result.write('\u200b' * (fold.end - fold.start - 1));
      start = fold.end;
    }
    return (result..write(text.substring(start))).toString();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final composing = withComposing && value.isComposingRangeValid
        ? value.composing
        : TextRange.empty;
    return _Highlight(
      Theme.of(context).colorScheme,
      _highlight ? selection : composing,
      desktop(context),
      _highlight,
    ).build(_display, style);
  }
}

class _Highlight {
  _Highlight(this.colors, this.range, this.desktop, this.highlight);
  final bool highlight;
  final bool desktop;
  bool tableRow = false;
  final ColorScheme colors;
  final TextRange range;
  final spans = <TextSpan>[];
  int offset = 0;

  late final marker = TextStyle(
    color: colors.secondary,
    fontWeight: FontWeight.bold,
  );
  late final heading = TextStyle(
    color: colors.primary,
    fontWeight: FontWeight.bold,
  );
  late final code = TextStyle(
    color: colors.onTertiaryContainer,
    backgroundColor: colors.tertiaryContainer,
    fontFamily: 'monospace',
  );
  late final link = TextStyle(
    color: colors.primary,
    decoration: TextDecoration.underline,
  );

  static final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
  static final _title = RegExp(r'^ {0,3}#{1,6}(?:\s|$)');
  static final _underline = RegExp(r'^ {0,3}(?:=+|-+)\s*$');
  static final _rule = RegExp(
    r'^ {0,3}(?:(?:\*\s*){3,}|(?:-\s*){3,}|(?:_\s*){3,})$',
  );
  static final _quote = RegExp(r'^ {0,3}(?:> ?)+');
  static final _list = RegExp(
    r'^\s*(?:[-+*]|\d{1,9}[.)])\s+(?:\[[ xX]\](?:\s+|$))?',
  );
  static final _definition = RegExp(r'^ {0,3}\[[^\]]+\]:\s*');
  static final _table = RegExp(
    r'^\s*\|?\s*:?-+:?\s*(?:\|\s*:?-+:?\s*)+\|?\s*$',
  );
  static final _inline = RegExp(
    r'\\[^\w\s]'
    r'|(?<code>`+)(?!`).+?\k<code>(?!`)'
    r'|(?<link>\[\[[^\[\]\r\n]+\]\]|!?\[[^\]]*\](?:\([^)]*\)|\[[^\]]*\])|<https?://[^<>\s]+>|<[^<>\s]+@[^<>\s]+>|(?:https?://|www\.)[^\s<>]+)'
    '|(?<hashtag>$tagPattern)'
    r'|(?<tag><[^<>]+>)'
    r'|(?<em>\*{1,3}|(?<!\w)_{1,3}|~~)(?!\s)(.+?)(?<!\s)\k<em>'
    r'|\|',
    unicode: true,
  );

  void add(String s, [TextStyle? style]) {
    if (s.isEmpty) return;
    if (tableRow) {
      style = (style ?? const TextStyle()).copyWith(fontFamily: 'monospace');
    }
    final start = (range.start - offset).clamp(0, s.length);
    final end = (range.end - offset).clamp(0, s.length);
    offset += s.length;
    if (start >= end) {
      spans.add(TextSpan(text: s, style: style));
      return;
    }
    if (start > 0) {
      spans.add(TextSpan(text: s.substring(0, start), style: style));
    }
    spans.add(
      TextSpan(
        text: s.substring(start, end),
        style: (style ?? const TextStyle()).copyWith(
          backgroundColor: highlight ? colors.primary : null,
          color: highlight ? colors.onPrimary : null,
          decoration: highlight
              ? TextDecoration.none
              : TextDecoration.combine([
                  ?style?.decoration,
                  TextDecoration.underline,
                ]),
        ),
      ),
    );
    if (end < s.length) {
      spans.add(TextSpan(text: s.substring(end), style: style));
    }
  }

  void inline(String line, TextStyle? base) {
    var pos = 0;
    for (final m in _inline.allMatches(line)) {
      add(line.substring(pos, m.start), base);
      final token = m[0]!;
      final em = m.namedGroup('em');
      final style = switch (token) {
        '|' => marker,
        _ when m.namedGroup('code') != null => code,
        _ when m.namedGroup('link') != null => link,
        _ when m.namedGroup('hashtag') != null => tagStyle(colors),
        _ when m.namedGroup('tag') != null => TextStyle(color: colors.tertiary),
        _ when em == '~~' => TextStyle(
          decoration: TextDecoration.lineThrough,
          color: colors.onSurfaceVariant,
        ),
        _ when em != null => TextStyle(
          fontWeight: em.length >= 2 ? FontWeight.bold : null,
          fontStyle: em.length.isOdd ? FontStyle.italic : null,
          color: colors.tertiary,
        ),
        _ => null,
      };
      add(token, base?.merge(style) ?? style);
      pos = m.end;
    }
    add(line.substring(pos), base);
  }

  TextSpan build(String source, TextStyle? style) {
    final lines = source.split('\n');
    String? fence;
    var indented = false;
    for (var i = 0; i < lines.length; i++) {
      if (i > 0) add('\n');
      final line = lines[i];
      tableRow =
          desktop &&
          line.trimLeft().startsWith('|') &&
          line.trimRight().endsWith('|');
      final next = i + 1 < lines.length ? lines[i + 1] : '';
      final delimiter = _fence.firstMatch(line);
      indented =
          fence == null &&
          (indented || i == 0 || lines[i - 1].trim().isEmpty) &&
          (line.startsWith('    ') || line.startsWith('\t')) &&
          !_list.hasMatch(line);
      if (indented) {
        add(line, code);
      } else if (fence != null) {
        add(line, code);
        if (delimiter != null &&
            delimiter[1]!.startsWith(fence) &&
            delimiter[2]!.trim().isEmpty) {
          fence = null;
        }
      } else if (delimiter != null) {
        fence = delimiter[1];
        add(line, code);
      } else if (line.length > 8192) {
        // Bound regex work on very long pasted lines with incomplete markup.
        add(line);
      } else if (_rule.hasMatch(line) ||
          _underline.hasMatch(line) ||
          _table.hasMatch(line)) {
        add(line, marker);
      } else if (_definition.hasMatch(line)) {
        add(line, link);
      } else {
        final quote = _quote.firstMatch(line);
        final body = line.substring(quote?.end ?? 0);
        final list = _list.firstMatch(body);
        final start = (quote?.end ?? 0) + (list?.end ?? 0);
        add(line.substring(0, start), marker);
        final content = line.substring(start);
        final title =
            _title.hasMatch(content) ||
            _underline.hasMatch(next) ||
            (content.contains('|') && _table.hasMatch(next));
        inline(
          content,
          title
              ? heading
              : quote == null
              ? null
              : TextStyle(color: colors.secondary, fontStyle: FontStyle.italic),
        );
      }
    }
    return TextSpan(style: style, children: spans);
  }
}
