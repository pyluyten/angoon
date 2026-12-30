import 'package:angoon/notebook.dart';
import 'package:angoon/git_engine.dart';
import 'package:angoon/native/api/git.dart';
import 'package:angoon/sync_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class FakeSync implements SyncEngine, MergeEngine {
  bool failPush = false;
  @override
  Future<MergePlan> preview() async => const MergePlan(
    branch: 'main',
    localId: 'local',
    remoteId: 'remote',
    conflicts: [],
    incoming: [],
  );
  @override
  Future<SyncStatus> apply(MergePlan plan, List<MergeChoice> choices) async {
    behind = 0;
    return sync(SyncAction.inspect);
  }

  final calls = <SyncAction>[];
  bool offline = false;
  bool dirty = true;
  int seconds = 1700000000;
  bool? different;
  int ahead = 0, behind = 0;
  @override
  Future<SyncStatus> sync(
    SyncAction action, {
    String message = '',
    List<String> expected = const [],
  }) async {
    calls.add(action);
    if ((action == SyncAction.fetch || action == SyncAction.probe) && offline) {
      throw StateError('Hors ligne');
    }
    if (action == SyncAction.commit) {
      expect(expected, ['M courses.md']);
      dirty = false;
      ahead++;
    }
    if (action == SyncAction.go) {
      if (failPush) throw StateError('Push rejected');
      ahead = behind = 0;
    }
    return SyncStatus(
      branch: 'main',
      changes: dirty ? ['M courses.md'] : [],
      blocked: false,
      ahead: ahead,
      behind: behind,
      lastCommitSeconds: seconds,
      remoteDiffers: action == SyncAction.probe ? different : null,
    );
  }
}

void main() {
  Widget notebook(FakeSync engine) => MaterialApp(
    home: Notebook(
      key: ObjectKey(engine),
      previewCloned: true,
      previewNotes: const [],
      previewSync: engine,
    ),
  );

  testWidgets('Startup probes without fetching, then refreshes after Sync', (
    tester,
  ) async {
    final engine = FakeSync()
      ..dirty = false
      ..different = true;
    await tester.pumpWidget(notebook(engine));
    await tester.pumpAndSettle();
    expect(engine.calls, [SyncAction.inspect, SyncAction.probe]);
    expect(find.byTooltip('Changes to sync'), findsOneWidget);
    expect(find.textContaining('Last commit 2023-'), findsOneWidget);
    engine.offline = true;
    await tester.tap(find.text('Sync'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Changes to sync'), findsOneWidget);
    engine.offline = false;
    engine.behind = 1;
    await tester.tap(find.text('Sync'));
    await tester.pumpAndSettle();
    expect(find.text('1 commit to pull'), findsOneWidget);
    engine.seconds = 1750000000;
    await tester.tap(find.text('Pull changes'));
    await tester.pumpAndSettle();
    expect(find.text('Notes synchronized'), findsOneWidget);
    expect(find.byType(SyncPage), findsNothing);
    expect(find.textContaining('Last commit 2025-'), findsOneWidget);
    expect(find.byTooltip('Changes to sync'), findsNothing);
    expect(engine.calls.last, SyncAction.inspect);
  });

  testWidgets(
    'Offline local changes and unpushed commits still highlight Sync',
    (tester) async {
      for (final engine in [
        FakeSync()..offline = true,
        FakeSync()
          ..dirty = false
          ..ahead = 1
          ..offline = true,
      ]) {
        await tester.pumpWidget(notebook(engine));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Changes to sync'), findsOneWidget);
        expect(find.textContaining('Last commit'), findsOneWidget);
      }
      await tester.pumpWidget(
        notebook(
          FakeSync()
            ..dirty = false
            ..different = false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Changes to sync'), findsNothing);
    },
  );

  Future<void> tap(WidgetTester t, String label) async {
    await t.tap(find.text(label));
    await t.pumpAndSettle();
  }

  Future<void> open(WidgetTester t, FakeSync engine) async {
    await t.pumpWidget(notebook(engine));
    await t.pumpAndSettle();
    await tap(t, 'Sync');
  }

  testWidgets('Commit and sync in one tap, then return to the notebook', (
    t,
  ) async {
    final engine = FakeSync();
    await open(t, engine);
    expect(find.text('courses.md'), findsOneWidget);
    await t.enterText(find.byType(TextField), ' ');
    await t.pump();
    expect(
      t
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Commit & Sync'),
          )
          .onPressed,
      isNull,
    );
    await t.enterText(find.byType(TextField), 'Groceries');
    await t.pump();
    await tap(t, 'Commit & Sync');
    expect(engine.calls.sublist(4), [
      SyncAction.commit,
      SyncAction.go,
      SyncAction.inspect,
    ]);
    expect(find.byType(SyncPage), findsNothing);
    expect(find.text('Notes synchronized'), findsOneWidget);
  });

  testWidgets('Offline retry and rejected push do not duplicate a commit', (
    t,
  ) async {
    final engine = FakeSync()
      ..offline = true
      ..failPush = true;
    await open(t, engine);
    expect(find.text('Commit & Sync'), findsNothing);
    expect(find.text('Commit only'), findsNothing);
    engine.offline = false;
    await tap(t, 'Try again');
    await tap(t, 'Commit & Sync');
    expect(find.textContaining('Push rejected'), findsOneWidget);
    expect(find.byType(SyncPage), findsOneWidget);
    engine.failPush = false;
    await tap(t, 'Try again');
    await tap(t, 'Push changes');
    expect(engine.calls.where((a) => a == SyncAction.commit), hasLength(1));
    expect(find.text('Notes synchronized'), findsOneWidget);
  });

  testWidgets('Concurrent changes require review before push', (t) async {
    final engine = FakeSync()..behind = 1;
    await open(t, engine);
    await tap(t, 'Commit & Review');
    expect(find.text('Merge notes'), findsOneWidget);
    await tap(t, 'Cancel');
    expect(engine.calls, isNot(contains(SyncAction.go)));
    await tap(t, 'Resolve changes');
    await tap(t, 'Apply');
    await tap(t, 'Create commit');
    await tap(t, 'Push changes');
    expect(find.text('Notes synchronized'), findsOneWidget);
  });

  testWidgets('Done closes an up-to-date notebook without writing', (t) async {
    final engine = FakeSync()..dirty = false;
    await open(t, engine);
    await tap(t, 'Done');
    expect(find.byType(SyncPage), findsNothing);
    expect(engine.calls, isNot(contains(SyncAction.go)));
    expect(find.text('Notes synchronized'), findsNothing);
  });
}
