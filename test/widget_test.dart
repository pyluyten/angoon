import 'package:angoon/wiki_links.dart';

import 'dart:io';

import 'package:angoon/main.dart';
import 'package:angoon/notes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test(
    'Every guide link resolves and every lesson links back into the notebook',
    () {
      final notes = Directory('assets/notes')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.md'))
          .map((f) => Note.parse(f.uri.pathSegments.last, f.readAsStringSync()))
          .toList();
      final home = notes.singleWhere((n) => n.title == 'Angoon basics');
      expect(
        home.wikiTargets,
        unorderedEquals(notes.where((n) => n != home).map((n) => n.title)),
      );
      for (final note in notes) {
        expect(note.tags, contains('#guide'));
        expect(note.wikiTargets, isNotEmpty);
        for (final target in note.wikiTargets) {
          final destination = resolveWikiLink(notes, target);
          expect(destination, isNotNull, reason: target);
          expect(backlinks(notes, destination!), contains(note));
        }
      }
    },
  );
  test('Use the file name as a fallback title', () {
    final note = Note.parse('carnet.md', 'Texte libre');
    expect(note.title, 'carnet');
    expect(note.body, 'Texte libre');
    expect(note.matches('CARNET.md'), isTrue);
  });

  testWidgets('List, filter, read and return to filtered results', (
    tester,
  ) async {
    await tester.pumpWidget(const Angoon());
    await tester.pumpAndSettle();
    expect(find.text('Links and backlinks'), findsOneWidget);
    final field = find.byType(TextField);
    await tester.enterText(field, '  BINOCULARS ');
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    await tester.tap(find.text('Tables and lists'));
    await tester.pumpAndSettle();
    expect(find.text('Tables and lists.md'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    await tester.enterText(field, 'zzzzz');
    await tester.pumpAndSettle();
    expect(find.text('No notes found'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Links and backlinks'), findsOneWidget);
  });

  testWidgets('Render Markdown in dark mode', (tester) async {
    final note = Note.parse(
      'Angoon basics.md',
      File('assets/notes/Angoon basics.md').readAsStringSync(),
    );
    await tester.pumpWidget(
      MaterialApp(theme: ThemeData.dark(), home: Reader(note)),
    );
    await tester.pumpAndSettle();
    final quote = tester
        .widgetList<RichText>(find.byType(RichText))
        .firstWhere(
          (w) => w.text.toPlainText().contains('Keep one file per note'),
        );
    final colors = Theme.of(tester.element(find.byType(Reader))).colorScheme;
    Color? color;
    void visit(InlineSpan span, Color? inherited) {
      final current = span.style?.color ?? inherited;
      if (span is TextSpan) {
        if (span.text?.contains('Keep one file') ?? false) color = current;
        span.children?.forEach((child) => visit(child, current));
      }
    }

    visit(quote.text, null);
    expect(color, colors.onSurface);
    expect(find.byType(Table), findsOneWidget);
    expect(find.byIcon(Icons.check_box), findsOneWidget);
    expect(find.byIcon(Icons.check_box_outline_blank), findsNWidgets(2));
    expect(find.text('Things to try', findRichText: true), findsWidgets);
    expect(
      find.textContaining('Weekend plans', findRichText: true),
      findsWidgets,
    );
  });
}
