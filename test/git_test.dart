import 'dart:io';
import 'dart:typed_data';

import 'package:angoon/clone_page.dart';
import 'package:angoon/git_engine.dart';
import 'package:angoon/hosting.dart';
import 'package:angoon/notes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class FakeEngine implements GitEngine {
  String? requested;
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
    requested = address;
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

  test('Les liens collés restent sur le site sélectionné', () {
    for (final url in [
      'https://github.com/alice/notes/',
      'git@github.com:alice/notes.git',
      'ssh://git@github.com/alice/notes.git',
    ]) {
      expect(
        Hosting.github.project(url)?.address,
        'git@github.com:alice/notes.git',
      );
      expect(Hosting.gitlab.project(url), isNull);
    }
    for (final url in [
      'https://github.com.example/alice/notes',
      'https://github.com/alice/../notes',
      'https://github.com/alice/notes?token=abc',
    ]) {
      expect(Hosting.github.project(url), isNull);
    }
  });

  testWidgets('Assistant mobile GitHub et GitLab sur écran étroit', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(340, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final engine = FakeEngine();
    await tester.pumpWidget(MaterialApp(home: ClonePage(engine)));
    await tester.pumpAndSettle();
    final field = find.byType(TextField).first;
    await tester.enterText(field, 'alice/notes');
    await tester.pumpAndSettle();
    expect(find.text('git@github.com:alice/notes.git'), findsOneWidget);
    await tester.tap(find.text('GitLab'));
    await tester.pumpAndSettle();
    await tester.enterText(field, 'https://gitlab.com/g/team/notes');
    await tester.pumpAndSettle();
    expect(find.text('git@gitlab.com:g/team/notes.git'), findsOneWidget);
    expect(engine.requested, isNull);
    await tester.scrollUntilVisible(
      find.text('Cloner'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cloner'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(engine.requested, 'git@gitlab.com:g/team/notes.git');
    expect(find.text('SHA256:TEST'), findsOneWidget);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
  });

  testWidgets('Dépôt déjà cloné, accès à la clé sans second clonage', (
    tester,
  ) async {
    final engine = FakeEngine();
    await tester.pumpWidget(
      MaterialApp(home: ClonePage(engine, existing: true)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Copier la clé publique'), findsOneWidget);
    expect(find.text('Ouvrir les clés de déploiement'), findsOneWidget);
    expect(find.text('Cloner'), findsNothing);
    await tester.tap(find.text('SSH'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(engine.requested, isNull);
  });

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
    await tester.tap(find.text('SSH'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'git@example.org:notes.git',
    );
    for (final choice in ['Annuler', 'Confirmer et cloner']) {
      await tester.scrollUntilVisible(
        find.text('Cloner'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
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
