import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';

import 'markdown_syntax.dart';

class Note {
  // Parse Markdown at most once per note when searching tags or backlinks.
  late final _references = extractReferences(markdown);
  late final Set<String> tags = tagToken.hasMatch(markdown)
      ? _references.tags
      : const {};
  late final Set<String> wikiTargets = markdown.contains('[[')
      ? _references.wikiTargets
      : const {};

  final String filename;
  final String title;
  final String markdown;
  final int modified;
  final int _bodyStart;
  String get body => markdown.substring(_bodyStart).trim();

  Note(
    this.filename,
    this.title,
    this.markdown, [
    this._bodyStart = 0,
    this.modified = 0,
  ]);

  static final headingPattern = RegExp(r'^\s*#[ \t]+([^\r\n]+)');

  factory Note.parse(String filename, String markdown, {int modified = 0}) {
    final heading = headingPattern.firstMatch(markdown);
    if (heading != null) {
      return Note(
        filename,
        heading[1]!.trim(),
        markdown,
        heading.end,
        modified,
      );
    }
    return Note(
      filename,
      filename.replaceFirst(RegExp(r'\.md$', caseSensitive: false), ''),
      markdown,
      0,
      modified,
    );
  }

  static const _fold = {
    'à': 'a',
    'â': 'a',
    'ä': 'a',
    'á': 'a',
    'ç': 'c',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'î': 'i',
    'ï': 'i',
    'í': 'i',
    'ô': 'o',
    'ö': 'o',
    'ó': 'o',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ú': 'u',
    'ÿ': 'y',
    'œ': 'oe',
    'æ': 'ae',
  };
  static final _accents = RegExp('[${_fold.keys.join()}\u0300-\u036f]');
  static String _plain(String value) =>
      value.replaceAllMapped(_accents, (m) => _fold[m[0]] ?? '');

  bool matches(String query) {
    final term = query.trim().toLowerCase();
    if (term.isEmpty) return true;
    if (term.startsWith('#') &&
        tagToken.matchAsPrefix(term)?.end == term.length) {
      return tags.contains(term);
    }
    return matchesName(term) || markdown.toLowerCase().contains(term);
  }

  bool matchesName(String query) {
    final term = query.trim().toLowerCase();
    final heading = title.toLowerCase();
    final path = filename.toLowerCase();
    if (heading.contains(term) || path.contains(term)) return true;
    final plain = _plain(term);
    return plain.isNotEmpty &&
        (_plain(heading).contains(plain) || _plain(path).contains(plain));
  }
}

Future<List<Note>> loadDemoNotes() async {
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  final paths = manifest.listAssets().where(
    (p) => p.startsWith('assets/notes/') && p.endsWith('.md'),
  );
  final notes = await Future.wait(
    paths.map(
      (path) async =>
          Note.parse(path.split('/').last, await rootBundle.loadString(path)),
    ),
  );
  return notes
    ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
}

Future<List<Note>> loadRepositoryNotes(
  Directory root, {
  bool skipHidden = false,
}) => Isolate.run(() => _readNotes(root, skipHidden));

// Traverse away from the UI isolate. A selected folder may contain many
// unrelated files, especially when testing with a project checkout.
List<Note> _readNotes(Directory root, bool skipHidden) {
  final notes = <Note>[];
  final folders = [root];
  final separator = Platform.pathSeparator;
  final offset = root.path.length + (root.path.endsWith(separator) ? 0 : 1);
  while (folders.isNotEmpty) {
    final folder = folders.removeLast();
    for (final entity in folder.listSync(followLinks: false)) {
      final name = entity.path.substring(
        entity.path.lastIndexOf(separator) + 1,
      );
      if (name.toLowerCase() == '.git' ||
          (skipHidden && name.startsWith('.'))) {
        continue;
      }
      if (entity is Directory) {
        folders.add(entity);
      } else if (entity is File && name.toLowerCase().endsWith('.md')) {
        final stat = entity.statSync();
        if (stat.type != FileSystemEntityType.file) continue;
        notes.add(
          Note.parse(
            entity.path.substring(offset).replaceAll(separator, '/'),
            entity.readAsStringSync(),
            modified: stat.modified.microsecondsSinceEpoch,
          ),
        );
      }
    }
  }
  return notes
    ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
}
