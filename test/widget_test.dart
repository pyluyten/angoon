import 'dart:io';

import 'package:angoon/main.dart';
import 'package:angoon/notes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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
    expect(find.text('Walk along the canal'), findsOneWidget);
    final field = find.byType(TextField);
    await tester.enterText(field, '  HONEY ');
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    await tester.tap(find.text('Ginger lemonade'));
    await tester.pumpAndSettle();
    expect(find.text('lemonade.md'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    await tester.enterText(field, 'zzzzz');
    await tester.pumpAndSettle();
    expect(find.text('No notes found'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Walk along the canal'), findsOneWidget);
  });

  testWidgets('Render Markdown in dark mode', (tester) async {
    final note = Note.parse(
      'ideas.md',
      File('assets/notes/ideas.md').readAsStringSync(),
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
    expect(find.textContaining('git status', findRichText: true), findsWidgets);
  });
}
