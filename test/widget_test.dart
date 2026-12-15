import 'dart:io';

import 'package:angoon/main.dart';
import 'package:angoon/notes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Sans titre, le nom du fichier sert de titre', () {
    final note = Note.parse('carnet.md', 'Texte libre');
    expect(note.title, 'carnet');
    expect(note.body, 'Texte libre');
    expect(note.matches('CARNET.md'), isTrue);
  });

  testWidgets('Lister, filtrer, lire et revenir au filtre', (tester) async {
    await tester.pumpWidget(const Angoon());
    await tester.pumpAndSettle();
    expect(find.text('Balade au bord du canal'), findsOneWidget);
    final field = find.byType(TextField);
    await tester.enterText(field, '  MIEL ');
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    await tester.tap(find.text('Citronnade au gingembre'));
    await tester.pumpAndSettle();
    expect(find.text('cuisine.md'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    await tester.enterText(field, 'zzzzz');
    await tester.pumpAndSettle();
    expect(find.text('Aucune note trouvée'), findsOneWidget);
    await tester.tap(find.byTooltip('Effacer'));
    await tester.pumpAndSettle();
    expect(find.text('Balade au bord du canal'), findsOneWidget);
  });

  testWidgets('Rendu Markdown du carnet en thème sombre', (tester) async {
    final note = Note.parse(
      'idees.md',
      File('assets/notes/idees.md').readAsStringSync(),
    );
    await tester.pumpWidget(
      MaterialApp(theme: ThemeData.dark(), home: Reader(note)),
    );
    await tester.pumpAndSettle();
    final quote = tester
        .widgetList<RichText>(find.byType(RichText))
        .firstWhere(
          (w) => w.text.toPlainText().contains('Garder un fichier par note'),
        );
    final colors = Theme.of(tester.element(find.byType(Reader))).colorScheme;
    Color? color;
    void visit(InlineSpan span, Color? inherited) {
      final current = span.style?.color ?? inherited;
      if (span is TextSpan) {
        if (span.text?.contains('Garder un fichier') ?? false) color = current;
        span.children?.forEach((child) => visit(child, current));
      }
    }

    visit(quote.text, null);
    expect(color, colors.onSurface);
    expect(find.byType(Table), findsOneWidget);
    expect(find.byIcon(Icons.check_box), findsOneWidget);
    expect(find.byIcon(Icons.check_box_outline_blank), findsNWidgets(2));
    expect(find.text('À tester', findRichText: true), findsWidgets);
    expect(find.textContaining('git status', findRichText: true), findsWidgets);
  });
}
