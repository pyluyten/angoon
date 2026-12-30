import 'package:angoon/note_menu.dart';

import 'dart:convert';

import 'package:angoon/gist.dart';
import 'package:angoon/notes.dart';
import 'package:angoon/share_menu.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final note = Note.parse('work/test.md', '# Test\n\nHéllo!');
  const custom = 'https://example.org/api/v3/gists';

  test('Unlisted Markdown copy without notebook path', () {
    expect(jsonDecode(gistPayload(note)), {
      'public': false,
      'files': {
        'test.md': {'content': note.markdown},
      },
    });
    for (final value in [
      'http://example.org',
      'https://user:pass@example.org',
      '$custom?secret=1',
      '',
    ]) {
      expect(gistUri(value), isNull);
    }
  });

  testWidgets('Edit endpoint, reject HTTP and cancel sharing', (tester) async {
    var url = defaultGistUrl;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, update) => Column(
              children: [
                TextButton(
                  onPressed: () async {
                    final result = await editGistUrl(context, url);
                    if (result != null) update(() => url = result);
                  },
                  child: const Text('Settings'),
                ),
                NoteMenu(
                  note: note,
                  notebook: const [],
                  onOpen: (_) {},
                  sharing: NoteSharing(endpoint: url, onFile: () {}),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('Settings');
    await tester.enterText(find.byType(TextField), 'http://example.org');
    await tap('Save');
    expect(url, defaultGistUrl);
    await tester.enterText(find.byType(TextField), custom);
    await tap('Save');
    expect(url, custom);
    await tester.tap(find.byTooltip('Note actions'));
    await tester.pumpAndSettle();
    await tap('Share via Gist');
    expect(find.text(custom), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Create Gist'),
          )
          .onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextField), 'sample');
    await tap('Cancel');
    expect(find.byType(AlertDialog), findsNothing);
  });
}
