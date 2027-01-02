import 'package:angoon/markdown_controller.dart';
import 'package:angoon/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('Preserve Markdown and highlight syntax in $brightness', (
      t,
    ) async {
      const source =
          '# Été 🌱\r\n- [x] **fait** et _suite_ ~~retiré~~\n'
          '- first\n-\n- second\n- \n- third\n---\n'
          'Plain\n-\nHeading\n--\n'
          'Lunch #cuisine\n'
          '> [lien](https://example.org) et `code`\n'
          '~~~dart\n**brut**\n~~~\n'
          '| A | B |\n|---|---|\n\\*non italique\\*\n';
      final controller = MarkdownController(text: source);
      addTearDown(controller.dispose);
      await t.pumpWidget(
        MaterialApp(
          theme: angoonTheme(brightness),
          home: Scaffold(
            body: TextField(controller: controller, maxLines: null),
          ),
        ),
      );
      final context = t.element(find.byType(TextField));
      TextSpan build() =>
          controller.buildTextSpan(context: context, withComposing: true);
      final tree = build();
      expect(tree.toPlainText(), source);
      TextStyle? style(String text) => tree.children!
          .whereType<TextSpan>()
          .firstWhere((s) => s.text == text)
          .style;
      expect(style('# Été 🌱\r')?.color, Theme.of(context).colorScheme.primary);
      expect(
        style('#cuisine')?.backgroundColor,
        Theme.of(context).colorScheme.primaryContainer,
      );
      for (final item in ['first', 'second', 'third', 'Plain']) {
        expect(
          style(item)?.color,
          isNot(Theme.of(context).colorScheme.primary),
          reason: item,
        );
      }
      expect(style('Heading')?.color, Theme.of(context).colorScheme.primary);
      expect(style('- [x] ')?.fontWeight, FontWeight.bold);
      expect(style('**fait**')?.fontWeight, FontWeight.bold);
      expect(style('_suite_')?.fontStyle, FontStyle.italic);
      expect(style('~~retiré~~')?.decoration, TextDecoration.lineThrough);
      expect(
        style('[lien](https://example.org)')?.decoration,
        TextDecoration.underline,
      );
      expect(style('`code`')?.fontFamily, 'monospace');
      expect(style('**brut**')?.fontFamily, 'monospace');
      expect(style('|---|---|')?.color, isNotNull);
      final i = source.indexOf('fait');
      final value = TextEditingValue(
        text: source,
        selection: TextSelection.collapsed(offset: i + 4),
        composing: TextRange(start: i, end: i + 4),
      );
      controller.value = value;
      final composing = build();
      expect(composing.toPlainText(), source);
      expect(
        composing.children!
            .whereType<TextSpan>()
            .singleWhere((s) => s.text == 'fait')
            .style!
            .decoration!
            .contains(TextDecoration.underline),
        isTrue,
      );
      expect(controller.value, value);
    });
  }
}
