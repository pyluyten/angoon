import 'dart:io';

import 'notes.dart';

String suggestedName(DateTime now) => now
    .toIso8601String()
    .substring(0, 19)
    .replaceAll('T', '_')
    .replaceAll(':', '-');

String filenameFor(String input) {
  final name = input
      .trim()
      .replaceFirst(RegExp(r'\.md$', caseSensitive: false), '')
      .trim();
  if (name.isEmpty ||
      name.startsWith('.') ||
      RegExp(r'[/\\\x00-\x1f]').hasMatch(name)) {
    throw const FormatException('Choisis un nom sans chemin ni point initial.');
  }
  return '$name.md';
}

class NoteStore {
  NoteStore(this.directory);
  final Directory directory;

  // Seed the private notebook once, independently of any Git checkout.
  static Future<NoteStore> local(String root) async {
    final folder = Directory('$root/local');
    if (!await folder.exists()) {
      await Directory(root).create(recursive: true);
      final staging = await Directory(root).createTemp('.local-');
      try {
        for (final note in await loadDemoNotes()) {
          await File('${staging.path}/${note.filename}')
              .writeAsString(note.markdown);
        }
        await staging.rename(folder.path);
      } finally {
        if (await staging.exists()) await staging.delete(recursive: true);
      }
    }
    return NoteStore(folder);
  }

  Future<List<Note>> read() => loadRepositoryNotes(directory);

  Future<Note> create(String input) async {
    final filename = filenameFor(input);
    final file = File('${directory.path}/$filename');
    await checkParents(filename);
    try {
      await file.create(exclusive: true);
    } on PathExistsException {
      throw const FormatException('Ce nom existe déjà. Choisis-en un autre.');
    }
    return Note.parse(filename, '');
  }

  Future<void> checkParents(String filename) async {
    final parts = filename.split('/');
    if (!filename.toLowerCase().endsWith('.md') ||
        parts.any(
          (p) =>
              p.isEmpty || p == '.' || p == '..' || p.toLowerCase() == '.git',
        )) {
      throw const FormatException('Chemin de note invalide.');
    }
    var path = directory.path;
    for (final part in parts) {
      if (await FileSystemEntity.type(path, followLinks: false) !=
          FileSystemEntityType.directory) {
        throw const FormatException('Dossier déplacé ou remplacé.');
      }
      path = '$path/$part';
    }
  }

  Future<File> _checkedFile(Note note) async {
    await checkParents(note.filename);
    final file = File('${directory.path}/${note.filename}');
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        await file.readAsString() != note.markdown) {
      throw FormatException('Fichier modifié ou déplacé : ${note.filename}');
    }
    return file;
  }

  Future<void> deleteNotes(List<Note> notes) async {
    // Refuse the whole selection if any snapshot is already stale.
    for (final note in notes) {
      await _checkedFile(note);
    }
    for (final note in notes) {
      final file = await _checkedFile(note);
      await file.delete();
    }
  }

  Future<Note> save(Note previous, String markdown) async {
    await checkParents(previous.filename);
    final file = File('${directory.path}/${previous.filename}');
    final temp = await file.parent.createTemp('.angoon-');
    try {
      final staged = await File('${temp.path}/draft')
          .writeAsString(markdown, flush: true);
      await checkParents(previous.filename);
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
              FileSystemEntityType.file ||
          await file.readAsString() != previous.markdown) {
        throw const FormatException(
          'Fichier modifié ou déplacé. Copie ton brouillon avant de quitter.',
        );
      }
      await staged.rename(file.path);
      return Note.parse(previous.filename, markdown);
    } finally {
      if (await temp.exists()) await temp.delete(recursive: true);
    }
  }
}
