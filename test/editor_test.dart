import 'dart:io';

import 'package:angoon/note_store.dart';
import 'package:angoon/notes.dart';
import 'package:angoon/notebook.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class MemoryStore extends NoteStore {
  MemoryStore() : super(Directory('.'));
  @override
  Future<void> deleteNotes(List<Note> notes) async {
    for (final note in notes) {
      entries.remove(note.filename);
    }
  }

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

  test('Recherche sur le titre seul et les noms accentués', () {
    const note = Note('projet/École.md', 'Idées de Noël', 'Contenu');
    expect(note.matches(' idees DE noel '), isTrue);
    expect(note.matches('ecole'), isTrue);
    expect(note.matches('CONTENU'), isTrue);
    expect(note.matches('autre'), isFalse);
  });

  test(
    'Refuser tout le lot si une note a changé, ne pas suivre les liens',
    () async {
      final root = await Directory.systemTemp.createTemp('angoon-delete-');
      addTearDown(() => root.delete(recursive: true));
      final store = NoteStore(root);
      final first = await store.create('première');
      final last = await store.create('dernière');
      await store.save(last, 'modifié');
      await expectLater(
        store.deleteNotes([first, last]),
        throwsFormatException,
      );
      expect((await store.read()).length, 2);
      await Link('${root.path}/lien.md').create('${root.path}/première.md');
      await expectLater(
        store.deleteNotes([Note.parse('lien.md', '')]),
        throwsFormatException,
      );
      await store.deleteNotes(await store.read());
      expect(await store.read(), isEmpty);
    },
  );

  testWidgets('Appui long, retour, annulation et suppression filtrée', (
    t,
  ) async {
    final store = MemoryStore();
    for (final name in ['Idées A', 'Idées B', 'Autre']) {
      await store.create(name);
    }
    await t.pumpWidget(
      MaterialApp(
        home: Notebook(previewNotes: const [], previewStore: store),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'idees');
    await t.pumpAndSettle();
    expect(find.text('Autre'), findsNothing);
    await t.longPress(find.text('Idées A'));
    await t.pumpAndSettle();
    expect(find.text('1 sélectionnée'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byTooltip('Supprimer la sélection'), findsNothing);
    await t.longPress(find.text('Idées A'));
    await t.pumpAndSettle();
    await t.tap(find.text('Idées B'));
    await t.pumpAndSettle();
    expect(find.text('2 sélectionnées'), findsOneWidget);
    for (final action in ['Annuler', 'Supprimer']) {
      expect(store.entries.length, 3);
      await t.tap(find.byTooltip('Supprimer la sélection'));
      await t.pumpAndSettle();
      expect(find.text('Idées B.md'), findsOneWidget);
      await t.tap(find.text(action));
      await t.pumpAndSettle();
    }
    expect(store.entries.keys, ['Autre.md']);
    expect(find.text('Aucune note trouvée'), findsOneWidget);
    await t.tap(find.byTooltip('Effacer'));
    await t.pumpAndSettle();
    expect(find.text('Autre'), findsOneWidget);
    await t.longPress(find.text('Autre'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Supprimer la sélection'));
    await t.pumpAndSettle();
    expect(find.text('Supprimer cette note ?'), findsOneWidget);
    await t.tap(find.text('Supprimer'));
    await t.pumpAndSettle();
    expect(store.entries, isEmpty);
  });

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
    expect(find.byTooltip('Modifier'), findsNothing);
    await tester.tap(find.text('Bonjour', findRichText: true));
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
