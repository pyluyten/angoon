import 'package:angoon/note_menu.dart';

import 'dart:io';
import 'dart:typed_data';

import 'package:angoon/gist.dart';
import 'package:angoon/gist_store.dart';
import 'package:angoon/notes.dart';
import 'package:angoon/share_menu.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Vault extends GistStore {
  _Vault() : super('test');
  Uint8List? record;
  bool locked = false;
  @override
  Future<Uint8List?> access(String method, [Uint8List? bytes]) async {
    if (locked) throw StateError('Locked');
    if (method == 'gistRead') return record?.sublist(0);
    record = bytes?.sublist(0);
    return null;
  }
}

void main() {
  test('Bind protected token to the exact endpoint and replace it', () async {
    final store = _Vault();
    await store.save(defaultGistUrl, 'sample');
    expect(await store.read(defaultGistUrl), 'sample');
    expect(await store.read('$defaultGistUrl/other'), isNull);
    const other = 'https://example.org/gists';
    expect(await store.read(other), isNull);
    await store.save(other, 'new');
    expect(await store.read(defaultGistUrl), isNull);
    expect(await store.read(other), 'new');
    await store.forget();
    expect(await store.read(other), isNull);
  });

  test(
    'Linux keyring round trip in an isolated profile',
    () async {
      final temp = await Directory.systemTemp.createTemp('gist-test-');
      addTearDown(() => temp.delete(recursive: true));
      final store = GistStore(temp.path);
      await store.save(defaultGistUrl, 'dummy-token');
      expect(await GistStore(temp.path).read(defaultGistUrl), 'dummy-token');
      await store.save(defaultGistUrl, 'replacement');
      expect(await store.read(defaultGistUrl), 'replacement');
      await store.forget();
      expect(await temp.list().length, 0);
      await expectLater(store.read(defaultGistUrl), throwsStateError);
    },
    skip:
        Platform.environment['ANGOON_TEST_KEYRING'] != '1' || !Platform.isLinux,
  );

  testWidgets('Save, confirm without revealing, fall back and forget', (
    tester,
  ) async {
    final store = _Vault();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () =>
                      manageGistToken(context, defaultGistUrl, store),
                  child: const Text('Settings'),
                ),
                NoteMenu(
                  notebook: const [],
                  onOpen: (_) {},
                  note: Note.parse('note.md', 'text'),
                  sharing: NoteSharing(
                    endpoint: defaultGistUrl,
                    store: store,
                    onFile: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Settings'));
    await tester.enterText(find.byType(TextField), 'sample');
    await tester.pump();
    await tap(find.text('Remember token'));
    expect(await store.read(defaultGistUrl), 'sample');
    await tap(find.byTooltip('Note actions'));
    await tap(find.text('Share via Gist'));
    expect(find.text('Using saved token'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tap(find.text('Cancel'));
    store.locked = true;
    await tap(find.byTooltip('Note actions'));
    await tap(find.text('Share via Gist'));
    expect(find.byType(TextField), findsOneWidget);
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isFalse,
    );
    await tap(find.text('Cancel'));
    store.locked = false;
    await tap(find.text('Settings'));
    await tap(find.text('Forget token'));
    expect(await store.read(defaultGistUrl), isNull);
  });
}
