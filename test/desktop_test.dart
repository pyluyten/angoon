import 'dart:io';

import 'package:angoon/clone_page.dart';
import 'package:angoon/desktop.dart';
import 'package:angoon/hosting.dart';
import 'package:angoon/linux_engine.dart';
import 'package:angoon/notes.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _EmptyEngine extends LinuxGitEngine {
  _EmptyEngine() : super(Directory('/nonexistent'));
  @override
  Future<Directory?> notebook() async => null;
  @override
  Future<String?> publicKey() async => 'ssh-ed25519 test';
  String? requested;
  @override
  Future<Never> clone(String address, String branch, {String? approved}) async {
    requested = address;
    throw StateError('Test hors ligne');
  }
}

void main() {
  testWidgets(
    'Guided setup waits for confirmation before contacting the server',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1060, 860);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final engine = _EmptyEngine();
      addTearDown(engine.dispose);
      await tester.pumpWidget(
        MaterialApp(home: ClonePage(engine, laboratory: true)),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'alice/notes');
      await tester.pumpAndSettle();
      expect(find.text('git@github.com:alice/notes.git'), findsOneWidget);
      await tester.tap(find.text('GitLab'));
      await tester.pumpAndSettle();
      expect(find.text('git@gitlab.com:alice/notes.git'), findsOneWidget);
      expect(engine.requested, isNull);
      await tester.tap(find.text('Clone'));
      await tester.pumpAndSettle();
      expect(engine.requested, 'git@gitlab.com:alice/notes.git');
      await tester.tap(find.text('SSH'));
      await tester.pumpAndSettle();
      expect(find.text('SSH address'), findsOneWidget);
    },
  );

  test('Search a thousand notes by content and path', () async {
    final dir = await Directory.systemTemp.createTemp('angoon-many-');
    addTearDown(() => dir.delete(recursive: true));
    for (var i = 0; i < 1000; i++) {
      File('${dir.path}/note-$i.md')
          .writeAsStringSync('# Note $i\n\nUne phrase témoin n°$i.');
    }
    final notes = await loadRepositoryNotes(dir, skipHidden: true);
    expect(notes.length, 1000);
    expect(
      notes.where((n) => n.matches('TÉMOIN N°789.')).single.filename,
      'note-789.md',
    );
    expect(notes.where((n) => n.matches('NOTE-42.md')).single.title, 'Note 42');
  });

  test(
    'Linux keyring remains readable after closing the first profile',
    () async {
      final dir = await Directory.systemTemp.createTemp('angoon-test-');
      addTearDown(() => dir.delete(recursive: true));
      final engine = LinuxGitEngine(dir);
      final secret = Uint8List.fromList('test avec retour final\n'.codeUnits);
      await engine.storeIdentity('ssh-ed25519 test', secret);
      engine.dispose();
      final reopened = LinuxGitEngine(dir);
      addTearDown(reopened.dispose);
      expect(await reopened.unlock(), secret);
      expect(await dir.list().length, 1);
    },
    skip: Platform.environment['ANGOON_TEST_KEYRING'] != '1',
  );

  test('Hosting providers generate safe SSH addresses and settings URLs', () {
    final project = Hosting.github.project(' alice/notes.git ')!;
    expect(project.address, 'git@github.com:alice/notes.git');
    expect(
      project.settingsUrl.toString(),
      'https://github.com/alice/notes/settings/keys',
    );
    expect(
      Hosting.gitlab.project('g/equipe/notes')!.settingsUrl.toString(),
      'https://gitlab.com/g/equipe/notes/-/settings/repository',
    );
    expect(Hosting.github.project('g/equipe/notes'), isNull);
    for (final input in [
      'notes',
      'a/..',
      '../evil',
      'a//b',
      'a/x?key',
      'a/b#f',
      'http://example.org',
      'a/%2e%2e',
    ]) {
      expect(Hosting.gitlab.project(input), isNull, reason: input);
    }
  });

  test('Temporary Linux profiles only write the public key', () async {
    final dir = await Directory.systemTemp.createTemp('angoon-test-');
    addTearDown(() => dir.delete(recursive: true));
    final engine = LinuxGitEngine.fromEnvironment({
      'ANGOON_LAB_HOME': dir.path,
      'ANGOON_SESSION_KEY': '1',
    });
    final secret = Uint8List.fromList([1, 2, 3]);
    await engine.storeIdentity('ssh-ed25519 test', secret);
    secret.fillRange(0, 3, 0);
    expect(await engine.unlock(), [1, 2, 3]);
    expect(await engine.publicKey(), 'ssh-ed25519 test');
    final file = await dir.list().single as File;
    expect(await file.readAsString(), 'ssh-ed25519 test\n');
    engine.dispose();
    expect(await engine.publicKey(), isNull);
  });

  test('Local folders preserve Markdown and skip hidden directories', () async {
    final dir = await Directory.systemTemp.createTemp('angoon-test-');
    addTearDown(() => dir.delete(recursive: true));
    await Directory('${dir.path}/.cache').create();
    await File('${dir.path}/.cache/cache.md').writeAsString('# Caché');
    const raw = '# Titre\r\n\r\n  Une ligne  \r\n';
    await File('${dir.path}/guide.MD').writeAsString(raw);
    final notes = await loadRepositoryNotes(
      Directory('${dir.path}/'),
      skipHidden: true,
    );
    expect(notes.single.markdown, raw);
    expect(notes.single.filename, 'guide.MD');
    expect(notes.single.title, 'Titre');
    expect(notes.single.body, 'Une ligne');
  });

  testWidgets('Full-width notes, search, sharing and compact layouts', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1160, 760);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: DesktopNotebook(engine: _EmptyEngine(), environment: const {}),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    expect(find.text('Keyboard shortcuts'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNWidgets(5));
    expect(find.text('Angoon basics.md'), findsNothing);
    await tester.tap(find.text('Angoon basics'));
    await tester.pumpAndSettle();
    expect(find.text('Angoon basics.md'), findsOneWidget);
    expect(find.byType(Table), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('Angoon basics.md'), findsNothing);
    await tester.tap(find.byTooltip('Grid view'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'binoculars');
    await tester.pumpAndSettle();
    expect(find.text('Tables and lists'), findsOneWidget);
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    for (final action in ['Open folder', 'Refresh (F5)', 'Mobile preview']) {
      expect(find.text(action), findsNothing);
    }
    tester.state<ScaffoldState>(find.byType(Scaffold).first).closeDrawer();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tables and lists'));
    await tester.pumpAndSettle();
    expect(find.text('Tables and lists.md'), findsOneWidget);
    expect(find.byTooltip('Show source'), findsNothing);
    expect(find.byTooltip('Copy Markdown'), findsNothing);
    const channel = MethodChannel('angoon/linux');
    final messenger = tester.binding.defaultBinaryMessenger;
    MethodCall? sent;
    messenger.setMockMethodCallHandler(channel, (call) async {
      sent = call;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.tap(find.byTooltip('Note actions'));
    await tester.pumpAndSettle();
    expect(find.text('Copy Markdown'), findsOneWidget);
    expect(find.text('Share via Gist'), findsOneWidget);
    await tester.tap(find.text('Share .md file'));
    await tester.pumpAndSettle();
    expect(sent?.method, 'share');
    expect(sent?.arguments['filename'], 'Tables and lists.md');
    expect(sent?.arguments['markdown'], contains('Binoculars'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Clear'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('List view'));
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNWidgets(5));
    tester.view.physicalSize = const Size(385, 700);
    await tester.pumpAndSettle();
    expect(find.byType(SelectableText), findsNothing);
    await tester.tap(find.text('Links and backlinks'));
    await tester.pumpAndSettle();
    expect(find.text('Links and backlinks.md'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  });
}
