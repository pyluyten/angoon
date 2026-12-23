import 'dart:io';

import 'package:angoon/git_engine.dart';
import 'package:angoon/native/api/git.dart';
import 'package:angoon/note_store.dart';
import 'package:angoon/notes.dart';
import 'package:angoon/reader.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _History implements HistoryEngine {
  bool dirty = false;
  String head = 'abc1234';
  final requests = <String?>[];
  @override
  Future<NoteHistory> historyPage(String path, {String? cursor}) async =>
      NoteHistory(
        head: head,
        dirty: dirty,
        next: cursor == null ? 'older' : null,
        revisions: [
          NoteRevision(
            id: cursor == null ? 'abc1234' : 'def5678',
            author: 'Alice',
            seconds: 1700000000,
            summary: cursor == null ? 'Edit' : 'First',
          ),
        ],
      );
  @override
  Future<RevisionContent> revision(
    String path, {
    String? id,
    String working = '',
  }) async {
    requests.add(id);
    return switch (id) {
      null => RevisionContent(markdown: working, lines: ['+Draft']),
      'abc1234' => const RevisionContent(
        markdown: '# New',
        lines: ['-Old', '+New'],
      ),
      _ => const RevisionContent(markdown: '# Old', lines: ['+Old']),
    };
  }
}

void main() {
  late Directory directory;
  late File file;
  late _History engine;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('history-');
    file = await File('${directory.path}/a.md').writeAsString('# New');
    engine = _History();
  });
  tearDown(() => directory.delete(recursive: true));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, {bool local = false}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Reader(
          Note.parse('a.md', '# New'),
          store: NoteStore(directory),
          historyEngine: local ? null : engine,
        ),
      ),
    );
    await tap(tester, find.byTooltip('Note actions'));
    if (!local) await tap(tester, find.text('History'));
  }

  testWidgets('No history for a local notebook', (tester) async {
    await open(tester, local: true);
    expect(find.text('History'), findsNothing);
  });
  testWidgets('Browse pages, preview, cancel and restore one file', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final other = File('${directory.path}/b.md')
      ..writeAsStringSync('untouched');
    await open(tester);
    expect(engine.requests, ['abc1234']);
    expect(find.text('Version 2 of 2'), findsOneWidget);
    expect(find.text('-Old'), findsOneWidget);
    expect(find.text('+New'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('Version 1 of 2'), findsOneWidget);
    await tap(tester, find.text('Preview'));
    expect(find.byType(NoteContent), findsOneWidget);
    await tap(tester, find.text('Restore this version'));
    await tap(tester, find.text('Cancel'));
    expect(file.readAsStringSync(), '# New');
    await tap(tester, find.text('Restore this version'));
    await tester.tap(find.text('Restore'));
    await tester.pump();
    for (
      var i = 0;
      i < 100 && find.text('History · a.md').evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(file.readAsStringSync(), '# Old');
    expect(other.readAsStringSync(), 'untouched');
    expect(
      tester.widget<NoteContent>(find.byType(NoteContent)).note.markdown,
      '# Old',
    );
  });
  testWidgets(
    'Working copy blocks restoration and slider selects older revision',
    (tester) async {
      engine.dirty = true;
      await open(tester);
      expect(find.text('Working copy'), findsOneWidget);
      expect(find.text('+Draft'), findsOneWidget);
      await tester.drag(find.byType(Slider), const Offset(-800, 0));
      await tester.pumpAndSettle();
      expect(find.text('Version 1 of 2'), findsOneWidget);
      expect(find.text('Restore this version'), findsNothing);
      expect(find.textContaining('Commit this note'), findsOneWidget);
    },
  );
  testWidgets('A new commit while confirming blocks restoration', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, find.byTooltip('Older version'));
    await tap(tester, find.text('Restore this version'));
    engine.head = 'changed';
    await tap(tester, find.text('Restore'));
    expect(find.textContaining('Could not restore safely'), findsOneWidget);
    expect(file.readAsStringSync(), '# New');
  });
}
