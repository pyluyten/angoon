import 'package:angoon/main_menu.dart';
import 'package:angoon/list_preferences.dart';

import 'dart:io';

import 'package:angoon/linux_engine.dart';
import 'package:angoon/native/api/git.dart';
import 'package:angoon/repositories.dart';
import 'package:angoon/repository_actions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Local extends LinuxGitEngine {
  _Local(super.home);
  @override
  Future<SyncStatus> sync(
    SyncAction action, {
    String message = '',
    List<String> expected = const [],
  }) async {
    expect(action, SyncAction.inspect);
    return const SyncStatus(
      branch: 'main',
      changes: ['M secret.md'],
      blocked: false,
      ahead: 1,
      behind: 0,
    );
  }
}

class _Books extends Repositories {
  _Books(super.profile);
  String? removed;
  @override
  Future<void> remove(String name) async {
    removed = name;
  }

  @override
  LinuxGitEngine operator [](String name) => profile as LinuxGitEngine;
}

void main() {
  testWidgets('Open the selected checkout without switching notebooks', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('Angoon test é #');
    addTearDown(() => root.delete(recursive: true));
    final books = {
      for (final name in ['Home', 'Work'])
        name: LinuxGitEngine(Directory('${root.path}/$name')),
    };
    final work = Directory('${root.path}/Work/notes')
      ..createSync(recursive: true);
    late String chosen;
    final scaffold = GlobalKey<ScaffoldState>();
    Uri? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          key: scaffold,
          drawer: MainMenu(
            active: 'Home',
            preferences: ListPreferences(),
            changed: () {},
            books: {
              for (final name in books.keys)
                name: () => fail('Unexpected switch'),
            },
            repositories: books.keys,
            assist: (_) {},
            openFolder: (name) => chosen = name,
          ),
        ),
      ),
    );
    scaffold.currentState!.openDrawer();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Options for Work'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open in file manager'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => openRepositoryFolder(
        scaffold.currentContext!,
        books[chosen]!,
        launch: (uri) async {
          opened = uri;
          return true;
        },
      ),
    );
    expect(opened, work.uri);
    expect(scaffold.currentState!.isDrawerOpen, isFalse);
  });
  test('Persist selection and remove repositories independently', () async {
    final root = await Directory.systemTemp.createTemp('angoon-multi-');
    addTearDown(() => root.delete(recursive: true));
    final profile = LinuxGitEngine(root);
    final local = await File('${root.path}/local/privé.md')
        .create(recursive: true);
    await Directory('${root.path}/notes/.git').create(recursive: true);
    final books = Repositories(profile);
    await books.load();
    expect(books.active, legacyBook);
    for (final name in [
      '../notes',
      'Carnet local',
      '.',
      legacyBook,
      'a/b',
      '',
    ]) {
      await expectLater(books.prepare(name), throwsFormatException);
    }
    for (final name in ['Perso', 'Équipe 🌱']) {
      final engine = await books.prepare(name);
      await Directory('${await engine.root}/notes/.git')
          .create(recursive: true);
      await File('${await engine.root}/notes/test.md').writeAsString(name);
      await File('${await engine.root}/identity.pub')
          .writeAsString('ssh-ed25519 $name');
      await books.register(name, engine);
    }
    await expectLater(books.prepare('Perso'), throwsFormatException);
    await books.select('Perso');
    final restored = Repositories(profile);
    await restored.load();
    expect(restored.names, unorderedEquals([legacyBook, 'Perso', 'Équipe 🌱']));
    expect(restored.active, 'Perso');
    expect(await restored.current.publicKey(), 'ssh-ed25519 Perso');
    final work = await restored['Équipe 🌱'].root;
    final personal = await restored.current.root;
    await Link('$personal/notes/lien').create('$work/notes');
    await restored.remove('Perso');
    expect(await Directory('$personal/notes').exists(), false);
    expect(await File('$personal/identity.pub').exists(), true);
    expect(await File('$work/notes/test.md').readAsString(), 'Équipe 🌱');
    expect(await local.exists(), true);
    expect(restored.active, legacyBook);
    await restored.remove(legacyBook);
    expect(restored.active, 'Équipe 🌱');
    expect(await restored.current.publicKey(), 'ssh-ed25519 Équipe 🌱');
    final reopened = Repositories(profile);
    await reopened.load();
    expect(reopened.names, ['Équipe 🌱']);
    await reopened.remove('Équipe 🌱');
    expect(reopened.active, isNull);
    expect(await local.exists(), true);
  });

  test('A symlink cannot redirect removal to another checkout', () async {
    final root = await Directory.systemTemp.createTemp('angoon-protected-');
    addTearDown(() => root.delete(recursive: true));
    final books = Repositories(LinuxGitEngine(root));
    final folder = await Directory('${root.path}/notes/.git')
        .create(recursive: true);
    await books.load();
    await folder.parent.rename('${root.path}/outside');
    await Link('${root.path}/notes').create('${root.path}/outside');
    await expectLater(
      books.remove(legacyBook),
      throwsA(isA<FileSystemException>()),
    );
    expect(await Directory('${root.path}/outside/.git').exists(), true);
  });

  testWidgets('Cancel or confirm removal with unpushed changes', (t) async {
    final books = _Books(_Local(Directory('/nonexistent')));
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => removeRepository(context, books, 'Perso'),
            child: const Text('Ouvrir'),
          ),
        ),
      ),
    );
    Future<void> tap(String label) async {
      await t.tap(find.text(label));
      await t.pumpAndSettle();
    }

    await tap('Ouvrir');
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await tap('Cancel');
    expect(books.removed, isNull);
    await tap('Ouvrir');
    await t.enterText(find.byType(TextField), 'Autre');
    await t.pump();
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await t.enterText(find.byType(TextField), 'Perso');
    await t.pump();
    await tap('Delete');
    expect(books.removed, 'Perso');
  });
}
