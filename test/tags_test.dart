import 'package:angoon/notebook.dart';
import 'package:angoon/notes.dart';
import 'package:angoon/reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'editor_test.dart' show MemoryStore;

void main() {
  testWidgets('Tag taps leave wiki history and replace the active search', (
    t,
  ) async {
    final store = MemoryStore();
    for (final entry in {
      'start': '# Start\n\n[[sport]]',
      'sport': '# Sport\n\nToday #Gym!',
      'second': '# Second\n\n#gym',
      'other': '# Other\n\n#gymnastics',
    }.entries) {
      await store.save(await store.create(entry.key), entry.value);
    }
    await t.pumpWidget(
      MaterialApp(
        home: Notebook(previewNotes: const [], previewStore: store),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'star');
    await t.pumpAndSettle();
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    await t.tapOnText(find.textRange.ofSubstring('sport'));
    await t.pumpAndSettle();
    await t.tapOnText(find.textRange.ofSubstring('#Gym'));
    await t.pumpAndSettle();
    expect(
      t.widget<TextField>(find.byType(TextField)).controller!.text,
      '#Gym',
    );
    expect(find.text('Sport'), findsOneWidget);
    expect(find.text('Second'), findsOneWidget);
    expect(find.text('Other'), findsNothing);
    expect(find.text('Start'), findsNothing);
  });

  test('Headings, tags and ordinary text remain distinct', () {
    final note = Note.parse(
      'log.md',
      '# Training #Gym\n## Cuisine\n#gym (#Été-2026), #meal_prep',
    );
    expect(note.title, 'Training #Gym');
    expect(note.tags, {'#gym', '#été-2026', '#meal_prep'});
    expect(note.matches(' #GYM '), isTrue);
    expect(note.matches('#été'), isFalse);
    expect(note.matches('cuisine'), isTrue);
    expect(note.matches('#cuisine'), isFalse);
    final first = Note.parse('food.md', '#cuisine\nSoup');
    expect(first.title, 'food');
    expect(first.body, startsWith('#cuisine'));
    expect(first.matches('#cuisine'), isTrue);
    expect(Note.parse('a.md', '#\tTitle').title, 'Title');
  });

  test('Ignore code, escaped tags, fragments and wiki targets', () {
    final note = Note.parse('a.md', r'''## Heading
##invalid C#sharp https://example.org/#anchor \#escaped
[site](#section) [[#wiki]] `#code`

~~~md
#sample
~~~
#valid''');
    expect(note.tags, {'#valid'});
  });

  testWidgets('Search filters on the entire tag in list and grid', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Notebook(
          previewNotes: [
            Note.parse('a.md', '# First\n#Gym'),
            Note.parse('b.md', '# Second\n#gymnastics'),
            Note.parse('c.md', '# Gym'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '#gym');
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    await tester.tap(find.byTooltip('Grid view'));
    await tester.pumpAndSettle();
    expect(find.text('First'), findsOneWidget);
    expect(find.text('Second'), findsNothing);
    expect(find.text('Gym'), findsNothing);
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Second'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('Tags retain inline styling in $brightness', (tester) async {
      final theme = ThemeData(brightness: brightness);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Reader(
            Note.parse('a.md', '# Schedule\nToday #gym and #cuisine.'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tags = <String>[];
      void visit(InlineSpan span) {
        if (span is! TextSpan) return;
        if (span.style?.backgroundColor == theme.colorScheme.primaryContainer) {
          expect(span.style?.color, theme.colorScheme.onPrimaryContainer);
          tags.add(span.text!);
        }
        span.children?.forEach(visit);
      }

      for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
        visit(rich.text);
      }
      expect(tags, ['#gym', '#cuisine']);
    });
  }
}
