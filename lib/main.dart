import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'desktop.dart';
import 'notebook.dart';
import 'theme.dart';

export 'notebook.dart' show Notebook;
export 'reader.dart' show Reader;

void main() => runApp(Angoon(linux: Platform.isLinux));

class Angoon extends StatelessWidget {
  final bool linux;
  const Angoon({super.key, this.linux = false});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Angoon',
    debugShowCheckedModeBanner: false,
    theme: angoonTheme(Brightness.light),
    darkTheme: angoonTheme(Brightness.dark),
    home: linux ? const DesktopNotebook() : const Notebook(),
  );
}
