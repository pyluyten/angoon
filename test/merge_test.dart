import 'package:angoon/git_engine.dart';
import 'package:angoon/merge_page.dart';
import 'package:angoon/native/api/git.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Engine implements MergeEngine {
  _Engine(this.files);
  final List<ConflictFile> files;
  List<MergeChoice>? applied;
  @override
  Future<MergePlan> preview() async => MergePlan(
    branch: 'main',
    localId: 'a',
    remoteId: 'b',
    conflicts: files,
    incoming: ['M Courses.md'],
  );
  @override
  Future<SyncStatus> apply(MergePlan plan, List<MergeChoice> choices) async {
    applied = choices;
    return const SyncStatus(
      branch: 'main',
      changes: [],
      blocked: false,
      ahead: 1,
      behind: 0,
    );
  }
}

void main() {
  const file = ConflictFile(
    path: 'Carnet/Courses.md',
    base: 'base',
    local: 'ici',
    remote: 'là',
    supported: true,
  );
  Future<void> start(WidgetTester t, _Engine engine) async {
    await t.binding.setSurfaceSize(const Size(340, 720));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push<SyncStatus>(
              context,
              MaterialPageRoute(builder: (_) => MergePage(engine)),
            ),
            child: const Text('Ouvrir'),
          ),
        ),
      ),
    );
    await tap(t, 'Ouvrir');
  }

  bool ready(WidgetTester t) =>
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Apply'))
          .onPressed !=
      null;
  testWidgets('Resolve conflicts without defaults and allow cancellation', (
    t,
  ) async {
    final engine = _Engine([
      file,
      const ConflictFile(
        path: 'Rêve.md',
        base: 'base',
        local: 'abc',
        supported: true,
      ),
    ]);
    await start(t, engine);
    expect(
      t
          .widgetList<ChoiceChip>(find.byType(ChoiceChip))
          .where((c) => c.selected),
      isEmpty,
    );
    await tap(t, 'Courses.md');
    expect(find.text('Carnet/Courses.md'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await tap(t, 'Local');
    expect(ready(t), isFalse);
    await tap(t, 'Delete');
    expect(ready(t), isTrue);
    await tap(t, 'Cancel');
    expect(engine.applied, isNull);
    await tap(t, 'Ouvrir');
    expect(ready(t), isFalse);
    await tap(t, 'Remote');
    await tap(t, 'Keep');
    await tap(t, 'Apply');
    expect(engine.applied, isNull);
    await tap(t, 'Create commit');
    expect(engine.applied!.map((c) => c.side), ['remote', 'local']);
  });
  testWidgets('Keep a manual merge as a draft', (t) async {
    final engine = _Engine([file]);
    await start(t, engine);
    await tap(t, 'Merge');
    await t.enterText(find.byType(TextField), 'ensemble');
    final use = find.text('Use as starting point').first;
    await t.ensureVisible(use);
    await t.pumpAndSettle();
    await t.tap(use);
    await t.pumpAndSettle();
    await tap(t, 'Cancel');
    expect(
      t.widget<TextField>(find.byType(TextField)).controller!.text,
      'ensemble',
    );
    await t.ensureVisible(find.text('Accept draft'));
    await t.pumpAndSettle();
    await tap(t, 'Accept draft');
    expect(engine.applied, isNull);
    await tap(t, 'Apply');
    await tap(t, 'Create commit');
    expect(engine.applied!.single.text, 'ensemble');
    expect(engine.applied!.single.side, 'manual');
  });
  testWidgets(
    'Merge long notes from both sources without scrolling past them',
    (t) async {
      final tail = List.filled(200, 'unchanged').join('\n');
      final engine = _Engine([
        ConflictFile(
          path: 'notes.md',
          local: 'local\n$tail',
          remote: 'server\n$tail',
          supported: true,
        ),
      ]);
      await start(t, engine);
      await tap(t, 'Merge');
      final field = find.byType(TextField);
      final editor = t.widget<TextField>(field).controller!;
      expect(editor.text, isEmpty);
      expect(field.hitTestable(), findsOneWidget);
      expect(find.text('Accept draft'), findsOneWidget);
      await tap(t, 'Use as starting point');
      expect(editor.text, 'local\n$tail');
      await t.binding.setSurfaceSize(const Size(1100, 480));
      await t.pumpAndSettle();
      expect(t.getTopLeft(field).dx, greaterThan(500));
      await tap(t, 'Remote');
      expect(editor.text, 'local\n$tail');
      editor.selection = const TextSelection.collapsed(offset: 5);
      await t.longPressAt(
        t.getTopLeft(find.byType(SelectableText)) + const Offset(14, 8),
      );
      await t.pumpAndSettle();
      await tap(t, 'Insert selection');
      expect(editor.text, 'localserver\n$tail');
      await t.enterText(field, 'local + server\n$tail');
      expect(editor.text, 'local + server\n$tail');
      await tap(t, 'Accept draft');
      expect(engine.applied, isNull);
      await tap(t, 'Merge');
      expect(
        t.widget<TextField>(field).controller!.text,
        'local + server\n$tail',
      );
      await tap(t, 'Accept draft');
      await tap(t, 'Apply');
      await tap(t, 'Create commit');
      expect(engine.applied!.single.text, 'local + server\n$tail');
    },
  );

  testWidgets('Show unsupported conflicts and block merging', (t) async {
    await start(
      t,
      _Engine([file, const ConflictFile(path: 'autre.txt', supported: false)]),
    );
    await tap(t, 'Local');
    expect(find.text('autre.txt'), findsOneWidget);
    expect(ready(t), isFalse);
  });
  testWidgets('Require confirmation even for a clean merge', (t) async {
    final engine = _Engine([]);
    await start(t, engine);
    expect(ready(t), isTrue);
    expect(engine.applied, isNull);
  });
}

Future<void> tap(WidgetTester tester, String title) async {
  await tester.tap(find.text(title));
  await tester.pumpAndSettle();
}
