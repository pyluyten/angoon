import 'package:angoon/git_engine.dart';
import 'package:angoon/native/api/git.dart';
import 'package:angoon/sync_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class FakeSync implements SyncEngine {
  final calls = <SyncAction>[];
  bool offline = false;
  bool dirty = true;
  int ahead = 0, behind = 0;
  @override
  Future<SyncStatus> sync(
    SyncAction action, {
    String message = '',
    List<String> expected = const [],
  }) async {
    calls.add(action);
    if (action == SyncAction.fetch && offline) throw StateError('Hors ligne');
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
    );
  }
}

void main() {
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
