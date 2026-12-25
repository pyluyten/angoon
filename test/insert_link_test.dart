import 'package:angoon/editor.dart';
import 'package:angoon/notes.dart';
import 'package:angoon/wiki_links.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'editor_test.dart' show MemoryStore;

void main() {
  test('Use an unambiguous path when titles collide or contain brackets', () {
    final first = Note.parse('one/list.md', '# Shopping');
    final second = Note.parse('two/list.md', '# Shopping');
    final third = Note.parse('book.md', '# [Draft]');
    final notes = [first, second, third];
    expect(wikiLinkFor(notes, second), '[[two/list]]');
    expect(wikiLinkFor(notes, third), '[[book]]');
  });
  for (final platform in [
    TargetPlatform.android,
    TargetPlatform.linux,
    TargetPlatform.windows,
  ]) {
    testWidgets('Insert and save a filtered link on $platform', (tester) async {
      final store = MemoryStore();
      final current = Note.parse('dog.md', '');
      final other = Note.parse('food.md', '# Liste de Courses');
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          home: NoteEditor(
            store,
            current,
            notebook: [current, other, Note.parse('z.md', '# Café')],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      final controller = tester.widget<TextField>(field).controller!;
      if (platform == TargetPlatform.android) {
        await tester.longPress(field);
      } else {
        await tester.tap(
          field,
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('Insert note link'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'dog.md'), findsNothing);
      expect(find.text('Café'), findsOneWidget);
      await tester.enterText(field.last, 'cours');
      await tester.pumpAndSettle();
      expect(find.text('Café'), findsNothing);
      await tester.tap(find.text('Liste de Courses'));
      await tester.pumpAndSettle();
      expect(controller.text, '[[Liste de Courses]]');
      expect(controller.selection.extentOffset, controller.text.length);
      await tester.pump(const Duration(milliseconds: 350));
      expect(store.entries['dog.md']?.markdown, controller.text);
    });
  }
}
