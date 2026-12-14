import 'dart:io';
import 'dart:typed_data';

import 'package:angoon/clone_page.dart';
import 'package:angoon/git_engine.dart';
import 'package:angoon/notes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class FakeEngine implements GitEngine {
  final approvals = <String?>[];
  @override
  Future<String?> publicKey() async => 'ssh-ed25519 test';
  @override
  Future<String> createKey() => throw UnimplementedError();
  @override
  Future<Directory?> notebook() async => null;
  @override
  Future<HostFingerprint?> clone(
    String address,
    String branch, {
    String? approved,
  }) async {
    approvals.add(approved);
    return approved == null
        ? const HostFingerprint('example.org:22', 'SHA256:TEST')
        : null;
  }
}

void main() {
  test('Le nettoyage accepte les octets Android en lecture seule', () {
    final bytes = Uint8List.fromList([1, 2, 3]);
    final view = bytes.asUnmodifiableView();
    expect(() => view.fillRange(0, view.length, 0), throwsUnsupportedError);
    clearKeyBytes(view);
    clearKeyBytes(bytes);
    expect(bytes, [0, 0, 0]);
  });

  test(
    'Les sous-dossiers sont lus sans suivre les liens ni exposer .git',
    () async {
      final root = await Directory.systemTemp.createTemp('angoon-notes-');
      addTearDown(() => root.delete(recursive: true));
      for (final name in ['a', 'b', '.git']) {
        final folder = await Directory('${root.path}/$name').create();
        await File('${folder.path}/test.md').writeAsString('# $name');
      }
      await Link('${root.path}/lien.md').create('${root.path}/.git/test.md');
      await Link('${root.path}/cycle').create(root.path);
      final notes = await loadRepositoryNotes(root);
      expect(notes.map((note) => note.filename), ['a/test.md', 'b/test.md']);
    },
  );

  testWidgets('Aucun clonage sans action et confirmation de l’empreinte', (
    tester,
  ) async {
    final engine = FakeEngine();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push<bool>(
              context,
              MaterialPageRoute(builder: (_) => ClonePage(engine)),
            ),
            child: const Text('Ouvrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ouvrir'));
    await tester.pumpAndSettle();
    expect(engine.approvals, isEmpty);
    await tester.enterText(
      find.byType(TextField).first,
      'git@example.org:notes.git',
    );
    for (final choice in ['Annuler', 'Confirmer et cloner']) {
      await tester.ensureVisible(find.text('Cloner'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cloner'));
      // The indeterminate progress bar keeps animating behind the dialog.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('SHA256:TEST'), findsOneWidget);
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
    }
    expect(engine.approvals, [null, null, 'SHA256:TEST']);
    expect(find.text('Ouvrir'), findsOneWidget);
  });
}
