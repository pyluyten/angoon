import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'desktop.dart';
import 'list_preferences.dart';
import 'notebook.dart';
import 'theme.dart';

export 'notebook.dart' show Notebook;
export 'reader.dart' show Reader;

void main() => runApp(Angoon(linux: Platform.isLinux));

class Angoon extends StatefulWidget {
  final bool linux;
  const Angoon({super.key, this.linux = false});

  @override
  State<Angoon> createState() => _AngoonState();
}

class _AngoonState extends State<Angoon> {
  late final preferences = ListPreferences(
    onThemeChanged: () {
      if (mounted) setState(() {});
    },
  );

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Angoon',
    debugShowCheckedModeBanner: false,
    theme: angoonTheme(Brightness.light, accent: preferences.accent),
    darkTheme: angoonTheme(Brightness.dark, accent: preferences.accent),
    themeMode: preferences.themeMode,
    home: widget.linux
        ? DesktopNotebook(settings: preferences)
        : Notebook(previewSettings: preferences),
  );
}
