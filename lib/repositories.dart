import 'dart:convert';
import 'dart:io';

import 'git_engine.dart';
import 'linux_engine.dart';

// These keys also identify existing notebooks in saved profiles.
const localBook = 'Carnet local';
const legacyBook = 'Dépôt Git';

String bookLabel(String key) => switch (key) {
  localBook => 'Local notebook',
  legacyBook => 'Git repository',
  _ => key,
};

/// The original checkout stays at profile/notes. A new notebook gets its
/// own vault, host pins and checkout. Only encoded names enter paths.
class Repositories {
  Repositories(this.profile);
  final NativeGitEngine profile;
  final Map<String, NativeGitEngine> _books = {};
  Iterable<String> get names => _books.keys;
  String? active;
  NativeGitEngine get current => _books[active] ?? profile;
  NativeGitEngine operator [](String name) => _books[name]!;

  static String? validate(String name) {
    if (name.isEmpty ||
        utf8.encode(name).length > 96 ||
        RegExp(r'[/\\\x00-\x1f]').hasMatch(name) ||
        ['.', '..', legacyBook, localBook].contains(name)) {
      return 'Choose a short, non-reserved name without a path.';
    }
    return null;
  }

  static String _id(String name) =>
      base64Url.encode(utf8.encode(name)).replaceAll('=', '');

  static Future<bool> _directory(String path) async {
    final type = await FileSystemEntity.type(path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return false;
    if (type != FileSystemEntityType.directory) {
      throw const FileSystemException('Invalid repository folder');
    }
    return true;
  }

  NativeGitEngine _engine(String root, String id) => profile is LinuxGitEngine
      ? LinuxGitEngine(Directory('$root/repositories/$id'))
      : profile is WindowsGitEngine
      ? WindowsGitEngine(id)
      : AndroidGitEngine(id);

  Future<void> load() async {
    final root = await profile.root;
    if (await profile.notebook() != null) _books[legacyBook] = profile;
    final parent = Directory('$root/repositories');
    if (await _directory(parent.path)) {
      await for (final folder in parent.list(followLinks: false)) {
        if (folder is! Directory) continue;
        final id = folder.path.split(Platform.pathSeparator).last;
        String name;
        try {
          name = utf8.decode(base64Url.decode(base64Url.normalize(id)));
        } on FormatException {
          continue;
        }
        if (validate(name) != null ||
            _id(name) != id ||
            !await _directory('${folder.path}/notes')) {
          continue;
        }
        _books[name] = _engine(root, id);
      }
    }
    try {
      final last = await File('$root/active-book').readAsString();
      if (_books.containsKey(last)) active = last;
    } on IOException {
      // The selection is optional, including on upgrade.
    }
    active ??= names.firstOrNull;
  }

  Future<NativeGitEngine> prepare(String name) async {
    if (validate(name) != null || _books.containsKey(name)) {
      throw const FormatException('Name unavailable.');
    }
    final root = await profile.root;
    final id = _id(name);
    for (final path in ['$root/repositories', '$root/repositories/$id']) {
      if (!await _directory(path)) {
        await Directory(path).create(recursive: true);
      }
    }
    final engine = _engine(root, id);
    if (await _directory('${await engine.root}/notes')) {
      throw const FormatException('This repository already exists.');
    }
    return engine;
  }

  Future<void> _pending = Future.value();

  Future<void> select(String name) {
    if (!_books.containsKey(name)) throw StateError('Unknown repository');
    active = name;
    return _pending = _pending.then((_) => _remember(name));
  }

  Future<void> _remember(String name) async {
    try {
      await File('${await profile.root}/active-book')
          .writeAsString(name, flush: true);
    } on IOException {
      // A read-only profile still allows opening a notebook.
    }
  }

  Future<void> register(String name, NativeGitEngine engine) async {
    if (await engine.notebook() == null) throw StateError('Incomplete clone');
    _books[name] = engine;
    await select(name);
  }

  Future<void> remove(String name) async {
    final engine = this[name];
    final root = await profile.root;
    final home = name == legacyBook ? root : '$root/repositories/${_id(name)}';
    if (home != await engine.root ||
        (name != legacyBook && !await _directory('$root/repositories')) ||
        !await _directory(home) ||
        !await _directory('$home/notes') ||
        !await _directory('$home/notes/.git')) {
      throw StateError('Cannot remove an unrecognized Git folder.');
    }
    // Never delete the profile itself, its local notebook, or a linked folder.
    final checkout = Directory('$home/notes');
    final trash = await Directory(home).createTemp('.remove-');
    try {
      final moved = await checkout.rename('${trash.path}/notes');
      try {
        await moved.delete(recursive: true);
      } on FileSystemException {
        if (await moved.exists()) await moved.rename(checkout.path);
        rethrow;
      }
    } finally {
      try {
        await trash.delete();
      } on IOException {
        // Never recursively delete a folder that could not be restored.
      }
    }
    _books.remove(name);
    if (active == name) {
      active = names.firstOrNull;
      if (active != null) await select(active!);
    }
  }
}
