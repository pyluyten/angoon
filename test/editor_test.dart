import 'dart:io';

import 'package:angoon/note_store.dart';
import 'package:angoon/notes.dart';
import 'package:angoon/notebook.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class MemoryStore extends NoteStore {
  MemoryStore() : super(Directory('.'));
  int writes = 0;
  final entries = <String, Note>{};
  @override
  Future<List<Note>> read() async => entries.values.toList();
  @override
  Future<Note> create(String input) async {
    final filename = filenameFor(input);
    return entries[filename] = Note.parse(filename, '');
  }

  @override
  Future<Note> save(Note previous, String markdown) async {
    writes++;
    return entries[previous.filename] = Note.parse(previous.filename, markdown);
  }
}

void main() {
  test('Horodatage et noms simples', () {
    expect(suggestedName(DateTime(2026, 1, 2, 3, 4, 5)), '2026-01-02_03-04-05');
    expect(filenameFor(' Été.md '), 'Été.md');
    for (final name in ['', '.md', '.git', '../secret', 'a/b', r'a\b']) {
      expect(() => filenameFor(name), throwsFormatException);
    }
  });
  test(
    'Création exclusive, sauvegarde et refus des changements externes',
    () async {
      final root = await Directory.systemTemp.createTemp('angoon-notes-');
      addTearDown(() => root.delete(recursive: true));
      final store = NoteStore(root);
      final blank = await store.create('test');
      final note = await store.save(blank, '# Carnet\n\nBonjour');
      await expectLater(store.create('test.md'), throwsFormatException);
      expect((await store.read()).single.title, 'Carnet');
      await expectLater(store.save(blank, 'stale'), throwsFormatException);
      expect((await store.read()).single.markdown, note.markdown);
      await Link('${root.path}/link.md').create('${root.path}/test.md');
      await expectLater(
        store.save(Note.parse('link.md', note.markdown), 'Oops'),
        throwsFormatException,
      );
    },
  );

  testWidgets('Création et modification sur mobile', (tester) async {
    final store = MemoryStore();
    await tester.pumpWidget(
      MaterialApp(
        home: Notebook(previewNotes: const [], previewStore: store),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Nouvelle note'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Ma note');
    await tester.tap(find.text('Créer'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '# Bon');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.enterText(find.byType(TextField), '# Bonjour');
    await tester.pump(const Duration(milliseconds: 299));
    expect(store.writes, 0);
    expect(find.text('Modifications en attente'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    expect(store.writes, 1);
    await tester.pumpAndSettle();
    expect(store.entries['Ma note.md']!.title, 'Bonjour');
    await tester.tap(find.byTooltip('Terminer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bonjour'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Modifier'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '# Salut');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(store.entries['Ma note.md']!.title, 'Salut');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.enterText(find.byType(TextField), '# Bonsoir');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(store.writes, 3);
    expect(find.text('Bonsoir', findRichText: true), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Bonsoir'), findsOneWidget);
  });
}
