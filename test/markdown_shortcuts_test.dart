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

  test(
    'Tab completes a separator from the header and starts the first row',
    () {
      final c = at('| nouveua | tableau\n|-', '|-');
      c.selection = TextSelection.collapsed(offset: c.text.length);
      expect(markdownShortcut(c, tab), isTrue);
      expect(
        c.text,
        '| nouveua | tableau |\n| ------- | ------- |\n|         |         |',
      );
      expect(c.selection.extentOffset, c.text.lastIndexOf('\n') + 3);
      expect(c.selection.isCollapsed, isTrue);
    },
  );

  test('Complete only valid partial rules and retain existing data', () {
    final c = at('A | B | C\n| :- | -:\n1 | 2 | 3', '-:');
    expect(markdownShortcut(c, tab), isTrue);
    expect(c.text, contains('| :--- | ---: | --- |'));
    expect(c.selection.textInside(c.text), '1');
    for (final separator in ['|', '|- text', '|-|-|-']) {
      final invalid = at('| A | B\n$separator', '\n');
      invalid.selection = TextSelection.collapsed(offset: invalid.text.length);
      expect(markdownShortcut(invalid, tab), isFalse);
    }
  });

  const up = LogicalKeyboardKey.arrowUp;
  const down = LogicalKeyboardKey.arrowDown;

  test('Move a list subtree, but never cross its parent or a paragraph', () {
    const original =
        'Title\n- first\n  - child\n  - second\n- [x] last\n  details\nEnd';
    final c = at(original, 'first');
    markdownShortcut(c, up, alt: true);
    expect(c.text, original);
    markdownShortcut(c, down, alt: true);
    expect(
      c.text,
      'Title\n- [x] last\n  details\n- first\n  - child\n  - second\nEnd',
    );
    expect(c.selection.extentOffset, c.text.indexOf('first'));
    markdownShortcut(c, up, alt: true);
    expect(c.text, original);
    c.selection = TextSelection.collapsed(offset: c.text.indexOf('child'));
    markdownShortcut(c, up, alt: true);
    expect(c.text, original);
    markdownShortcut(c, down, alt: true);
    expect(c.text, contains('  - second\n  - child\n- [x] last'));
    final moved = c.text;
    markdownShortcut(c, down, alt: true);
    expect(c.text, moved);
  });

  test('Preserve numbering, blank lines, CRLF and caret across moves', () {
    const original = '9. short\r\n\r\n10. longer';
    final c = at(original, 'longer');
    markdownShortcut(c, up, alt: true);
    expect(c.text, '9. longer\r\n\r\n10. short');
    expect(c.selection.extentOffset, 3);
    markdownShortcut(c, down, alt: true);
    expect(c.text, original);
    expect(c.selection.extentOffset, original.indexOf('longer'));
  });

  test('Move only table data, retaining cell selection and spacing', () {
    const original = 'A | B\r\n---|---\r\na | first\r\nlong|second';
    final c = at(original, 'first');
    c.selection = TextSelection(
      baseOffset: original.indexOf('first'),
      extentOffset: original.indexOf('first') + 5,
    );
    markdownShortcut(c, up, alt: true);
    expect(c.text, original);
    markdownShortcut(c, down, alt: true);
    expect(c.text, 'A | B\r\n---|---\r\nlong|second\r\na | first');
    expect(c.selection.textInside(c.text), 'first');
    markdownShortcut(c, down, alt: true);
    markdownShortcut(c, up, alt: true);
    expect(c.text, original);
    for (final offset in [0, original.indexOf('---')]) {
      c.selection = TextSelection.collapsed(offset: offset);
      markdownShortcut(c, down, alt: true);
      expect(c.text, original);
    }
    expect(markdownShortcut(c, up), isFalse);
  });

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
