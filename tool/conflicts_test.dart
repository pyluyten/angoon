import 'dart:io';

import 'package:angoon/native/api/git.dart';
import 'package:angoon/native/frb_generated.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Préparer, annuler, résoudre et envoyer une fusion', () async {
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
    final file = File('$notes/Carnet/Courses.md');
    final original = await file.readAsString();
    final plan = await previewMerge(root: root);
    expect(plan.conflicts.length, 5);
    expect(plan.conflicts.every((c) => c.supported), isTrue);
    expect(await index.readAsBytes(), before);
    expect(await file.readAsString(), original);
    expect(await File('$notes/accord.md').exists(), false);
    final choices = [
      for (final c in plan.conflicts)
        MergeChoice(
          path: c.path,
          side: switch (c.path.split('/').last) {
            'Courses.md' => 'manual',
            'Jardin.md' || 'Rêve.md' || 'Voyages.md' => 'remote',
            _ => 'local',
          },
          text: '# Fusion\n',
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
    expect(await file.readAsString(), '# Fusion\n');
    expect(
      await File('$notes/Carnet/Ajout.md').readAsString(),
      contains('poste local'),
    );
    expect(
      await File('$notes/Carnet/Voyages.md').readAsString(),
      contains('poste distant'),
    );
    expect(await File('$notes/Carnet/Rêve.md').exists(), false);
    expect(await File('$notes/Carnet/Jardin.md').exists(), true);
    expect(await File('$notes/accord.md').exists(), true);
    expect((await sync(SyncAction.go)).ahead, 0);
  });
}
