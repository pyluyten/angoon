import 'dart:io';

import 'package:angoon/native/api/git.dart';
import 'package:angoon/native/frb_generated.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Native bridge generates a key and rejects local repositories',
    () async {
      final root = await Directory.systemTemp.createTemp('angoon-bridge-');
      addTearDown(() => root.delete(recursive: true));
      await RustLib.init(
        externalLibrary: ExternalLibrary.open(
          'rust/target/debug/libangoon_git.so',
        ),
      );
      addTearDown(RustLib.dispose);
      final pair = await generateIdentity();
      expect(pair.publicLine, startsWith('ssh-ed25519 '));
      expect(pair.secret, isNotEmpty);
      await expectLater(
        cloneNotes(
          root: root.path,
          address: 'file:///tmp/fixture',
          branch: '',
          secret: pair.secret,
        ),
        throwsA(anything),
      );
      expect(root.listSync(), isEmpty);
    },
    skip: Platform.environment['ANGOON_TEST_NATIVE'] != '1',
  );
}
