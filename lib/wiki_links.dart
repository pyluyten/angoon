import 'notes.dart';

String _wikiName(String target) =>
    target.trim().replaceFirst(RegExp(r'\.md$', caseSensitive: false), '');

/// Resolve against a single notebook, never a filtered list or the filesystem.
Note? resolveWikiLink(Iterable<Note> notes, String target) {
  final name = _wikiName(target);
  if (name.isEmpty ||
      name.contains('\\') ||
      name.split('/').any((part) => part.isEmpty || part.startsWith('.'))) {
    throw const FormatException('Invalid note link.');
  }
  final path = '$name.md';
  final lower = path.toLowerCase();
  Note? unique(bool Function(Note) matches) {
    final found = notes.where(matches).take(2).toList();
    if (found.length > 1) {
      throw const FormatException(
        'Several notes match. Include the folder in the link.',
      );
    }
    return found.firstOrNull;
  }

  final exact =
      unique((n) => n.filename == path) ??
      unique((n) => n.filename.toLowerCase() == lower);
  if (exact != null) return exact;
  if (name.contains('/')) {
    throw const FormatException(
      'No note at this path. Use a simple name to create a note.',
    );
  }
  return unique((n) => n.filename.split('/').last.toLowerCase() == lower) ??
      unique((n) => n.title.toLowerCase() == name.toLowerCase());
}

/// Only count links that would actually open this note in this notebook.
List<Note> backlinks(Iterable<Note> notebook, Note current) {
  final path = current.filename.toLowerCase();
  final candidates = {
    path,
    path.split('/').last,
    '${current.title.toLowerCase()}.md',
  };
  final resolved = <String, bool>{};

  bool pointsHere(String target) {
    // Avoid a full notebook lookup for unrelated links.
    if (!candidates.contains('${_wikiName(target).toLowerCase()}.md')) {
      return false;
    }
    try {
      return resolveWikiLink(notebook, target)?.filename == current.filename;
    } on FormatException {
      return false;
    }
  }

  return [
    for (final note in notebook)
      if (note.filename != current.filename &&
          note.wikiTargets.any(
            (target) => resolved.putIfAbsent(target, () => pointsHere(target)),
          ))
        note,
  ];
}

/// Only insert a target if following the link would open the selected file.
String? wikiLinkFor(Iterable<Note> notebook, Note selected) {
  for (final name in [
    selected.title,
    _wikiName(selected.filename),
    selected.filename,
  ]) {
    if (name.contains(RegExp(r'[\[\]\r\n]'))) continue;
    try {
      if (resolveWikiLink(notebook, name)?.filename == selected.filename) {
        return '[[$name]]';
      }
    } on FormatException {
      // An ambiguous title may still have an unambiguous file path.
    }
  }
  return null;
}
