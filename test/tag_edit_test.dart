import 'package:angoon/notebook.dart';
import 'package:angoon/notes.dart';
import 'package:angoon/tag_edit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'editor_test.dart' show MemoryStore;

void main() {
  test('Add tags after the title or a leading blank line, preserving CRLF', () {
    final note = Note.parse('a.md', '# Title\r\n\r\nBody #Gym');
    expect(
      editTags(note, {'#gym': true, '#été': true}),
      '# Title\r\n\r\n#été\r\n\r\nBody #Gym',
    );
    expect(
      editTags(Note.parse('b.md', 'Body'), {'#new': true}),
      '\n#new\n\nBody',
    );
    expect(editTags(Note.parse('c.md', ''), {'#new': true}), '\n#new');
    expect(
      editTags(Note.parse('a.md', '# Title\n\n#first\n\nBody'), {'#new': true}),
      '# Title\n\n#new #first\n\nBody',
    );
  });

  test('Adding then removing the tag restores paragraph spacing', () {
    for (final source in [
      '# Title\n\nBody',
      'Body',
      '',
      '# Title\r\n\r\nBody',
    ]) {
      final tagged = editTags(Note.parse('a.md', source), {'#new': true});
      expect(editTags(Note.parse('a.md', tagged), {'#new': false}), source);
    }
  });

  test(
    'Remove all real instances without changing code, links or longer tags',
    () {
      const source = r'''# Title #Gym
Today #gym and #gymnastics
#GYM
`#gym` [[#gym]] [site](#gym) \#gym
~~~md
#gym
~~~
#gym!''';
      final edited = editTags(Note.parse('a.md', source), {'#gym': false});
      expect(edited, r'''# Title
Today and #gymnastics
`#gym` [[#gym]] [site](#gym) \#gym
~~~md
#gym
~~~
!''');
    },
  );

  testWidgets(
    'Edit tags across a filtered selection, preserve mixed tags and cancel',
    (t) async {
      final store = MemoryStore();
      for (final entry in {
        'a': '# First\n\n#shared #mixed',
        'b': '# Second\n\n#shared',
        'c': '# Third\n\n#outside',
      }.entries) {
        await store.save(await store.create(entry.key), entry.value);
      }
      await t.pumpWidget(
        MaterialApp(
          home: Notebook(previewNotes: const [], previewStore: store),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '#shared');
      await t.pumpAndSettle();
      await t.longPress(find.text('First'));
      await t.pumpAndSettle();
      await t.tap(find.text('Second'));
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap(find.byTooltip('Tags'));
      expect(find.text('1 of 2 notes'), findsOneWidget);
      await tap(find.text('#mixed'));
      await tap(find.text('Cancel'));
      expect(store.writes, 3);
      await tap(find.byTooltip('Tags'));
      await tap(find.text('#outside'));
      await tap(find.widgetWithText(CheckboxListTile, '#shared'));
      await tap(find.text('Apply'));
      expect(store.writes, 5);
      expect(store.entries['a.md']!.tags, {'#mixed', '#outside'});
      expect(store.entries['b.md']!.tags, {'#outside'});
      expect(store.entries['c.md']!.markdown, '# Third\n\n#outside');
      expect(find.text('First'), findsNothing);
      expect(find.byTooltip('Tags'), findsNothing);
    },
  );
}
