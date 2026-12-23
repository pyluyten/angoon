import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'gist.dart';
import 'gist_store.dart';
import 'notes.dart';
import 'theme.dart';

enum NoteOrder {
  ascending('Title A–Z'),
  descending('Title Z–A'),
  recent('Newest first'),
  oldest('Oldest first');

  const NoteOrder(this.label);
  final String label;

  int compare(Note a, Note b) {
    final title = a.title.toLowerCase().compareTo(b.title.toLowerCase());
    final primary = switch (this) {
      ascending => title,
      descending => -title,
      recent => b.modified.compareTo(a.modified),
      oldest => a.modified.compareTo(b.modified),
    };
    if (primary != 0) return primary;
    return title != 0 ? title : a.filename.compareTo(b.filename);
  }
}

class ListPreferences {
  ListPreferences({this.onThemeChanged});
  final VoidCallback? onThemeChanged;
  ThemeMode _themeMode = ThemeMode.system;
  ThemeMode get themeMode => _themeMode;
  set themeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    onThemeChanged?.call();
  }

  Accent _accent = Accent.teal;
  Accent get accent => _accent;
  set accent(Accent value) {
    if (_accent == value) return;
    _accent = value;
    onThemeChanged?.call();
  }

  NoteOrder order = NoteOrder.ascending;
  GistStore? gistStore;
  String gistUrl = defaultGistUrl;
  bool excerpts = true;
  bool grid = false;
  bool rememberView = true;
  File? _file;
  Future<void> _pending = Future.value();

  Future<void> load(String profile) async {
    if (!Platform.isLinux ||
        Platform.environment['ANGOON_SESSION_KEY'] != '1') {
      gistStore = GistStore(profile);
    }
    final file = _file = File('$profile/list-settings');
    try {
      final lines = await file.readAsLines();
      order =
          NoteOrder.values
              .where((o) => o.name == lines.firstOrNull)
              .firstOrNull ??
          NoteOrder.ascending;
      gistUrl =
          gistUri(lines.elementAtOrNull(6) ?? '')?.toString() ?? defaultGistUrl;
      rememberView = lines.elementAtOrNull(4) != 'false';
      grid = rememberView && lines.elementAtOrNull(5) == 'grid';
      excerpts = lines.elementAtOrNull(1) != 'false';
      themeMode =
          ThemeMode.values
              .where((m) => m.name == lines.elementAtOrNull(2))
              .firstOrNull ??
          ThemeMode.system;
      accent =
          Accent.values
              .where((a) => a.name == lines.elementAtOrNull(3))
              .firstOrNull ??
          Accent.teal;
    } on IOException {
      // First launch or a profile without readable preferences.
    } on FormatException {
      // Ignore damaged preferences without blocking access to notes.
    }
  }

  Future<void> save() {
    final file = _file;
    if (file == null) return Future.value();
    final data =
        '${order.name}\n$excerpts\n${themeMode.name}\n${accent.name}\n'
        '$rememberView\n${rememberView && grid ? 'grid' : 'list'}\n$gistUrl\n';
    final write = _pending.then((_) async {
      await file.parent.create(recursive: true);
      await file.writeAsString(data, flush: true);
    });
    _pending = write.catchError((Object _) {});
    return write;
  }
}
