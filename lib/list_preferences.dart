import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'notes.dart';

enum NoteOrder {
  ascending('Titre de A à Z'),
  descending('Titre de Z à A'),
  recent('Plus récentes'),
  oldest('Plus anciennes');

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
  final ValueChanged<ThemeMode>? onThemeChanged;
  ThemeMode _themeMode = ThemeMode.system;
  ThemeMode get themeMode => _themeMode;
  set themeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    onThemeChanged?.call(mode);
  }

  NoteOrder order = NoteOrder.ascending;
  bool excerpts = true;
  File? _file;
  Future<void> _pending = Future.value();

  Future<void> load(String profile) async {
    final file = _file = File('$profile/list-settings');
    try {
      final lines = await file.readAsLines();
      order =
          NoteOrder.values
              .where((o) => o.name == lines.firstOrNull)
              .firstOrNull ??
          NoteOrder.ascending;
      excerpts = lines.elementAtOrNull(1) != 'false';
      themeMode =
          ThemeMode.values
              .where((m) => m.name == lines.elementAtOrNull(2))
              .firstOrNull ??
          ThemeMode.system;
    } on IOException {
      // First launch or a profile without readable preferences.
    } on FormatException {
      // Ignore damaged preferences without blocking access to notes.
    }
  }

  Future<void> save() {
    final file = _file;
    if (file == null) return Future.value();
    final data = '${order.name}\n$excerpts\n${themeMode.name}\n';
    final write = _pending.then((_) async {
      await file.parent.create(recursive: true);
      await file.writeAsString(data, flush: true);
    });
    _pending = write.catchError((Object _) {});
    return write;
  }
}
