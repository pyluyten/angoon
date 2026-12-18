import 'package:angoon/notebook.dart';
import 'package:angoon/notes.dart';
import 'package:angoon/wiki_links.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test(
    'Backlinks use wiki resolution, ignore code and list each source once',
    () {
      final current = Note.parse('os/linux.md', '# Kernel\n[[linux]]');
      final first = Note.parse('first.md', '[[Linux.md]] and [[linux]]');
      final second = Note.parse('second.md', '**[[Kernel]]**');
      final third = Note.parse('third.md', '[[os/Linux]]');
      final ignored = Note.parse('ignored.md', r'''
Linux [[linux mint]] [[../linux]] [[missing/linux]]
\[[linux]] `[[linux]]` [Linux](linux.md)

```
[[linux]]
```
''');
      final notes = [current, first, second, third, ignored];
      expect(backlinks(notes, current), [first, second, third]);
      notes.add(Note.parse('another/linux.md', '# Kernel'));
      expect(backlinks(notes, current), [third]);
    },
  );

  testWidgets('Backlinks open sources outside the search and support Back', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: Notebook(
          previewNotes: [
            Note.parse('linux.md', '# Penguin'),
            Note.parse('os/install.md', '# Install\n\nSee [[linux]]'),
            Note.parse('unrelated.md', '# Other'),
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Peng');
    await t.pumpAndSettle();
    await t.tap(find.text('Penguin'));
    await t.pumpAndSettle();
    Future<void> openMenu() async {
      await t.tap(find.byTooltip('Note actions'));
      await t.pumpAndSettle();
      await t.tap(find.text('Backlinks'));
      await t.pumpAndSettle();
    }

    await openMenu();
    expect(find.text('os/install.md'), findsOneWidget);
    expect(find.text('Other'), findsNothing);
    await t.tap(find.text('Install'));
    await t.pumpAndSettle();
    expect(find.text('os/install.md'), findsOneWidget);
    await openMenu();
    expect(find.text('No other notes link to this note.'), findsOneWidget);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.text('linux.md'), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.text('Peng'), findsOneWidget);
    expect(find.text('Install'), findsNothing);
  });
}
