import 'markdown_syntax.dart';
import 'notes.dart';

/// Only apply explicit choices. An untouched mixed tag stays mixed.
String editTags(Note note, Map<String, bool> changes) {
  final add = <String>[];
  final remove = <String>{};
  for (final entry in changes.entries) {
    if (entry.value && !note.tags.contains(entry.key)) add.add(entry.key);
    if (!entry.value && note.tags.contains(entry.key)) remove.add(entry.key);
  }
  var source = note.markdown;
  if (remove.isNotEmpty) source = _remove(source, remove);
  if (add.isEmpty) return source;

  final newline = source.contains('\r\n') ? '\r\n' : '\n';
  final heading = Note.headingPattern.firstMatch(source);
  final prefix = heading == null ? newline : '${heading[0]}$newline$newline';
  final rest = source
      .substring(heading?.end ?? 0)
      .replaceFirst(RegExp(r'^(?:[ \t]*\r?\n)+'), '');
  final tags = add.join(' ');
  final firstLine = rest.split('\n').first.trim();
  if (firstLine.isNotEmpty &&
      !rest.startsWith('    ') &&
      !rest.startsWith('\t') &&
      firstLine
          .split(RegExp(r'\s+'))
          .every((word) => tagToken.matchAsPrefix(word)?.end == word.length)) {
    return '$prefix$tags $rest';
  }
  if (rest.isEmpty) {
    return '$prefix$tags${source.endsWith('\n') ? newline : ''}';
  }
  return '$prefix$tags$newline$newline$rest';
}

String _remove(String source, Set<String> remove) {
  // The Markdown tree has no source offsets. Mark each candidate uniquely
  // in a temporary copy so the normal parser can exclude code and links,
  // even when the same spelling occurs in both code and prose.
  var marker = '#angoontag';
  final lower = source.toLowerCase();
  while (lower.contains(marker)) {
    marker += 'x';
  }
  final candidates = RegExp(tagWord, unicode: true);
  final marked = source.replaceAllMapped(
    candidates,
    (m) => remove.contains(m[0]!.toLowerCase()) ? '$marker${m.start}' : m[0]!,
  );
  final valid = extractReferences(marked).tags;
  final output = StringBuffer();
  final newline = source.contains('\r\n') ? '\r\n' : '\n';
  final heading = Note.headingPattern.firstMatch(source);
  final prefix = heading == null ? newline : '${heading[0]}$newline$newline';
  var skipBlank = false;
  for (final line in RegExp(r'[^\n]*\n|[^\n]+$').allMatches(source)) {
    final raw = line[0]!;
    final skip = skipBlank && raw == newline;
    skipBlank = false;
    if (skip) continue;
    final cleaned = StringBuffer();
    var cursor = 0;
    for (final match in candidates.allMatches(raw)) {
      if (!valid.contains('$marker${line.start + match.start}')) continue;
      var start = match.start;
      var end = match.end;
      if (end < raw.length && raw[end] == ' ') {
        end++;
      } else if (start > cursor && raw[start - 1] == ' ') {
        start--;
      }
      cleaned.write(raw.substring(cursor, start));
      cursor = end;
    }
    cleaned.write(raw.substring(cursor));
    if (cursor == 0 || cleaned.toString().trim().isNotEmpty) {
      output.write(cleaned);
    } else if (line.start == prefix.length && source.startsWith(prefix)) {
      // Remove only the spacer introduced with a leading tag paragraph.
      if (heading == null) output.clear();
      skipBlank = true;
    }
  }
  return output.toString();
}
