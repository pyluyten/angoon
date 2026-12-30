import 'package:flutter/services.dart';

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
  testWidgets('Desktop click, help, save, close and new note', (tester) async {
    final store = MemoryStore();
    final note = Note.parse('desk.md', '# Desk\n\nUnique paragraph');
    store.entries[note.filename] = note;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: Notebook(previewNotes: [note], previewStore: store),
      ),
    );
    Future<void> ctrl(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    await tester.pumpAndSettle();
    await tester.tap(find.text('Desk'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Edit'), findsNothing);
    final paragraph = find.text('Unique paragraph', findRichText: true);
    await tester.tapAt(tester.getTopLeft(paragraph) + const Offset(2, 8));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byType(TextField))
          .controller!
          .selection
          .baseOffset,
      8,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    expect(find.text('Ctrl+W'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Saved');
    await ctrl(LogicalKeyboardKey.keyS);
    expect(store.entries['desk.md']!.markdown, 'Saved');
    await tester.enterText(find.byType(TextField), 'Closed');
    await ctrl(LogicalKeyboardKey.keyW);
    await tester.pumpAndSettle();
    expect(store.entries['desk.md']!.markdown, 'Closed');
    expect(find.byTooltip('New note'), findsOneWidget);
    await ctrl(LogicalKeyboardKey.keyN);
    await tester.pumpAndSettle();
    expect(find.text('Create'), findsOneWidget);
  });
  test('Timestamps and simple file names', () {
    expect(suggestedName(DateTime(2026, 1, 2, 3, 4, 5)), '2026-01-02_03-04-05');
    expect(filenameFor(' Été.md '), 'Été.md');
    for (final name in ['', '.md', '.git', '../secret', 'a/b', r'a\b']) {
      expect(() => filenameFor(name), throwsFormatException);
    }
  });
  test(
    'Exclusive creation, saving and protection against external changes',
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

  test('Search titles and accented file names', () {
    final note = Note('projet/École.md', 'Idées de Noël', 'Contenu');
    expect(note.matches(' idees DE noel '), isTrue);
    expect(note.matches('ecole'), isTrue);
    expect(note.matches('CONTENU'), isTrue);
    expect(note.matches('autre'), isFalse);
  });

  test(
    'Reject the entire batch if a note changed and never follow links',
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

  testWidgets('Long press, back, cancel and delete filtered notes', (t) async {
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
    expect(find.text('1 selected'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byTooltip('Delete selected notes'), findsNothing);
    await t.tap(find.byTooltip('Grid view'));
    await t.pumpAndSettle();
    await t.longPress(find.text('Idées A'));
    await t.pumpAndSettle();
    await t.tap(find.text('Idées B'));
    await t.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
    for (final action in ['Cancel', 'Delete']) {
      expect(store.entries.length, 3);
      await t.tap(find.byTooltip('Delete selected notes'));
      await t.pumpAndSettle();
      expect(find.text('Idées B.md'), findsOneWidget);
      await t.tap(find.text(action));
      await t.pumpAndSettle();
    }
    expect(store.entries.keys, ['Autre.md']);
    expect(find.text('No notes found'), findsOneWidget);
    await t.tap(find.byTooltip('Clear'));
    await t.pumpAndSettle();
    expect(find.text('Autre'), findsOneWidget);
    await t.longPress(find.text('Autre'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Delete selected notes'));
    await t.pumpAndSettle();
    expect(find.text('Delete this note?'), findsOneWidget);
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(store.entries, isEmpty);
  });

  testWidgets('Create and edit a note on mobile', (tester) async {
    final store = MemoryStore();
    await tester.pumpWidget(
      MaterialApp(
        home: Notebook(previewNotes: const [], previewStore: store),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New note'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Ma note');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '# Bon');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.enterText(find.byType(TextField), '# Bonjour');
    await tester.pump(const Duration(milliseconds: 299));
    expect(store.writes, 0);
    expect(find.text('Pending changes'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    expect(store.writes, 1);
    await tester.pumpAndSettle();
    expect(store.entries['Ma note.md']!.title, 'Bonjour');
    await tester.tap(find.byTooltip('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bonjour'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Edit'), findsNothing);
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
