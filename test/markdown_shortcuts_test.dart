import 'package:angoon/editor.dart';
import 'package:angoon/markdown_controller.dart';
import 'package:angoon/markdown_shortcuts.dart';
import 'package:angoon/notes.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'editor_test.dart' show MemoryStore;

void main() {
  const tab = LogicalKeyboardKey.tab;
  const right = LogicalKeyboardKey.arrowRight;
  const left = LogicalKeyboardKey.arrowLeft;
  MarkdownController at(String source, String mark) {
    final c = MarkdownController(text: source);
    addTearDown(c.dispose);
    c.selection = TextSelection.collapsed(offset: source.indexOf(mark));
    return c;
  }

  test('Navigate, align, swap and extend a CRLF table', () {
    final c = at('Intro\r\nA | Long\r\n:-- | --:\r\n1 | a\\|b\r\nEnd', 'A');
    String selected() => c.selection.textInside(c.text);
    expect(markdownShortcut(c, tab), isTrue);
    expect(selected(), 'Long');
    expect(
      c.text,
      'Intro\r\n| A    | Long |\r\n| :--- | ---: |\r\n| 1    | a\\|b |\r\nEnd',
    );
    markdownShortcut(c, tab);
    expect(selected(), '1');
    markdownShortcut(c, tab, shift: true);
    expect(selected(), 'Long');
    markdownShortcut(c, left, alt: true);
    expect(selected(), 'Long');
    expect(c.text, contains('| ---: | :--- |\r\n| a\\|b | 1    |'));
    markdownShortcut(c, right, alt: true);
    markdownShortcut(c, tab);
    markdownShortcut(c, tab);
    expect(selected(), 'a\\|b');
    markdownShortcut(c, tab);
    expect(c.text, endsWith('|      |      |\r\nEnd'));
    expect(c.text.substring(c.selection.start), '     |      |\r\nEnd');
  });

  test('Cycle a nested ordered item both ways and keep the caret', () {
    final c = at('  3. apple', 'ple');
    for (final expected in ['[ ] apple', '[x] apple', 'apple']) {
      expect(markdownShortcut(c, right, alt: true), isTrue);
      expect(c.text, '  3. $expected');
      expect(c.text.substring(c.selection.start), 'ple');
    }
    markdownShortcut(c, left, alt: true);
    expect(c.text, '  3. [x] apple');
  });

  test('Plain text and fenced examples are untouched', () {
    final c = at('~~~md\n# Demo\n- todo\n~~~\nleft | right', 'Demo');
    expect(markdownShortcut(c, tab), isFalse);
    c.selection = TextSelection.collapsed(offset: c.text.indexOf('todo'));
    expect(markdownShortcut(c, right, alt: true), isFalse);
    c.selection = TextSelection.collapsed(offset: c.text.length);
    expect(markdownShortcut(c, tab), isFalse);
  });

  testWidgets('Desktop folds are visual only and list shortcuts autosave', (
    t,
  ) async {
    const source = '# A\nBody 📝\n## Nested\nmore\n# B\n- task';
    final store = MemoryStore();
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: NoteEditor(store, Note.parse('a.md', source)),
      ),
    );
    await t.pumpAndSettle();
    final field = t.widget<TextField>(find.byType(TextField));
    final c = field.controller!;
    String display() => c
        .buildTextSpan(
          context: t.element(find.byType(TextField)),
          style: null,
          withComposing: false,
        )
        .toPlainText();
    c.selection = const TextSelection.collapsed(offset: 2);
    await t.sendKeyEvent(tab);
    await t.pumpAndSettle();
    expect(display(), isNot(contains('Nested')));
    expect(display(), contains('# B'));
    expect(c.text, source);
    expect(store.writes, 0);
    c.selection = TextSelection.collapsed(offset: c.text.length);
    await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await t.sendKeyEvent(right);
    await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await t.pump(const Duration(milliseconds: 310));
    expect(
      store.entries['a.md']?.markdown,
      source.replaceFirst('- task', '- [ ] task'),
    );
    expect(display(), isNot(contains('Nested')));
    c.selection = const TextSelection.collapsed(offset: 2);
    await t.sendKeyEvent(tab);
    await t.pumpAndSettle();
    expect(display(), c.text);
  });
}
