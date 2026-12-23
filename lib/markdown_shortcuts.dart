import 'dart:math' as math;

import 'package:flutter/services.dart';

import 'markdown_controller.dart';

final _heading = RegExp(r'^ {0,3}(#{1,6})(?:[ \t]+|$)');
final _underline = RegExp(r'^ {0,3}(=+|-+)\s*$');
final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
final _item = RegExp(
  r'^(\s*(?:[-+*]|\d{1,9}[.)])[ \t]+)(?:\[([ xX])\](?:[ \t]+|$))?',
);
final _rule = RegExp(r'^:?-+:?$');

/// Return false outside structured Markdown so normal keyboard handling wins.
bool markdownShortcut(
  MarkdownController editor,
  LogicalKeyboardKey key, {
  bool shift = false,
  bool alt = false,
}) {
  final tab = key == LogicalKeyboardKey.tab && !alt;
  final left = key == LogicalKeyboardKey.arrowLeft;
  if (!tab &&
      !(alt && !shift && (left || key == LogicalKeyboardKey.arrowRight))) {
    return false;
  }
  final caret = editor.selection.extentOffset;
  if (caret < 0 || !editor.value.composing.isCollapsed) return false;
  final source = editor.text;
  final lines = source.split('\n');
  final starts = <int>[];
  final code = <bool>[];
  String? fence;
  var offset = 0;
  for (final line in lines) {
    starts.add(offset);
    offset += line.length + 1;
    final match = _fence.firstMatch(line);
    code.add(fence != null || match != null);
    if (match == null) continue;
    if (fence == null) {
      fence = match[1];
    } else if (match[1]!.startsWith(fence) && match[2]!.trim().isEmpty) {
      fence = null;
    }
  }
  final row = starts.lastIndexWhere((start) => start <= caret);
  if (code[row]) return false;
  final line = lines[row].replaceFirst(RegExp(r'\r$'), '');
  final start = starts[row];
  int? heading(int i) {
    if (i < 0 || code[i]) return null;
    final atx = _heading.firstMatch(lines[i].trimRight())?[1];
    if (atx != null) return atx.length;
    if (i + 1 == lines.length ||
        lines[i].trim().isEmpty ||
        _item.hasMatch(lines[i]) ||
        _underline.hasMatch(lines[i])) {
      return null;
    }
    final underline = _underline.firstMatch(lines[i + 1])?[1];
    return underline == null
        ? null
        : underline.startsWith('=')
        ? 1
        : 2;
  }

  final title =
      _underline.hasMatch(line) && row > 0 && !_heading.hasMatch(lines[row - 1])
      ? row - 1
      : row;
  final level = heading(title);
  if (level != null) {
    if (!tab || shift) return false;
    final lastTitleLine = _heading.hasMatch(lines[title]) ? title : title + 1;
    var next = lastTitleLine + 1;
    while (next < lines.length && (heading(next) ?? 7) > level) {
      next++;
    }
    final from =
        starts[lastTitleLine] +
        lines[lastTitleLine].replaceFirst(RegExp(r'\r$'), '').length;
    var end = next == lines.length ? source.length : starts[next] - 1;
    if (end > 0 && source[end - 1] == '\r') end--;
    if (end <= from || source.substring(from, end).trim().isEmpty) return false;
    editor.toggleFold(TextRange(start: from, end: end));
    return true;
  }
  final item = _item.firstMatch(line);
  if (item != null && !tab) {
    final state = item[2] == null
        ? 0
        : item[2] == ' '
        ? 1
        : 2;
    final marker = const ['', '[ ] ', '[x] '][(state + (left ? -1 : 1)) % 3];
    final from = start + item[1]!.length;
    final to = start + item.end;
    final pos = caret < from
        ? caret
        : from + marker.length + math.max<int>(0, caret - to);
    editor.value = TextEditingValue(
      text: source.replaceRange(from, to, marker),
      selection: TextSelection.collapsed(offset: pos),
    );
    return true;
  }

  final rows = <int, _Row>{};
  bool parse(int i) {
    if (i < 0 || i >= lines.length || code[i]) return false;
    final parsed = _Row.parse(lines[i]);
    if (parsed == null) return false;
    rows[i] = parsed;
    return true;
  }

  if (!parse(row)) return false;
  var first = row, last = row;
  while (parse(first - 1)) {
    first--;
  }
  while (parse(last + 1)) {
    last++;
  }
  final separator = first + 1;
  if (last == first ||
      !rows[separator]!.cells.every(_rule.hasMatch) ||
      rows[first]!.cells.length != rows[separator]!.cells.length) {
    return false;
  }
  final count = rows.values.map((r) => r.cells.length).reduce(math.max);
  for (final entry in rows.entries) {
    final cells = entry.value.cells;
    while (cells.length < count) {
      cells.add(entry.key == separator ? '---' : '');
    }
  }
  var column = rows[row]!.column(caret - start);
  var target = row;
  if (!tab) {
    final other = column + (left ? -1 : 1);
    if (other < 0 || other >= count) return true;
    for (final r in rows.values) {
      final old = r.cells[column];
      r.cells[column] = r.cells[other];
      r.cells[other] = old;
    }
    column = other;
  } else {
    column += shift ? -1 : 1;
    if (row == separator || column < 0 || column >= count) {
      target += shift ? -1 : 1;
      if (target == separator) target += shift ? -1 : 1;
      column = shift ? count - 1 : 0;
    }
    if (target < first) {
      target = first;
      column = 0;
    }
    if (target > last) {
      rows[target] = _Row(rows[last]!.indent, List.filled(count, ''), []);
    }
  }

  final widths = List.filled(count, 3);
  for (final entry in rows.entries) {
    for (var c = 0; c < count; c++) {
      final cell = entry.value.cells[c];
      final width = entry.key == separator
          ? 3 + ':'.allMatches(cell).length
          : cell.runes.length;
      widths[c] = math.max(widths[c], width);
    }
  }
  final result = StringBuffer();
  final newline = lines[first].endsWith('\r') ? '\r\n' : '\n';
  late TextSelection selection;
  for (var i = first; i <= math.max(last, target); i++) {
    if (i != first) result.write(newline);
    final r = rows[i]!;
    result.write('${r.indent}|');
    for (var c = 0; c < count; c++) {
      result.write(' ');
      final cell = r.cells[c];
      final leftMark = cell.startsWith(':') ? ':' : '';
      final rightMark = cell.endsWith(':') ? ':' : '';
      final value = i == separator
          ? leftMark +
                '-' * (widths[c] - leftMark.length - rightMark.length) +
                rightMark
          : cell;
      if (i == target && c == column) {
        final pos = starts[first] + result.length;
        selection = TextSelection(
          baseOffset: pos,
          extentOffset: pos + value.length,
        );
      }
      result.write(value);
      result.write(' ' * (widths[c] - value.runes.length));
      result.write(' |');
    }
  }
  final end =
      starts[last] + lines[last].length - (lines[last].endsWith('\r') ? 1 : 0);
  editor.value = TextEditingValue(
    text: source.replaceRange(starts[first], end, result.toString()),
    selection: selection,
  );
  return true;
}

class _Row {
  _Row(this.indent, this.cells, this.pipes);
  final String indent;
  final List<String> cells;
  final List<int> pipes;
  int column(int cursor) =>
      pipes.where((p) => p < cursor).length.clamp(0, cells.length - 1);

  static _Row? parse(String line) {
    final pipes = <int>[];
    for (var i = 0; i < line.length; i++) {
      if (line[i] == '\\') {
        i++;
      } else if (line[i] == '|') {
        pipes.add(i);
      }
    }
    if (pipes.isEmpty) return null;
    final indent = line.substring(0, line.length - line.trimLeft().length);
    final from = pipes.first == indent.length ? pipes.removeAt(0) + 1 : 0;
    final end = pipes.isNotEmpty && pipes.last == line.trimRight().length - 1
        ? pipes.removeLast()
        : line.length;
    final cells = <String>[];
    var start = from;
    for (final boundary in [...pipes, end]) {
      cells.add(line.substring(start, boundary).trim());
      start = boundary + 1;
    }
    return _Row(indent, cells, pipes);
  }
}
