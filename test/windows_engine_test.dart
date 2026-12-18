import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:angoon/git_engine.dart';
import 'package:angoon/notes.dart';
import 'package:angoon/repositories.dart';
import 'package:angoon/reader.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Le moteur Windows échange les clés avec le coffre natif', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final channel = ChannelGitEngine.storage;
    final calls = <String>[];
    String? storedPublic;
    Uint8List? storedSecret;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'root':
          return r'C:\Users\Tester\AppData\Local\Angoon';
        case 'public':
          return storedPublic;
        case 'create':
          final arguments = Map<Object?, Object?>.from(call.arguments as Map);
          storedPublic = arguments['public'] as String;
          storedSecret = Uint8List.fromList(arguments['secret'] as Uint8List);
          return null;
        case 'unlock':
          return storedSecret;
      }
      throw StateError('Méthode inattendue : ${call.method}');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final engine = WindowsGitEngine();
    expect(await engine.root, r'C:\Users\Tester\AppData\Local\Angoon');
    expect(await engine.publicKey(), isNull);
    final secret = Uint8List.fromList([1, 2, 3]);
    await engine.storeIdentity('ssh-ed25519 test', secret);
    secret.fillRange(0, secret.length, 0);

    expect(await engine.publicKey(), 'ssh-ed25519 test');
    expect(await engine.unlock(), [1, 2, 3]);
    expect(calls, ['root', 'public', 'create', 'public', 'unlock']);
  });

  test('Les dépôts Windows isolent leur coffre par identifiant', () async {
    final root = await Directory.systemTemp.createTemp('angoon-windows-');
    addTearDown(() => root.delete(recursive: true));

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final channel = ChannelGitEngine.storage;
    final scopes = <String?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      final arguments = Map<Object?, Object?>.from(call.arguments as Map);
      final id = arguments['repository'] as String?;
      scopes.add(id);
      if (call.method == 'root') {
        return id == null
            ? root.path
            : '${root.path}${Platform.pathSeparator}repositories'
                  '${Platform.pathSeparator}$id';
      }
      if (call.method == 'public') return null;
      if (call.method == 'create') return null;
      if (call.method == 'unlock') return Uint8List.fromList([4]);
      throw StateError('Méthode inattendue : ${call.method}');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final books = Repositories(WindowsGitEngine());
    final engine = await books.prepare('Équipe');
    final id = base64Url.encode(utf8.encode('Équipe')).replaceAll('=', '');

    expect(engine, isA<WindowsGitEngine>());
    expect(
      await engine.root,
      '${root.path}${Platform.pathSeparator}repositories'
      '${Platform.pathSeparator}$id',
    );
    await engine.publicKey();
    await engine.storeIdentity('ssh-ed25519 test', Uint8List.fromList([1]));
    expect(await engine.unlock(), [4]);
    expect(scopes.whereType<String>(), everyElement(id));
  });

  testWidgets('Le lecteur Windows permet de copier et enregistrer une note', (
    tester,
  ) async {
    if (!Platform.isWindows) return;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final requests = <Map<Object?, Object?>>[];
    messenger.setMockMethodCallHandler(ChannelGitEngine.storage, (call) async {
      expect(call.method, 'share');
      requests.add(Map<Object?, Object?>.from(call.arguments as Map));
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(ChannelGitEngine.storage, null),
    );

    const markdown = '# Guide\n\nUn lien [[annexe]].';
    await tester.pumpWidget(
      MaterialApp(home: Reader(Note.parse('guide.md', markdown))),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Share a copy'));
    await tester.pumpAndSettle();
    expect(find.text('Copy text'), findsOneWidget);
    await tester.tap(find.text('Copy text'));
    await tester.pumpAndSettle();
    expect(requests.single, {'text': markdown});
    expect(find.text('Markdown copied to clipboard.'), findsOneWidget);

    await tester.tap(find.byTooltip('Share a copy'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share .md file'));
    await tester.pumpAndSettle();
    expect(requests.last, {'text': markdown, 'file': 'guide.md'});
  });
}
