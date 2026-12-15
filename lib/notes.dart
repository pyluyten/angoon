import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';

class Note {
  final String filename;
  final String title;
  final String markdown;
  final int modified;
  final int _bodyStart;
  String get body => markdown.substring(_bodyStart).trim();

  const Note(
    this.filename,
    this.title,
    this.markdown, [
    this._bodyStart = 0,
    this.modified = 0,
  ]);

  factory Note.parse(String filename, String markdown, {int modified = 0}) {
    final heading = RegExp(r'^\s*# ([^\r\n]+)').firstMatch(markdown);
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

  bool matches(String query) {
    final term = query.trim().toLowerCase();
    return [
      title,
      markdown,
      filename,
    ].any((field) => field.toLowerCase().contains(term));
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
  final offset = root.path.length + (root.path.endsWith('/') ? 0 : 1);
  while (folders.isNotEmpty) {
    final folder = folders.removeLast();
    for (final entity in folder.listSync(followLinks: false)) {
      final name = entity.path.substring(entity.path.lastIndexOf('/') + 1);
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
            entity.path.substring(offset),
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
