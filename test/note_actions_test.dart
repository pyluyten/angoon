import 'package:angoon/notes.dart';
import 'package:angoon/reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'editor_test.dart' show MemoryStore;

void main() {
  testWidgets('Find and Tags stay visible while Done replaces the menu', (
    tester,
  ) async {
    final store = MemoryStore();
    final note = Note.parse('test.md', '# Title\nBody');
    await tester.pumpWidget(MaterialApp(home: Reader(note, store: store)));
    for (final label in ['Find in note', 'Tags', 'Note actions']) {
      expect(find.byTooltip(label), findsOneWidget);
    }
    await tester.tap(find.text('Body', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Note actions'), findsNothing);
    expect(find.byTooltip('Find in note'), findsOneWidget);
    expect(find.byTooltip('Done'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '# Title\nLatest draft');
    await tester.tap(find.byTooltip('Tags'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'travel');
    await tester.pump();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    final editor = tester.widget<TextField>(find.byType(TextField));
    expect(editor.controller!.text, contains('#travel'));
    expect(editor.controller!.text, endsWith('Latest draft'));
    await tester.tap(find.byTooltip('Done'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Note actions'), findsOneWidget);
    expect(store.entries[note.filename]!.markdown, contains('#travel'));
    expect(store.entries[note.filename]!.markdown, endsWith('Latest draft'));
  });
  testWidgets(
    'Find reveals a distant match and keeps it selected for editing',
    (tester) async {
      final store = MemoryStore();
      final source = '# Hello\n${'Line\n' * 90}HELLO!';
      final note = Note.parse('test.md', source);
      await tester.pumpWidget(MaterialApp(home: Reader(note, store: store)));
      await tester.tap(find.byTooltip('Find in note'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Find in note'),
        'hello',
      );
      await tester.pumpAndSettle();
      expect(find.text('1/2'), findsOneWidget);
      await tester.tap(find.byTooltip('Next match'));
      await tester.pumpAndSettle();
      expect(find.text('2/2'), findsOneWidget);
      final field = find.byWidgetPredicate((w) => w is TextField && w.expands);
      final editor = tester.widget<TextField>(field);
      expect(editor.controller!.selection.start, source.indexOf('HELLO'));
      final scroll = find.descendant(
        of: field,
        matching: find.byType(Scrollable),
      );
      expect(
        tester.state<ScrollableState>(scroll).position.pixels,
        greaterThan(0),
      );
      await tester.tap(find.byTooltip('Edit here'));
      await tester.pumpAndSettle();
      expect(editor.focusNode!.hasFocus, isTrue);
      expect(editor.controller!.selection.textInside(source), 'HELLO');
      expect(store.writes, 0);
      tester.testTextInput.enterText(source.replaceFirst('HELLO', 'World'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(store.entries['test.md']!.markdown, endsWith('World!'));
    },
  );

  testWidgets('Create a tag from an open note and reopen its tag list', (
    tester,
  ) async {
    final store = MemoryStore();
    final note = Note.parse('test.md', '# Title\nBody');
    await tester.pumpWidget(MaterialApp(home: Reader(note, store: store)));
    Future<void> open() async {
      await tester.tap(find.byTooltip('Tags'));
      await tester.pumpAndSettle();
    }

    await open();
    await tester.enterText(find.byType(TextField), 'cuisine');
    await tester.pump();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(store.entries[note.filename]!.tags, contains('#cuisine'));
    await open();
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      true,
    );
  });
}
