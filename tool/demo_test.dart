import 'dart:io';

import 'package:angoon/native/api/git.dart';
import 'package:angoon/native/frb_generated.dart';
import 'package:angoon/note_store.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Du clone au push sur le serveur temporaire', () async {
    final env = Platform.environment;
    final root = env['ANGOON_LAB_HOME']!;
    final address = env['ANGOON_DEMO_URL']!;
    expect(Uri.parse(address).host, '127.0.0.1');
    await RustLib.init(
      externalLibrary: ExternalLibrary.open(
        'rust/target/debug/libangoon_git.so',
      ),
    );
    addTearDown(RustLib.dispose);
    final pair = await generateIdentity();
    await File('$root/session.pub').writeAsString('${pair.publicLine}\n');
    Future<HostCheck?> clone(String? approved) => cloneNotes(
      root: root,
      address: address,
      branch: '',
      secret: pair.secret,
      approved: approved,
    );
    final host = await clone(null);
    expect(host!.fingerprint, env['ANGOON_TEST_HOST']);
    expect(await clone(host.fingerprint), isNull);
    final store = NoteStore(Directory('$root/notes'));
    await store.save(await store.create('essai'), '# Essai');
    Future<SyncStatus> sync(
      SyncAction action, {
      List<String> changes = const [],
    }) => syncNotes(
      root: root,
      action: action,
      secret: pair.secret,
      message: 'Essai',
      expected: changes,
    );
    final status = await sync(SyncAction.fetch);
    expect(status.changes, ['+ essai.md']);
    expect((await sync(SyncAction.commit, changes: status.changes)).ahead, 1);
    expect((await sync(SyncAction.go)).ahead, 0);
  });
}
