import 'package:material_ui/material_ui.dart';

ThemeData angoonTheme(Brightness brightness, {bool mobilePreview = false}) =>
    ThemeData(
      platform: mobilePreview ? TargetPlatform.android : null,
      visualDensity: mobilePreview ? VisualDensity.standard : null,
      materialTapTargetSize: mobilePreview
          ? MaterialTapTargetSize.padded
          : null,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xff14685e),
        brightness: brightness,
      ),
    );
