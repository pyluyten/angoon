import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;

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

abstract class ChannelGitEngine extends NativeGitEngine {
  static const storage = MethodChannel('angoon/storage');
  Map<String, String?> get _scope;

  @override
  Future<String> get root async =>
      (await storage.invokeMethod<String>('root', _scope))!;

  @override
  Future<String?> publicKey() => storage.invokeMethod<String>('public', _scope);

  @override
  Future<void> storeIdentity(String publicLine, Uint8List bytes) =>
      storage.invokeMethod<void>('create', {
        ..._scope,
        'public': publicLine,
        'secret': bytes,
      });

  @override
  Future<Uint8List> unlock() async =>
      (await storage.invokeMethod<Uint8List>('unlock', _scope))!;
}

class AndroidGitEngine extends ChannelGitEngine {
  AndroidGitEngine([this.id]);
  final String? id;

  @override
  Map<String, String?> get _scope => {'repository': id};

  @override
  Future<HostFingerprint?> clone(
    String address,
    String branch, {
    String? approved,
  }) async {
    if (approved == null) {
      await ChannelGitEngine.storage.invokeMethod<void>('prepareClone', _scope);
    }
    return super.clone(address, branch, approved: approved);
  }

  @override
  Future<Directory?> notebook() async =>
      Platform.isAndroid ? super.notebook() : null;
}

class WindowsGitEngine extends ChannelGitEngine {
  WindowsGitEngine([this.id]);
  final String? id;

  @override
  Map<String, String?> get _scope => {'repository': id};

  @override
  Future<Directory?> notebook() async =>
      Platform.isWindows ? super.notebook() : null;
}

abstract interface class SyncEngine {
  Future<rust.SyncStatus> sync(
    rust.SyncAction action, {
    String message = '',
    List<String> expected = const [],
  });
}

abstract interface class MergeEngine {
  Future<rust.MergePlan> preview();
  Future<rust.SyncStatus> apply(
    rust.MergePlan plan,
    List<rust.MergeChoice> choices,
  );
}

abstract interface class HistoryEngine {
  Future<rust.NoteHistory> historyPage(String path, {String? cursor});
  Future<rust.RevisionContent> revision(
    String path, {
    String? id,
    String working = '',
  });
}

abstract class NativeGitEngine
    implements GitEngine, SyncEngine, MergeEngine, HistoryEngine {
  @override
  Future<rust.NoteHistory> historyPage(String path, {String? cursor}) async {
    await _native;
    return rust.noteHistory(root: await root, path: path, cursor: cursor);
  }

  @override
  Future<rust.RevisionContent> revision(
    String path, {
    String? id,
    String working = '',
  }) async {
    await _native;
    return rust.noteRevision(
      root: await root,
      path: path,
      id: id,
      working: working,
    );
  }

  @override
  Future<rust.MergePlan> preview() async {
    await _native;
    return rust.previewMerge(root: await root);
  }

  @override
  Future<rust.SyncStatus> apply(
    rust.MergePlan plan,
    List<rust.MergeChoice> choices,
  ) async {
    await _native;
    final secret = await unlock();
    try {
      return await rust.applyMerge(
        root: await root,
        secret: secret,
        branch: plan.branch,
        localId: plan.localId,
        remoteId: plan.remoteId,
        choices: choices,
      );
    } finally {
      clearKeyBytes(secret);
    }
  }

  @override
  Future<rust.SyncStatus> sync(
    rust.SyncAction action, {
    String message = '',
    List<String> expected = const [],
  }) async {
    await _native;
    final path = await root;
    // A background check must never create a new identity for a demo repository.
    if (action == rust.SyncAction.probe && await publicKey() == null) {
      throw StateError('No SSH identity available.');
    }
    final secret =
        action == rust.SyncAction.fetch ||
            action == rust.SyncAction.go ||
            action == rust.SyncAction.probe
        ? await unlock()
        : Uint8List(0);
    try {
      return await rust.syncNotes(
        root: path,
        action: action,
        secret: secret,
        message: message,
        expected: expected,
      );
    } finally {
      clearKeyBytes(secret);
    }
  }

  // Always load the bundled library, even when launched from a source checkout.
  static final Future<void> _native = RustLib.init(
    externalLibrary: Platform.isLinux
        ? ExternalLibrary.open(
            '${File(Platform.resolvedExecutable).parent.path}/lib/libangoon_git.so',
          )
        : Platform.isWindows
        ? ExternalLibrary.open(
            '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}angoon_git.dll',
          )
        : null,
  );

  Future<String> get root;
  Future<void> storeIdentity(String publicLine, Uint8List bytes);
  Future<Uint8List> unlock();

  @override
  Future<Directory?> notebook() async {
    final directory = Directory('${await root}/notes');
    return await directory.exists() ? directory : null;
  }

  @override
  Future<String> createKey() async {
    await _native;
    final key = await rust.generateIdentity();
    try {
      await storeIdentity(key.publicLine, key.secret);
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
    final path = await root;
    final secret = await unlock();
    try {
      final result = await rust.cloneNotes(
        root: path,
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
