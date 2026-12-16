import 'dart:io';

import 'package:angoon/native/api/git.dart';
import 'package:angoon/native/frb_generated.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Preview, cancel, resolve and push a merge', () async {
    final root = Platform.environment['ANGOON_LAB_HOME']!;
    expect(
      Uri.parse(Platform.environment['ANGOON_DEMO_URL']!).host,
      '127.0.0.1',
    );
    await RustLib.init(
      externalLibrary: ExternalLibrary.open(
        'rust/target/debug/libangoon_git.so',
      ),
    );
    addTearDown(RustLib.dispose);
    final pair = await generateIdentity();
    await File('$root/session.pub').writeAsString('${pair.publicLine}\n');
    Future<SyncStatus> sync(SyncAction action) => syncNotes(
      root: root,
      action: action,
      secret: pair.secret,
      message: '',
      expected: [],
    );
    final initial = await sync(SyncAction.fetch);
    expect(initial.ahead, 1);
    expect(initial.behind, 1);
    final notes = '$root/notes';
    final index = File('$notes/.git/index');
    final before = await index.readAsBytes();
    final file = File('$notes/Notebook/Shopping.md');
    final original = await file.readAsString();
    final plan = await previewMerge(root: root);
    expect(plan.conflicts.length, 5);
    expect(plan.conflicts.every((c) => c.supported), isTrue);
    expect(await index.readAsBytes(), before);
    expect(await file.readAsString(), original);
    expect(await File('$notes/agreement.md').exists(), false);
    final choices = [
      for (final c in plan.conflicts)
        MergeChoice(
          path: c.path,
          side: switch (c.path.split('/').last) {
            'Shopping.md' => 'manual',
            'Garden.md' || 'Dream.md' || 'Travel.md' => 'remote',
            _ => 'local',
          },
          text: '# Merge\n',
        ),
    ];
    Future<SyncStatus> apply(List<MergeChoice> selected, {String? remote}) =>
        applyMerge(
          root: root,
          secret: pair.secret,
          branch: plan.branch,
          localId: plan.localId,
          remoteId: remote ?? plan.remoteId,
          choices: selected,
        );
    await expectLater(apply([]), throwsA(anything));
    await expectLater(apply(choices, remote: plan.localId), throwsA(anything));
    await file.writeAsString('Modification externe');
    await expectLater(apply(choices), throwsA(anything));
    expect(await file.readAsString(), 'Modification externe');
    await file.writeAsString(original);
    final merged = await apply(choices);
    expect(merged.changes, isEmpty);
    expect(merged.behind, 0);
    expect(await file.readAsString(), '# Merge\n');
    expect(
      await File('$notes/Notebook/Addition.md').readAsString(),
      contains('local side'),
    );
    expect(
      await File('$notes/Notebook/Travel.md').readAsString(),
      contains('remote side'),
    );
    expect(await File('$notes/Notebook/Dream.md').exists(), false);
    expect(await File('$notes/Notebook/Garden.md').exists(), true);
    expect(await File('$notes/agreement.md').exists(), true);
    expect((await sync(SyncAction.go)).ahead, 0);
  });
}
