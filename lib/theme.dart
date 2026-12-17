import 'package:material_ui/material_ui.dart';

enum Accent {
  blue('Blue', Color(0xff3584e4)),
  teal('Teal', Color(0xff2190a4)),
  green('Green', Color(0xff3a944a)),
  yellow('Yellow', Color(0xffc88800)),
  orange('Orange', Color(0xffed5b00)),
  red('Red', Color(0xffe62d42)),
  pink('Pink', Color(0xffd56199)),
  purple('Purple', Color(0xff9141ac)),
  slate('Slate', Color(0xff6f8396));

  const Accent(this.label, this.color);
  final String label;
  final Color color;
}

ThemeData angoonTheme(
  Brightness brightness, {
  bool mobilePreview = false,
  Accent accent = Accent.teal,
}) => ThemeData(
  platform: mobilePreview ? TargetPlatform.android : null,
  visualDensity: mobilePreview ? VisualDensity.standard : null,
  materialTapTargetSize: mobilePreview ? MaterialTapTargetSize.padded : null,
  colorScheme: ColorScheme.fromSeed(
    seedColor: accent.color,
    brightness: brightness,
  ),
);

TextStyle tagStyle(ColorScheme colors) => TextStyle(
  color: colors.onPrimaryContainer,
  backgroundColor: colors.primaryContainer,
  fontWeight: FontWeight.w600,
);
