import 'dart:io';

import 'package:flutter/services.dart';

class Note {
  final String filename;
  final String title;
  final String body;

  const Note(this.filename, this.title, this.body);

  factory Note.parse(String filename, String markdown) {
    final lines = markdown.trim().split('\n');
    final heading = lines.first.trim();
    if (heading.startsWith('# ')) {
      return Note(
        filename,
        heading.substring(2).trim(),
        lines.skip(1).join('\n').trim(),
      );
    }
    return Note(
      filename,
      filename.replaceFirst(RegExp(r'\.md$'), ''),
      markdown.trim(),
    );
  }

  bool matches(String query) {
    final term = query.trim().toLowerCase();
    return [
      title,
      body,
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

Future<List<Note>> loadRepositoryNotes(Directory root) async {
  final notes = <Note>[];
  Future<void> visit(Directory folder) async {
    await for (final entity in folder.list(followLinks: false)) {
      if (entity.uri.pathSegments
              .where((part) => part.isNotEmpty)
              .last
              .toLowerCase() ==
          '.git') {
        continue;
      }
      if (entity is Directory) {
        await visit(entity);
      } else if (entity is File && entity.path.toLowerCase().endsWith('.md')) {
        final relative = entity.path.substring(root.path.length + 1);
        notes.add(Note.parse(relative, await entity.readAsString()));
      }
    }
  }

  await visit(root);
  return notes
    ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
}
