import 'dart:io';

import 'package:flutter/services.dart';

import 'native/api/git.dart' as rust;
import 'native/frb_generated.dart';

// Platform channels can return read-only views. Only clear writable buffers.
void clearKeyBytes(Uint8List bytes) {
  try {
    bytes.fillRange(0, bytes.length, 0);
  } on UnsupportedError {
    // The channel owns this immutable buffer. Preserve the SSH result/error.
  }
}

class HostFingerprint {
  final String endpoint;
  final String fingerprint;
  const HostFingerprint(this.endpoint, this.fingerprint);
}

abstract interface class GitEngine {
  Future<String?> publicKey();
  Future<String> createKey();
  Future<HostFingerprint?> clone(
    String address,
    String branch, {
    String? approved,
  });
  Future<Directory?> notebook();
}

class AndroidGitEngine implements GitEngine {
  static const storage = MethodChannel('angoon/storage');
  static final Future<void> _native = RustLib.init();

  Future<String> get _root async =>
      (await storage.invokeMethod<String>('root'))!;

  @override
  Future<Directory?> notebook() async {
    if (!Platform.isAndroid) return null;
    final directory = Directory('${await _root}/notes');
    return await directory.exists() ? directory : null;
  }

  @override
  Future<String?> publicKey() => storage.invokeMethod<String>('public');

  @override
  Future<String> createKey() async {
    await _native;
    final key = await rust.generateIdentity();
    try {
      await storage.invokeMethod<void>('create', {
        'public': key.publicLine,
        'secret': key.secret,
      });
      return key.publicLine;
    } finally {
      clearKeyBytes(key.secret);
    }
  }

  @override
  Future<HostFingerprint?> clone(
    String address,
    String branch, {
    String? approved,
  }) async {
    await _native;
    final root = await _root;
    final secret = (await storage.invokeMethod<Uint8List>('unlock'))!;
    try {
      final result = await rust.cloneNotes(
        root: root,
        address: address,
        branch: branch,
        secret: secret,
        approved: approved,
      );
      return result == null
          ? null
          : HostFingerprint(result.endpoint, result.fingerprint);
    } finally {
      clearKeyBytes(secret);
    }
  }
}
