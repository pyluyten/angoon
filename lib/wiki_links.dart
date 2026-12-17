import 'package:markdown/markdown.dart' as md;

import 'notes.dart';

class WikiSyntax extends md.InlineSyntax {
  WikiSyntax() : super(r'\[\[([^\[\]\r\n]+)\]\]', startCharacter: 0x5b);

  static String hrefFor(String name) => 'wiki:${Uri.encodeComponent(name)}';

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final name = match[1]!.trim();
    if (name.isEmpty) {
      parser.addNode(md.Text(match[0]!));
    } else {
      parser.addNode(
        md.Element.text('a', name)..attributes['href'] = hrefFor(name),
      );
    }
    return true;
  }
}

/// Resolve against a single notebook, never a filtered list or the filesystem.
Note? resolveWikiLink(Iterable<Note> notes, String target) {
  final name = target.trim().replaceFirst(
    RegExp(r'\.md$', caseSensitive: false),
    '',
  );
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
