import 'package:angoon/notebook.dart';
import 'package:angoon/git_engine.dart';
import 'package:angoon/native/api/git.dart';
import 'package:angoon/sync_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class FakeSync implements SyncEngine {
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
    if (action == SyncAction.go) ahead = behind = 0;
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
    await tester.tap(find.text('GO'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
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

  testWidgets('Fetch on opening and require explicit commit and GO actions', (
    tester,
  ) async {
    final engine = FakeSync();
    await tester.pumpWidget(MaterialApp(home: SyncPage(engine)));
    await tester.pumpAndSettle();
    expect(engine.calls, [SyncAction.inspect, SyncAction.fetch]);
    expect(find.text('courses.md'), findsOneWidget);
    await tester.tap(find.text('GO'));
    expect(engine.calls.length, 2);
    await tester.tap(find.text('Create commit'));
    await tester.pumpAndSettle();
    expect(engine.calls.last, SyncAction.commit);
    expect(find.text('1 commit to push'), findsOneWidget);
    await tester.tap(find.text('GO'));
    await tester.pumpAndSettle();
    expect(engine.calls.last, SyncAction.go);
    expect(find.text('Everything is up to date.'), findsOneWidget);
  });
  testWidgets('Commit offline and prevent automatic merges', (tester) async {
    final engine = FakeSync()
      ..offline = true
      ..behind = 1;
    await tester.pumpWidget(MaterialApp(home: SyncPage(engine)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Hors ligne'), findsOneWidget);
    await tester.tap(find.text('Create commit'));
    await tester.pumpAndSettle();
    expect(engine.calls.last, SyncAction.commit);
    engine.offline = false;
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(find.textContaining('diverged'), findsOneWidget);
    await tester.tap(find.text('GO'));
    expect(engine.calls.last, SyncAction.fetch);
  });
}
