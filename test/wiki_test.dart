import 'package:angoon/markdown_syntax.dart';
import 'package:angoon/notebook.dart';
import 'package:angoon/notes.dart';
import 'package:angoon/wiki_links.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import 'editor_test.dart' show MemoryStore;

void main() {
  test('Wiki syntax keeps code, escaped brackets and regular links intact', () {
    final html = md.markdownToHtml(
      r'''Try [[cuisine]] and [[Café noir]] and [site](https://example.org).

`[[code]]` \[[literal]]

```
[[sample]]
```''',
      inlineSyntaxes: [WikiSyntax()],
    );
    expect(html, contains('href="wiki:cuisine"'));
    expect(html, contains('href="wiki:Caf%C3%A9%20noir"'));
    expect(html, contains('href="https://example.org"'));
    expect('href="wiki:'.allMatches(html).length, 2);
  });

  test(
    'Resolve file names, titles and subfolders without guessing or escaping',
    () {
      final a = Note.parse('recipes/Cuisine.md', '# Recipes');
      final b = Note.parse('other/cuisine.md', '# More');
      expect(resolveWikiLink([a], 'cuisine'), same(a));
      expect(resolveWikiLink([a], 'recipes'), same(a));
      expect(resolveWikiLink([a, b], 'other/cuisine.md'), same(b));
      expect(resolveWikiLink([a], 'new note'), isNull);
      for (final link in [
        'cuisine',
        '../secret',
        '.git/config',
        '/outside',
        'missing/name',
        r'..\outside',
      ]) {
        expect(() => resolveWikiLink([a, b], link), throwsFormatException);
      }
    },
  );

  testWidgets('Read-only notebooks allow navigation but reject creation', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: Notebook(
          previewNotes: [
            Note.parse('a.md', '# Alpha\n\n[[beta]]'),
            Note.parse('beta.md', '# Second\n\n[[missing]]'),
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Alpha'));
    await t.pumpAndSettle();
    await t.tapOnText(find.textRange.ofSubstring('beta'));
    await t.pumpAndSettle();
    await t.tapOnText(find.textRange.ofSubstring('missing'));
    await t.pumpAndSettle();
    expect(find.text('beta.md'), findsOneWidget);
    expect(find.textContaining('read only'), findsOneWidget);
  });

  testWidgets('Wiki taps open filtered notes, create once and navigate back', (
    t,
  ) async {
    final store = MemoryStore();
    await store.save(
      await store.create('start'),
      '# Start\n\nFaire la [[cuisine]] ce soir.',
    );
    await store.save(
      await store.create('Cuisine'),
      '# Recipes\n\n[[Café noir]]',
    );
    await t.pumpWidget(
      MaterialApp(
        home: Notebook(previewNotes: const [], previewStore: store),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'star');
    await t.pumpAndSettle();
    expect(find.text('Recipes'), findsNothing);
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    Future<void> tapLink(String label) async {
      await t.tapOnText(find.textRange.ofSubstring(label));
      await t.pumpAndSettle();
    }

    await tapLink('cuisine');
    expect(find.text('Cuisine.md'), findsOneWidget);
    await tapLink('Café noir');
    expect(find.text('Café noir.md'), findsOneWidget);
    expect(store.entries.keys, ['start.md', 'Cuisine.md', 'Café noir.md']);
    await t.tap(find.text('Café noir', findRichText: true));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '# Coffee');
    await t.tap(find.byTooltip('Done'));
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Cuisine.md'), findsOneWidget);
    await tapLink('Café noir');
    expect(find.text('Coffee', findRichText: true), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('start.md'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Start'), findsWidgets);
    expect(find.text('Recipes'), findsNothing);
  });
}
