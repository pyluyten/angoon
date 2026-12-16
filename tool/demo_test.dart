import 'dart:io';

import 'package:angoon/native/api/git.dart';
import 'package:angoon/native/frb_generated.dart';
import 'package:angoon/note_store.dart';
import 'package:angoon/linux_engine.dart';
import 'package:angoon/repositories.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Clone and push to the temporary server', () async {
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
    final books = Repositories(LinuxGitEngine(Directory(root)));
    await books.load();
    final second = await books.prepare('Deuxième');
    final otherRoot = await second.root;
    expect(
      await cloneNotes(
        root: otherRoot,
        address: address,
        branch: '',
        secret: pair.secret,
        approved: host.fingerprint,
      ),
      isNull,
    );
    await books.register('Deuxième', second);
    expect(books.names, [legacyBook, 'Deuxième']);
    final store = NoteStore(Directory('$root/notes'));
    await store.save(await store.create('writing'), '# Writing');
    final deleted = (await store.read()).singleWhere(
      (note) => note.filename == 'welcome.md',
    );
    await store.deleteNotes([deleted]);
    Future<SyncStatus> sync(
      SyncAction action, {
      List<String> changes = const [],
    }) => syncNotes(
      root: root,
      action: action,
      secret: pair.secret,
      message: 'Writing',
      expected: changes,
    );
    final status = await sync(SyncAction.fetch);
    expect(status.changes, ['D welcome.md', '+ writing.md']);
    expect((await sync(SyncAction.commit, changes: status.changes)).ahead, 1);
    expect((await sync(SyncAction.go)).ahead, 0);
    expect(await File('$otherRoot/notes/writing.md').exists(), false);
    expect(await File('$otherRoot/notes/welcome.md').exists(), true);
    await books.remove('Deuxième');
    expect(books.active, legacyBook);
    expect(await File('$root/notes/writing.md').readAsString(), '# Writing');
    expect((await sync(SyncAction.fetch)).ahead, 0);
  });
}
